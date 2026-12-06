// karing-v2：节点 IP 归属地查询（免费接口 + 本地缓存）。
//
// 主接口 ip-api.com /batch（免费档，每批最多 100 个 IP，每分钟最多
// 45 次请求，HTTP 明文——免费档只支持 http）。
// 备用接口 ipwho.is（免费档，无需 key，HTTPS，逐个查，每月 1 万次）。
// 主接口在部分网络下可能不通（比如国内 HTTP 被干扰、超时、限流
// 429），查不到的 IP 自动走备用接口；两个都失败才留空。
// 失败不丢弃：按退避重试（30s/60s/120s/300s，最多 5 次）；5 次都
// 失败则等下次触发（切分组、重进页面、重启应用都会重新排队），
// 不再一次失败就永远显示地球。
// 结果存本地 JSON 缓存（90 天有效），38 个节点一轮通常只发 1 次请求。
// 只把 IP 本身发给接口，不含其他数据。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:karing/app/utils/path_utils.dart';
import 'package:path/path.dart' as path;

class IpCountryCache {
  static const String _apiUrl = 'http://ip-api.com/batch';
  static const String _fallbackBaseUrl = 'https://ipwho.is';
  static const Duration _cacheTtl = Duration(days: 90);
  static const int _maxBatch = 100;
  static const Duration _batchDelay = Duration(milliseconds: 300);
  static const int _maxAttempts = 5;
  // 失败退避：第 1 次失败后 30s、第 2 次 60s、第 3 次 120s、第 4 次 300s。
  static const List<int> _backoffSeconds = [30, 60, 120, 300];
  static const int _fallbackConcurrency = 5;

  static final Map<String, _CacheEntry> _cache = {};
  static final Set<String> _pending = {};
  static final Map<String, int> _attempts = {};
  static final Map<String, DateTime> _nextRetryAt = {};
  static final List<void Function()> _listeners = [];
  static bool _loaded = false;
  static Future<void>? _loading;
  static bool _flushScheduled = false;
  static bool _flushing = false;
  static Timer? _retryTimer;

  /// 查一个 IP 的国家代码（小写两字母），缓存里没有返回 null。
  /// 未缓存的 IP 自动加入待查队列（300ms 内凑齐一批一次发走），
  /// 查完后通知监听者（表格/卡片重建显示国旗）。
  static Future<String?> lookup(String ip) async {
    final key = ip.trim();
    if (key.isEmpty) {
      return null;
    }
    await _ensureLoaded();
    final entry = _cache[key];
    if (entry != null) {
      if (!entry.isStale) {
        return entry.code;
      }
      // 过期条目：先返回旧值顶着，后台重新查。
      _queue(key);
      return entry.code;
    }
    _queue(key);
    return null;
  }

  /// 批量查一批 IP（已缓存的直接返回，不重复请求）。
  static Future<Map<String, String>> lookupAll(List<String> ips) async {
    final result = <String, String>{};
    final missing = <String>[];
    await _ensureLoaded();
    for (final ip in ips) {
      final key = ip.trim();
      if (key.isEmpty) {
        continue;
      }
      final entry = _cache[key];
      if (entry != null && !entry.isStale) {
        result[key] = entry.code;
      } else {
        missing.add(key);
      }
    }
    if (missing.isEmpty) {
      return result;
    }
    final fetched = await _fetchBatch(missing);
    result.addAll(fetched);
    return result;
  }

  /// 缓存更新监听（国旗 widget 在 initState 注册、dispose 取消）。
  static void addListener(void Function() listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  static void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  static void _notify() {
    for (final listener in List.of(_listeners)) {
      try {
        listener();
      } catch (_) {}
    }
  }

  /// 字符串是不是合法的 IPv4/IPv6 地址。
  static bool isIp(String value) {
    return InternetAddress.tryParse(value.trim()) != null;
  }

  static void _queue(String ip) {
    if (_cache.containsKey(ip) && !_cache[ip]!.isStale) {
      return;
    }
    if (_pending.contains(ip)) {
      return; // 已在队列里（含退避等待中），不再重复排队。
    }
    _pending.add(ip);
    _attempts.remove(ip);
    _nextRetryAt.remove(ip);
    _scheduleFlush(_batchDelay);
  }

  static void _scheduleFlush(Duration delay) {
    if (_flushScheduled) {
      return;
    }
    _flushScheduled = true;
    Future.delayed(delay, _flushPending);
  }

  static Future<void> _flushPending() async {
    _flushScheduled = false;
    if (_pending.isEmpty || _flushing) {
      return;
    }
    final now = DateTime.now();
    // 只取到期的 IP（退避等待中的这次不查）。
    final batch = _pending
        .where((ip) {
          final t = _nextRetryAt[ip];
          return t == null || !t.isAfter(now);
        })
        .take(_maxBatch)
        .toList();
    if (batch.isEmpty) {
      // 都在退避等待中：按最近的到期时间再约一次。
      _scheduleRetryTimer();
      return;
    }
    _flushing = true;
    try {
      final resolved = await _fetchBatch(batch);
      var hasFailed = false;
      for (final ip in batch) {
        if (resolved.containsKey(ip)) {
          _pending.remove(ip);
          _attempts.remove(ip);
          _nextRetryAt.remove(ip);
        } else {
          // 没查到：记一次，5 次以内留在队列里等退避重试。
          final n = (_attempts[ip] ?? 0) + 1;
          if (n >= _maxAttempts) {
            _pending.remove(ip);
            _attempts.remove(ip);
            _nextRetryAt.remove(ip);
          } else {
            _attempts[ip] = n;
            _nextRetryAt[ip] = now.add(
              Duration(seconds: _backoffSeconds[n - 1]),
            );
            hasFailed = true;
          }
        }
      }
      if (_pending.isNotEmpty) {
        if (hasFailed) {
          _scheduleRetryTimer();
        } else {
          // 还有未到期的或新加入的，300ms 后再跑一轮。
          _scheduleFlush(_batchDelay);
        }
      }
    } finally {
      _flushing = false;
    }
  }

  /// 按最近的退避到期时间约一次重试。
  static void _scheduleRetryTimer() {
    _retryTimer?.cancel();
    DateTime? earliest;
    for (final ip in _pending) {
      final t = _nextRetryAt[ip];
      if (t == null) {
        continue;
      }
      if (earliest == null || t.isBefore(earliest)) {
        earliest = t;
      }
    }
    if (earliest == null) {
      return;
    }
    var delay = earliest.difference(DateTime.now());
    if (delay.isNegative) {
      delay = Duration.zero;
    }
    _retryTimer = Timer(delay, () => _scheduleFlush(Duration.zero));
  }

  /// 发一批查询（最多 100 个），只返回查到的 {ip: 国家代码}。
  /// 先走主接口 ip-api.com，查不到的再走备用 ipwho.is（HTTPS）。
  static Future<Map<String, String>> _fetchBatch(List<String> ips) async {
    final result = <String, String>{};
    if (ips.isEmpty) {
      return result;
    }
    result.addAll(await _fetchFromIpApi(ips));
    final missing = ips.where((ip) => !result.containsKey(ip)).toList();
    if (missing.isNotEmpty) {
      result.addAll(await _fetchFromIpWhoIs(missing));
    }
    if (result.isNotEmpty) {
      for (final entry in result.entries) {
        _cache[entry.key] = _CacheEntry(entry.value, DateTime.now());
      }
      await _save();
      _notify();
    }
    return result;
  }

  /// 主接口 ip-api.com /batch（HTTP，免费档每批 100 个、每分钟 45 次）。
  static Future<Map<String, String>> _fetchFromIpApi(List<String> ips) async {
    final result = <String, String>{};
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 8);
      final request = await client.postUrl(Uri.parse(_apiUrl));
      request.headers.contentType = ContentType.json;
      final body = ips
          .map((ip) => {
                'query': ip,
                'fields': 'status,countryCode,query',
              })
          .toList();
      request.write(jsonEncode(body));
      final response = await request
          .close()
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        return result;
      }
      final text = await response.transform(utf8.decoder).join();
      final data = jsonDecode(text);
      if (data is! List) {
        return result;
      }
      for (final item in data) {
        if (item is! Map) {
          continue;
        }
        if (item['status'] != 'success') {
          continue;
        }
        final query = (item['query'] as String?)?.trim() ?? '';
        final code = (item['countryCode'] as String?)?.trim().toLowerCase() ??
            '';
        if (query.isEmpty || code.isEmpty || code.length != 2) {
          continue;
        }
        result[query] = code;
      }
    } catch (_) {
      // 主接口不通（被墙、超时、限流）很正常，交给备用接口。
    } finally {
      client?.close(force: true);
    }
    return result;
  }

  /// 备用接口 ipwho.is（HTTPS，免费档无需 key，每月 1 万次）。
  /// 主接口查不到的 IP 逐个查，5 个并发。
  static Future<Map<String, String>> _fetchFromIpWhoIs(
    List<String> ips,
  ) async {
    final result = <String, String>{};
    for (var i = 0; i < ips.length; i += _fallbackConcurrency) {
      final chunk = ips.skip(i).take(_fallbackConcurrency).toList();
      final codes = await Future.wait(chunk.map(_fetchOneFromIpWhoIs));
      for (var j = 0; j < chunk.length; j++) {
        final code = codes[j];
        if (code != null) {
          result[chunk[j]] = code;
        }
      }
    }
    return result;
  }

  static Future<String?> _fetchOneFromIpWhoIs(String ip) async {
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 6);
      final request = await client.getUrl(
        Uri.parse('$_fallbackBaseUrl/$ip?fields=country_code,success'),
      );
      final response = await request
          .close()
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        return null;
      }
      final text = await response.transform(utf8.decoder).join();
      final data = jsonDecode(text);
      if (data is! Map || data['success'] != true) {
        return null;
      }
      final code = (data['country_code'] as String?)?.trim().toLowerCase() ??
          '';
      if (code.length != 2) {
        return null;
      }
      return code;
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  static Future<void> _ensureLoaded() {
    _loading ??= _load();
    return _loading!;
  }

  static Future<void> _load() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    try {
      final file = File(await _cacheFilePath());
      if (!await file.exists()) {
        return;
      }
      final text = await file.readAsString();
      if (text.isEmpty) {
        return;
      }
      final data = jsonDecode(text);
      if (data is! Map) {
        return;
      }
      data.forEach((key, value) {
        if (key is! String || value is! Map) {
          return;
        }
        final code = (value['code'] as String?)?.trim().toLowerCase() ?? '';
        final time = (value['time'] as num?)?.toInt() ?? 0;
        if (code.length != 2 || time <= 0) {
          return;
        }
        _cache[key] = _CacheEntry(
          code,
          DateTime.fromMillisecondsSinceEpoch(time),
        );
      });
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      final file = File(await _cacheFilePath());
      final data = <String, dynamic>{};
      _cache.forEach((ip, entry) {
        data[ip] = {
          'code': entry.code,
          'time': entry.time.millisecondsSinceEpoch,
        };
      });
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {}
  }

  static Future<String> _cacheFilePath() async {
    final dir = await PathUtils.cacheDir();
    return path.join(dir, 'ip_country_cache.json');
  }
}

class _CacheEntry {
  _CacheEntry(this.code, this.time);

  final String code;
  final DateTime time;

  bool get isStale =>
      DateTime.now().difference(time) > IpCountryCache._cacheTtl;
}
