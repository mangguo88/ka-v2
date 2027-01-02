// ignore_for_file: non_constant_identifier_names
// kav2：Windows 真实现——直接拉起 kav2Service.exe 子进程。
// 占位包之前 start() 假装成功、currentState 恒为 disconnected，
// 导致测延迟永远报 "service is not running"、节点永远连不上。
// 现在：prepareConfig 存下控制端口/核心配置路径/service.json 路径等，
// start() 用 Process.start 拉起
// "kav2Service.exe run -c service_core.json -s service.json"，
// 轮询 Clash API 控制端口直到通（或超时），currentState 按子进程
// 存活状态返回，stop() 杀掉子进程。非 Windows 平台仍为空操作。
// 注意：-s（service.json）必须传——run 命令的 karing 扩展启动时要
// 读 service.json（控制端口/work_dir 等），不传它读空路径直接
// FATAL "open : The system cannot find the file specified."，
// 之前只传 -c 就是这么退的。
// 注意 2：启动前先探入站端口（10808/10809/10810 等，见
// _clearBlockedInboundPorts）：残留进程可能占着入站端口却没占控制
// 端口 3057（别的代理软件、另一个 KA-V2 的 core），控制端口检查放行、
// core 一 bind 就 FATAL "Only one usage of each socket address"。
// 占端口的是 kav2Service.exe 就按 PID 杀掉再起，是别的程序就报
// 明白话（进程名 + PID）让用户自己关。另：start() 有防并发守卫，
// 两个 start() 同时跑会让两个 core 先后起来、第二个 bind 失败。
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';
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

  // kav2：Windows 服务进程跟踪（见文件头注释）。
  static VpnServiceConfig? _preparedConfig;
  static String _tunnelServicePath = '';
  // kav2：service.json（VpnServiceConfig 写盘后的路径），start()
  // 要把它以 -s 传给 kav2Service.exe；之前 prepareConfig 收了
  // configFilePath 却没存，run 只传了 -c，exe 读空路径直接 FATAL 退出。
  static String _serviceConfigPath = '';
  static Process? _serviceProcess;
  static bool _serviceProcessExited = true;
  // kav2：首页流量/速度统计用的上次快照（算速度）与服务启动时间
  //（Connections.startTime）。stop() 时清掉，避免重启后速度乱跳。
  static num _prevUploadTotal = 0;
  static num _prevDownloadTotal = 0;
  static DateTime? _prevTrafficAt;
  // kav2 (aa 2026-12-27): direct totals must be cumulative.
  // Clash /connections only lists live connections, so summing
  // direct chains each snapshot drops when a direct connection
  // closes; home then computes proxy = total-diff - direct-diff
  // and frequently clamps to 0 while traffic is flowing. Keep
  // per-connection maxima so direct totals never go backwards.
  static final Map<String, List<num>> _directConnMax = {};
  static DateTime? _serviceStartTime;
  static void Function(FlutterVpnServiceState state, Map<String, String> params)?
      _stateCallback;

  static void _fireState(FlutterVpnServiceState state,
      [Map<String, String> params = const {}]) {
    _stateCallback?.call(state, params);
  }

  // kav2：安卓真核心 channel。原生侧 VpnServicePlugin/VpnServiceImpl
  // 跑 libbox；start 等状态变 connected 才返回，失败带真实原因。
  static const MethodChannel _androidChannel =
      MethodChannel('io.nebula.vpn_service');
  static const EventChannel _androidStateChannel =
      EventChannel('io.nebula.vpn_service/state');
  static StreamSubscription<dynamic>? _androidStateSubscription;
  static FlutterVpnServiceState _androidState =
      FlutterVpnServiceState.disconnected;

  static FlutterVpnServiceState _parseAndroidState(String? name) {
    switch (name) {
      case 'connected':
        return FlutterVpnServiceState.connected;
      case 'connecting':
        return FlutterVpnServiceState.connecting;
      case 'disconnecting':
        return FlutterVpnServiceState.disconnecting;
      default:
        return FlutterVpnServiceState.disconnected;
    }
  }

  static void _ensureAndroidStateSubscription() {
    if (!Platform.isAndroid || _androidStateSubscription != null) {
      return;
    }
    _androidStateSubscription =
        _androidStateChannel.receiveBroadcastStream().listen((event) {
      final state = _parseAndroidState(event?.toString());
      _androidState = state;
      if (state == FlutterVpnServiceState.connected) {
        _serviceStartTime ??= DateTime.now();
      } else if (state == FlutterVpnServiceState.disconnected) {
        _serviceStartTime = null;
      }
      final userStop = event?.toString() == 'disconnected:user_stop';
      _fireState(
        state,
        userStop ? const {'reason': 'user_stop'} : const {'reason': 'native'},
      );
    }, onError: (_) {});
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
  /// kav2: lightweight fake-death probe for the watchdog.
  /// GET /version with a generous timeout; unlike
  /// clashiApiConnections it does not touch traffic snapshots.
  static Future<bool> probeClashApiAlive() =>
      _isClashApiReady(timeout: const Duration(seconds: 3));

  static Future<bool> _isClashApiReady({
    Duration timeout = const Duration(milliseconds: 500),
  }) async {
    final port = _preparedConfig?.control_port ?? 0;
    final secret = _preparedConfig?.secret ?? '';
    if (port <= 0) {
      return false;
    }
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = timeout;
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:$port/version'),
      );
      if (secret.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $secret');
      }
      final response = await request.close().timeout(timeout);
      await response.drain().timeout(timeout);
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

  // kav2：Windows 上真正判断当前进程是不是以管理员身份运行。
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

  static Future<String> getABIs() async {
    if (Platform.isAndroid) {
      try {
        return await _androidChannel.invokeMethod<String>('getABIs') ?? '';
      } catch (_) {
        return '';
      }
    }
    return '';
  }

  static void onStateChanged(
    void Function(FlutterVpnServiceState state, Map<String, String> params)
        callback,
  ) {
    _stateCallback = callback;
    _ensureAndroidStateSubscription();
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
    // kav2：service.json 路径必须存下来，start() 要以 -s 传给 exe。
    _serviceConfigPath = configFilePath;
    if (Platform.isAndroid) {
      // kav2：安卓原生侧靠这些路径找核心配置/数据目录，存进
      // SharedPreferences，VpnServiceImpl 启动时读。
      try {
        await _androidChannel.invokeMethod('prepareConfig', {
          ...config.toJson(),
          'config_file_path': configFilePath,
          'exclude_ports': excludePorts.join(','),
        });
      } catch (_) {}
      _ensureAndroidStateSubscription();
    }
  }

  static Future<VpnServiceResultError?> installService() async => null;

  static Future<VpnServiceResultError?> uninstallService() async => null;

  static Future<void> setAlwaysOn(bool value) async {}

  /// kav2：从 service_core.json 读出所有入站要监听的 TCP 端口
  /// （mixed/socks/http 入站的 listen_port；TUN 入站没有端口）。
  /// 启动前探这些端口，比只探控制端口 3057 更全：残留进程可能占着
  /// 10808 却没占 3057（别的代理软件、或另一个 KA-V2 的 core），
  /// 那时控制端口检查放行、core 一 bind 就 FATAL。
  /// 解析失败返回空表（等于以前的行为，不恶化）。
  static Future<List<int>> _inboundListenPorts() async {
    final corePath = _preparedConfig?.core_path ?? '';
    if (corePath.isEmpty) {
      return <int>[];
    }
    try {
      final content = await File(corePath).readAsString();
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) {
        return <int>[];
      }
      final inbounds = decoded['inbounds'];
      if (inbounds is! List) {
        return <int>[];
      }
      final ports = <int>{};
      for (final item in inbounds) {
        if (item is! Map<String, dynamic>) {
          continue;
        }
        final port = item['listen_port'];
        if (port is int && port > 0 && port <= 65535) {
          ports.add(port);
        }
      }
      return ports.toList();
    } catch (_) {
      return <int>[];
    }
  }

  /// 指定 TCP 端口在 127.0.0.1 上是否已有监听（netstat 不可用时的
  /// 兜底探测；netstat 能查到监听者 PID 时优先用它）。
  static Future<bool> _isTcpPortOpen(int port) async {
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

  /// 用 netstat -ano 查正在监听指定端口的进程 PID。
  /// 行格式：TCP 127.0.0.1:10808 0.0.0.0:0 LISTENING 12345
  /// （中文 Windows 下协议和状态仍是英文，照常解析）。
  static Future<int?> _pidListeningOnPort(int port) async {
    try {
      final result = await Process.run(
        'netstat',
        ['-ano'],
      ).timeout(const Duration(seconds: 5));
      final output = result.stdout?.toString() ?? '';
      for (final line in output.split('\n')) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length < 5) {
          continue;
        }
        if (parts[0] != 'TCP' || parts[3] != 'LISTENING') {
          continue;
        }
        final local = parts[1];
        if (!local.endsWith(':$port')) {
          continue;
        }
        return int.tryParse(parts[4]);
      }
    } catch (_) {}
    return null;
  }

  /// 用 tasklist 查 PID 对应的进程名（kav2Service.exe 这类）。
  static Future<String?> _imageNameForPid(int pid) async {
    try {
      final result = await Process.run(
        'tasklist',
        ['/FI', 'PID eq $pid', '/FO', 'CSV', '/NH'],
      ).timeout(const Duration(seconds: 5));
      final output = (result.stdout?.toString() ?? '').trim();
      if (output.isEmpty || output.startsWith('INFO:')) {
        return null;
      }
      final firstLine = output.split('\n').first.trim();
      if (firstLine.isEmpty) {
        return null;
      }
      final firstField = firstLine.split(',').first.trim();
      final name = firstField.replaceAll('"', '');
      return name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }

  /// kav2：启动前清入站端口。返回 null 表示端口全通、可以起；
  /// 返回错误表示有端口被占且处理不了，调用方直接报给用户、不再拉
  /// 起 core（否则 sing-box bind 失败 FATAL，弹窗里只剩一串栈）。
  /// 占着端口的是 kav2Service.exe → 按 PID 杀掉、等端口释放再起
  /// （残留进程：上次崩溃/旧版没关干净、或并发启动的另一个 core）；
  /// 是别的程序 → 不杀，只报明白话（进程名 + PID），让用户自己关，
  /// 或去设置里改 SOCKS/HTTP/混合端口。
  static Future<VpnServiceResultError?> _clearBlockedInboundPorts() async {
    final ports = await _inboundListenPorts();
    // kav2 (aa 2026-12-29): probe every port with a loopback
    // connect first, in parallel. The old order ran a full
    // `netstat -ano` serially per port (5 inbounds = 5 runs)
    // on every start even when all ports were free, which alone
    // could eat the 3-4s shield/latency delay. netstat now runs
    // only for a port that is actually occupied, to name the PID.
    final occupiedFlags =
        await Future.wait(ports.map(_isTcpPortOpen));
    for (var i = 0; i < ports.length; i++) {
      final port = ports[i];
      if (!occupiedFlags[i]) {
        continue;
      }
      var pid = await _pidListeningOnPort(port);
      final image = pid == null ? null : await _imageNameForPid(pid);
      final who = image == null
          ? (pid == null ? '未知程序' : 'PID $pid')
          : '$image (PID $pid)';
      if (image != null && image.toLowerCase() == 'kav2service.exe') {
        try {
          await Process.run(
            'taskkill',
            ['/F', '/PID', '$pid'],
          ).timeout(const Duration(seconds: 5));
        } catch (_) {}
        var freed = false;
        for (var i = 0; i < 15; i++) {
          await Future.delayed(const Duration(milliseconds: 200));
          if (!await _isTcpPortOpen(port)) {
            freed = true;
            break;
          }
        }
        if (freed) {
          continue;
        }
        return VpnServiceResultError(
          '端口 $port 还被 kav2Service.exe (PID $pid) 占着（自动结束失败）。请打开任务管理器，手动结束 kav2Service.exe，再重新连接。',
        );
      }
      return VpnServiceResultError(
        '端口 $port 已被 $who 占用，服务无法启动。\n'
        '二选一：\n'
        '1. 关掉 $who（任务管理器里结束掉它），再重新连接；\n'
        // kav2：举例端口改 10828/10829（aa 2026-12-09：默认已改
        // 10818/10819，举例再写它俩就错了——被占的很可能就是 10818）。
        '2. 改端口：设置 → 端口 → 把被占的端口改成别的（比如 SOCKS 端口改成 10828、HTTP 端口改成 10829），改完断开重连一次。',
      );
    }
    return null;
  }

  static Future<VpnServiceWaitResult> restart(Duration timeout) async {
    if (Platform.isAndroid) {
      // kav2：安卓重载走全停全起，TUN 一并重建，避免 libbox
      // reload 时旧 TUN fd 与新配置对不上。
      await stop();
      return start(timeout);
    }
    if (!Platform.isWindows) {
      return VpnServiceWaitResult(VpnServiceWaitType.done, null);
    }
    // kav2：先等正在进行的 start() 落定再停/起，避免 restart
    // 的 stop() 把正在启动的进程杀掉、随后的 start() 又和它撞端口。
    final ongoing = _startFuture;
    if (ongoing != null) {
      try {
        await ongoing;
      } catch (_) {}
    }
    await stop();
    return start(timeout);
  }

  static Future<VpnServiceWaitResult>? _startFuture;

  static Future<VpnServiceWaitResult> start(Duration timeout) async {
    if (Platform.isAndroid) {
      // Same anti-concurrency guard as Windows: two starts at once
      // overwrite the native pending result and race the core.
      final ongoing = _startFuture;
      if (ongoing != null) {
        return ongoing;
      }
      final future = _startAndroidImpl(timeout);
      _startFuture = future;
      try {
        return await future;
      } finally {
        _startFuture = null;
      }
    }
    if (!Platform.isWindows) {
      return VpnServiceWaitResult(VpnServiceWaitType.done, null);
    }
    // kav2：防并发重复拉起。两个 start() 同时跑时，await 之间
    // 的空隙会让第二个也通过“未在跑/控制端口未通”的检查，两个
    // kav2Service.exe 先后起来、第二个 bind 10808 失败 FATAL。
    // 同一时刻只跑一个 _startImpl，后来的调用等同一个结果。
    final ongoing = _startFuture;
    if (ongoing != null) {
      return ongoing;
    }
    final future = _startImpl(timeout);
    _startFuture = future;
    try {
      return await future;
    } finally {
      _startFuture = null;
    }
  }

  static Future<VpnServiceWaitResult> _startAndroidImpl(
      Duration timeout) async {
      _ensureAndroidStateSubscription();
      try {
        // 原生侧等核心 connected 才返回；失败返回错误字符串。
        final err = await _androidChannel
            .invokeMethod<String>('start')
            .timeout(timeout);
        if (err != null && err.isNotEmpty) {
          return VpnServiceWaitResult(
            VpnServiceWaitType.done,
            VpnServiceResultError(err),
          );
        }
        _androidState = FlutterVpnServiceState.connected;
        _serviceStartTime = DateTime.now();
        _fireState(FlutterVpnServiceState.connected);
        return VpnServiceWaitResult(VpnServiceWaitType.done, null);
      } on TimeoutException {
        return VpnServiceWaitResult(VpnServiceWaitType.timeout, null);
      } catch (err) {
        return VpnServiceWaitResult(
          VpnServiceWaitType.done,
          VpnServiceResultError('start service failed: $err'),
        );
      }
  }

  static Future<VpnServiceWaitResult> _startImpl(Duration timeout) async {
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
          '服务控制端口 ${_preparedConfig?.control_port ?? 0} 已被别的程序占用，请关掉占着它的程序后重试。',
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
    // kav2：只传 -s，不传 -c。run 命令的 karing 扩展读 service.json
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
    // kav2：启动前探入站端口（10808/10809/10810 等）。残留进程
    // 可能占着入站端口却没占控制端口 3057（别的代理软件、另一个
    // KA-V2 的 core、或并发启动的 core），那时上面的控制端口检查
    // 放行，core 一 bind 就 FATAL。被占时这里先处理（kav2Service.exe
    // 杀掉、别的程序报明白话），处理不了就不拉起。
    final blockedErr = await _clearBlockedInboundPorts();
    if (blockedErr != null) {
      return VpnServiceWaitResult(
        VpnServiceWaitType.done,
        blockedErr,
      );
    }
    final exeDir = File(exePath).parent.path;
    // kav2：sing-box 配置里的规则集/缓存/日志是相对路径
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
    // kav2：stderr 同时记一份在内存里——core 刚起就退时，调用方读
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
        // kav2: tag the origin so the keepalive watchdog only
        // reacts to a real core process exit, never to an explicit
        // stop()/restart() disconnect (aa 2026-12-19).
        _fireState(FlutterVpnServiceState.disconnected,
            {'reason': 'process_exit', 'exit_code': '$code'});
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
        // kav2：等 Clash API 真正响应才算成功，不只是 TCP 端口通。
        // 这样 start() 返回后 getDelay / 流量统计立刻就能调，不会撞上
        // “控制端口未就绪”、第一次测延迟变 -1。
        _serviceStartTime = DateTime.now();
        _fireState(FlutterVpnServiceState.connected);
        return VpnServiceWaitResult(VpnServiceWaitType.done, null);
      }
      // aa 2026-12-27: 50ms poll granularity, core-ready is
      // noticed sooner instead of up to 200ms late.
      await Future.delayed(const Duration(milliseconds: 50));
    }
    // kav2：超时也要把刚拉起的进程杀掉，不留孤儿进程占着
    // 10808/3057——否则下次启动会撞上“端口被占”再报 bind FATAL。
    // 调用方（VPNService.start）超时后也会调 stop()，这里先杀是
    // 兜底（不是每个调用方都会调 stop），重复杀无害。
    final lingering = _serviceProcess;
    if (lingering != null) {
      try {
        lingering.kill();
      } catch (_) {}
    }
    return VpnServiceWaitResult(VpnServiceWaitType.timeout, null);
  }

  static Future<void> stop() async {
    if (Platform.isAndroid) {
      try {
        await _androidChannel.invokeMethod('stop');
      } catch (_) {}
      // Native stop is async (intent + thread): wait until the core
      // reports disconnected, otherwise an immediate start races the
      // old core and fails with address already in use.
      for (int i = 0; i < 50; i++) {
        if (await currentState == FlutterVpnServiceState.disconnected) {
          break;
        }
        await Future.delayed(const Duration(milliseconds: 100));
      }
      _androidState = FlutterVpnServiceState.disconnected;
      _prevUploadTotal = 0;
      _prevDownloadTotal = 0;
      _prevTrafficAt = null;
      _directConnMax.clear();
      _serviceStartTime = null;
      _fireState(FlutterVpnServiceState.disconnected, const {'reason': 'stop'});
      return;
    }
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
        await Process.run('taskkill', ['/F', '/IM', 'kav2Service.exe'])
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    _serviceProcessExited = true;
    // kav2：流量统计状态清掉，避免重启后拿旧快照算速度乱跳。
    _prevUploadTotal = 0;
    _prevDownloadTotal = 0;
    _prevTrafficAt = null;
    // kav2 (aa 2026-12-28 全面排查)：Windows stop 也清直连
    // 累计，不然重连后总量归零、direct 还是上一会话的，proxy
    // 总量为负显示空白（安卓分支本来就清）。
    _directConnMax.clear();
    _serviceStartTime = null;
    _fireState(FlutterVpnServiceState.disconnected, const {'reason': 'stop'});
  }

  static Future<void> setSystemProxy(ProxyOption options) async {}

  static Future<String> getSystemVersion() async {
    if (Platform.isAndroid) {
      try {
        return await _androidChannel
                .invokeMethod<String>('getSystemVersion') ??
            '';
      } catch (_) {
        return '';
      }
    }
    return '';
  }

  /// kav2：首页流量/速度统计的真实数据来源。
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
              chains.any((c) =>
                  c.toString() == 'direct_out' || c.toString() == 'direct');
          final down = (item['download'] as num?) ?? 0;
          final up = (item['upload'] as num?) ?? 0;
          if (isDirect) {
            final id = (item['id'] ?? '').toString();
            if (id.isNotEmpty) {
              final prev = _directConnMax[id];
              if (prev == null) {
                _directConnMax[id] = [up, down];
              } else {
                if (up > prev[0]) prev[0] = up;
                if (down > prev[1]) prev[1] = down;
              }
            } else {
              downloadDirect += down;
              uploadDirect += up;
            }
          }
          if (chains is List && chains.isNotEmpty) {
            outTags.add(chains.last.toString());
          }
        }
      }
      for (final v in _directConnMax.values) {
        uploadDirect += v[0];
        downloadDirect += v[1];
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
        'memory': (decoded['memory'] as num?) ?? 0,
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
    if (Platform.isAndroid) {
      try {
        final name = await _androidChannel.invokeMethod<String>('state');
        _androidState = _parseAndroidState(name);
      } catch (_) {}
      return _androidState;
    }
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
