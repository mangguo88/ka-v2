// ignore_for_file: non_constant_identifier_names
// karing-v2：Windows 真实现——直接拉起 karingService.exe 子进程。
// 占位包之前 start() 假装成功、currentState 恒为 disconnected，
// 导致测延迟永远报 "service is not running"、节点永远连不上。
// 现在：prepareConfig 存下控制端口/核心配置路径/service.json 路径等，
// start() 用 Process.start 拉起
// "karingService.exe run -c service_core.json -s service.json"，
// 轮询 Clash API 控制端口直到通（或超时），currentState 按子进程
// 存活状态返回，stop() 杀掉子进程。非 Windows 平台仍为空操作。
// 注意：-s（service.json）必须传——run 命令的 karing 扩展启动时要
// 读 service.json（控制端口/work_dir 等），不传它读空路径直接
// FATAL "open : The system cannot find the file specified."，
// 之前只传 -c 就是这么退的。
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:vpn_service/proxy_manager.dart';
import 'package:vpn_service/state.dart';

class VpnServiceResultError {
  String message;

  VpnServiceResultError([this.message = '']);
}

enum VpnServiceWaitType {
  done,
  timeout,
}

class VpnServiceWaitResult {
  final VpnServiceWaitType type;
  final VpnServiceResultError? err;

  VpnServiceWaitResult(this.type, this.err);
}

class VpnServiceConfig {
  int control_port = 0;
  String base_dir = '';
  String work_dir = '';
  String cache_dir = '';
  String core_path = '';
  String log_path = '';
  String err_path = '';
  String id = '';
  String version = '';
  String name = '';
  String secret = '';
  String install_refer = '';
  int expired_time = 0;
  String time_connect = '';
  String time_disconnect = '';
  String sentry_minversion = '';

  VpnServiceConfig();

  void fromJson(Map<String, dynamic> json) {
    control_port = json['control_port'] as int? ?? control_port;
    base_dir = json['base_dir'] as String? ?? base_dir;
    work_dir = json['work_dir'] as String? ?? work_dir;
    cache_dir = json['cache_dir'] as String? ?? cache_dir;
    core_path = json['core_path'] as String? ?? core_path;
    log_path = json['log_path'] as String? ?? log_path;
    err_path = json['err_path'] as String? ?? err_path;
    id = json['id'] as String? ?? id;
    version = json['version'] as String? ?? version;
    name = json['name'] as String? ?? name;
    secret = json['secret'] as String? ?? secret;
    install_refer = json['install_refer'] as String? ?? install_refer;
    expired_time = json['expired_time'] as int? ?? expired_time;
    time_connect = json['time_connect'] as String? ?? time_connect;
    time_disconnect = json['time_disconnect'] as String? ?? time_disconnect;
    sentry_minversion = json['sentry_minversion'] as String? ?? sentry_minversion;
  }

  Map<String, dynamic> toJson() {
    return {
      'control_port': control_port,
      'base_dir': base_dir,
      'work_dir': work_dir,
      'cache_dir': cache_dir,
      'core_path': core_path,
      'log_path': log_path,
      'err_path': err_path,
      'id': id,
      'version': version,
      'name': name,
      'secret': secret,
      'install_refer': install_refer,
      'expired_time': expired_time,
      'time_connect': time_connect,
      'time_disconnect': time_disconnect,
      'sentry_minversion': sentry_minversion,
    };
  }
}

class FlutterVpnService {
  FlutterVpnService._();

  // karing-v2：Windows 服务进程跟踪（见文件头注释）。
  static VpnServiceConfig? _preparedConfig;
  static String _tunnelServicePath = '';
  // karing-v2：service.json（VpnServiceConfig 写盘后的路径），start()
  // 要把它以 -s 传给 karingService.exe；之前 prepareConfig 收了
  // configFilePath 却没存，run 只传了 -c，exe 读空路径直接 FATAL 退出。
  static String _serviceConfigPath = '';
  static Process? _serviceProcess;
  static bool _serviceProcessExited = true;
  // karing-v2：首页流量/速度统计用的上次快照（算速度）与服务启动时间
  //（Connections.startTime）。stop() 时清掉，避免重启后速度乱跳。
  static num _prevUploadTotal = 0;
  static num _prevDownloadTotal = 0;
  static DateTime? _prevTrafficAt;
  static DateTime? _serviceStartTime;
  static void Function(FlutterVpnServiceState state, Map<String, String> params)?
      _stateCallback;

  static void _fireState(FlutterVpnServiceState state) {
    _stateCallback?.call(state, {});
  }

  /// 控制端口是否已有 core 在监听（127.0.0.1:control_port）。
  static Future<bool> _isControlPortOpen() async {
    final port = _preparedConfig?.control_port ?? 0;
    if (port <= 0) {
      return false;
    }
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(milliseconds: 200),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Clash API 是否真的在响应（不只是 TCP 端口通）。
  /// 只看 TCP 会误判：别的进程占着端口、或 core 只开了监听还没就绪，
  /// 都会让“已连接”变假阳性。GET /version 带 secret，200 才算通；
  /// 404 说明端点不存在（老版本核心），退回 TCP 判断，不恶化。
  static Future<bool> _isClashApiReady() async {
    final port = _preparedConfig?.control_port ?? 0;
    final secret = _preparedConfig?.secret ?? '';
    if (port <= 0) {
      return false;
    }
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(milliseconds: 500);
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:$port/version'),
      );
      if (secret.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $secret');
      }
      final response = await request.close().timeout(
        const Duration(milliseconds: 500),
      );
      await response.drain().timeout(
        const Duration(milliseconds: 500),
      );
      if (response.statusCode == 200) {
        return true;
      }
      if (response.statusCode == 404) {
        return await _isControlPortOpen();
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      client?.close(force: true);
    }
  }

  // karing-v2：Windows 上真正判断当前进程是不是以管理员身份运行。
  // 之前这里写死 false，所以 VPNService._runAsAdmin 恒为 false，
  // TUN 开关每次都弹“需要系统管理员权限”，管理员身份重开也一样。
  // IsUserAnAdmin（shell32.dll）是标准做法：UAC 开着时只有提权后的
  // 进程才返回 true；调失败时回落 false（等于以前的行为，不恶化）。
  static Future<bool> isRunAsAdmin() async {
    if (!Platform.isWindows) {
      return false;
    }
    try {
      final shell32 = DynamicLibrary.open('shell32.dll');
      final isUserAnAdmin =
          shell32.lookupFunction<Int32 Function(), int Function()>(
        'IsUserAnAdmin',
      );
      return isUserAnAdmin() != 0;
    } catch (_) {
      return false;
    }
  }

  static Future<void> firewallAddApp(String path, String name) async {}

  static Future<void> firewallAddPorts(List<int> ports, String exeName) async {}

  static Future<String> getABIs() async => '';

  static void onStateChanged(
    void Function(FlutterVpnServiceState state, Map<String, String> params)
        callback,
  ) {
    _stateCallback = callback;
  }

  static Future<bool> getSystemProxyEnable(ProxyOption options) async => false;

  static Future<void> cleanSystemProxy() async {}

  static Future<void> prepareConfig({
    required VpnServiceConfig config,
    required String tunnelServicePath,
    required String configFilePath,
    required bool systemExtension,
    required String bundleIdentifier,
    required String uiServerAddress,
    required String uiLocalizedDescription,
    required List<int> excludePorts,
  }) async {
    _preparedConfig = config;
    _tunnelServicePath = tunnelServicePath;
    // karing-v2：service.json 路径必须存下来，start() 要以 -s 传给 exe。
    _serviceConfigPath = configFilePath;
  }

  static Future<VpnServiceResultError?> installService() async => null;

  static Future<VpnServiceResultError?> uninstallService() async => null;

  static Future<void> setAlwaysOn(bool value) async {}

  static Future<VpnServiceWaitResult> restart(Duration timeout) async {
    if (!Platform.isWindows) {
      return VpnServiceWaitResult(VpnServiceWaitType.done, null);
    }
    await stop();
    return start(timeout);
  }

  static Future<VpnServiceWaitResult> start(Duration timeout) async {
    if (!Platform.isWindows) {
      return VpnServiceWaitResult(VpnServiceWaitType.done, null);
    }
    // 已在跑：直接成功。
    if (_serviceProcess != null && !_serviceProcessExited) {
      return VpnServiceWaitResult(VpnServiceWaitType.done, null);
    }
    _serviceProcess = null;
    _serviceProcessExited = true;
    // 上次崩溃残留的 core 还占着控制端口：先确认它真是我们的 core
    //（Clash API 用同一个 secret 能通）再认领，不再重复拉起。
    // 端口通但 API 不认——是别的进程占着端口，不要静默认领一个跑着
    // 旧配置/别人配置的 core，直接报端口被占。
    if (await _isControlPortOpen()) {
      if (await _isClashApiReady()) {
        _serviceStartTime = DateTime.now();
        _fireState(FlutterVpnServiceState.connected);
        return VpnServiceWaitResult(VpnServiceWaitType.done, null);
      }
      return VpnServiceWaitResult(
        VpnServiceWaitType.done,
        VpnServiceResultError(
          'service control port ${_preparedConfig?.control_port ?? 0} is occupied by another process, please close it and retry',
        ),
      );
    }
    final exePath = _tunnelServicePath;
    if (exePath.isEmpty || !await File(exePath).exists()) {
      return VpnServiceWaitResult(
        VpnServiceWaitType.done,
        VpnServiceResultError('service file not exist, please reinstall'),
      );
    }
    final corePath = _preparedConfig?.core_path ?? '';
    if (corePath.isEmpty || !await File(corePath).exists()) {
      return VpnServiceWaitResult(
        VpnServiceWaitType.done,
        VpnServiceResultError('service core config not found'),
      );
    }
    // karing-v2：只传 -s，不传 -c。run 命令的 karing 扩展读 service.json
    // 拿控制端口/work_dir/core_path 等，并自己用 core_path 加载核心配置；
    // 再传 -c 会让同一份 service_core.json 被加载两次、合并成一份
    // （sing-box 的 readConfigAndMerge 会把两个 -c 文件数组拼起来），
    // 于是报 "unmarshal merged config: duplicate inbound tag:
    // mixed_in_direct"、exit code 1——2026-12-06 测延迟报的就是这个错。
    // 实测：官方 sing-box 1.14.0 单文件 check 通过；同一文件传两次
    // （-c config.json -c config.json）复现一字不差的 FATAL；而单文件
    // 本身有重复 tag 时报错是 "decode config at ...: duplicate inbound
    // tag: ..."（措辞不同），所以不是我们生成的配置里有重复。
    // core_path 的存在校验仍保留在上面（缺文件时报明白话）。
    final serviceConfigPath = _serviceConfigPath;
    if (serviceConfigPath.isEmpty ||
        !await File(serviceConfigPath).exists()) {
      return VpnServiceWaitResult(
        VpnServiceWaitType.done,
        VpnServiceResultError('service config not found'),
      );
    }
    final exeDir = File(exePath).parent.path;
    // karing-v2：sing-box 配置里的规则集/缓存/日志是相对路径
    //（flutter_assets/...、cache.db、service_core.log），相对的是
    // service.json 里的 work_dir（<exeDir>/data），不是 exe 所在目录；
    // 之前用 exeDir 起，规则集文件找不到，core 一启动就退出。
    // work_dir 为空或不存在时回落到 exeDir（与之前一致）。
    String runDir = exeDir;
    final workDir = _preparedConfig?.work_dir ?? '';
    if (workDir.isNotEmpty) {
      try {
        if (await Directory(workDir).exists()) {
          runDir = workDir;
        }
      } catch (_) {}
    }
    Process process;
    try {
      process = await Process.start(
        exePath,
        ['run', '-s', serviceConfigPath],
        workingDirectory: runDir,
        runInShell: false,
      );
    } catch (err) {
      return VpnServiceWaitResult(
        VpnServiceWaitType.done,
        VpnServiceResultError('start service failed: $err'),
      );
    }
    _serviceProcess = process;
    _serviceProcessExited = false;
    _fireState(FlutterVpnServiceState.connecting);
    // core 的 stdout/stderr 分别写进 log/err 文件（与原有逻辑一致：
    // VPNService.start 会读 err 文件判断启动是否报错）。
    // karing-v2：stderr 同时记一份在内存里——core 刚起就退时，调用方读
    // err 文件可能赶在落盘前，内存这份一定能拿到真实原因。
    final logPath = _preparedConfig?.log_path ?? '';
    final errPath = _preparedConfig?.err_path ?? '';
    final errBuffer = StringBuffer();
    int? exitCode;
    IOSink? logSink;
    IOSink? errSink;
    try {
      if (logPath.isNotEmpty) {
        logSink = File(logPath).openWrite(mode: FileMode.append);
        process.stdout.listen(logSink.add, onError: (_) {});
      }
      if (errPath.isNotEmpty) {
        // err 文件每次启动截断重写：调用方把它当“本次启动报错”信号读，
        // 残留旧内容会误报。
        errSink = File(errPath).openWrite(mode: FileMode.write);
      }
      process.stderr.transform(utf8.decoder).listen((text) {
        errBuffer.write(text);
        errSink?.write(text);
      }, onError: (_) {});
    } catch (_) {}
    process.exitCode.then((code) {
      exitCode = code;
      if (identical(_serviceProcess, process)) {
        _serviceProcess = null;
        _serviceProcessExited = true;
        _fireState(FlutterVpnServiceState.disconnected);
      }
      logSink?.close().catchError((_) {});
      errSink?.close().catchError((_) {});
    });
    // 等控制端口通（core 已就绪）或超时。
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (_serviceProcessExited) {
        // core 刚起就退了：等 stderr 落盘，给调用方读 err 文件；报错里
        // 直接带上 stderr 的真实原因（只留末尾 500 字，太长弹窗装不下），
        // 不再只给一句通用的 service exited unexpectedly。
        await Future.delayed(const Duration(milliseconds: 300));
        final detail = errBuffer.toString().trim();
        final shown = detail.length > 500
            ? '...${detail.substring(detail.length - 500)}'
            : detail;
        final codeText =
            exitCode == null ? '' : ' (exit code $exitCode)';
        return VpnServiceWaitResult(
          VpnServiceWaitType.done,
          VpnServiceResultError(
            shown.isEmpty
                ? 'service exited unexpectedly$codeText'
                : 'service exited unexpectedly$codeText: $shown',
          ),
        );
      }
      if (await _isClashApiReady()) {
        // karing-v2：等 Clash API 真正响应才算成功，不只是 TCP 端口通。
        // 这样 start() 返回后 getDelay / 流量统计立刻就能调，不会撞上
        // “控制端口未就绪”、第一次测延迟变 -1。
        _serviceStartTime = DateTime.now();
        _fireState(FlutterVpnServiceState.connected);
        return VpnServiceWaitResult(VpnServiceWaitType.done, null);
      }
      await Future.delayed(const Duration(milliseconds: 200));
    }
    return VpnServiceWaitResult(VpnServiceWaitType.timeout, null);
  }

  static Future<void> stop() async {
    final process = _serviceProcess;
    _serviceProcess = null;
    if (process != null) {
      try {
        process.kill();
      } catch (_) {}
      try {
        await process.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {
        try {
          process.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }
    } else if (Platform.isWindows && await _isControlPortOpen()) {
      // 无跟踪进程但控制端口还占着：上次崩溃残留的 core，用 taskkill 清掉。
      try {
        await Process.run('taskkill', ['/F', '/IM', 'karingService.exe'])
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    _serviceProcessExited = true;
    // karing-v2：流量统计状态清掉，避免重启后拿旧快照算速度乱跳。
    _prevUploadTotal = 0;
    _prevDownloadTotal = 0;
    _prevTrafficAt = null;
    _serviceStartTime = null;
    _fireState(FlutterVpnServiceState.disconnected);
  }

  static Future<void> setSystemProxy(ProxyOption options) async {}

  static Future<String> getSystemVersion() async => '';

  /// karing-v2：首页流量/速度统计的真实数据来源。
  /// 之前返回空串，jsonDecode 抛错被 _updateConnections 静默吞掉，
  /// 首页流量总计、代理流量、上下行速度永远是 0。
  /// 现在调 Clash API GET /connections 拿快照（sing-box 的
  /// /connections 不带 Upgrade 头时返回单次 JSON 快照，含
  /// downloadTotal/uploadTotal 与 connections 数组），速度用两次
  /// 快照的差值 / 时间算，直连流量按 chains 含 direct_out 的连接
  /// 汇总。任何失败都返回 ''（等于以前的行为，不恶化）。
  static Future<String> clashiApiConnections(bool flag) async {
    final port = _preparedConfig?.control_port ?? 0;
    final secret = _preparedConfig?.secret ?? '';
    if (port <= 0) {
      return '';
    }
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 1);
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:$port/connections'),
      );
      if (secret.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $secret');
      }
      final response = await request.close().timeout(
        const Duration(seconds: 1),
      );
      if (response.statusCode != 200) {
        return '';
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 1));
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final downloadTotal = (decoded['downloadTotal'] as num?) ?? 0;
      final uploadTotal = (decoded['uploadTotal'] as num?) ?? 0;
      num downloadDirect = 0;
      num uploadDirect = 0;
      int inCount = 0;
      final outTags = <String>{};
      final connections = decoded['connections'];
      if (connections is List) {
        inCount = connections.length;
        for (final item in connections) {
          if (item is! Map<String, dynamic>) {
            continue;
          }
          final chains = item['chains'];
          final isDirect = chains is List &&
              chains.any((c) => c.toString() == 'direct_out');
          final down = (item['download'] as num?) ?? 0;
          final up = (item['upload'] as num?) ?? 0;
          if (isDirect) {
            downloadDirect += down;
            uploadDirect += up;
          }
          if (chains is List && chains.isNotEmpty) {
            outTags.add(chains.last.toString());
          }
        }
      }
      final now = DateTime.now();
      num downloadSpeed = 0;
      num uploadSpeed = 0;
      if (_prevTrafficAt != null) {
        final elapsed = now.difference(_prevTrafficAt!).inMilliseconds / 1000;
        if (elapsed > 0) {
          downloadSpeed =
              ((downloadTotal - _prevDownloadTotal) / elapsed).clamp(0, 1e18);
          uploadSpeed =
              ((uploadTotal - _prevUploadTotal) / elapsed).clamp(0, 1e18);
        }
      }
      _prevDownloadTotal = downloadTotal;
      _prevUploadTotal = uploadTotal;
      _prevTrafficAt = now;
      final result = <String, dynamic>{
        'startTime': _serviceStartTime?.toIso8601String() ?? '',
        'downloadTotal': downloadTotal,
        'uploadTotal': uploadTotal,
        'downloadTotalDirect': downloadDirect,
        'uploadTotalDirect': uploadDirect,
        'downloadSpeed': downloadSpeed,
        'uploadSpeed': uploadSpeed,
        'memory': 0,
        'memoryTotal': 0,
        'connectionsOutCount': outTags.length,
        'connectionsInCount': inCount,
        'goroutines': 0,
        'threadCount': 0,
      };
      if (flag) {
        result['connections'] = connections;
      }
      return jsonEncode(result);
    } catch (_) {
      return '';
    } finally {
      client?.close(force: true);
    }
  }

  static Future<String?> setExcludeFromRecents(bool value) async => null;

  static Future<void> hideDockIcon(bool value) async {}

  static Future<bool> isServiceAuthorized(String servicePath) async => false;

  static Future<VpnServiceResultError?> authorizeService(
    String servicePath,
    String password,
  ) async => null;

  static Future<Directory?> getAppGroupDirectory(String groupId) async => null;

  static Future<void> autoStartCreate(
    String taskName,
    String exePath, {
    String? processArgs,
    bool? runElevated,
  }) async {}

  static Future<void> autoStartDelete(String taskName) async {}

  static Future<bool> autoStartIsActive(String taskName) async => false;

  static Future<FlutterVpnServiceState> get currentState async {
    if (!Platform.isWindows) {
      return FlutterVpnServiceState.disconnected;
    }
    if (_serviceProcess != null && !_serviceProcessExited) {
      return FlutterVpnServiceState.connected;
    }
    // 无跟踪进程但控制端口通：残留 core 在跑，认作已连接。
    if (await _isControlPortOpen()) {
      return FlutterVpnServiceState.connected;
    }
    return FlutterVpnServiceState.disconnected;
  }
}
