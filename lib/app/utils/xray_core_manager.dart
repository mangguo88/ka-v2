// karing-v2: Xray 内核切换第一期（Windows，aa 2026-12-17）。
// sing-box 仍当前置（入站 10818/10819、分流、TUN、Clash API），
// 当前节点选 Xray 时由本类拉起 xray.exe，sing-box 里该节点出站
// 改成 socks 指向 xray 本地入站。安卓不走这里（第二期）。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/xray_config_builder.dart';
import 'package:path/path.dart' as path;

class XrayCoreManager {
  static Process? _process;
  static int _internalPort = 0;
  static String _currentTag = "";
  static String _stderrTail = "";

  static bool get isRunning => _process != null;
  static int get internalPort => _internalPort;
  static String get currentTag => _currentTag;

  static bool useXray(ProxyConfig server) {
    if (!Platform.isWindows) return false;
    if (!XrayConfigBuilder.supportsType(server.type)) return false;
    final raw = server.raw;
    if (raw is! Map) return false;
    return XrayConfigBuilder.coreTypeOf(raw) == XrayConfigBuilder.kCoreXray;
  }

  static String xrayExePath() {
    return path.join(PathUtils.exeDir(), "xray.exe");
  }

  static Future<int> _freePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  /// 拉起 xray 跑当前节点。成功返回 null，失败返回中文原因。
  static Future<String?> startForServer(ProxyConfig server) async {
    if (!Platform.isWindows) return "Xray 内核第一期只支持 Windows";
    await stop();
    final exe = xrayExePath();
    if (!await File(exe).exists()) {
      return "找不到 xray.exe（应在程序目录下），请确认用的是带 Xray 的新构建包";
    }
    final raw = server.raw is Map
        ? (server.raw as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    // 复用上次内部端口，重载时 sing-box 旧出站不至于指向死端口。
    if (_internalPort == 0) {
      _internalPort = await _freePort();
    }
    final config = XrayConfigBuilder.build(
      type: server.type,
      raw: raw,
      internalPort: _internalPort,
    );
    final profileDir = await PathUtils.profileDir();
    final configPath = path.join(profileDir, "xray_config.json");
    try {
      await File(configPath).writeAsString(
        const JsonEncoder.withIndent('  ').convert(config),
        flush: true,
      );
    } catch (err) {
      return "写 Xray 配置失败：$err";
    }
    return _launch(exe, configPath, server.tag);
  }

  static Future<String?> _launch(
    String exe,
    String configPath,
    String tag, {
    List<int>? waitPorts,
  }) async {
    _stderrTail = "";
    Process process;
    try {
      process = await Process.start(
        exe,
        ["run", "-c", configPath],
        workingDirectory: PathUtils.exeDir(),
      );
    } catch (err) {
      return "启动 xray.exe 失败：$err";
    }
    _process = process;
    _currentTag = tag;
    process.stderr.transform(utf8.decoder).listen((data) {
      _stderrTail = (_stderrTail + data);
      if (_stderrTail.length > 4000) {
        _stderrTail = _stderrTail.substring(_stderrTail.length - 4000);
      }
    });
    process.stdout.transform(utf8.decoder).listen((_) {});
    var exited = false;
    process.exitCode.then((_) {
      exited = true;
      if (identical(_process, process)) {
        _process = null;
        _currentTag = "";
      }
    });
    // 等本地 socks 入站监听起来（最多 5 秒），进程先退就报 stderr。
    for (var i = 0; i < 50; i++) {
      if (exited) {
        return "xray.exe 启动后退出：${_stderrTail.trim()}";
      }
      try {
        for (final port in waitPorts ?? [_internalPort]) {
          final socket = await Socket.connect(
            InternetAddress.loopbackIPv4,
            port,
            timeout: const Duration(milliseconds: 200),
          );
          await socket.close();
        }
        Log.d("xray started tag=$tag port=$_internalPort");
        return null;
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
    }
    await stop();
    return "xray.exe 启动超时：${_stderrTail.trim()}";
  }

  /// 拉起 xray 跑负载均衡组（多节点 balancer）。
  /// 不支持的协议（hy2/TUIC 等）跳过；可用节点少于 2 个报错。
  static Future<String?> startForLoadBalance(
      String remark, List<ProxyConfig> servers) async {
    if (!Platform.isWindows) return "负载均衡走 Xray 内核，第一期只支持 Windows";
    await stop();
    final exe = xrayExePath();
    if (!await File(exe).exists()) {
      return "找不到 xray.exe（应在程序目录下），请确认用的是带 Xray 的新构建包";
    }
    final nodes = <Map<String, dynamic>>[];
    for (final server in servers) {
      if (!XrayConfigBuilder.supportsType(server.type)) continue;
      final raw = server.raw is Map
          ? (server.raw as Map).map((k, v) => MapEntry(k.toString(), v))
          : <String, dynamic>{};
      raw["_type"] = server.type;
      nodes.add(raw);
    }
    if (nodes.length < 2) {
      return "负载均衡至少需要 2 个 Xray 支持的节点（VMess/VLESS/Trojan/SS/SOCKS/HTTP），hy2/TUIC 等不支持";
    }
    if (_internalPort == 0) {
      _internalPort = await _freePort();
    }
    final config = XrayConfigBuilder.buildLoadBalance(
      nodes: nodes,
      internalPort: _internalPort,
    );
    final profileDir = await PathUtils.profileDir();
    final configPath = path.join(profileDir, "xray_config.json");
    try {
      await File(configPath).writeAsString(
        const JsonEncoder.withIndent('  ').convert(config),
        flush: true,
      );
    } catch (err) {
      return "写 Xray 配置失败：$err";
    }
    return _launch(exe, configPath, "lb:$remark");
  }


  /// Combined start: optional single Xray node + all load-balance
  /// groups referenced by diversion rules (or current), one xray
  /// process, one socks inbound per group.
  /// Returns (error, groupRemark -> port, singlePort).
  static Future<(String?, Map<String, int>, int)> startCombined({
    ProxyConfig? single,
    required Map<String, List<ProxyConfig>> loadBalances,
  }) async {
    if (!Platform.isWindows) {
      return ("Xray 内核第一期只支持 Windows", <String, int>{}, 0);
    }
    await stop();
    final exe = xrayExePath();
    if (!await File(exe).exists()) {
      return (
        "找不到 xray.exe（应在程序目录下），请确认用的是带 Xray 的新构建包",
        <String, int>{},
        0
      );
    }
    Map<String, dynamic> rawOf(ProxyConfig s) {
      final raw = s.raw is Map
          ? (s.raw as Map).map((k, v) => MapEntry(k.toString(), v))
          : <String, dynamic>{};
      raw["_type"] = s.type;
      return raw;
    }

    final ports = <String, int>{};
    final groups = <Map<String, dynamic>>[];
    for (final entry in loadBalances.entries) {
      final nodes = entry.value
          .where((s) => XrayConfigBuilder.supportsType(s.type))
          .map(rawOf)
          .toList();
      if (nodes.length < 2) {
        return (
          "负载均衡「${entry.key}」至少需要 2 个 Xray 支持的节点（VMess/VLESS/Trojan/SS/SOCKS/HTTP），hy2/TUIC 等不支持",
          <String, int>{},
          0
        );
      }
      final port = await _freePort();
      ports[entry.key] = port;
      groups.add({"port": port, "nodes": nodes});
    }
    var singlePort = 0;
    if (single != null) {
      if (_internalPort == 0) {
        _internalPort = await _freePort();
      }
      singlePort = _internalPort;
    } else if (ports.isNotEmpty) {
      _internalPort = ports.values.first;
    }
    final config = XrayConfigBuilder.buildCombined(
      single: single == null ? null : rawOf(single),
      singlePort: singlePort,
      groups: groups,
    );
    final profileDir = await PathUtils.profileDir();
    final configPath = path.join(profileDir, "xray_config.json");
    try {
      await File(configPath).writeAsString(
        const JsonEncoder.withIndent('  ').convert(config),
        flush: true,
      );
    } catch (err) {
      return ("写 Xray 配置失败：$err", <String, int>{}, 0);
    }
    final err = await _launch(
      exe,
      configPath,
      single?.tag ?? "lb:${ports.keys.join(",")}",
      waitPorts: [
        if (singlePort > 0) singlePort,
        ...ports.values,
      ],
    );
    return (err, ports, singlePort);
  }

  static Future<void> stop() async {
    final process = _process;
    _process = null;
    _currentTag = "";
    if (process != null) {
      process.kill();
      try {
        await process.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {
        process.kill(ProcessSignal.sigkill);
      }
    }
  }

  /// 单节点测延迟：临时拉一个 xray 实例，走本地 http 入口发请求计时，
  /// 不打扰正在跑的主实例。返回毫秒，失败 -1。
  static Future<int> testLatency(ProxyConfig server, String url) async {
    if (!Platform.isWindows) return -1;
    final exe = xrayExePath();
    if (!await File(exe).exists()) return -1;
    final raw = server.raw is Map
        ? (server.raw as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    final port = await _freePort();
    final config = XrayConfigBuilder.build(
      type: server.type,
      raw: raw,
      internalPort: port,
    );
    // 测延迟另开 http 入口，Dart HttpClient 直接走它计时。
    final httpPort = await _freePort();
    (config["inbounds"] as List).add({
      "tag": "kav2-xray-test-in",
      "listen": "127.0.0.1",
      "port": httpPort,
      "protocol": "http",
    });
    ((config["routing"] as Map)["rules"] as List).add({
      "type": "field",
      "inboundTag": ["kav2-xray-test-in"],
      "outboundTag": "proxy",
    });
    final profileDir = await PathUtils.profileDir();
    final configPath = path.join(profileDir, "xray_test_config.json");
    Process? process;
    try {
      await File(configPath).writeAsString(
        const JsonEncoder.withIndent('  ').convert(config),
        flush: true,
      );
      process = await Process.start(
        exe,
        ["run", "-c", configPath],
        workingDirectory: PathUtils.exeDir(),
      );
      process.stderr.drain<void>();
      process.stdout.drain<void>();
      var ready = false;
      for (var i = 0; i < 50 && !ready; i++) {
        try {
          final socket = await Socket.connect(
            InternetAddress.loopbackIPv4,
            httpPort,
            timeout: const Duration(milliseconds: 200),
          );
          await socket.close();
          ready = true;
        } catch (_) {
          await Future.delayed(const Duration(milliseconds: 100));
        }
      }
      if (!ready) return -1;
      final client = HttpClient();
      client.findProxy = (_) => "PROXY 127.0.0.1:$httpPort";
      // karing-v2：默认验证书，自签例外看设置开关（aa 2026-12-20）。
      client.badCertificateCallback = (cert, host, port) =>
          SettingManager.getConfig().allowInsecureCertificate;
      client.connectionTimeout = const Duration(seconds: 10);
      try {
        final stopwatch = Stopwatch()..start();
        final request = await client
            .getUrl(Uri.parse(url))
            .timeout(const Duration(seconds: 15));
        final response =
            await request.close().timeout(const Duration(seconds: 15));
        await response.drain<void>();
        stopwatch.stop();
        return stopwatch.elapsedMilliseconds;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return -1;
    } finally {
      process?.kill();
    }
  }
}

