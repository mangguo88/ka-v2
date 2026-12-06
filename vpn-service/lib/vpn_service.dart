// ignore_for_file: non_constant_identifier_names
// karing-v2：Windows 真实现——直接拉起 karingService.exe 子进程。
// 占位包之前 start() 假装成功、currentState 恒为 disconnected，
// 导致测延迟永远报 "service is not running"、节点永远连不上。
// 现在：prepareConfig 存下控制端口/核心配置路径等，start() 用
// Process.start 拉起 "karingService.exe run -c service_core.json"，
// 轮询 Clash API 控制端口直到通（或超时），currentState 按子进程
// 存活状态返回，stop() 杀掉子进程。非 Windows 平台仍为空操作。
import 'dart:async';
import 'dart:convert';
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
  static Process? _serviceProcess;
  static bool _serviceProcessExited = true;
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

  static Future<bool> isRunAsAdmin() async => false;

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
    // 上次崩溃残留的 core 还占着控制端口：直接认领，不再重复拉起。
    if (await _isControlPortOpen()) {
      _fireState(FlutterVpnServiceState.connected);
      return VpnServiceWaitResult(VpnServiceWaitType.done, null);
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
        ['run', '-c', corePath],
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
      if (await _isControlPortOpen()) {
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
    _fireState(FlutterVpnServiceState.disconnected);
  }

  static Future<void> setSystemProxy(ProxyOption options) async {}

  static Future<String> getSystemVersion() async => '';

  static Future<String> clashiApiConnections(bool flag) async => '';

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
