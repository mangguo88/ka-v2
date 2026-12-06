// karing-v2：节点 IP 归属地查询（免费接口 ip-api.com + 本地缓存）。
//
// 为什么不用仓库里的 .srs：assets/datas/geoip/*.srs 是 sing-box 二进制
// 规则集（"SRS" + 版本 + zlib 压缩），Dart 侧没有现成解析器，从头写
// 解析器成本高、且无法在本机离线验证格式正确性；geoip_subnets.json
// 每国只有一条示例子网，不能用于真实归属查询。
// 方案：节点地址是 IP 且别名/地址关键词匹配不到时，用 ip-api.com 的
// /batch 接口（免费档，每批最多 100 个 IP，每分钟最多 45 次请求）
// 在线查，结果存本地 JSON 缓存（90 天有效），38 个节点一轮只发
// 1 次请求，之后不再重复查。只把 IP 本身发给接口，不含其他数据。
// 注意：免费档只支持 http（https 不通），这是接口的限制。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:karing/app/utils/path_utils.dart';
import 'package:path/path.dart' as path;

class IpCountryCache {
  static const String _apiUrl = 'http://ip-api.com/batch';
  static const Duration _cacheTtl = Duration(days: 90);
  static const int _maxBatch = 100;
  static const Duration _batchDelay = Duration(milliseconds: 300);

  static final Map<String, _CacheEntry> _cache = {};
  static final Set<String> _pending = {};
  static final List<void Function()> _listeners = [];
  static bool _loaded = false;
  static Future<void>? _loading;
  static bool _flushScheduled = false;
  static bool _flushing = false;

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
    _pending.add(ip);
    if (_flushScheduled) {
      return;
    }
    _flushScheduled = true;
    Future.delayed(_batchDelay, _flushPending);
  }

  static Future<void> _flushPending() async {
    _flushScheduled = false;
    if (_pending.isEmpty || _flushing) {
      return;
    }
    _flushing = true;
    try {
      final batch = _pending.take(_maxBatch).toList();
      for (final ip in batch) {
        _pending.remove(ip);
      }
      await _fetchBatch(batch);
      if (_pending.isNotEmpty) {
        _flushScheduled = true;
        Future.delayed(_batchDelay, _flushPending);
      }
    } finally {
      _flushing = false;
    }
  }

  /// 发一批查询（最多 100 个），只返回查到的 {ip: 国家代码}。
  static Future<Map<String, String>> _fetchBatch(List<String> ips) async {
    final result = <String, String>{};
    if (ips.isEmpty) {
      return result;
    }
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 10);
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
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        return result;
      }
      final text = await response.transform(utf8.decoder).join();
      final data = jsonDecode(text);
      if (data is! List) {
        return result;
      }
      var changed = false;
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
        _cache[query] = _CacheEntry(code, DateTime.now());
        result[query] = code;
        changed = true;
      }
      if (changed) {
        await _save();
        _notify();
      }
    } catch (_) {
      // 查不到就保持地球图标，不弹错（离线/接口限流都是正常情况）。
    } finally {
      client?.close(force: true);
    }
    return result;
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
