// ignore_for_file: non_constant_identifier_names
// 最小占位实现：按调用方接口编写，非原作者代码。无原生端，不做真实 VPN/系统代理操作。
// 所有方法只返回哑值（成功/未运行/空），不执行任何系统操作。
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

  static Future<bool> isRunAsAdmin() async => false;

  static Future<void> firewallAddApp(String path, String name) async {}

  static Future<void> firewallAddPorts(List<int> ports, String exeName) async {}

  static Future<String> getABIs() async => '';

  static void onStateChanged(
    void Function(FlutterVpnServiceState state, Map<String, String> params)
        callback,
  ) {}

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
  }) async {}

  static Future<VpnServiceResultError?> installService() async => null;

  static Future<VpnServiceResultError?> uninstallService() async => null;

  static Future<void> setAlwaysOn(bool value) async {}

  static Future<VpnServiceWaitResult> restart(Duration timeout) async {
    return VpnServiceWaitResult(VpnServiceWaitType.done, null);
  }

  static Future<VpnServiceWaitResult> start(Duration timeout) async {
    return VpnServiceWaitResult(VpnServiceWaitType.done, null);
  }

  static Future<void> stop() async {}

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

  static Future<FlutterVpnServiceState> get currentState async =>
      FlutterVpnServiceState.disconnected;
}
