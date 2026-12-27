// ignore_for_file: unused_catch_stack, empty_catches

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/modules/proxy_cluster.dart';
import 'package:kav2/app/modules/remote_config_manager.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_args.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/clash_api.dart';
import 'package:kav2/app/utils/did.dart';
import 'package:kav2/app/utils/error_reporter_utils.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/geoip_subnet_utils.dart';
import 'package:kav2/app/utils/install_referrer_utils.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/network_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/policy_group_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/ruleset_codes_utils.dart';
import 'package:kav2/app/utils/singbox_config_builder.dart';
import 'package:kav2/app/utils/windows_system_proxy.dart';
import 'package:kav2/app/utils/xray_config_builder.dart';
import 'package:kav2/app/utils/tsubasa_core_manager.dart';
import 'package:kav2/app/utils/xray_core_manager.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:tuple/tuple.dart';
import 'package:vpn_service/proxy_manager.dart';
import 'package:vpn_service/state.dart';
import 'package:vpn_service/vpn_service.dart';

class VPNServiceSetServerOptions {
  String disabledServerError = "";
  String invalidServerError = "";
  String expiredServerError = "";
  Set<String> allOutboundsTags = {};
}

class VPNService {
  static const localhost = "127.0.0.1";
  static bool _useSystemExtension = false;
  static ProxyConfig _current = ProxyConfig();
  static bool _runAsAdmin = false;
  static List<String> _abis = [];
  // karing-v2 (aa 2026-12-19): core keepalive watchdog. _wantRunning
  // is the user's intent: set on successful start/restart, cleared
  // by stop() (manual stop never auto-restarts). Unexpected
  // disconnect while intent is on restarts the core, max 3 tries
  // with backoff, then gives up instead of looping forever.
  static bool _wantRunning = false;
  static int _watchdogTries = 0;
  static bool _operationInProgress = false;
  static Timer? _watchdogTimer;
  static DateTime? _lastWatchdogRestartAt;
  static Timer? _healthTimer;
  static int _healthFailures = 0;
  static int _tsubasaReviveTries = 0;
  static bool _inWatchdogRestart = false;
  // karing-v2 (aa 2026-12-26): service started only to test latency
  // must not take over traffic: no TUN inbound, no system-proxy
  // change, no tsubasa native tunnel, no watchdog restart. Only a
  // user-started node captures traffic. Biz.isTestOnlyServiceStart
  // delegates here so config generation sees the same flag.
  static bool testOnlyServiceStart = false;

  // karing-v2 (aa 2026-12-19): only a real core process exit (or an
  // Android native disconnect) may trigger the watchdog. Explicit
  // stop()/restart() disconnects carry reason=stop and are ignored,
  // so direct traffic is never interrupted by keepalive while the
  // core is alive. Debounce: wait, then re-check the core is really
  // down before restarting; at most one restart per 30s, max 3.
  static void _scheduleWatchdogRestart(Map<String, String> params) {
    if (testOnlyServiceStart) {
      return;
    }
    final reason = params['reason'] ?? '';
    if (reason == 'user_stop') {
      // Android notification/revoke manual stop: user intent off.
      _wantRunning = false;
      return;
    }
    if (reason != 'process_exit' && reason != 'native' && reason != 'fake_death') {
      return;
    }
    if (!_wantRunning || _operationInProgress) {
      return;
    }
    if (_watchdogTimer?.isActive ?? false) {
      return;
    }
    if (_watchdogTries >= 3) {
      Log.w("VPNService watchdog: giving up after 3 restarts");
      _wantRunning = false;
      return;
    }
    final last = _lastWatchdogRestartAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 30)) {
      // karing-v2: do not drop the retry on debounce (that capped
      // keepalive at 1 try); re-check after the remaining window.
      final remain =
          const Duration(seconds: 30) - DateTime.now().difference(last);
      Log.w("VPNService watchdog: restart deferred "
          "${remain.inSeconds}s (30s debounce)");
      _watchdogTimer = Timer(remain, () => _scheduleWatchdogRestart(params));
      return;
    }
    Log.w("VPNService watchdog: core down reason=$reason "
        "exit_code=${params['exit_code'] ?? '-'}; verifying in 3s");
    _watchdogTimer = Timer(const Duration(seconds: 3), () async {
      if (!_wantRunning || _operationInProgress) {
        return;
      }
      if (reason != 'fake_death' && await getStarted()) {
        Log.w("VPNService watchdog: core is back, no restart");
        return;
      }
      if (reason == 'fake_death' &&
          await FlutterVpnService.probeClashApiAlive()) {
        // API recovered during the verify window: it was a slow
        // core under load, not a hung one. Never kill a live core.
        Log.w("VPNService watchdog: Clash API back, no restart");
        _healthFailures = 0;
        return;
      }
      _watchdogTries++;
      _lastWatchdogRestartAt = DateTime.now();
      Log.w("VPNService watchdog: restarting core "
          "($_watchdogTries/3)");
      if (reason == 'fake_death') {
        // Hung core: process alive but Clash API dead. Kill it first
        // (without clearing user intent), then start fresh.
        await FlutterVpnService.stop();
      }
      _inWatchdogRestart = true;
      final err = await start(const Duration(seconds: 30));
      _inWatchdogRestart = false;
      if (err == null) {
        // Do not reset _watchdogTries here: a core that keeps
        // "dying" must hit the 3-restart cap instead of looping
        // forever (runtime/connections resetting every cycle).
        // Manual start/restart resets the counter.
        // The disconnected handler cleaned the system proxy; put it
        // back the same way restart() does, else the browser stops
        // being captured after a watchdog restart.
        if (!testOnlyServiceStart &&
            Platform.isWindows &&
            SettingManager.getConfig().proxy.autoSetSystemProxy) {
          await setSystemProxy(
            SettingManager.getConfig().proxyMode !=
                SettingConfig.proxyModeDirect,
          );
        }
        Log.w("VPNService watchdog: core restarted ok");
      } else {
        Log.w("VPNService watchdog: restart failed ${err.message}");
        _scheduleWatchdogRestart(params);
      }
    });
  }

  static final List<
          void Function(
              FlutterVpnServiceState state, Map<String, String> params)>
      onEventStateChanged = [];

  static Future<void> init() async {
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    if (Platform.isWindows) {
      _runAsAdmin = await FlutterVpnService.isRunAsAdmin();
      FlutterVpnService.firewallAddApp(
          Platform.resolvedExecutable, PathUtils.getExeName());
      FlutterVpnService.firewallAddApp(
          PathUtils.serviceExePath(), PathUtils.serviceExeName());
    }

    launchAtStartup.setup(
        appName: packageInfo.appName,
        appPath: Platform.resolvedExecutable, //windows下开机启动的路径里不能有/,否则无法正常启动
        args: [AppArgs.launchStartup]);
    if (Platform.isMacOS) {
      _useSystemExtension =
          await File(PathUtils.tunnelServiceSEPath()).exists();
    }
    if (Platform.isAndroid) {
      String abisAll = await FlutterVpnService.getABIs();
      _abis = abisAll.replaceAll("[", "").replaceAll("]", "").split(",");
    }
    FlutterVpnService.onStateChanged(
        (FlutterVpnServiceState state, Map<String, String> params) async {
      if (getSupportSystemProxy()) {
        if (state == FlutterVpnServiceState.disconnected) {
          bool enable = await FlutterVpnService.getSystemProxyEnable(
              await getSystemProxyOptions());
          if (enable) {
            await FlutterVpnService.cleanSystemProxy();
          }
        }
      }

      if (state == FlutterVpnServiceState.disconnected) {
        _scheduleWatchdogRestart(params);
      }
      for (var callback in onEventStateChanged) {
        callback(state, params);
      }
    });

    await _prepareConfig();

    if (Platform.isWindows) {
      // karing-v2: fake-death probe. Process/port state alone kept
      // the shield green while the core was hung; verify the Clash
      // API answers, 3 consecutive failures = hung core, watchdog
      // restarts it (direct traffic only breaks at that moment).
      _healthTimer?.cancel();
      // 10s interval, 6 consecutive failures (~60s of silence)
      // before calling it hung. The old 5s x 3 with a 1s
      // /connections timeout misjudged a busy core (video load)
      // as dead and restarted it in a loop.
      _healthTimer = Timer.periodic(const Duration(seconds: 10), (_) async {
        if (!_wantRunning || _operationInProgress) {
          _healthFailures = 0;
          return;
        }
        if (!await getStarted()) {
          _healthFailures = 0;
          return;
        }
        // karing-v2 (aa 2026-12-27): sing-box green is not enough
        // for a tsubasa node. If the native tunnel died after start
        // (adapter failure a few seconds in), nothing revived it
        // and no traffic ever entered it. Revive here, capped so a
        // hard failure (no admin rights) does not loop forever;
        // the exit reason stays visible in the right panel/log.
        if (Platform.isWindows &&
            !testOnlyServiceStart &&
            _current.type == "tsubasa" &&
            SettingManager.getConfig().ruleSets.enableTsubasaRouting &&
            !TsubasaCoreManager.isRunning) {
          if (_tsubasaReviveTries < 3) {
            _tsubasaReviveTries++;
            Log.w("VPNService health: tsubasa tunnel dead, "
                "revive try $_tsubasaReviveTries/3 "
                "last=${TsubasaCoreManager.lastExitInfo}");
            final err = await _ensureTsubasaNative();
            if (err == null && TsubasaCoreManager.isRunning) {
              _tsubasaReviveTries = 0;
              Log.w("VPNService health: tsubasa tunnel revived");
            } else {
              Log.w("VPNService health: tsubasa revive failed "
                  "${err?.message ?? TsubasaCoreManager.lastExitInfo}");
            }
          }
          return;
        }
        _tsubasaReviveTries = 0;
        if (await FlutterVpnService.probeClashApiAlive()) {
          _healthFailures = 0;
          return;
        }
        _healthFailures++;
        Log.w("VPNService health probe failed $_healthFailures/6");
        if (_healthFailures >= 6) {
          _healthFailures = 0;
          _scheduleWatchdogRestart(const {'reason': 'fake_death'});
        }
      });
    }

    //await setDefaultOutbound();

    if (Platform.isWindows) {
      //启动后就把之前残留的进程杀掉,后续验证端口需要用
      // karing-v2：第 75 点：启动清理不碰系统代理（见 stop() 的说明）。
      await stop(clearSystemProxy: false);
    }
  }

  static Future<void> uninit() async {
    if (PlatformUtils.isPC() &&
        SettingManager.getConfig().proxy.disconnectWhenQuit) {
      await stop();
    }
  }

  static List<String> getABIs() {
    return _abis;
  }

  static void setCurrent(ProxyConfig currentServer) {
    _current = currentServer;
  }

  static ProxyConfig getCurrent() {
    return _current;
  }

  static void setCurrentServerForUrltest(
      CurrentServerForUrltest server) {}

  static String getCurrentRealTag() {
    return "";
  }

  static bool currentIsDirect() {
    return false;
  }

  static Future<bool> getSystemProxyEnable() async {
    // karing-v2：之前写死 false，顶栏“代理”开关和系统代理卡片永远
    // 显示“关”，即使注册表里代理已启用。改成读真实值
    //（Windows 读注册表，见 getSystemProxy；其余平台仍走占位）。
    return getSystemProxy();
  }

  static Future<void> initABI() async {}

  static Future<void> prepareFiles() async {}

  static ReturnResultError? convertErr(VpnServiceResultError? err) {
    if (err == null) {
      return null;
    }
    return ReturnResultError(err.message);
  }

  static String durationToString(Duration? duration) {
    if (duration == null) {
      return "";
    }
    var microseconds = duration.inMicroseconds;
    var sign = "";
    var negative = microseconds < 0;

    var hours = microseconds ~/ Duration.microsecondsPerHour;
    microseconds = microseconds.remainder(Duration.microsecondsPerHour);

    // Correcting for being negative after first division, instead of before,
    // to avoid negating min-int, -(2^31-1), of a native int64.
    if (negative) {
      hours = 0 - hours; // Not using `-hours` to avoid creating -0.0 on web.
      microseconds = 0 - microseconds;
      sign = "-";
    }

    var minutes = microseconds ~/ Duration.microsecondsPerMinute;
    microseconds = microseconds.remainder(Duration.microsecondsPerMinute);

    var minutesPadding = minutes < 10 ? "0" : "";

    var seconds = microseconds ~/ Duration.microsecondsPerSecond;
    microseconds = microseconds.remainder(Duration.microsecondsPerSecond);

    var secondsPadding = seconds < 10 ? "0" : "";

    return "$sign$hours:"
        "$minutesPadding$minutes:"
        "$secondsPadding$seconds";
  }

  static Future<bool> _prepareConfig() async {
    var proxy = SettingManager.getConfig().proxy;
    var excludePorts = [
      proxy.mixedRulePort,
      proxy.mixedDirectPort,
      proxy.mixedForwordPort,
      proxy.controlPort,
      proxy.clusterPort,
      //独立入站端口启用时也要排除，避免 VPN 把发往本机代理端口的流量再绕进隧道。
      if (proxy.socksPort > 0) proxy.socksPort,
      if (proxy.httpPort > 0) proxy.httpPort,
    ];

    String name = AppUtils.getName();
    String vpnName = name;
    String configFilePath = await PathUtils.serviceConfigFilePath();
    String installReferrer = await InstallReferrerUtils.getString();
    var setting = SettingManager.getConfig();
    VpnServiceConfig config = VpnServiceConfig();
    config.control_port = setting.proxy.controlPort;
    config.base_dir = await PathUtils.profileDir();
    config.work_dir = PathUtils.appAssetsDir();
    config.cache_dir = await PathUtils.cacheDir();
    config.core_path = await PathUtils.serviceCoreConfigFilePath();
    config.log_path = await PathUtils.serviceLogFilePath();
    config.err_path = await PathUtils.serviceStdErrorFilePath();
    config.id = await Did.getDid();
    config.version = AppUtils.getBuildinVersion();
    config.name = name;
    config.secret = await ClashApi.getSecret();
    config.install_refer = installReferrer;
    config.expired_time =
        DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch;
    config.time_connect = durationToString(setting.timeConnect);
    config.time_disconnect = durationToString(setting.timeDisconnect);
    config.sentry_minversion = RemoteConfigManager.getConfig().sentryMinVersion;
    // karing-v2：prepareConfig 必须 await——之前 fire-and-forget，
    // 体里现在全是同步赋值所以无害，但后续一旦加了异步工作就会与
    // 末尾的写文件、start() 的读文件竞态。
    await FlutterVpnService.prepareConfig(
      config: config,
      tunnelServicePath: PathUtils.serviceExePath(),
      configFilePath: configFilePath,
      systemExtension: _useSystemExtension,
      bundleIdentifier: getBundleId(),
      uiServerAddress: name,
      uiLocalizedDescription: vpnName,
      excludePorts: excludePorts,
    );
    File confFile = File(configFilePath);
    bool reinstall = false;
    if (Platform.isIOS || Platform.isMacOS) {
      bool exists = await confFile.exists();
      if (exists) {
        try {
          String content = await confFile.readAsString();
          if (content.isNotEmpty) {
            var configJson = jsonDecode(content);
            VpnServiceConfig configOld = VpnServiceConfig();
            configOld.fromJson(configJson);
            if (config.install_refer != configOld.install_refer) {
              reinstall = true;
            }
          }
        } catch (err, stacktrace) {
          Log.w("VPNService.prepareConfig exception ${err.toString()}");
        }
      }
    }

    const JsonEncoder encoder = JsonEncoder.withIndent('  ');
    String content = encoder.convert(config);
    try {
      await confFile.writeAsString(content, flush: true);
    } catch (err) {
      ErrorReporterUtils.tryReportNoSpace(err.toString());
    }

    if (Platform.isMacOS) {
      ProxyManager().setExcludeDevices({vpnName});
    }

    return reinstall;
  }

  static Duration getTimeoutByOutboundCount(int count, bool tunMode) {
    int seconds = 20;
    if (Platform.isWindows && tunMode) {
      seconds += 5;
    }
    if (count > 1000) {
      seconds += (((count - 1000) ~/ 1000) + 1) * 2;
    }

    return Duration(seconds: seconds);
  }

  static Future<ReturnResultError?> install() async {
    VpnServiceResultError? err = await FlutterVpnService.installService();
    if (err != null) {
      Log.w("VPNService.install err ${err.message.toString()}");
    }
    return convertErr(err);
  }

  static Future<ReturnResultError?> uninstall() async {
    VpnServiceResultError? err = await FlutterVpnService.uninstallService();
    if (err != null) {
      Log.w("VPNService.uninstall err ${err.message.toString()}");
    }
    return convertErr(err);
  }

  static Future<ReturnResultError?> restart(Duration timeout) async {
    _operationInProgress = true;
    try {
      return await _restartInner(timeout);
    } finally {
      _operationInProgress = false;
    }
  }

  static Future<ReturnResultError?> _restartInner(Duration timeout) async {
    var started = await getStarted();
    if (!started) {
      return null;
    }
    // System proxy opens only with TUN on AND a global routing rule
    // (aa 2026-12-14); closing TUN or leaving global closes it. It is
    // not tied to the proxy switch. On Android it is the
    // appendHttpProxy flag in the generated config, so sync it before
    // building the config.
    if (Platform.isAndroid) {
      // TUN off: proxy-only capture so shield start networks without
      // TUN; TUN on: capture flag only for global (system proxy rule).
      SettingManager.getConfig().tun.appendHttpProxy =
          !testOnlyServiceStart &&
          (!SettingManager.getConfig().tun.enable ||
              SettingManager.getConfig().proxyMode ==
                  SettingConfig.proxyModeGlobal);
    }
    bool reinstall = await _prepareConfig();
    if (reinstall) {
      await uninstall();
    }

    var setting = SettingManager.getConfig();

    if (Platform.isWindows) {
      if (setting.proxy.host == SettingConfigItemProxy.hostNetwork) {
        FlutterVpnService.firewallAddPorts([
          setting.proxy.mixedDirectPort,
          setting.proxy.mixedForwordPort,
          setting.proxy.mixedRulePort,
          if (setting.proxy.socksPort > 0) setting.proxy.socksPort,
          if (setting.proxy.httpPort > 0) setting.proxy.httpPort,
        ], PathUtils.serviceExeName());
      }
    }
    if (Platform.isIOS || Platform.isMacOS) {
      await FlutterVpnService.setAlwaysOn(false);
    }

    VpnServiceWaitResult result = await FlutterVpnService.restart(timeout);
    if (result.type == VpnServiceWaitType.timeout) {
      ReturnResult<String> result = await ClashApi.mainStack(
        SettingManager.getConfig().proxy.controlPort,
      );
      String extra = "";
      if (result.data != null) {
        extra = result.data!;
      }
      await stop();
      return ReturnResultError("service restart timeout:$extra");
    }
    if (result.type != VpnServiceWaitType.done) {
      Log.w(
          "VPNService.restart err ${result.type}:${result.err!.message.toString()}");
      if (result.err!.message.contains("timeout")) {
        ReturnResult<String> result1 = await ClashApi.mainStack(
          SettingManager.getConfig().proxy.controlPort,
        );
        String extra = "";
        if (result1.data != null) {
          extra = result1.data!;
        }
        result.err!.message += ":$extra";
      }
      // karing-v2：同 start()，err 文件里的真实原因拼到报错里。
      final restartErrPath = await PathUtils.serviceStdErrorFilePath();
      final restartErrContent =
          await FileUtils.readAndDelete(restartErrPath);
      if (restartErrContent != null &&
          restartErrContent.trim().isNotEmpty) {
        result.err!.message += ": ${restartErrContent.trim()}";
      }
      await stop();
      return convertErr(result.err);
    }
    // karing-v2：进程已活、控制端口已通，说明重启成功；stderr 里的内容
    // 只是启动期警告（规则集/DNS/TUN 警告都走 stderr），不能当致命
    // 错误把一次成功的重启杀掉。只记日志、不停服务（文件照常清掉，
    // 避免残留内容误报下一次）。
    String errorPath = await PathUtils.serviceStdErrorFilePath();
    String? content = await FileUtils.readAndDelete(errorPath);
    if (content != null && content.isNotEmpty) {
      Log.w("VPNService.restart stderr warnings: $content");
    }
    if (Platform.isIOS || Platform.isMacOS) {
      if (setting.alwayOn) {
        await FlutterVpnService.setAlwaysOn(setting.alwayOn);
      }
    }
    // karing-v2：重载后也要补设系统代理（与 start() 一致）。之前
    // restart() 不调 setSystemProxy，换节点重载后代理可能没设上。
    // karing-v2：第 72 点：只有全局模式才自动开电脑系统代理（aa
    // 2026-12-11：不开全局模式时不要自动打开电脑系统代理开关）。
    // 规则/绕过大陆/直连模式下重载也不碰系统代理。
    // aa 2026-12-14: system proxy = TUN on AND global routing rule;
    // anything else closes ours. Proxy switch does not control it.
    // karing-v2 (aa 2026-12-27): reload/restart must also revive
    // a dead tsubasa native tunnel (see _ensureTsubasaNative).
    final tsubasaErr = await _ensureTsubasaNative();
    if (tsubasaErr != null) {
      return tsubasaErr;
    }
    if (Platform.isWindows && !testOnlyServiceStart) {
      // karing-v2: like v2rayN auto-config, system proxy captures
      // traffic whenever running (split rules then decide direct
      // vs node); only direct mode leaves it off (aa 2026-12-16).
      await setSystemProxy(
        SettingManager.getConfig().proxyMode !=
            SettingConfig.proxyModeDirect,
      );
    }
    _wantRunning = true;
    _watchdogTries = 0;
    return null;
  }

  // karing-v2 (aa 2026-12-27): a user-started tsubasa node must
  // have its native tunnel actually running. Paths that skip
  // setServer (watchdog restart) or raced a test-only stop could
  // leave sing-box green with the tunnel dead and no traffic.
  // Revive it here; test-only starts never launch it.
  static Future<ReturnResultError?> _ensureTsubasaNative() async {
    if (testOnlyServiceStart ||
        !Platform.isWindows ||
        _current.type != "tsubasa" ||
        !SettingManager.getConfig().ruleSets.enableTsubasaRouting) {
      return null;
    }
    if (!TsubasaCoreManager.isRunning) {
      final err = await TsubasaCoreManager.startNative(_current);
      if (err != null) {
        return ReturnResultError(err, report: false);
      }
    }
    await setSystemProxy(false);
    return null;
  }

  static Future<ReturnResultError?> start(Duration timeout) async {
    _operationInProgress = true;
    try {
      var err = await _startInner(timeout);
      err ??= await _ensureTsubasaNative();
      if (err == null) {
        _wantRunning = !testOnlyServiceStart;
        _tsubasaReviveTries = 0;
        if (!_inWatchdogRestart) {
          _watchdogTries = 0;
        }
      }
      return err;
    } finally {
      _operationInProgress = false;
    }
  }

  static Future<ReturnResultError?> _startInner(Duration timeout) async {
    // Android: stop old core first, else wrong-state / port-in-use.
    // stop() clears the proxy flag, so preserve the caller's intent
    // across it or a restart would silently turn the proxy switch off.
    if (Platform.isAndroid && await getStarted()) {
      final proxyIntent = SettingManager.getConfig().tun.appendHttpProxy;
      await stop();
      SettingManager.getConfig().tun.appendHttpProxy = proxyIntent;
    }
    // appendHttpProxy is the Android system proxy, not the proxy
    // switch: the caller sets it only for TUN on + global rule
    // (test-only starts keep it off). Proxy switch/shield = node
    // networking, TUN = capture, system proxy = TUN + global
    // (aa 2026-12-14).
    bool reinstall = await _prepareConfig();
    if (reinstall) {
      await uninstall();
    }
    var setting = SettingManager.getConfig();
    if (Platform.isWindows) {
      if (setting.proxy.host == SettingConfigItemProxy.hostNetwork) {
        FlutterVpnService.firewallAddPorts([
          setting.proxy.mixedDirectPort,
          setting.proxy.mixedForwordPort,
          setting.proxy.mixedRulePort,
          if (setting.proxy.socksPort > 0) setting.proxy.socksPort,
          if (setting.proxy.httpPort > 0) setting.proxy.httpPort,
        ], PathUtils.serviceExeName());
      }
    }
    VpnServiceWaitResult result = await FlutterVpnService.start(timeout);
    if (result.type == VpnServiceWaitType.timeout) {
      ReturnResult<String> result1 = await ClashApi.mainStack(
        SettingManager.getConfig().proxy.controlPort,
      );
      String extra = "";
      if (result1.data != null) {
        extra = result1.data!;
      }

      await stop();
      return ReturnResultError("service start timeout:$extra");
    }

    if (result.err != null) {
      Log.w("VPNService.start err ${result.err!.message.toString()}");
      if (result.err!.message.contains("timeout")) {
        ReturnResult<String> result1 = await ClashApi.mainStack(
          SettingManager.getConfig().proxy.controlPort,
        );
        String extra = "";
        if (result1.data != null) {
          extra = result1.data!;
        }
        result.err!.message += ":$extra";
      }
      // karing-v2：start() 返回的通用错误可能盖住 err 文件里的真实原因
      //（core 刚起就退时 stderr 写在这里），有内容就拼到报错里。
      String errorPath = await PathUtils.serviceStdErrorFilePath();
      final errContent = await FileUtils.readAndDelete(errorPath);
      if (errContent != null && errContent.trim().isNotEmpty) {
        result.err!.message += ": ${errContent.trim()}";
      }
      await stop();
      return convertErr(result.err);
    }
    // karing-v2：进程已活、控制端口已通，说明服务已起来；stderr 里的
    // 内容只是启动期警告（规则集/DNS/TUN 警告都走 stderr），不能当
    // 致命错误把一次成功的启动杀掉。只记日志、不停服务（文件照常清掉，
    // 避免残留内容误报下一次）。真正的启动失败（进程退出）由
    // FlutterVpnService.start() 的 _serviceProcessExited 分支返回，
    // 不走这里。
    String errorPath = await PathUtils.serviceStdErrorFilePath();
    String? content = await FileUtils.readAndDelete(errorPath);
    if (content != null && content.isNotEmpty) {
      Log.w("VPNService.start stderr warnings: $content");
    }
    if (Platform.isIOS || Platform.isMacOS) {
      if (setting.alwayOn) {
        await FlutterVpnService.setAlwaysOn(setting.alwayOn);
      }
    }

    // Windows system proxy is synced by the caller after start: only
    // TUN on + global rule opens it, anything else closes ours, and a
    // latency-test start touches nothing (aa 2026-12-14).
    return null;
  }

  // karing-v2：第 75 点：启动时不碰系统代理（aa 2026-12-11：打开
  // KAV2 就把正在用的 v2ray 链接断掉了，要重启 v2 才能连）。启动
  // 清理本意只是杀掉上次残留的服务进程，但 stop() 里会调
  // setSystemProxy(false)，而 v2ray 和 KAV2 默认都用 10808/10809，
  // isOurProxyEnabled 按地址+端口认“自己的代理”时会把 v2ray 的
  // 代理也认成自己的、顺手清掉，系统代理一关 v2ray 就断了。
  // 启动时 KAV2 本来就没连过，没资格动代理；只杀进程、不清代理。
  static Future<void> stop(
      {bool clearSystemProxy = true, bool stopTsubasa = true}) async {
    _wantRunning = false;
    _watchdogTimer?.cancel();
    _watchdogTries = 0;
    if (Platform.isIOS || Platform.isMacOS) {
      await FlutterVpnService.setAlwaysOn(false);
    }
    if (Platform.isAndroid) {
      SettingManager.getConfig().tun.appendHttpProxy = false;
    } else if (clearSystemProxy) {
      await setSystemProxy(false);
    }
    await FlutterVpnService.stop();
    if (Platform.isWindows) {
      await XrayCoreManager.stop();
      // karing-v2 (aa 2026-12-27): test-only cleanup passes
      // stopTsubasa:false; it never launched the native tunnel,
      // so it must not kill a user-started one.
      if (stopTsubasa) {
        await TsubasaCoreManager.stop();
      }
    }

    if (Platform.isWindows) {
      await uninstall();
    }
  }

  static bool getSupportSystemProxy() {
    return PlatformUtils.isPC();
  }

  static Future<void> setSystemProxy(bool enable) async {
    // tsubasa原生TUN内部分流，系统代理会把流量截进sing-box占位出站，强制关。
    if (enable &&
        _current.type == "tsubasa" &&
        SettingManager.getConfig().ruleSets.enableTsubasaRouting) {
      enable = false;
    }
    if (Platform.isAndroid) {
      // karing-v2: Android system proxy = proxy-only VPN (http_proxy,
      // no routes) when TUN is off; with TUN on it appends http proxy.
      var setting = SettingManager.getConfig();
      if (setting.tun.appendHttpProxy != enable) {
        setting.tun.appendHttpProxy = enable;
        SettingManager.setDirty(true);
        SettingManager.save();
        if (await getStarted()) {
          await restart(const Duration(seconds: 10));
        }
      }
      return;
    }
    if (getSupportSystemProxy()) {
      try {
        // karing-v2：Windows 走真实现（注册表 + WinINet 通知，HTTP/SOCKS
        // 端口分开设）；vpn-service 占位包的 setSystemProxy 是空操作，
        // 不走它。macOS/Linux 仍走占位（未实现，与之前一致）。
        if (Platform.isWindows) {
          var options = await getSystemProxyOptions();
          var proxy = SettingManager.getConfig().proxy;
          if (enable) {
            await WindowsSystemProxy.setProxy(
              host: options.host,
              httpPort: options.httpPort ?? proxy.httpLocalPort,
              socksPort: options.socksPort ?? proxy.socksLocalPort,
              bypassDomains: proxy.systemProxyBypassDomain,
              bypassEnabled: proxy.bypassSystemProxy,
            );
          } else {
            if (await WindowsSystemProxy.isOurProxyEnabled(
              host: options.host,
              httpPort: options.httpPort ?? proxy.httpLocalPort,
              socksPort: options.socksPort ?? proxy.socksLocalPort,
            )) {
              await WindowsSystemProxy.clearProxy();
            }
          }
          return;
        }
        if (enable) {
          await FlutterVpnService.setSystemProxy(await getSystemProxyOptions());
        } else {
          if (await FlutterVpnService.getSystemProxyEnable(
              await getSystemProxyOptions())) {
            await FlutterVpnService.cleanSystemProxy();
          }
        }
      } catch (err) {
        Log.w("VPNService setSystemProxy exception:${err.toString()}");
      }
    }
  }

  static Future<bool> getSystemProxy() async {
    if (Platform.isAndroid) {
      return SettingManager.getConfig().tun.appendHttpProxy;
    }
    if (getSupportSystemProxy()) {
      // karing-v2：Windows 读注册表真值；其余平台仍走占位。
      if (Platform.isWindows) {
        var options = await getSystemProxyOptions();
        var proxy = SettingManager.getConfig().proxy;
        return WindowsSystemProxy.isOurProxyEnabled(
          host: options.host,
          httpPort: options.httpPort ?? proxy.httpLocalPort,
          socksPort: options.socksPort ?? proxy.socksLocalPort,
        );
      }
      bool enable = await FlutterVpnService.getSystemProxyEnable(
          await getSystemProxyOptions());
      return enable;
    }
    return false;
  }

  static bool isRunAsAdmin() {
    return _runAsAdmin;
  }

  static Future<bool> getTunMode() async {
    // karing-v2 (aa 2026-12-26): latency-test-only start never
    // captures via TUN, whatever the saved TUN/global settings.
    if (testOnlyServiceStart) {
      return false;
    }
    // karing-v2 (aa 2026-12-27): tsubasa native TUN owns capture
    // and routing. sing-box must never also build its TUN inbound
    // (saved global+TUN settings made two adapters fight over the
    // default route; traffic entered sing-box and died on the
    // placeholder direct outbound, browser showed no internet
    // while the tunnel looked connected with ~0 traffic).
    if (Platform.isWindows &&
        _current.type == "tsubasa" &&
        SettingManager.getConfig().ruleSets.enableTsubasaRouting) {
      return false;
    }
    // karing-v2: TUN only in global mode, all platforms incl. Windows
    // (aa 2026-12-16). Split mode never captures via TUN; Android
    // keeps proxy-only VPN carrying http_proxy for split rules.
    final globalMode = SettingManager.getConfig().proxyMode ==
        SettingConfig.proxyModeGlobal;
    if (Platform.isAndroid &&
        !globalMode &&
        SettingManager.getConfig().tun.appendHttpProxy) {
      return true;
    }
    if (!globalMode) {
      return false;
    }
    if (Platform.isAndroid &&
        !SettingManager.getConfig().tun.enable &&
        SettingManager.getConfig().tun.appendHttpProxy) {
      return true;
    }
    if (!SettingManager.getConfig().tun.enable) {
      return false;
    }
    if (Platform.isWindows) {
      return isRunAsAdmin();
    }
    return true;
  }

  // TUN switch shows real tun.enable only, not proxy-only VPN.
  static Future<bool> getTunSwitchValue() async {
    if (SettingManager.getConfig().proxyMode !=
        SettingConfig.proxyModeGlobal) {
      return false;
    }
    if (!SettingManager.getConfig().tun.enable) return false;
    if (Platform.isWindows) return isRunAsAdmin();
    return true;
  }

  static Future<FlutterVpnServiceState> getState() async {
    return await FlutterVpnService.currentState;
  }

  static Future<bool> getStarted() async {
    FlutterVpnServiceState newState = await FlutterVpnService.currentState;
    if (newState == FlutterVpnServiceState.connected) {
      return true;
    }

    return false;
  }

  static Future<List<int?>> getPortsBySetting(
      ProxyStrategy proxyStrategy) async {
    bool start = await getStarted();
    if (start) {
      var setting = SettingManager.getConfig();
      switch (proxyStrategy) {
        case ProxyStrategy.onlyDirect:
          return [setting.proxy.mixedDirectPort];
        case ProxyStrategy.onlyProxy:
          return [setting.proxy.mixedForwordPort];
        case ProxyStrategy.preferDirect:
          return [
            setting.proxy.mixedDirectPort,
            setting.proxy.mixedForwordPort
          ];
        default:
          return [
            setting.proxy.mixedForwordPort,
            setting.proxy.mixedDirectPort
          ];
      }
    }
    return [null];
  }

  static Future<List<int?>> getPortsByPrefer(bool preferForward) async {
    var started = await getStarted();
    if (started) {
      var setting = SettingManager.getConfig();
      if (preferForward) {
        return [setting.proxy.mixedForwordPort, setting.proxy.mixedDirectPort];
      }
      return [setting.proxy.mixedDirectPort, setting.proxy.mixedForwordPort];
    }
    return [null];
  }

  static Future<int?> getPort() async {
    var setting = SettingManager.getConfig();
    var started = await getStarted();
    return started ? setting.proxy.mixedForwordPort : null;
  }

  static Future<ReturnResultError?> reload(Duration timeout) async {
    //reload经常因为连接中的请求造成阻塞,重新载入配置文件可能延迟高,新配置生效不及时
    return restart(timeout);
    /*  var started = await getStarted();
    if (!started) {
      return ReturnResultError("service is not running");
    }
    VpnServiceResultError? err = await FlutterVpnService.reload();
    if (err != null) {
      return convertErr(err);
    }
    return null;*/
  }

  static List<SingboxOutboundUrltest> getUrltests(Set<String> allOutboundsTags,
      {bool uniTag = true, bool includeEmpty = true}) {
    List<SingboxOutboundUrltest> urltests = [];
    ServerConfigGroupItem customGroup = ServerManager.getCustomGroup();

    for (var ul in customGroup.urltests) {
      SingboxOutboundUrltest urltest = SingboxOutboundUrltest();
      urltest.type = kOutboundTypeUrltest;

      urltest.tag =
          uniTag ? ServerManager.getUrltestTagForCustom(ul.remark) : ul.remark;
      if (!allOutboundsTags.contains(urltest.tag)) {
        List<String> outbounds = [];
        for (var tag in ul.tags) {
          if (allOutboundsTags.contains(tag)) {
            outbounds.add(tag);
          }
        }
        List<String> searchTags = [];
        for (var reg in ul.regexs) {
          searchTags.addAll(ServerManager.searchTagsIn(allOutboundsTags, reg));
        }

        for (var tag in searchTags) {
          if (!outbounds.contains(tag)) {
            outbounds.add(tag);
          }
        }

        if (outbounds.isEmpty) {
          if (!includeEmpty) {
            continue;
          }
        }

        urltest.outbounds = outbounds;
        urltests.add(urltest);
      }
    }
    return urltests;
  }

  // karing-v2：第 58 点：策略组编成 urltest 出站（sing-box 版；最低延迟/
  // 故障转移/最稳定三者都是 urltest）。uniTag 为真时 tag 为 policy-<别名>，
  // 假时 tag 为别名（节点选择页显示用，跟 getUrltests 的 uniTag 一个意思）。
  static List<SingboxOutboundUrltest> getPolicyGroupUrltests(
      Set<String> allOutboundsTags,
      {bool uniTag = true}) {
    List<SingboxOutboundUrltest> urltests = [];
    PolicyGroups policyGroups = PolicyGroups.loadSync();
    for (var group in policyGroups.groups) {
      if (group.remark.isEmpty) {
        continue;
      }
      String tag =
          uniTag ? PolicyGroups.tagFor(group.remark) : group.remark;
      if (uniTag && allOutboundsTags.contains(tag)) {
        continue;
      }
      List<String> outbounds =
          PolicyGroups.effectiveTags(group, allOutboundsTags);
      if (outbounds.isEmpty) {
        continue;
      }
      SingboxOutboundUrltest urltest = SingboxOutboundUrltest();
      urltest.type = kOutboundTypeUrltest;
      urltest.tag = tag;
      urltest.outbounds = outbounds;
      urltests.add(urltest);
    }
    return urltests;
  }

  static Set<String> getOutboundsForUrltest(
    Set<String> allOutboundsTags,
    List<ProxyConfig> allOutboundProxys,
  ) {
    var settings = SettingManager.getConfig();
    var use = ServerManager.getUse();
    Set<String> selectOutboundsTags = {};
    if (settings.autoSelect.prioritizeMyFav) {
      //先检查收藏
      for (var server in use.fav) {
        if (!allOutboundsTags.contains(server.tag)) {
          continue;
        }
        if (server.tag.isEmpty) {
          continue; //这些不能添加到服务器列表,否则在后续过滤的时候可能被过滤掉导致可用列表为空,引起服务无法启动
        }

        if (settings.autoSelect.filter) {
          if (server.latency.isNotEmpty) {
            int? value = int.tryParse(server.latency);
            if (value == null) {
              continue;
            }
          }
        }
        selectOutboundsTags.add(server.tag);
      }
    }

    if (selectOutboundsTags.isEmpty) {
      //收藏无效的情况,重新组装数据
      for (var outbound in allOutboundProxys) {
        if (settings.autoSelect.filter) {
          if (outbound.latency.isNotEmpty) {
            int? value = int.tryParse(outbound.latency);
            if (value == null) {
              continue;
            }
          }
        }
        selectOutboundsTags.add(outbound.tag);
        if (selectOutboundsTags.length >= settings.autoSelect.limitedNum) {
          break;
        }
      }
    }
    if (selectOutboundsTags.isEmpty) {
      //依然没有可用数据,取前n个
      for (var outbound in allOutboundProxys) {
        selectOutboundsTags.add(outbound.tag);
        if (selectOutboundsTags.length >= settings.autoSelect.limitedNum) {
          break;
        }
      }
    }
    return selectOutboundsTags;
  }

  static void getOutboundsWithoutUrltest(
      Set<String> allOutboundsTags,
      Tuple2<List<ProxyConfig>, List<dynamic>>? allOutbounds,
      Map<String, List<String>>? urltestGroupTags,
      {bool sortByLatency = false}) {
    var configs = ServerManager.getConfig();
    var use = ServerManager.getUse();

    for (var group in configs.items) {
      if (!group.enable) {
        continue;
      }

      for (var server in group.servers) {
        // karing-v2：my-tailscale 是 Endpoint 形态，不进 outbounds（sing-box
        // 1.12+ 出站形态的 tailscale 已移除）；它由
        // SingboxConfigBuilder.endpoints() 另行输出。这里显式排除，避免
        // 将来有人给该节点补了 server/server_port 后又混进出站。
        if (server.type == "tailscale") {
          continue;
        }
        // karing-v2：第 62 点：my-warp 也是 Endpoint 形态，不进 outbounds
        //（sing-box 1.13+ wireguard 出站已移除，继续发会被核心以
        // unknown outbound type: wireguard 拒掉）；它由
        // SingboxConfigBuilder.endpoints() 另行输出。只排除 WARP 分组
        // 里的 my-warp，用户自己导入的 wireguard 节点不在此列。
        if (server.type == "wireguard" &&
            server.groupid == ServerManager.getCustomWarpGroupId() &&
            server.tag == ServerManager.getCustomWarpServerTag()) {
          continue;
        }
        if (server.tag.isEmpty ||
            server.server.isEmpty ||
            server.serverport == 0) {
          continue;
        }
        String disableKey = ServerUse.getDisableKey(server);
        bool disabled = use.disable.contains(disableKey);
        if (disabled) {
          continue;
        }
        if (!allOutboundsTags.contains(server.tag)) {
          if (!SingboxConfigBuilder.canBuildOutbound(server)) {
            continue;
          }

          allOutboundsTags.add(server.tag);
          allOutbounds?.item1.add(server);

          String tag = ServerManager.getUrltestTagForCustom(group.remark);

          if (urltestGroupTags != null) {
            List<String>? tg = urltestGroupTags[tag];
            if (tg == null) {
              urltestGroupTags[tag] = [server.tag];
            } else {
              tg.add(server.tag);
            }
          }
        }
      }
    }

    if (allOutbounds != null) {
      if (sortByLatency) {
        allOutbounds.item1.sort((a, b) {
          int? lantecyA = int.tryParse(a.latency);
          int? lantecyB = int.tryParse(b.latency);
          if (lantecyA == null && lantecyB == null) {
            return 0;
          }
          if (lantecyA != null && lantecyB == null) {
            return -1;
          }
          if (lantecyA == null && lantecyB != null) {
            return 1;
          }
          return lantecyA! - lantecyB!;
        });
      }
      for (var server in allOutbounds.item1) {
        allOutbounds.item2.add(SingboxConfigBuilder.buildOutbound(server));
      }
    }
  }

  // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：前置/落地代理
  // （链式代理）。当前节点所在分组设了前置代理别名（prevProfile）和/
  // 或落地代理别名（nextProfile）时，按别名在全部已启用分组里找节点，
  // 组出一条链：前置节点 → 当前节点 → 落地节点。
  // sing-box 用 detour 实现链：当前节点 detour 到前置节点；落地节点
  // detour 到当前节点；路由 final 指向链的最后一跳（有落地节点就用
  // 落地节点，没有就用当前节点）。别名找不到对应节点时记一条警告，
  // 不中断启动（v2rayN 同款做法）。只对普通节点生效，urltest 分组/
  // 直连/拦截/Tailscale 不走链。
  static dynamic applyGroupChainProxy(
    ProxyConfig currentServer,
    dynamic selectOutbound,
    List<dynamic> outbounds,
    Set<String> allOutboundsTags,
  ) {
    // 只对普通节点生效。
    if (currentServer.groupid == ServerManager.getUrltestGroupId() ||
        currentServer.groupid == ServerManager.getDirectGroupId() ||
        currentServer.groupid == ServerManager.getBlockGroupId() ||
        currentServer.groupid == ServerManager.getCustomTailscaleGroupId()) {
      return selectOutbound;
    }
    ServerConfigGroupItem? group = ServerManager.getByGroupId(
      currentServer.groupid,
    );
    if (group == null) {
      return selectOutbound;
    }
    String prevAlias = group.prevProfile.trim();
    String nextAlias = group.nextProfile.trim();
    if (prevAlias.isEmpty && nextAlias.isEmpty) {
      return selectOutbound;
    }
    ProxyConfig? prevNode;
    ProxyConfig? nextNode;
    if (prevAlias.isNotEmpty) {
      prevNode = ServerManager.getConfig().getByTag(prevAlias);
      if (prevNode == null || !allOutboundsTags.contains(prevNode.tag)) {
        Log.w("分组「${group.remark}」前置代理「$prevAlias」找不到对应节点，已忽略");
        prevNode = null;
      }
    }
    if (nextAlias.isNotEmpty) {
      nextNode = ServerManager.getConfig().getByTag(nextAlias);
      if (nextNode == null || !allOutboundsTags.contains(nextNode.tag)) {
        Log.w("分组「${group.remark}」落地代理「$nextAlias」找不到对应节点，已忽略");
        nextNode = null;
      }
    }
    if (prevNode == null && nextNode == null) {
      return selectOutbound;
    }
    // 当前节点 detour 到前置节点（前置在前）。
    if (prevNode != null) {
      for (var outbound in outbounds) {
        if (outbound is Map && outbound["tag"] == currentServer.tag) {
          outbound["detour"] = prevNode.tag;
          break;
        }
      }
    }
    // 落地节点 detour 到当前节点；路由 final 改指落地节点（最后一跳）。
    if (nextNode != null) {
      for (var outbound in outbounds) {
        if (outbound is Map && outbound["tag"] == nextNode.tag) {
          outbound["detour"] = currentServer.tag;
          break;
        }
      }
      return SingboxConfigBuilder.buildOutbound(nextNode);
    }
    return selectOutbound;
  }

  static Future<ReturnResultError?> setServer(
      ProxyConfig currentServer,
      VPNServiceSetServerOptions options,
      SingboxExportType exportType,
      String? hostAddress,
      String secret,
      String savePath) async {
    // karing-v2 (aa 2026-12-27): record current before building
    // the config; getTunMode()/setSystemProxy() read _current
    // during generation and must see this node, not the previous.
    _current = currentServer;
    dynamic selectOutbound;

    Map<String, List<String>> testGroupTags = {};
    Set<String> allOutboundsTags = {};
    Tuple2<List<ProxyConfig>, List<dynamic>> allOutbounds = Tuple2([], []);

    getOutboundsWithoutUrltest(allOutboundsTags, allOutbounds, testGroupTags,
        sortByLatency:
            currentServer.groupid == ServerManager.getUrltestGroupId());
    Set<String> selectOutboundTags = getOutboundsForUrltest(
      allOutboundsTags,
      allOutbounds.item1,
    );
    // karing-v2：当前节点是 my-tailscale（Endpoint 形态）时，允许
    // selectOutboundTags 为空（它不在出站列表里，urltest 测不到它；
    // 路由 final 直接指向 endpoint tag，不依赖 urltest）。
    bool currentIsTailscale =
        currentServer.groupid == ServerManager.getCustomTailscaleGroupId() &&
        currentServer.tag == ServerManager.getCustomTailscaleServerTag();
    // karing-v2：第 62 点：当前节点是 my-warp（Endpoint 形态）时同样
    // 允许 selectOutboundTags 为空（同 my-tailscale 的道理）。
    bool currentIsWarp =
        currentServer.groupid == ServerManager.getCustomWarpGroupId() &&
        currentServer.tag == ServerManager.getCustomWarpServerTag();
    if (selectOutboundTags.isEmpty &&
        !currentIsTailscale &&
        !currentIsWarp) {
      return ReturnResultError(options.expiredServerError, report: false);
    }
    Set<String> urltestCustomGroupTags = {};
    List<SingboxOutboundUrltest> urltests =
        getUrltests(allOutboundsTags, uniTag: true, includeEmpty: false);
    // karing-v2：第 58 点：策略组同样编成 urltest 出站。
    List<SingboxOutboundUrltest> policyUrltests =
        getPolicyGroupUrltests(allOutboundsTags);

    if (currentServer.groupid == ServerManager.getUrltestGroupId()) {
      if (currentServer.tag != kOutboundTagUrltest) {
        String tag = ServerManager.getUrltestTagForCustom(currentServer.tag);
        bool hasUrltest = false;

        for (var urltest in urltests) {
          if (urltest.tag == tag) {
            hasUrltest = true;
            break;
          }
        }
        if (!hasUrltest) {
          return ReturnResultError(
              options.invalidServerError,
              report: false);
        }
      }
    }
    // karing-v2：第 58 点：当前出站是策略组时，校验该策略组存在。
    if (currentServer.groupid == ServerManager.getPolicyGroupId()) {
      String tag = PolicyGroups.tagFor(currentServer.tag);
      bool hasPolicy = false;
      for (var urltest in policyUrltests) {
        if (urltest.tag == tag) {
          hasPolicy = true;
          break;
        }
      }
      if (!hasPolicy) {
        return ReturnResultError(options.invalidServerError, report: false);
      }
    }
    for (var urltest in urltests) {
      allOutbounds.item2.add(urltest.toJson());
      allOutboundsTags.add(urltest.tag);
      urltestCustomGroupTags.add(urltest.tag);
    }

    // karing-v2：第 58 点：策略组 urltest 出站进配置。
    for (var urltest in policyUrltests) {
      allOutbounds.item2.add(urltest.toJson());
      allOutboundsTags.add(urltest.tag);
      urltestCustomGroupTags.add(urltest.tag);
    }

    options.allOutboundsTags = allOutboundsTags;

    if (currentServer.groupid == ServerManager.getUrltestGroupId()) {
      if (selectOutboundTags.isEmpty) {
        return ReturnResultError(options.expiredServerError, report: false);
      }
      if (currentServer.tag != kOutboundTypeUrltest) {
        selectOutbound = {
          "tag": ServerManager.getUrltestTagForCustom(currentServer.tag),
          "type": currentServer.type,
        };
      }
      // karing-v2：第 58 点：当前出站是策略组时，指向该策略组的 urltest 出站。
    } else if (currentServer.groupid == ServerManager.getPolicyGroupId()) {
      if (selectOutboundTags.isEmpty) {
        return ReturnResultError(options.expiredServerError, report: false);
      }
      selectOutbound = {
        "tag": PolicyGroups.tagFor(currentServer.tag),
        "type": currentServer.type,
      };
    } else if (currentServer.groupid == ServerManager.getDirectGroupId() ||
        currentServer.groupid == ServerManager.getBlockGroupId()) {
      selectOutbound = {"tag": currentServer.tag, "type": currentServer.type};
    } else {
      String disableKey = ServerUse.getDisableKey(currentServer);
      bool disabled = ServerManager.getUse().disable.contains(disableKey);
      if (disabled) {
        return ReturnResultError(
            options.disabledServerError,
            report: false);
      }
      // karing-v2：my-tailscale 是 Endpoint 形态，不在 allOutboundsTags 里；
      // 选它当当前节点时不走出站校验，直接以 endpoint tag 作为当前出站，
      // 路由 final 会指向该 endpoint（sing-box 允许路由指向 endpoint tag）。
      // 若 Tailscale 未启用/节点不存在，则按无效节点处理。
      if (currentServer.groupid == ServerManager.getCustomTailscaleGroupId() &&
          currentServer.tag == ServerManager.getCustomTailscaleServerTag()) {
        if (!ServerManager.isCustomTailscaleAvailable()) {
          return ReturnResultError(
              options.invalidServerError,
              report: false);
        }
        selectOutbound = {
          "tag": ServerManager.getCustomTailscaleServerTag(),
          "type": "tailscale",
        };
      } else if (currentServer.groupid ==
              ServerManager.getCustomWarpGroupId() &&
          currentServer.tag == ServerManager.getCustomWarpServerTag()) {
        // karing-v2：第 62 点：my-warp 也是 Endpoint 形态（同上），选它
        // 当当前节点时直接以 endpoint tag 作为当前出站；若 WARP 未启用/
        // 节点不存在，则按无效节点处理。
        if (!ServerManager.isCustomWarpAvailable()) {
          return ReturnResultError(
              options.invalidServerError,
              report: false);
        }
        selectOutbound = {
          "tag": ServerManager.getCustomWarpServerTag(),
          "type": "wireguard",
        };
      } else {
        if (!allOutboundsTags.contains(currentServer.tag)) {
          return ReturnResultError(
              options.invalidServerError,
              report: false);
        }

        selectOutbound = SingboxConfigBuilder.buildOutbound(currentServer);
      }
    }

    var diversionGroupsResult = ServerManager.getDiversionGroups();
    List<Tuple2<DiversionRulesGroup, ProxyConfig>> diversionGroups =
        (diversionGroupsResult.data ?? [])
            .map((e) => Tuple2(e.item1, e.item2))
            .toList();

    // karing-v2: Xray 内核切换第一期（Windows，aa 2026-12-17）。
    // 当前节点选 Xray 时先拉起 xray.exe，sing-box 里该节点出站换成
    // socks 指向 xray 本地入站；分流/TUN/入站端口仍归 sing-box，
    // 全局+TUN 也走这条串联。没选 Xray 就停掉旧 xray 进程。
    // karing-v2：负载均衡（aa 2026-12-19 单独设置项）。当前出站是
    // 负载均衡组时拉起 xray balancer，sing-box 里 policy-<别名> 出站
    // 换成 socks 指向 xray 本地入站（同单节点 Xray 串联）。
    // karing-v2: every load-balance group in the config (current or
    // referenced by diversion rules) runs on a real Xray balancer,
    // not silently as urltest. One xray process, one socks inbound
    // per group, combined with a single Xray current node if any.
    // karing-v2: tsubasa规则（aa 2026-12-25）：当前节点必须是
    // tsubasa 节点，拉起原生隧道内部分流，不经 SOCKS；没选
    // tsubasa规则就停掉旧隧道进程。
    if (TsubasaCoreManager.isTsubasa(currentServer) &&
        !testOnlyServiceStart) {
      if (!SettingManager.getConfig().ruleSets.enableTsubasaRouting) {
        return ReturnResultError(
            "tsubasa规则开关已关，请打开后再启动 tsubasa 节点",
            report: false);
      }
      final tsubasaErr = await TsubasaCoreManager.startNative(currentServer);
      if (tsubasaErr != null) {
        return ReturnResultError(tsubasaErr, report: false);
      }
      await setSystemProxy(false);
    } else if (Platform.isWindows && !testOnlyServiceStart) {
      await TsubasaCoreManager.stop();
    }
    final lbGroups = PolicyGroups.loadSync()
        .groups
        .where(PolicyGroups.isLoadBalance)
        .where((g) =>
            allOutboundsTags.contains(PolicyGroups.tagFor(g.remark)))
        .toList();
    // karing-v2: group custom Socks port set -> current node runs on
    // Xray (v2rayN custom-config semantics), socks inbound uses it.
    final currentGroupForSocks =
        ServerManager.getByGroupId(currentServer.groupid);
    final forceXrayBySocksPort =
        currentGroupForSocks != null && currentGroupForSocks.preSocksPort > 0;
    if (forceXrayBySocksPort &&
        !XrayConfigBuilder.supportsType(currentServer.type)) {
      return ReturnResultError(
          "自定义配置的Socks端口已设置，将使用Xray，但当前节点协议 Xray 不支持，请清空该端口或换节点",
          report: false);
    }
    final singleXray =
        (XrayCoreManager.useXray(currentServer) || forceXrayBySocksPort)
            ? currentServer
            : null;
    if (lbGroups.isNotEmpty || singleXray != null) {
      if (!Platform.isWindows) {
        return ReturnResultError(
            "负载均衡/Xray 内核第一期只支持 Windows，安卓请改用 sing_box 节点",
            report: false);
      }
      final loadBalances = <String, List<ProxyConfig>>{};
      for (final g in lbGroups) {
        final servers = <ProxyConfig>[];
        for (final tag in PolicyGroups.effectiveTags(g, allOutboundsTags)) {
          final pc = ServerManager.getConfig().getByTag(tag);
          if (pc != null) servers.add(pc);
        }
        loadBalances[g.remark] = servers;
      }
      final (xrayErr, lbPorts, singlePort) =
          await XrayCoreManager.startCombined(
        single: singleXray,
        loadBalances: loadBalances,
      );
      if (xrayErr != null) {
        return ReturnResultError(xrayErr, report: false);
      }
      Map<String, dynamic> socksOut(String tag, int port) => {
            "type": "socks",
            "tag": tag,
            "server": "127.0.0.1",
            "server_port": port,
            "version": "5",
          };
      for (final entry in lbPorts.entries) {
        final lbTag = PolicyGroups.tagFor(entry.key);
        final outbound = socksOut(lbTag, entry.value);
        var replaced = false;
        for (var i = 0; i < allOutbounds.item2.length; i++) {
          final o = allOutbounds.item2[i];
          if (o is Map && o["tag"] == lbTag) {
            allOutbounds.item2[i] = outbound;
            replaced = true;
          }
        }
        if (!replaced) {
          allOutbounds.item2.add(outbound);
          allOutboundsTags.add(lbTag);
        }
        if (currentServer.groupid == ServerManager.getPolicyGroupId() &&
            currentServer.tag == entry.key) {
          selectOutbound = outbound;
        }
      }
      if (singleXray != null) {
        final outbound = socksOut(currentServer.tag, singlePort);
        for (var i = 0; i < allOutbounds.item2.length; i++) {
          final o = allOutbounds.item2[i];
          if (o is Map && o["tag"] == currentServer.tag) {
            allOutbounds.item2[i] = outbound;
          }
        }
        selectOutbound = outbound;
      }
    } else if (Platform.isWindows) {
      await XrayCoreManager.stop();
    }

    // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：前置/落地代理
    // （链式代理）。当前节点所在分组设了前置代理别名 / 落地代理别名时，
    // 按别名找节点组链：前置节点 → 当前节点 → 落地节点；sing-box 里用
    // detour 实现，路由 final 指向链的最后一跳。
    selectOutbound = applyGroupChainProxy(
      currentServer,
      selectOutbound,
      allOutbounds.item2,
      allOutboundsTags,
    );

    // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：自定义 Socks
    // 端口（分组级）。当前节点所在分组设了自定义端口（> 0）时，SOCKS
    // 入站就用这个端口，不用全局端口；没设就用全局的。
    int? customSocksPort;
    ServerConfigGroupItem? currentGroup = ServerManager.getByGroupId(
      currentServer.groupid,
    );
    if (currentGroup != null && currentGroup.preSocksPort > 0) {
      customSocksPort = currentGroup.preSocksPort;
    }

    var result = await VPNService.setOutbound(
      selectOutbound,
      selectOutboundTags,
      testGroupTags,
      allOutbounds.item1,
      allOutbounds.item2,
      allOutboundsTags,
      urltestCustomGroupTags,
      diversionGroups,
      exportType,
      hostAddress,
      secret,
      savePath,
      customSocksPort: customSocksPort,
    );
    if (result != null) {
      return result;
    }
    _current = currentServer;
    return null;
  }

  static Future<ReturnResultError?> setOutbound(
      dynamic selectOutbound,
      Set<String> selectOutboundTags,
      Map<String, List<String>> testGroupTags,
      List<ProxyConfig> allOutboundProxys,
      List<dynamic> outbounds,
      Set<String> allOutboundsTags,
      Set<String> urltestCustomGroupTags,
      List<Tuple2<DiversionRulesGroup, ProxyConfig>> diversionGroups,
      SingboxExportType exportType,
      String? hostAddress,
      String secret,
      String savePath, {
    // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：自定义 Socks
    // 端口（分组级），> 0 时 SOCKS 入站用这个端口。
    int? customSocksPort,
  }) async {
    String configPath = savePath;
    String serviceLogFileName = PathUtils.serviceLogFileName();
    String cacheDBFileName = PathUtils.cacheDBFileName();
    String serviceLogFilePath = await PathUtils.serviceLogFilePath();
    String cacheDBFilePath = await PathUtils.cacheDBFilePath();
    if (secret.isEmpty) {
      secret = await ClashApi.getSecret();
    }

    String geoSiteDir = exportType == SingboxExportType.karing
        ? await PathUtils.geoSiteDir()
        : "";
    String geoIpDir = exportType == SingboxExportType.karing
        ? await PathUtils.geoIpDir()
        : "";
    String aclDir = exportType == SingboxExportType.karing
        ? await PathUtils.geoAclDir()
        : "";

    var setting = SettingManager.getConfig();
    String? clientSubnet =
        await GeoipSubnetUtils.subnet(setting.regionCode.toLowerCase());
    if ((exportType == SingboxExportType.karing) &&
        setting.originSBProfile.isNotEmpty) {
      try {
        var file = File(setting.originSBProfile);
        if (!await file.exists()) {
          return ReturnResultError("${setting.originSBProfile} not exists");
        }
        String content = await file.readAsString();
        var config = jsonDecode(content);
        var log = config["log"] ?? {};
        var experimental = config["experimental"] ?? {};
        var inbounds = config["inbounds"] ?? [];

        log["level"] = SingboxConfigBuilder.logLevel();
        log["output"] = serviceLogFileName;

        var clashapi = experimental["clash_api"] ?? {};
        var cachefile = experimental["cache_file"] ?? {};
        clashapi["external_controller"] =
            "127.0.0.1:${setting.proxy.controlPort}";
        clashapi["secret"] = secret;

        cachefile["path"] = cacheDBFileName;
        experimental["clash_api"] = clashapi;
        experimental["cache_file"] = cachefile;

        if (testOnlyServiceStart ||
            (Platform.isWindows &&
                _current.type == "tsubasa" &&
                SettingManager.getConfig()
                    .ruleSets
                    .enableTsubasaRouting)) {
          inbounds = inbounds
              .where((inbound) => inbound["type"] != "tun")
              .toList();
        }
        for (var inbound in inbounds) {
          if (inbound["type"] == "tun") {
            inbound["interface_name"] =
                "Karing TUN Network Adapter for Origin sb";
            var platform = inbound["platform"];
            if (platform is Map) {
              var httpproxy = platform["http_proxy"];
              if (httpproxy is Map) {
                if (httpproxy["server_port"] is num) {
                  httpproxy["server_port"] = setting.proxy.mixedRulePort;
                }
              }
            }
          } else if (inbound["type"] == "mixed") {
            if (inbound["listen_port"] is num) {
              if (kInboundTagMixedRule == inbound["tag"]) {
                inbound["listen_port"] = setting.proxy.mixedRulePort;
              } else if (kInboundTagMixedDirect == inbound["tag"]) {
                inbound["listen_port"] = setting.proxy.mixedDirectPort;
              } else if (kInboundTagMixedProxy == inbound["tag"]) {
                inbound["listen_port"] = setting.proxy.mixedForwordPort;
              }
            }
          } else if (inbound["type"] == "socks") {
            //独立端口未启用（0）时不改写，保留原配置里的端口。
            if (inbound["listen_port"] is num &&
                kInboundTagSocks == inbound["tag"] &&
                setting.proxy.socksPort > 0) {
              inbound["listen_port"] = setting.proxy.socksPort;
            }
          } else if (inbound["type"] == "http") {
            if (inbound["listen_port"] is num &&
                kInboundTagHttp == inbound["tag"] &&
                setting.proxy.httpPort > 0) {
              inbound["listen_port"] = setting.proxy.httpPort;
            }
          }
        }

        config["log"] = log;
        config["inbounds"] = inbounds;
        config["experimental"] = experimental;
        const JsonEncoder encoder = JsonEncoder.withIndent('  ');
        String configContent = encoder.convert(config);
        await File(configPath).writeAsString(configContent, flush: true);
        return null;
      } catch (err, stacktrace) {
        return ReturnResultError(err.toString());
      }
    }

    bool tunMode = await VPNService.getTunMode();
    List<NetInterfacesInfo> interfaces = await NetworkUtils.getInterfaces(
        addressType: InternetAddressType.IPv4, filter: !Platform.isWindows);

    SingboxConfig config = SingboxConfig();
    String externalControllerHost = (exportType == SingboxExportType.tvos ||
            (setting.dev.devMode && setting.dev.allowRemoteAccessHtmlBoard))
        ? "0.0.0.0"
        : "127.0.0.1";
    String pprofHost =
        (setting.dev.devMode && setting.dev.allowRemoteAccessPprof)
            ? "0.0.0.0"
            : "127.0.0.1";
    config.experimental = SingboxConfigBuilder.experimental(
        externalControllerHost, pprofHost, secret, cacheDBFileName);
    config.log = SingboxConfigBuilder.log(serviceLogFileName);
    if (setting.ntp.enable) {
      config.ntp = SingboxConfigBuilder.ntp();
    }

    config.dns = SingboxConfigBuilder.dns(tunMode, exportType, clientSubnet);
    config.inbounds = SingboxConfigBuilder.inbounds(
      setting.proxyAll,
      tunMode,
      interfaces,
      exportType,
      hostAddress,
      customSocksPort: customSocksPort,
    );

    config.outbounds = SingboxConfigBuilder.outbounds(
        setting.proxyAll,
        selectOutboundTags,
        testGroupTags,
        urltestCustomGroupTags,
        outbounds,
        selectOutbound,
        allOutboundsTags,
        // karing-v2: the chain-proxy UI writes chainProxy; generation
        // used to read frontProxy, which nothing writes, so the chain
        // never took effect. Feed chainProxy (legacy frontProxy only
        // as fallback for old saved configs).
        setting.chainProxy.isNotEmpty
            ? setting.chainProxy
            : setting.frontProxy,
        exportType);

    // karing-v2：my-tailscale 以 Endpoint 形态发进 config.endpoints
    //（sing-box 1.12+，含 exit_node）；出站里已不含它。
    config.endpoints = SingboxConfigBuilder.endpoints(config.outbounds);

    var sitecodesHashCode = await RulesetCodesUtils.siteCodesHashCode();
    var ipcodesHashCode = await RulesetCodesUtils.ipCodesHashCode();
    var aclcodesHashCode = await RulesetCodesUtils.aclCodesHashCode();
    Map<String, List<String>> staticIPs = {};
    config.route = SingboxConfigBuilder.route(
        geoSiteDir,
        geoIpDir,
        aclDir,
        sitecodesHashCode,
        ipcodesHashCode,
        aclcodesHashCode,
        setting.proxyMode,
        outbounds,
        allOutboundsTags,
        selectOutbound,
        diversionGroups,
        config.inbounds,
        config.dns,
        staticIPs,
        "",
        exportType);
    SingboxConfigBuilder.optimizationOutboundsByRoute(
        config.outbounds, urltestCustomGroupTags, config.route);
    bool hasRemoteRuleset = false;
    for (var ruleset in config.route.rule_set) {
      String? type = ruleset["type"];
      if (type == "remote") {
        hasRemoteRuleset = true;
        break;
      }
    }

    if (!hasRemoteRuleset &&
        (setting.dns.proxyResolveMode !=
            SettingConfigItemDNSProxyResolveMode.fakeip)) {
      config.experimental.cache_file.enabled = false;
    }

    if (PlatformUtils.isPC()) {
      if (setting.proxy.enableCluster) {
        List<dynamic> routes = [];
        var inbounds =
            await ProxyCluster.inboundsAndRulesFrom(allOutboundProxys, routes);
        config.inbounds.addAll(inbounds);
        config.route.rules.addAll(routes);
      }
    }

    const JsonEncoder encoder = JsonEncoder.withIndent('  ');
    String configContent = encoder.convert(config);

    try {
      await File(configPath).writeAsString(configContent, flush: true);
    } catch (err) {
      return ReturnResultError(err.toString());
    }

    if (exportType == SingboxExportType.karing) {
      const inProduction = bool.fromEnvironment("dart.vm.product");
      if (inProduction) {
        try {
          var file = File(serviceLogFileName);
          var fileSize = await file.length();
          if (fileSize > 500 * 1024) {
            await file.writeAsString("", flush: true);
          }
        } catch (err) {}
      }
      if (Platform.isIOS ||
          Platform.isMacOS ||
          Platform.isAndroid ||
          Platform.isLinux) {
        var fileLog =
            File(serviceLogFilePath); //日志文件必须先创建,否则ios及macos下sb会包chown错误
        if (!await fileLog.exists()) {
          await fileLog.create();
        }
        var fileCache = File(cacheDBFilePath); //文件必须先创建,否则ios及macos下sb会包chown错误
        if (!await fileCache.exists()) {
          await fileCache.create();
        }
      }
    }

    return null;
  }

  static String getLaunchAtStartupTaskName() {
    return "${AppUtils.getName()} Autorun";
  }

  static Future<ReturnResultError?> setLaunchAtStartup(bool enable) async {
    if (PlatformUtils.isPC()) {
      try {
        if (enable) {
          if (Platform.isWindows) {
            bool admin = isRunAsAdmin();
            await FlutterVpnService.autoStartCreate(
                getLaunchAtStartupTaskName(), Platform.resolvedExecutable,
                processArgs: AppArgs.launchStartup, runElevated: admin);
            return null;
          }
        } else {
          await FlutterVpnService.autoStartDelete(getLaunchAtStartupTaskName());
          await launchAtStartup.disable();
        }
      } catch (err, stacktrace) {
        return ReturnResultError(err.toString());
      }
    }
    return null;
  }

  static Future<bool> getLaunchAtStartup() async {
    if (PlatformUtils.isPC()) {
      try {
        if (Platform.isWindows) {
          if (await FlutterVpnService.autoStartIsActive(
              getLaunchAtStartupTaskName())) {
            return true;
          }
        }
        return await launchAtStartup.isEnabled();
      } catch (err, stacktrace) {
        return false;
      }
    }
    return false;
  }

  static Future<ProxyOption> getSystemProxyOptions() async {
    var proxy = SettingManager.getConfig().proxy;
    //系统代理：HTTP 用独立 HTTP 端口（未启用则沿用 mixed 规则端口），
    //SOCKS 用独立 SOCKS 端口（未启用则沿用 mixed 规则端口）。
    if (Platform.isMacOS) {
      List<NetInterfacesInfo> interfaces = await NetworkUtils.getInterfaces(
          addressType: InternetAddressType.IPv4);
      if (proxy.host == SettingConfigItemProxy.hostNetwork) {
        for (var face in interfaces) {
          if (face.name.startsWith("en")) {
            return ProxyOption(face.address, proxy.httpLocalPort,
                httpPort: proxy.httpLocalPort,
                socksPort: proxy.socksLocalPort);
          }
        }
      }
    }
    return ProxyOption(localhost, proxy.httpLocalPort,
        httpPort: proxy.httpLocalPort, socksPort: proxy.socksLocalPort);
  }

  static Future<void> setDefaultOutbound() async {
    String configPath = await PathUtils.serviceCoreConfigFilePath();
    bool exists = await File(configPath).exists();
    if (exists) {
      return;
    }

    SingboxConfig config = SingboxConfig();
    config.log = SingboxConfigBuilder.log(await PathUtils.serviceLogFilePath());
    config.ntp = SingboxConfigBuilder.ntp();
    config.dns =
        SingboxConfigBuilder.dns(false, SingboxExportType.karing, null);
    config.inbounds = SingboxConfigBuilder.inbounds(
        false, false, [], SingboxExportType.karing, null);
    config.outbounds = SingboxConfigBuilder.outbounds(
        false, {}, null, null, [], null, {}, [], SingboxExportType.karing);
    //String configContent = jsonEncode(config);
    const JsonEncoder encoder = JsonEncoder.withIndent('  ');
    String configContent = encoder.convert(config);

    await File(configPath).writeAsString(configContent, flush: true);
  }

  static String getBundleId() {
    if (Platform.isIOS || Platform.isMacOS) {
      if (_useSystemExtension) {
        return "com.nebula.karing.karingServiceSE";
      }

      return AppUtils.getBundleId();
    }
    return "";
  }
}
