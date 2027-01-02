// ignore_for_file: prefer_interpolation_to_compose_strings, use_build_context_synchronously, empty_catches, unused_catch_stack

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:after_layout/after_layout.dart';
import 'package:fast_cached_network_image/fast_cached_network_image.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inapp_notifications/flutter_inapp_notifications.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/auto_update_manager.dart';
import 'package:kav2/app/modules/biz.dart';
import 'package:kav2/app/modules/board_provider_manager.dart';
import 'package:kav2/app/modules/board_provider_notice_manager.dart';
import 'package:kav2/app/modules/notice_manager.dart';
import 'package:kav2/app/modules/proxy_cluster.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/modules/zashboard.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/accessibility_utils.dart';
import 'package:kav2/app/utils/app_lifecycle_state_notify.dart';
import 'package:kav2/app/utils/app_scheme_actions.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/clash_api.dart';
import 'package:kav2/app/utils/diversion_custom_utils.dart';
import 'package:kav2/app/utils/emoji_utils.dart';
import 'package:kav2/app/utils/error_reporter_utils.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/http_utils.dart';
import 'package:kav2/app/utils/local_notifications_utils.dart';
import 'package:kav2/app/utils/local_storage.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/tsubasa_routing_utils.dart';
import 'package:kav2/app/utils/main_channel_utils.dart';
import 'package:kav2/app/utils/move_to_background_utils.dart';
import 'package:kav2/app/utils/network_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/region_flag_utils.dart';
import 'package:kav2/app/utils/routing_scheme_utils.dart';
import 'package:kav2/app/utils/singbox_config_builder.dart';
import 'package:kav2/app/utils/stacktrace_utils.dart';
import 'package:kav2/app/utils/system_scheme_utils.dart';
import 'package:kav2/app/utils/tsubasa_core_manager.dart';
import 'package:kav2/app/utils/url_launcher_utils.dart';
import 'package:kav2/app/utils/vpn_action_handler.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/add_profile_by_link_or_content_screen.dart';
import 'package:kav2/screens/appearance_theme_screen.dart';
import 'package:kav2/screens/add_profile_by_scan_qrcode_screen.dart';
import 'package:kav2/screens/brand_icon.dart';
import 'package:kav2/screens/common_dialog.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/diversion_rules_screen.dart';
import 'package:kav2/screens/group_helper.dart';
import 'package:kav2/screens/home_screen_widgets.dart';
import 'package:kav2/screens/language_settings_screen.dart';
import 'package:kav2/screens/local_image_provider.dart';
import 'package:kav2/screens/my_profiles_screen.dart';
import 'package:kav2/screens/net_check_screen.dart';
import 'package:kav2/screens/net_connections_screen.dart';
import 'package:kav2/screens/perapp_android_screen.dart';
import 'package:kav2/screens/region_settings_screen.dart';
import 'package:kav2/screens/richtext_viewer.screen.dart';
import 'package:kav2/screens/scheme_handler.dart';
import 'package:kav2/screens/settings_screen.dart';
import 'package:kav2/screens/theme_define.dart';
import 'package:kav2/screens/themes.dart';
import 'package:kav2/screens/webview_helper.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/num.dart';
import 'package:kav2/screens/widgets/sheet.dart';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';
import 'package:protocol_handler/protocol_handler.dart';
import 'package:provider/provider.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:tuple/tuple.dart';
import 'package:vpn_service/state.dart';
import 'package:vpn_service/vpn_service.dart';
import 'package:window_manager/window_manager.dart';

class HomeScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "/");
  }

  final String launchUrl; // await protocolHandler.getInitialUrl();
  const HomeScreen({super.key, required this.launchUrl});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends LasyRenderingState<HomeScreen>
    with WidgetsBindingObserver, ProtocolListener, AfterLayoutMixin {
  String? _invalidBackgroundImageUrl;

  // kav2：右侧栏宽屏默认打开，功能栏图标已取消（aa
  // 2026-12-23），靠绿色折叠开关收起/展开。
  final bool _showRightPanel = true;
  // kav2：右侧栏折叠开关与宽度（aa 2026-12-19：默认缩小、
  // 拖边线调宽记住、折叠按钮收起/展开）。
  bool _rightPanelFolded = false;
  // kav2：点展开后右侧栏完整显示（aa 2026-12-24：展开自动
  // 展示全部内容宽度，不要只露出一点）；折叠后恢复渐进显示。
  bool _rightPanelForceFull = false;
  double? _rightPanelWidth;
  final ValueNotifier<List<ConnectionIn>> _connectionsNotifier =
      ValueNotifier<List<ConnectionIn>>([]);

  // kav2：顶栏中间控件横向滚动的控制器（aa 2026-12-08：窗口窄时
  // 后面的图标要能滑动查看）。给 Scrollbar 和 SingleChildScrollView
  // 共用，滑块常显、可按住拖动。
  final ScrollController _topBarScrollController = ScrollController();

  static const String userAgreementAgreedIdKey = 'userAgreementAgreedKey';

  final FocusNode _focusNodeSwitch = FocusNode(debugLabel: "switch");

  final FocusNode _focusNodeRuntimeInfo = FocusNode(
    debugLabel: "scroll.${RunTimeInfoCard.id()}",
  );
  final FocusNode _focusNodeMemoryInfo = FocusNode(
    debugLabel: "scroll.${MemoryInfoCard.id()}",
  );
  final FocusNode _focusNodeConnectionsInfo = FocusNode(
    debugLabel: "scroll.${ConnectionsInfoCard.id()}",
  );

  final FocusNode _focusNodeOutletIpByCurrentSelectedInfo = FocusNode(
    debugLabel: "scroll.${OutletIpByCurrentSelectedInfoCard.id()}",
  );
  // final FocusNode _focusNodeOutletIpByDirectInfo =
  //    FocusNode(debugLabel: "scroll.${OutletIpByDirectInfoCard.id()}");

  final FocusNode _focusNodeTrafficTotalInfo = FocusNode(
    debugLabel: "scroll.${TrafficTotalInfoCard.id()}",
  );
  final FocusNode _focusNodeTrafficProxyInfo = FocusNode(
    debugLabel: "scroll.${TrafficProxyInfoCard.id()}",
  );
  final FocusNode _focusNodeTrafficSpeedInfo = FocusNode(
    debugLabel: "scroll.${TrafficSpeedInfoCard.id()}",
  );
  final FocusNode _focusNodeProfileSubTraffic = FocusNode(
    debugLabel: "scroll.${ProfileSubTrafficInfoCard.id()}",
  );
  final FocusNode _focusNodeOutboundMode = FocusNode(
    debugLabel: "scroll.${OutboundModeCard.id()}",
  );
  final FocusNode _focusNodeTun = FocusNode(
    debugLabel: "scroll.${TunCard.id()}",
  );
  final FocusNode _focusNodeTunRouteExclusion = FocusNode(
    debugLabel: "scroll.${TunRouteExclusionCard.id()}",
  );
  final FocusNode _focusNodeSystemProxy = FocusNode(
    debugLabel: "scroll.${SystemProxyCard.id()}",
  );
  final FocusNode _focusNodeSystemProxyBypass = FocusNode(
    debugLabel: "scroll.${SystemProxyBypassCard.id()}",
  );
  final FocusNode _focusNodeMyProfiles = FocusNode(
    debugLabel: "scroll.${MyProfilesCard.id()}",
  );
  final FocusNode _focusNodeAddProfile = FocusNode(
    debugLabel: "scroll.${AddProfileCard.id()}",
  );
  final FocusNode _focusNodePerApp = FocusNode(
    debugLabel: "scroll.${PerAppCard.id()}",
  );
  final FocusNode _focusNodeDns = FocusNode(
    debugLabel: "scroll.${DNSCard.id()}",
  );
  final FocusNode _focusNodeDiversion = FocusNode(
    debugLabel: "scroll.${DiversionCard.id()}",
  );
  final FocusNode _focusNodeDiversionRules = FocusNode(
    debugLabel: "scroll.${DiversionRulesCard.id()}",
  );
  final FocusNode _focusNodeNetCheck = FocusNode(
    debugLabel: "scroll.${NetcheckCard.id()}",
  );
  final FocusNode _focusNodeSpeedTest = FocusNode(
    debugLabel: "scroll.${SpeedTestCard.id()}",
  );
  final FocusNode _focusNodeMyLink = FocusNode(
    debugLabel: "scroll.${MyLinkCard.id()}",
  );
  final FocusNode _focusNodeAppleTv = FocusNode(
    debugLabel: "scroll.${AppleTVCard.id()}",
  );
  final FocusNode _focusNodeHtmlBoard = FocusNode(
    debugLabel: "scroll.${HtmlBoardCard.id()}",
  );
  final FocusNode _focusNodeNetshare = FocusNode(
    debugLabel: "scroll.${NetShareCard.id()}",
  );
  final FocusNode _focusNodeStatistics = FocusNode(
    debugLabel: "scroll.${StatisticsAndAnalysisCard.id()}",
  );
  final FocusNode _focusNodeBackupAndSync = FocusNode(
    debugLabel: "scroll.${BackupAndSyncCard.id()}",
  );

  final _scrollController = ScrollController();
  bool _agreementApproved = false;

  late HomeWidgetOptions _widgetOptions;

  bool _working = false;
  FlutterVpnServiceState _state = FlutterVpnServiceState.disconnected;

  // kav2：底部栏流量跑动（aa 2026-12-09：节点正常时在底部栏
  // 一行显示 proxy/direct 跑动速度，节点不正常（延迟 -1）时不显示）。
  // Clash API 只给总速度、不给 direct 速度，这里用总量差分算：
  // direct 速度 = direct 总量 1 秒增量，proxy 速度 = 总量增量 - direct
  // 增量。_updateConnections 每秒跑一次，增量就是每秒速度。
  num _prevUpTotal = -1;
  num _prevDownTotal = -1;
  num _prevUpDirect = -1;
  num _prevDownDirect = -1;
  final ValueNotifier<String> _statusTrafficNotifier =
      ValueNotifier<String>("");

  // kav2：信息栏A/B面板实时数据（aa 2027-01-02）。_updateConnections
  // 每秒更新一次真实计数并 _infoTick++，A/B 两套面板共用同一份数据，
  // 切换只是换样子、数字不重置。速度/连接数/内存为底层真计数；
  // 今日累计按每秒增量累加存设置、按天清零（见 setting_manager）。
  final ValueNotifier<int> _infoTick = ValueNotifier<int>(0);
  num _infoUpSpeed = 0;
  num _infoDownSpeed = 0;
  num _infoConnCount = 0;
  num _infoMemory = 0;
  final List<num> _infoDownHistory = [];
  final List<num> _infoUpHistory = [];
  // aa 2027-01-02: mini-chart histories for the A panel six
  // cells and B panel runtime row (same per-second real counts).
  final List<num> _infoLatencyHistory = [];
  final List<num> _infoConnHistory = [];
  final List<num> _infoMemoryHistory = [];
  void _pushInfoHistory(List<num> list, num v) {
    list.add(v);
    while (list.length > 60) {
      list.removeAt(0);
    }
  }
  final Map<String, num> _infoBlockSeen = {};
  int _infoSaveCounter = 0;

  Timer? _timerStateChecker;
  Timer? _timerConnectToCore;
  Timer? _timerCurrentUrltest;
  // kav2：定时测速定时器（manual 时不建；hourly/daily 按间隔跑）。
  Timer? _timerSpeedTest;
  CurrentServerForUrltest _currentServerForUrltest = CurrentServerForUrltest();

  ProxyConfig _currentServer = ProxyConfig();

  // kav2：表格当前显示的分组。空表示跟随当前节点所在分组；
  // 点分组胶囊后固定显示该分组，只改表格显示，不改当前节点/订阅。
  String _tableGroupId = "";

  // kav2：节点表格的 GlobalKey（顶栏/状态栏调测延迟用）。
  final _tableKey = GlobalKey<ServerTableCardState>();
  // kav2：九宫格视图开关（顶栏切换，存设置里下次还用）。
  bool _isGridView = false;

  bool _onInitAllFinished = false;
  String _initUrl = "";
  QuickActions? _quickActions;
  bool _quickActionWorking = false;
  @override
  void initState() {
    super.initState();
    _isGridView = SettingManager.getConfig().ui.serverTableGridView;

    WidgetsBinding.instance.addObserver(this);

    protocolHandler.addListener(this);
    Biz.onEventSingletonInstance = (String url) {
      Log.w("onEventSingletonInstance: $url");
      if (!mounted) {
        return;
      }
      SchemeHandler.handle(context, url);
    };
    _initUrl = widget.launchUrl;

    _widgetOptions = HomeWidgetOptions(
      runtimeInfo: HomeWidgetCard1Options(() {}, null, _focusNodeRuntimeInfo),
      memoryInfo: HomeWidgetCard1Options(() {}, null, _focusNodeMemoryInfo),
      connectionsInfo: HomeWidgetCard1Options(
        onConnectionsInfoPressed,
        onConnectionsInfoLongPress,
        _focusNodeConnectionsInfo,
      ),
      outletIpByCurrentSelectedInfo: HomeWidgetCard1Options(
        () {
          onTapOutletIp(context);
        },
        null,
        _focusNodeOutletIpByCurrentSelectedInfo,
      ),
      /*outletIpByDirectInfo: HomeWidgetCard1Options(
        () {},
        null,
        _focusNodeOutletIpByDirectInfo,
      ),*/
      trafficTotalInfo: HomeWidgetCard2Options(
        () {},
        null,
        _focusNodeTrafficTotalInfo,
      ),
      trafficProxyInfo: HomeWidgetCard2Options(
        () {},
        null,
        _focusNodeTrafficProxyInfo,
      ),
      trafficSpeedInfo: HomeWidgetCard2Options(
        () {},
        null,
        _focusNodeTrafficSpeedInfo,
      ),
      profileSubTraffic: HomeWidgetProfileSubTrafficOptions(
        _focusNodeProfileSubTraffic,
      ),
      outboundMode: HomeWidgetOutboundModeOptions(
        onOutboundModeChanged,
        _focusNodeOutboundMode,
      ),
      tun: HomeWidgetSwitchOptions(onTunChanged, () async {
        await checkAndReload("tun");
        setState(() {});
      }, _focusNodeTun),
      tunRouteExclusion: HomeWidgetSwitchOptions(
        onTunRouteExclusionChanged,
        () {},
        _focusNodeTunRouteExclusion,
      ),
      systemProxy: HomeWidgetSwitchOptions(
        (value) {},
        onSystemProxyPressed,
        _focusNodeSystemProxy,
      ),
      systemProxyBypass: HomeWidgetSwitchOptions(
        (value) {},
        () {},
        _focusNodeSystemProxyBypass,
      ),
      myProfiles: HomeWidgetCard0Options(
        onTapMyProfiles,
        null,
        _focusNodeMyProfiles,
      ),
      addProfile: HomeWidgetCard0Options(
        onTapAddProfile,
        null,
        _focusNodeAddProfile,
      ),
      perapp: HomeWidgetCard0Options(onTapPerApp, null, _focusNodePerApp),
      dns: HomeWidgetCard0Options(onTapDNS, null, _focusNodeDns),
      diversion: HomeWidgetCard0Options(
        onTapDiversion,
        null,
        _focusNodeDiversion,
      ),
      diversionRules: HomeWidgetCard0Options(
        onTapDiversionRules,
        null,
        _focusNodeDiversionRules,
      ),
      netCheck: HomeWidgetCard0Options(onTapNetCheck, null, _focusNodeNetCheck),
      speedtest: HomeWidgetCard0Options(
        onTapSpeedTest,
        null,
        _focusNodeSpeedTest,
      ),
      myLink: HomeWidgetCard0Options(onTapLink, null, _focusNodeMyLink),
      appleTv: HomeWidgetCard0Options(onTapAppleTV, null, _focusNodeAppleTv),
      htmlBoard: HomeWidgetCard0Options(
        onTapHtmlBoard,
        null,
        _focusNodeHtmlBoard,
      ),
      netshare: HomeWidgetCard0Options(onTapNetShare, null, _focusNodeNetshare),
      statistics: HomeWidgetCard0Options(
        onTapStatistics,
        null,
        _focusNodeStatistics,
      ),
      backupAndSync: HomeWidgetCard0Options(
        onTapBackupAndSync,
        null,
        _focusNodeBackupAndSync,
      ),
    );

    resetWidgetNotifier();
    _init();
    LocalNotifications.init();
  }

  @override
  FutureOr<void> afterFirstLayout(BuildContext context) async {
    await AppLifecycleStateNofity.updateState();
    Biz.initHomeFinish();

    ErrorReporterUtils.register(() {
      if (!mounted) {
        return;
      }
      final tcontext = Translations.of(context);
      DialogUtils.showAlertDialog(
        context,
        tcontext.meta.deviceNoSpace,
        showCopy: true,
        showFAQ: true,
        withVersion: true,
      );
    });

    Future.delayed(const Duration(seconds: 0), () async {
      showAgreement();
    });

    Future.delayed(const Duration(seconds: 0), () async {
      if (Platform.isMacOS) {
        await hotKeyManager.unregisterAll();
        HotKey hotKey = HotKey(
          key: PhysicalKeyboardKey.keyW,
          modifiers: [HotKeyModifier.meta],
          scope: HotKeyScope.inapp,
        );
        await hotKeyManager.register(
          hotKey,
          keyDownHandler: (hotKey) {
            windowManager.hide();
          },
        );
      }
    });
    var setting = SettingManager.getConfig();
    if (setting.ui.tvMode) {
      _focusNodeSwitch.requestFocus();
    }
  }

  void resetWidgetNotifier() {
    _widgetOptions.runtimeInfo!.notifier.value = "0:00:00";
    _widgetOptions.memoryInfo!.notifier.value = "0 B";
    _widgetOptions.connectionsInfo!.notifier.value = "";
    _widgetOptions.outletIpByCurrentSelectedInfo!.notifier.value = "";

    _widgetOptions.trafficTotalInfo!.notifier.value = "↑ 0 B";
    _widgetOptions.trafficTotalInfo!.notifier2.value = "↓ 0 B";

    _widgetOptions.trafficProxyInfo!.notifier.value = "↑ 0 B";
    _widgetOptions.trafficProxyInfo!.notifier2.value = "↓ 0 B";

    _widgetOptions.trafficSpeedInfo!.notifier.value = "↑ 0 B/s";
    _widgetOptions.trafficSpeedInfo!.notifier2.value = "↓ 0 B/s";
  }

  void showAgreement() async {
    String? agreement;
    try {
      agreement = await LocalStorage.read(userAgreementAgreedIdKey);
    } catch (e) {}

    if (agreement != null) {
      _agreementApproved = true;
      /*String? installer = await AutoUpdateManager.checkReplace();
      if (installer != null) {
        await Navigator.push(
            context,
            MaterialPageRoute(
                settings: VersionUpdateScreen.routeSettings(),
                fullscreenDialog: true,
                builder: (context) => const VersionUpdateScreen(
                      force: true,
                    )));
      }*/
      AccessibilityUtils.setAccessibilityEnabled(
        AccessibilityUtils.getAccessibilityEnabled(),
      );
      return;
    }

    AccessibilityUtils.setAccessibilityEnabled(true);
    // kav2：首次使用向导只留两步（aa 2026-12-09 定三步，第 61 点
    // aa 2026-12-11 取消第三个分流规则设置步骤：语言→国家与地区，
    // 点下一步直接到节点面板）。协议页已取消；首次使用通知是“隐私政
    // 策与法律声明”（第 38 点种、第 59 点更正恢复），不再弹协议页。
    var tcontext = Translations.of(context);
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: LanguageSettingsScreen.routeSettings(),
        fullscreenDialog: true,
        builder: (context) => LanguageSettingsScreen(
          canPop: false,
          canGoBack: false,
          nextText: () {
            var tcontext = Translations.of(context);
            return tcontext.meta.next;
          },
        ),
      ),
    );
    tcontext = Translations.of(context);

    // kav2：首次使用向导只留两步，电视模式/无障碍这一步也取消，
    // 语言之后直接进国家与地区。
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: RegionSettingsScreen.routeSettings(),
        fullscreenDialog: true,
        builder: (context) => RegionSettingsScreen(
          canPop: false,
          canGoBack: false,
          nextText: tcontext.meta.next,
        ),
      ),
    );

    var settingConfig = SettingManager.getConfig();
    var regionCode = settingConfig.regionCode.toLowerCase();

    DiversionCustomRules rules =
        (await DiversionCustomRulesPreset.getPreset(regionCode)) ??
        DiversionCustomRules();

    // kav2：第 61 点（aa 2026-12-11 19:35：首次使用向导取消第三
    // 个分流规则设置步骤）。分流规则设置页不再弹，国家与地区点下一步
    // 直接到节点面板；地区预置分流组仍在后台直接导入（跟原来点下一步
    // 一个效果），不想要预置的话去分流规则页自己改。
    await DiversionCustomRules.importRules(rules);

    LocalStorage.write(userAgreementAgreedIdKey, "true");
    _agreementApproved = true;
    setState(() {});
    // kav2：国家与地区点下一步直接到节点面板；没有节点也不再
    // 自动弹添加页，用户自己点面板上的 + 添加。
    if (Platform.isAndroid) {
      String version = await FlutterVpnService.getSystemVersion();
      int? v = int.tryParse(version);
      if (v != null && v >= 33) {
        final status = await Permission.notification.status;
        if (status != PermissionStatus.granted) {
          await Permission.notification.request();
        }
      }
    }
  }

  void checkError(String from, {bool showAlert = true}) async {
    String errorPath = await PathUtils.serviceStdErrorFilePath();
    //String? content = await FileUtils.readAndDelete(errorPath);
    String? content;
    try {
      var file = File(errorPath);
      if (await file.exists()) {
        content = await file.readAsString();
        content = content.trim();
      }
    } catch (e) {}

    if (content != null && content.isNotEmpty) {
      bool isPanic = content.contains("panic:");
      if (!isPanic) {
        await FileUtils.deletePath(errorPath);
      }
      if (!content.contains("Config expired, Please start from app") &&
          !content.contains("FromSockAddr failed on netmask")) {
        if (showAlert) {
          await DialogUtils.showAlertDialog(
            context,
            content,
            showCopy: true,
            showFAQ: true,
            withVersion: true,
          );
        }
      }
    }
  }

  void _startStateCheckTimer() {
    if (!Platform.isAndroid) {
      return;
    }
    const Duration duration = Duration(seconds: 1);
    _timerStateChecker ??= Timer.periodic(duration, (timer) async {
      if (AppLifecycleStateNofity.isPaused()) {
        return;
      }

      await _checkState();
    });
  }

  void _stopStateCheckTimer() {
    _timerStateChecker?.cancel();
    _timerStateChecker = null;
  }

  // kav2：定时测速：复用首页其它定时器同一套 Timer.periodic 写法。
  // manual（Duration.zero）不建定时器；hourly/daily 按间隔触发。
  // 触发时只复用手动测速 onTapSpeedTest() 的逻辑；仓库里没有后台测速能力，
  // 也没有测速结果存储，所以自动测速就是在满足下面条件时打开同一个可见
  // 测速页面，不做静默假测速、不编造结果记录。
  void _startSpeedTestTimer() {
    _stopSpeedTestTimer();
    Duration interval = SettingManager.getConfig().speedTestIntervalDuration;
    if (interval == Duration.zero) {
      return;
    }
    _timerSpeedTest ??= Timer.periodic(interval, (timer) async {
      if (!mounted) {
        return;
      }
      // 应用切后台时不触发。
      if (AppLifecycleStateNofity.isPaused()) {
        return;
      }
      // 用户不在首页（进了设置页/订阅页等）时不触发，不把人从当前页面拽走；
      // 测速页本身打开时首页也不是当前路由，同样不会重复触发。
      if (ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      onTapSpeedTest();
    });
  }

  void _stopSpeedTestTimer() {
    _timerSpeedTest?.cancel();
    _timerSpeedTest = null;
  }

  Future<void> _checkState() async {
    var state = await VPNService.getState();
    await _onStateChanged(state, {});
  }

  void _connectToCurrent() async {
    if (_currentServer.groupid != ServerManager.getUrltestGroupId()) {
      return;
    }
    if (AppLifecycleStateNofity.isPaused()) {
      return;
    }
    bool started = await VPNService.getStarted();
    if (!started) {
      String now = _currentServerForUrltest.now;
      int delay = _currentServerForUrltest.history.delay;
      _currentServerForUrltest.clear();
      VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
      if (_currentServerForUrltest.now != now ||
          _currentServerForUrltest.history.delay != delay) {
        setState(() {});
      }
      return;
    }
    if (_timerCurrentUrltest != null) {
      return;
    }

    _timerCurrentUrltest ??= Timer.periodic(const Duration(seconds: 1), (
      timer,
    ) async {
      bool started = await VPNService.getStarted();
      if (!started) {
        if (_currentServerForUrltest.now.isNotEmpty ||
            _currentServerForUrltest.history.delay != 0) {
          _currentServerForUrltest.clear();
          VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
          setState(() {});
        }

        return;
      }
      ReturnResult<CurrentServerForUrltest> result =
          await ClashApi.getCurrentServerForUrltest(
            ServerManager.getUrltestTagForCustom(_currentServer.tag),
            SettingManager.getConfig().proxy.controlPort,
          );
      String now = _currentServerForUrltest.now;
      int delay = _currentServerForUrltest.history.delay;
      if (result.error != null) {
        _currentServerForUrltest.clear();
        VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
      } else {
        _currentServerForUrltest = result.data!;
        VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
        ProxyConfig? proxy = ServerManager.getConfig().getByTag(
          _currentServerForUrltest.now,
        );
        // 只认比手动测更新的历史，旧历史不回填覆盖手动结果。
        if (proxy == null ||
            _currentServerForUrltest.history.time >= proxy.latencyTime) {
          _currentServer.latency = _currentServerForUrltest.history.delay > 0
              ? _currentServerForUrltest.history.delay.toString()
              : _currentServerForUrltest.history.error;
          if (proxy != null) {
            proxy.latency = _currentServer.latency;
            proxy.latencyTime = _currentServerForUrltest.history.time;
          }
        }
        if (_currentServer.groupid == ServerManager.getUrltestGroupId() &&
            _currentServer.tag == kOutboundTagUrltest) {
          if (ServerManager.getUse().selectDefault !=
              _currentServerForUrltest.now) {
            ServerManager.getUse().selectDefault = _currentServerForUrltest.now;
            ServerManager.saveUse();
          }
        }
      }
      if (_currentServerForUrltest.now != now ||
          _currentServerForUrltest.history.delay != delay) {
        if (_currentServerForUrltest.now != now) {
          _updateWanIP();
        }
        setState(() {});
      }
    });
  }

  void _disconnectToCurrent() {
    //Log.w("_disconnectToCurrent");
    if (_state != FlutterVpnServiceState.connected) {
      _currentServerForUrltest.clear();
      VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
    }

    _timerCurrentUrltest?.cancel();
    _timerCurrentUrltest = null;
  }

  Future<void> _updateConnections() async {
    String connections = await FlutterVpnService.clashiApiConnections(true);
    // kav2 (aa 2026-12-27): a failed snapshot returns '' and
    // used to be parsed as all-zero totals, flashing proxy 0 B/s
    // and resetting the diff baseline while traffic flowed.
    // Keep the last real display instead.
    if (connections.isEmpty) {
      return;
    }
    Connections con = Connections();
    try {
      var obj = jsonDecode(connections);
      con.fromJson(obj, true);
    } catch (err) {}
    // kav2: tsubasa 原生 TUN 流量不经 sing-box，底部/右侧改读
    // 虚拟网卡计数（aa 2026-12-26）。
    if (TsubasaCoreManager.isRunning) {
      final counters = await TsubasaCoreManager.trafficCounters();
      if (counters != null) {
        final (up, down, nicName) = counters;
        con.uploadTotal = up;
        con.downloadTotal = down;
        con.uploadTotalDirect = 0;
        con.downloadTotalDirect = 0;
        con.connectionsInCount = 1;
        final item = ConnectionIn()
          ..id = "tsubasa-tunnel"
          ..upload = up
          ..download = down
          ..rule = "tsubasa规则"
          ..chains = ["tsubasa"];
        item.metadata.host = "tsubasa 隧道";
        item.metadata.destinationPort = "";
        item.metadata.processPath = nicName;
        item.metadata.protocol = "tun";
        con.connectionsIn = [item];
      }
    } else if (_currentServer.type == "tsubasa" &&
        _state == FlutterVpnServiceState.connected &&
        !Biz.isTestOnlyServiceStart &&
        TsubasaCoreManager.lastExitInfo.isNotEmpty) {
      // kav2 (aa 2026-12-27): service green but native tunnel
      // dead used to show a bare "暂无连接" with no reason. Show
      // why the tunnel exited so a screenshot is diagnostic.
      final item = ConnectionIn()
        ..id = "tsubasa-tunnel-dead"
        ..rule = "tsubasa 隧道未运行"
        ..rulePayload = TsubasaCoreManager.lastExitInfo
        ..chains = ["tsubasa"];
      item.metadata.host = "tsubasa 隧道未运行";
      item.metadata.destinationPort = "";
      item.metadata.protocol = "tun";
      // 提示项追加不替换，国内直连的真实连接不消失。
      con.connectionsIn = [item, ...con.connectionsIn];
    }
    _connectionsNotifier.value = con.connectionsIn;
    if (con.startTime != null) {
      final startDurationNotify = DateTime.now()
          .difference(con.startTime!)
          .toString()
          .split(".")[0];

      _widgetOptions.runtimeInfo!.notifier.value = startDurationNotify;
    }
    _widgetOptions.trafficTotalInfo!.notifier.value =
        "↑ " + ProxyConfUtils.convertTrafficToStringDouble(con.uploadTotal);

    _widgetOptions.trafficTotalInfo!.notifier2.value =
        "↓ " + ProxyConfUtils.convertTrafficToStringDouble(con.downloadTotal);

    _widgetOptions.trafficProxyInfo!.notifier.value =
        "↑ " +
        ProxyConfUtils.convertTrafficToStringDouble(
          con.uploadTotal - con.uploadTotalDirect,
        );

    _widgetOptions.trafficProxyInfo!.notifier2.value =
        "↓ " +
        ProxyConfUtils.convertTrafficToStringDouble(
          con.downloadTotal - con.downloadTotalDirect,
        );

    _widgetOptions.trafficSpeedInfo!.notifier.value =
        "↑ " +
        ProxyConfUtils.convertTrafficToStringDouble(con.uploadSpeed) +
        "/s";

    _widgetOptions.trafficSpeedInfo!.notifier2.value =
        "↓ " +
        ProxyConfUtils.convertTrafficToStringDouble(con.downloadSpeed) +
        "/s";

    // kav2：底部栏一行流量跑动（aa 2026-12-09）。用总量 1 秒
    // 差分算 proxy/direct 速度：direct 增量就是 direct 速度，
    // proxy 增量 = 总量增量 - direct 增量。第一次没上轮总量时不算，
    // 只记下本轮总量、等下一秒再算。负数（服务重启总量回落）按 0 算。
    if (_prevUpTotal >= 0 &&
        _prevDownTotal >= 0 &&
        _prevUpDirect >= 0 &&
        _prevDownDirect >= 0) {
      final directUp = (con.uploadTotalDirect - _prevUpDirect).clamp(0, 1 << 62);
      final directDown =
          (con.downloadTotalDirect - _prevDownDirect).clamp(0, 1 << 62);
      final totalUp = (con.uploadTotal - _prevUpTotal).clamp(0, 1 << 62);
      final totalDown = (con.downloadTotal - _prevDownTotal).clamp(0, 1 << 62);
      final proxyUp = (totalUp - directUp).clamp(0, 1 << 62);
      final proxyDown = (totalDown - directDown).clamp(0, 1 << 62);
      _statusTrafficNotifier.value =
          "proxy ↑${ProxyConfUtils.convertTrafficToStringDouble(proxyUp)}/s "
          // kav2: only proxy traffic shown (aa 2026-12-13).
          "↓${ProxyConfUtils.convertTrafficToStringDouble(proxyDown)}/s";
    }
    // kav2：信息栏A/B面板今日累计（aa 2027-01-02）。用与底部栏同一份
    // 每秒增量累加：今日上/下行、走节点（总量-直连）、直连；拦截量
    // 底层无总量，按连接 chains 含 block/reject 的连接字节增量累加。
    // 按天清零；每 10 秒存一次盘，避免每秒写设置文件。
    final uiCfg = SettingManager.getConfig().ui;
    final today = DateTime.now().toString().substring(0, 10);
    if (uiCfg.infoTrafficDate != today) {
      uiCfg.infoTrafficDate = today;
      uiCfg.infoTodayUp = 0;
      uiCfg.infoTodayDown = 0;
      uiCfg.infoTodayProxy = 0;
      uiCfg.infoTodayDirect = 0;
      uiCfg.infoTodayBlock = 0;
      _infoBlockSeen.clear();
    }
    if (_prevUpTotal >= 0 &&
        _prevDownTotal >= 0 &&
        _prevUpDirect >= 0 &&
        _prevDownDirect >= 0) {
      final dUp = (con.uploadTotal - _prevUpTotal).clamp(0, 1 << 62);
      final dDown = (con.downloadTotal - _prevDownTotal).clamp(0, 1 << 62);
      final dDirect =
          ((con.uploadTotalDirect - _prevUpDirect).clamp(0, 1 << 62)) +
              ((con.downloadTotalDirect - _prevDownDirect).clamp(0, 1 << 62));
      uiCfg.infoTodayUp += dUp.toInt();
      uiCfg.infoTodayDown += dDown.toInt();
      uiCfg.infoTodayDirect += dDirect.toInt();
      uiCfg.infoTodayProxy +=
          ((dUp + dDown - dDirect).clamp(0, 1 << 62)).toInt();
      final aliveBlock = <String>{};
      for (final c in con.connectionsIn) {
        final blocked = c.chains.any((e) {
          final s = e.toLowerCase();
          return s.contains("block") || s.contains("reject");
        });
        if (!blocked || c.id.isEmpty) {
          continue;
        }
        aliveBlock.add(c.id);
        final bytes = c.upload + c.download;
        final prev = _infoBlockSeen[c.id];
        if (prev != null && bytes > prev) {
          uiCfg.infoTodayBlock += (bytes - prev).toInt();
        }
        _infoBlockSeen[c.id] = bytes;
      }
      _infoBlockSeen.removeWhere((id, _) => !aliveBlock.contains(id));
      if (++_infoSaveCounter >= 10) {
        _infoSaveCounter = 0;
        SettingManager.setDirty(true);
        SettingManager.save();
      }
    }
    _prevUpTotal = con.uploadTotal;
    _prevDownTotal = con.downloadTotal;
    _prevUpDirect = con.uploadTotalDirect;
    _prevDownDirect = con.downloadTotalDirect;

    // kav2：信息栏A/B面板每秒真计数与近 60 秒速度历史（aa 2027-01-02）。
    _infoUpSpeed = con.uploadSpeed;
    _infoDownSpeed = con.downloadSpeed;
    _infoConnCount = con.connectionsInCount;
    _infoMemory = con.memory;
    _pushInfoHistory(_infoDownHistory, con.downloadSpeed);
    _pushInfoHistory(_infoUpHistory, con.uploadSpeed);
    _pushInfoHistory(
        _infoLatencyHistory, num.tryParse(_currentServer.latency) ?? 0);
    _pushInfoHistory(_infoConnHistory, con.connectionsInCount);
    _pushInfoHistory(_infoMemoryHistory, con.memory);
    _infoTick.value++;

    if (SettingManager.getConfig().dev.devMode) {
      _widgetOptions.memoryInfo!.notifier.value =
          "${ProxyConfUtils.convertTrafficToStringDouble(con.memory)}/${ProxyConfUtils.convertTrafficToStringDouble(con.memoryTotal)}/${con.goroutines}";
      _widgetOptions.connectionsInfo!.notifier.value =
          "${con.connectionsInCount}/${con.connectionsOutCount}";
    } else {
      _widgetOptions.memoryInfo!.notifier.value =
          ProxyConfUtils.convertTrafficToStringDouble(con.memory);
      _widgetOptions.connectionsInfo!.notifier.value = con.connectionsInCount
          .toString();
    }
  }

  Future<void> _connectToService() async {
    bool started = await VPNService.getStarted();
    if (!started) {
      return;
    }
    if (AppLifecycleStateNofity.isPaused()) {
      return;
    }
    await _updateConnections();
    const Duration duration = Duration(seconds: 1);
    _timerConnectToCore ??= Timer.periodic(duration, (timer) async {
      if (AppLifecycleStateNofity.isPaused()) {
        return;
      }
      await _updateConnections();
      _updateNetStateLocalNotifications();
    });

    _updateWanIP();
    _updateDirectWanIP();
  }

  Future<void> _disconnectToService() async {
    _removeNetStateLocalNotifications();
    //Log.w("_disconnectToService");
    _timerConnectToCore?.cancel();
    _timerConnectToCore = null;
    // kav2：断开后清掉流量差分基线和底部栏流量文字（aa 2026-12-09：
    // 下次连上重新算，不拿旧总量算出离谱速度；断开时底部栏也不留旧流量）。
    _prevUpTotal = -1;
    _prevDownTotal = -1;
    _prevUpDirect = -1;
    _prevDownDirect = -1;
    _statusTrafficNotifier.value = "";
    // kav2：信息栏A/B面板断开后速度落 0、波浪变平、连接数清零，
    // 今日累计保留（aa 2027-01-02）；顺手把今日累计存盘。
    _infoUpSpeed = 0;
    _infoDownSpeed = 0;
    _infoConnCount = 0;
    _pushInfoHistory(_infoDownHistory, 0);
    _pushInfoHistory(_infoUpHistory, 0);
    _pushInfoHistory(_infoConnHistory, 0);
    _infoBlockSeen.clear();
    _infoTick.value++;
    SettingManager.setDirty(true);
    SettingManager.save();
    resetWidgetNotifier();
  }

  void _updateVpnStateLocalNotifications(String state) {
    /*LocalNotifications.notifiy(
        kLocalNotificationsIdVpnStateId,
        kLocalNotificationsIdVpnState,
        AppUtils.getName(),
        state,
        "",
        () => null);*/
  }
  void _updateWanIP() async {
    var setting = SettingManager.getConfig();
    if (!setting.uiScreen.widgets.contains(
      OutletIpByCurrentSelectedInfoCard.id(),
    )) {
      return;
    }
    bool started = await VPNService.getStarted();
    if (!started) {
      return;
    }

    final iplocal = await NetworkUtils.getOutletIp(
      setting.proxy.mixedForwardPort,
    );

    _widgetOptions.outletIpByCurrentSelectedInfo!.notifier.value =
        iplocal.item1 != null
        ? "${EmojiUtils.countryCodeToEmoji(iplocal.item1!.countryCode)} ${iplocal.item1!.ip}"
        : "";
  }

  void _updateDirectWanIP() async {
    bool started = await VPNService.getStarted();
    if (!started) {
      return;
    }
    var setting = SettingManager.getConfig();

    var now = DateTime.now();
    var last = DateTime.tryParse(setting.dns.clientSubnetLatestUpdate);
    if (setting.dns.clientSubnet.isNotEmpty) {
      if (last != null) {
        Duration dur = now.difference(last);
        if (dur < const Duration(hours: 1)) {
          return;
        }
      }
    }
    setting.dns.clientSubnetLatestUpdate = now.toString();
    final result = await HttpUtils.httpGetRequest(
      "https://checkip.amazonaws.com/",
      setting.proxy.mixedDirectPort,
      null,
      const Duration(seconds: 3),
      null,
      null,
    );

    if (result.error != null) {
      return;
    }
    String ip = result.data!.trim();
    if (NetworkUtils.isIpv4(ip) || NetworkUtils.isIpv6(ip)) {
      if (setting.dns.clientSubnet != ip) {
        setting.dns.clientSubnet = ip;
        SettingManager.save();
      }
    }
    //_widgetOptions.outletIpByDirectInfo!.notifier.value = ip;
  }

  void _updateNetStateLocalNotifications() {
    /*final tcontext = Translations.of(context);
    String title =
        "${tcontext.netSpeed} ↑ $_trafficUpSpeedNotify ↓ $_trafficDownSpeedNotify";

    String content =
        "${tcontext.HomeScreen.trafficProxy} ↑ $_trafficUpTotalProxyNotify ↓ $_trafficDownTotalProxyNotify \n";
    content +=
        "${tcontext.HomeScreen.trafficTotal} ↑ $_trafficUpTotalNotify ↓ $_trafficDownTotalNotify\n";
    LocalNotifications.notifiy(kLocalNotificationsIdNetStateId,
        kLocalNotificationsIdNetState, title, content, "", () => null);*/
  }

  void _removeNetStateLocalNotifications() {
    //LocalNotifications.remove(kLocalNotificationsIdNetStateId);
  }

  void _init() async {
    Biz.onEventInitAllFinish.add(() async {
      if (Platform.isAndroid) {
        if (SettingManager.getConfig().ui.excludeFromRecent) {
          FlutterVpnService.setExcludeFromRecents(true);
        }
      }
      await _onInitAllFinish();
    });
  }

  void initQuickAction() async {
    if (!Platform.isIOS && !Platform.isAndroid) {
      return;
    }
    String connect = AppSchemeActions.connectAction();
    String disconnect = AppSchemeActions.disconnectAction();
    try {
      _quickActions ??= QuickActions();
      await _quickActions!.initialize((String shortcutType) async {
        if (_quickActionWorking) {
          return;
        }
        _quickActionWorking = true;
        var state = await VPNService.getState();
        if (shortcutType == connect) {
          if (state != FlutterVpnServiceState.invalid &&
              state != FlutterVpnServiceState.disconnected) {
            MoveToBackgroundUtils.moveToBackground(
              duration: const Duration(milliseconds: 300),
            );
            _quickActionWorking = false;
            return;
          }

          ReturnResultError? err = await start("quickAction");
          if (err == null) {
            MoveToBackgroundUtils.moveToBackground(
              duration: const Duration(milliseconds: 300),
            );
          }
        } else if (shortcutType == disconnect) {
          if (state == FlutterVpnServiceState.connected) {
            await stop();
          }
          MoveToBackgroundUtils.moveToBackground(
            duration: const Duration(milliseconds: 300),
          );
        }
        _quickActionWorking = false;
      });

      await _quickActions!.setShortcutItems(<ShortcutItem>[
        ShortcutItem(type: connect, localizedTitle: 'ON', icon: 'ic_launcher'),
        ShortcutItem(
          type: disconnect,
          localizedTitle: 'OFF',
          icon: 'ic_launcher',
        ),
      ]);
    } catch (err, stacktrace) {
      Log.w("initQuickAction exception ${err.toString()}");
    }
  }

  Future<void> _onInitAllFinish() async {
    NoticeManager.onEventCheck.add(() {
      setState(() {});
    });
    BoardProviderNoticeManager.onEventCheck.add(() {
      setState(() {});
    });
    AutoUpdateManager.onEventCheck.add(() {
      setState(() {});
    });
    DialogUtils.faqCallback = (BuildContext context, String text) async {
      CommonDialog.loadFAQByError(context, text, true);
    };

    //checkError("_onInitAllFinish", showAlert: false);

    if (_currentServer.tag.isEmpty) {
      ProxyConfig? config = ServerManager.getMostRecent();
      if (config != null) {
        _currentServer = config;
        if (_currentServer.groupid != ServerManager.getUrltestGroupId()) {
          ProxyConfig? server;
          if (_currentServer.tag.isNotEmpty) {
            if (_currentServer.groupid.isNotEmpty) {
              server = ServerManager.getConfig().getByGroupIdAndTag(
                _currentServer.groupid,
                _currentServer.tag,
              );
            }
            server ??= ServerManager.getConfig().getByTag(_currentServer.tag);
          }
          if (server != null) {
            _currentServer = server;
          }
        } else {
          _currentServer.latency = "";
        }
        VPNService.setCurrent(_currentServer);
        _currentServerForUrltest.clear();
        VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
      } else {
        _currentServer = ServerManager.getUrltest();
        VPNService.setCurrent(_currentServer);
        _currentServerForUrltest.clear();
        VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
        ServerManager.addRecent(_currentServer);
        ServerManager.saveUse();
      }
    }

    Biz.onEventRequestStartVPN = _onRequestStartVPN;

    VPNService.onEventStateChanged.add(_onStateChanged);
    ServerManager.onEventAddConfig(hashCode, _onEventAddConfig);
    ServerManager.onEventUpdateConfig(hashCode, _onEventUpdateConfig);
    ServerManager.onEventLatencyUpdate(hashCode, _onEventLatencyUpdate);
    ServerManager.onEventRemoveConfig(hashCode, _onEventRemoveConfig);
    ServerManager.onEventEnableConfig(hashCode, _onEventEnableConfig);
    ServerManager.onEventRemoteTrafficReload(
      hashCode,
      (String groupid) {
        setState(() {});
      },
      (String groupid) {
        setState(() {});
      },
    );
    ServerManager.onEventReloadFromZip(hashCode, _onEventReloadFromZip);
    ServerManager.onEventTestLatency(hashCode, _onEventTestLatency);
    AppLifecycleStateNofity.onStateResumed(hashCode, _onStateResumed);
    AppLifecycleStateNofity.onStatePaused(hashCode, _onStatePaused);

    if (Platform.isWindows || Platform.isLinux) {
      // kav2：第 67 点：一键导入链接三个选项默认都打开；启动时自动注册
      // kav2/clash/sing-box 三个协议（原来只自动注册 kav2，另外两个要
      // 手动开开关才注册；开关本身读的是系统注册表状态，注册了就显示开）。
      for (final scheme in [
        SystemSchemeUtils.getKav2Scheme(),
        SystemSchemeUtils.getClashScheme(),
        SystemSchemeUtils.getSingboxScheme(),
      ]) {
        final registerErr = await SystemSchemeUtils.register(scheme);
        if (registerErr != null) {
          Log.w("register $scheme scheme failed: $registerErr");
        }
      }
    }

    VpnActionHandler.vpnConnect = _vpnConnect;
    VpnActionHandler.vpnDisconnect = _vpnDisconnect;
    VpnActionHandler.vpnReconnect = _vpnReconnect;
    initQuickAction();
    _onInitAllFinished = true;

    setState(() {});
    if (!AppLifecycleStateNofity.isPaused()) {
      _onStateResumed();
    }
    bool noConfig = ServerManager.getConfig().getServersCount(true) == 0;
    if (noConfig) {
      bool started = await VPNService.getStarted();

      if (!started) {
        bool hasBackup = await _hasAutoBackup();
        if (hasBackup) {
          var tcontext = Translations.of(context);
          await DialogUtils.showAlertDialog(
            context,
            tcontext.meta.noProfileGotAutoBackup,
            showCopy: false,
            showFAQ: true,
            withVersion: true,
          );
        }
      }
    }
    // kav2 (aa 2026-12-26): opening KAV2 must not take over
    // traffic from other proxy apps; no auto-connect on launch
    // even if autoConnectAfterLaunch was saved on. Only the user
    // starting a node captures traffic.
    if (Platform.isAndroid) {
      String? command = await MainChannel.call("getCommand", {});
      if (command == "connect") {
        ReturnResultError? err = await start("launch");
        if (err == null) {
          MoveToBackgroundUtils.moveToBackground(
            duration: const Duration(milliseconds: 300),
          );
        }
      } else if (command == "disconnect") {
        await stop();
        MoveToBackgroundUtils.moveToBackground(
          duration: const Duration(milliseconds: 300),
        );
      } else if (command == "reconnect") {
        await stop();
        ReturnResultError? err = await start("launch");
        if (err == null) {
          MoveToBackgroundUtils.moveToBackground(
            duration: const Duration(milliseconds: 300),
          );
        }
      }
    }
    if (_initUrl.isNotEmpty) {
      await SchemeHandler.handle(context, _initUrl);
      _initUrl = "";
    }

    setState(() {});
  }

  Future<void> _vpnConnect(String from, bool background) async {
    Future.delayed(const Duration(seconds: 0), () async {
      ReturnResultError? error = await start(from);
      if (error == null) {
        if (background) {
          MoveToBackgroundUtils.moveToBackground(
            duration: const Duration(milliseconds: 300),
          );
        }
      }
    });
  }

  Future<void> _vpnDisconnect(String from, bool background) async {
    Future.delayed(const Duration(seconds: 0), () async {
      await stop();
      if (background) {
        MoveToBackgroundUtils.moveToBackground(
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  Future<void> _vpnReconnect(String from, bool background) async {
    Future.delayed(const Duration(seconds: 0), () async {
      await stop();
      ReturnResultError? error = await start(from);
      if (error == null) {
        if (background) {
          MoveToBackgroundUtils.moveToBackground(
            duration: const Duration(milliseconds: 300),
          );
        }
      }
    });
  }

  Future<ReturnResultError?> _onRequestStartVPN(String from) async {
    if (ServerManager.getUpdateDirty()) {
      ServerManager.setDirty(true);
    }
    if (_state == FlutterVpnServiceState.connected) {
      return await checkAndReload(from, disableShowAlertDialog: true);
    }
    if (_state == FlutterVpnServiceState.disconnected) {
      // Background/test starts must not flip the proxy switch.
      return await start(from,
          disableShowAlertDialog: true, syncProxy: false);
    }
    return null;
  }

  Future<void> _onStateChanged(
    FlutterVpnServiceState state,
    Map<String, String> params,
  ) async {
    if (_state == state) {
      return;
    }
    //print("_onStateChanged $_state->$state");

    _state = state;
    if (state == FlutterVpnServiceState.disconnected) {
      _disconnectToCurrent();
      _disconnectToService();
      Biz.vpnStateChanged(false);
      _updateVpnStateLocalNotifications("stop");
      //checkError("onStateChanged");
    } else if (state == FlutterVpnServiceState.connecting) {
    } else if (state == FlutterVpnServiceState.connected) {
      if (!AppLifecycleStateNofity.isPaused()) {
        _connectToCurrent();
        _connectToService();
      }

      Biz.vpnStateChanged(true);
      _updateVpnStateLocalNotifications("start");
    } else if (state == FlutterVpnServiceState.reasserting) {
      _disconnectToCurrent();
      _disconnectToService();
      _updateVpnStateLocalNotifications("restart");
    } else if (state == FlutterVpnServiceState.disconnecting) {
      _stopStateCheckTimer();
    } else {
      _disconnectToCurrent();
      _disconnectToService();
      Biz.vpnStateChanged(false);
      _stopStateCheckTimer();
    }

    setState(() {});

    if (Platform.isWindows && params.isNotEmpty) {
      Log.w("VPNService process exit :${params.toString()}");
    }
  }

  Future<void> _onEventAddConfig(ServerConfigGroupItem item) async {
    if (_currentServer.groupid.isEmpty) {
      _currentServer = ServerManager.getUrltest();
      VPNService.setCurrent(_currentServer);

      ServerManager.addRecent(_currentServer);
      ServerManager.saveUse();
    }
    var settingConfig = SettingManager.getConfig();
    if (settingConfig.autoBackup.enable && settingConfig.autoBackup.addProfile) {
      _autoBackup();
    }
  }

  Future<void> _onEventUpdateConfig(List<ServerConfigGroupItem> groups) async {
    bool reload = false;
    for (var group in groups) {
      if (group.enable && group.reloadAfterProfileUpdate) {
        reload = true;
        break;
      }
    }
    if (!reload) {
      setState(() {});
      return;
    }

    await setServerAndReload(
      "onEventUpdateConfig",
      reason: t.meta.appNotifyWithReason(
        p: t.meta.reconnect,
        p1: t.reloadReason.profileUpdate,
      ),
    );
  }

  Future<void> _onEventLatencyUpdate(Set<ServerConfigGroupItem> groups) async {
    bool reload = false;
    for (var group in groups) {
      if (group.enable && group.testLatencyAutoRemove) {
        reload = true;
        break;
      }
    }
    if (!reload) {
      setState(() {});
      return;
    }

    await setServerAndReload(
      "onEventLatencyUpdate",
      reason: t.meta.appNotifyWithReason(
        p: t.meta.reconnect,
        p1: t.reloadReason.latencyTest,
      ),
    );
  }

  Future<void> _onEventRemoveConfig(
    String groupid,
    bool enable,
    bool hasDeviersionGroup,
  ) async {
    bool noConfig = ServerManager.getConfig().getServersCount(false) == 0;
    var settingConfig = SettingManager.getConfig();
    if (settingConfig.autoBackup.enable &&
        settingConfig.autoBackup.removeProfile &&
        !noConfig) {
      _autoBackup();
    }
    /*if (!enable) {
      return;
    }
    bool noConfig = ServerManager.getConfig().getServersCount(false) == 0;
    if (noConfig) {
      _currentServer = ProxyConfig();
      VPNService.setCurrent(_currentServer);

      await stop();

      return;
    }
    if (groupid == _currentServer.groupid) {
      _currentServer = ServerManager.getUrltest();
      VPNService.setCurrent(_currentServer);

      ServerManager.addRecent(_currentServer);
      ServerManager.saveUse();
    }
    await setServerAndReload("onEventRemoveConfig");*/
  }

  Future<void> _onEventEnableConfig(String groupid, bool enable) async {
    /*bool noConfig = ServerManager.getConfig().getServersCount(false) == 0;
    if (noConfig) {
      _currentServer = ProxyConfig();
      VPNService.setCurrent(_currentServer);

      await stop();

      return;
    }
    if (!enable) {
      return;
    }
    if (groupid == _currentServer.groupid) {
      _currentServer = ServerManager.getUrltest();
      VPNService.setCurrent(_currentServer);

      ServerManager.addRecent(_currentServer);
      ServerManager.saveUse();
    }
    await setServerAndReload("onEventEnableConfig");*/
  }

  Future<void> _onEventReloadFromZip() async {
    ProxyConfig? config = ServerManager.getMostRecent();
    if (config != null) {
      _currentServer = config;
      if (_currentServer.groupid != ServerManager.getUrltestGroupId()) {
        ProxyConfig? server;
        if (_currentServer.tag.isNotEmpty) {
          if (_currentServer.groupid.isNotEmpty) {
            server = ServerManager.getConfig().getByGroupIdAndTag(
              _currentServer.groupid,
              _currentServer.tag,
            );
          }
          server ??= ServerManager.getConfig().getByTag(_currentServer.tag);
        }

        if (server != null) {
          _currentServer = server;
        }
      }

      VPNService.setCurrent(_currentServer);
    } else {
      _currentServer = ServerManager.getUrltest();
      VPNService.setCurrent(_currentServer);

      ServerManager.addRecent(_currentServer);
      ServerManager.saveUse();
    }

    setState(() {});
  }

  Future<void> _onEventTestLatency(
    String groupid,
    String tag,
    bool start,
    bool finish,
  ) async {
    if (!mounted) {
      return;
    }

    if ((groupid == _currentServer.groupid && tag == _currentServer.tag) ||
        (tag == _currentServerForUrltest.now)) {
      ServerConfigGroupItem? item = ServerManager.getByGroupId(groupid);
      if (item != null) {
        ProxyConfig? ppc = item.getByTag(tag);
        if (ppc != null) {
          _currentServer.latency = ppc.latency;
          setState(() {});
        }
      }
    }
    if (finish) {
      if (ServerManager.getUrltestGroupId() == _currentServer.groupid) {
        if (SettingManager.getConfig()
            .autoSelect
            .updateCurrentServerAfterManualUrltest) {
          await ClashApi.updateUrltestCheck(
            SettingManager.getConfig().proxy.controlPort,
          );
          ReturnResult<CurrentServerForUrltest> result =
              await ClashApi.getCurrentServerForUrltest(
                ServerManager.getUrltestTagForCustom(_currentServer.tag),
                SettingManager.getConfig().proxy.controlPort,
              );

          if (result.error != null) {
            _currentServerForUrltest.clear();
            VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
          } else {
            _currentServerForUrltest = result.data!;
            VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
            ProxyConfig? proxy = ServerManager.getConfig().getByTag(
              _currentServerForUrltest.now,
            );
            if (proxy == null ||
                _currentServerForUrltest.history.time >= proxy.latencyTime) {
              _currentServer.latency =
                  _currentServerForUrltest.history.delay > 0
                  ? _currentServerForUrltest.history.delay.toString()
                  : _currentServerForUrltest.history.error;
              if (proxy != null) {
                proxy.latency = _currentServer.latency;
                proxy.latencyTime = _currentServerForUrltest.history.time;
              }
            }
            if (_currentServer.groupid == ServerManager.getUrltestGroupId() &&
                _currentServer.tag == kOutboundTagUrltest) {
              if (ServerManager.getUse().selectDefault !=
                  _currentServerForUrltest.now) {
                ServerManager.getUse().selectDefault =
                    _currentServerForUrltest.now;
                ServerManager.saveUse();
              }
            }
          }
        }
      }
    }
  }

  Future<void> _onStateResumed() async {
    _checkState();

    _startStateCheckTimer();
    _startSpeedTestTimer();

    _connectToCurrent();
    _connectToService();

    // kav2：打开/切回软件不再自动弹通知条（用户要求取消；未读通知
    // 仍在设置齿轮上打红点，点通知看下一条的逻辑也不动）。
    var setting = SettingManager.getConfig();
    if (setting.ui.tvMode) {
      _focusNodeSwitch.requestFocus();
    }
  }

  Future<void> _onStatePaused() async {
    _stopStateCheckTimer();
    _stopSpeedTestTimer();

    _disconnectToCurrent();
    _disconnectToService();
  }

  Future<bool> _hasAutoBackup() async {
    String dir = await PathUtils.backupDir();
    var files = FileUtils.recursionFile(dir, extensionFilter: {".zip"});
    return files.isNotEmpty;
  }

  Future<void> _autoBackup() async {
    var now = DateTime.now();
    String dir = await PathUtils.backupDir();
    String fileName =
        "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.zip";
    String filePath = path.join(dir, fileName);
    final err = await ServerManager.backupToZip(context, filePath);
    if (err != null) {
      Log.w("autoBackup failed: ${err.toString()}");
    }

    var files = FileUtils.recursionFile(dir, extensionFilter: {".zip"});
    // kav2：按天保留（默认 30 天），删掉超过保留天数的旧备份。
    final retentionDays = SettingManager.getConfig().autoBackup.retentionDays;
    final cutoff = now.subtract(Duration(days: retentionDays));
    for (var file in files) {
      if (file == filePath) {
        continue;
      }
      try {
        final modified = await File(file).lastModified();
        if (modified.isBefore(cutoff)) {
          await FileUtils.deletePath(file);
        }
      } catch (_) {}
    }
  }

  Future<Tuple2<ReturnResultError?, int?>> setServer() async {
    final tcontext = Translations.of(context);
    String savePath = await PathUtils.serviceCoreConfigFilePath();
    VPNServiceSetServerOptions options = VPNServiceSetServerOptions();
    options.disabledServerError = tcontext.HomeScreen.disabledServer(p: _currentServer.tag);
    options.invalidServerError = tcontext.HomeScreen.invalidServer(p: _currentServer.tag);
    options.expiredServerError = tcontext.HomeScreen.expiredServer;
    ReturnResultError? resultError;
    if (_currentServer.groupid.isEmpty) {
      _currentServer = ServerManager.getUrltest();
    }
    try {
      resultError = await VPNService.setServer(
        _currentServer,
        options,
        SingboxExportType.karing,
        null,
        "",
        savePath,
      );
    } catch (err, stacktrace) {
      resultError = ReturnResultError(
        "${err.toString()}\n\n${StackTraceUtils.trim(stacktrace, null)}",
      );
      Log.w(
        "setServer exception: ${err.toString()}\n\n${StackTraceUtils.trim(stacktrace, null)}",
      );
    }

    if (resultError != null) {
      return Tuple2(resultError, options.allOutboundsTags.length);
    }
    if (PlatformUtils.isMobile()) {
      int maxCount = Platform.isIOS ? 3000 : 12000;
      if (options.allOutboundsTags.length > maxCount) {
        String description = Platform.isIOS
            ? tcontext.HomeScreen.tooMuchServers(
                p: options.allOutboundsTags.length,
                p1: maxCount,
              )
            : tcontext.HomeScreen.tooMuchServers2(
                p: options.allOutboundsTags.length,
                p1: maxCount,
              );
        _showNotifyWarningContent(description, ignorePaused: true);
      }
    }

    return Tuple2(null, options.allOutboundsTags.length);
  }

  Future<bool> startVPN() async {
    return await Biz.startOrRestartIfDirtyVPN(context, "HomeScreen");
  }

  Future<ReturnResultError?> setServerAndReload(
    String from, {
    bool disableShowAlertDialog = false,
    String reason = "",
  }) async {
    if (_state != FlutterVpnServiceState.connected) {
      return null;
    }

    SettingManager.setDirty(false);
    ServerManager.setDirty(false);
    ServerManager.setUpdateDirty(false);

    await ProxyCluster.stop();
    _disconnectToCurrent();
    _disconnectToService();
    _currentServerForUrltest.clear();
    VPNService.setCurrentServerForUrltest(_currentServerForUrltest);

    setState(() {});
    if (Platform.isAndroid && !Biz.isTestOnlyServiceStart) {
      // Reload (TUN toggle / mode switch / node switch) must keep the
      // Android capture: TUN off proxy-only capture on, TUN on only
      // for global. Sync before setServer generates the config.
      SettingManager.getConfig().tun.appendHttpProxy =
          !SettingManager.getConfig().tun.enable ||
          SettingManager.getConfig().proxyMode ==
              SettingConfig.proxyModeGlobal;
    }
    // kav2 (aa 2026-12-19): switch without dropping the
    // network. Single core + fixed ports/TUN cannot pre-start a
    // second core in parallel, so back up the running config
    // before generating the new one; if the switch fails, restore
    // the old config and restart the old node automatically
    // instead of leaving the user disconnected.
    String? backupConfig;
    try {
      final coreConfigPath = await PathUtils.serviceCoreConfigFilePath();
      final coreConfigFile = File(coreConfigPath);
      if (await coreConfigFile.exists()) {
        backupConfig = await coreConfigFile.readAsString();
      }
    } catch (_) {}
    var result = await setServer();
    bool tunMode = await VPNService.getTunMode();
    if (result.item1 == null) {
      final tcontext = Translations.of(context);
      AccessibilityUtils.announce(context, tcontext.meta.reconnect);
      var err = await VPNService.reload(
        VPNService.getTimeoutByOutboundCount(result.item2!, tunMode),
      );

      if (err != null) {
        var switchErr = err;
        if (backupConfig != null && backupConfig.isNotEmpty) {
          try {
            final coreConfigPath =
                await PathUtils.serviceCoreConfigFilePath();
            await File(coreConfigPath).writeAsString(backupConfig);
            final rollbackErr = await VPNService.start(
              VPNService.getTimeoutByOutboundCount(result.item2!, tunMode),
            );
            if (rollbackErr == null) {
              switchErr = ReturnResultError(
                  "${switchErr.message}\n已自动回退到上一个节点，网络未中断");
            }
          } catch (_) {}
        }
        AccessibilityUtils.announce(context, switchErr.message);
        if (!disableShowAlertDialog) {
          CommonDialog.handleStartError(context, switchErr);
        }
        return switchErr;
      }
      AccessibilityUtils.announce(context, tcontext.meta.connected);
      if (PlatformUtils.isPC()) {
        var settingConfig = SettingManager.getConfig();
        if (settingConfig.proxy.enableCluster) {
          String? error = await ProxyCluster.start();
          if (error != null) {
            if (!disableShowAlertDialog) {
              DialogUtils.showAlertDialog(
                context,
                error,
                showCopy: true,
                showFAQ: true,
                withVersion: true,
              );
            }
            return ReturnResultError(error);
          }
        }
      }

      if (reason.isNotEmpty) {
        _showNotifyContent(reason);
      }
    } else {
      await VPNService.stop();
      await Zashboard.stop();
    }

    return null;
  }

  void onTapSetting() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: SettingsScreen.routeSettings(),
        builder: (context) => const SettingsScreen(),
      ),
    );
    await checkAndReload("onTapSetting");
    // kav2：设置页可能改了测速间隔，按新值重建定时器。
    _startSpeedTestTimer();
    setState(() {});
  }

  // aa 2026-12-30: theme icon in the function bar, direct switch.
  void onTapAppearanceTheme() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: AppearanceThemeScreen.routeSettings(),
        builder: (context) => const AppearanceThemeScreen(),
      ),
    );
    if (mounted) setState(() {});
  }

  // kav2：扫码添加（aa 2026-12-11：第 47 点）：打开扫码页，扫到
  // 二维码内容后自动进添加配置链接页（链接已填好），用户直接改备注
  // 保存；返回后刷新节点列表。扫码页本身已分平台：手机用相机扫，电
  // 脑上截屏扫屏幕上的二维码；这里只复用它，不新写扫码逻辑。
  Future<void> onTapScanQrcode() async {
    final result = await Navigator.push<QrcodeScanResult>(
      context,
      MaterialPageRoute(
        settings: AddProfileByScanQrcodeScanScreen.routeSettings(),
        builder: (context) => const AddProfileByScanQrcodeScanScreen(),
      ),
    );
    if (result == null || result.qrcode == null || result.qrcode!.isEmpty) {
      return;
    }
    if (!mounted) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: AddProfileByLinkOrContentScreen.routeSettings(),
        builder: (context) => AddProfileByLinkOrContentScreen(
          urlOrContent: result.qrcode!,
        ),
      ),
    );
    await checkAndReload("onTapScanQrcode");
    setState(() {});
  }

  Future<void> onTapShowAddProfile() async {
    await GroupHelper.showAddProfile(context, false);
    await checkAndReload("onTapShowAddProfile");
    setState(() {});
  }

  void onTapSpeedTest() async {
    final tcontext = Translations.of(context);
    var setting = SettingManager.getConfig();
    await WebviewHelper.loadUrl(
      context,
      setting.speedTest,
      "HSS_speedTest",
      title: tcontext.SettingsScreen.speedTest,
    );
  }

  void onTapLink() async {
    final tcontext = Translations.of(context);
    if (SettingManager.getConfig().uiScreen.myLink.isEmpty) {
      await DialogUtils.showAlertDialog(
        context,
        tcontext.HomeScreen.myLinkEmpty,
      );
    } else {
      await WebviewHelper.loadUrl(
        context,
        SettingManager.getConfig().uiScreen.myLink,
        "HSS_myLink",
        title: SettingManager.getConfig().uiScreen.myLink,
      );
    }
  }

  void onTapAppleTV() async {
    GroupHelper.showAppleTVByScanQRCode(context);
  }

  void onTapHtmlBoard() async {
    bool ok = await startVPN();
    if (!ok) {
      return;
    }
    GroupHelper.showHtmlBoard(context, "home");
  }

  void onTapNetShare() async {
    await GroupHelper.showNetShare(context, "home");
    await checkAndReload("onTapNetShare");
    setState(() {});
  }

  void onTapStatistics() async {
    await GroupHelper.showStatistics(context, "home");
    await checkAndReload("onTapStatistics");
    setState(() {});
  }

  void onTapBackupAndSync() async {
    await GroupHelper.showBackupAndSync(context);
    await checkAndReload("onTapBackupAndSync");
    setState(() {});
  }

  void onTapMyProfiles() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: MyProfilesScreen.routeSettings(),
        builder: (context) => const MyProfilesScreen(),
      ),
    );
    await checkAndReload("onTapMyProfiles");
    setState(() {});
  }

  void onTapAddProfile() async {
    await GroupHelper.showAddProfile(context, false);
    await checkAndReload("onTapAddProfile");
    setState(() {});
  }

  void onTapAddProfileByAgreement() async {
    await GroupHelper.showAddProfile(context, true);
    await checkAndReload("onTapAddProfileByAgreement");
    setState(() {});
  }

  void onTapAddProfileByStart() async {
    await GroupHelper.showAddProfile(context, false);
    await checkAndReload("onTapAddProfileByStart");
    setState(() {});
  }

  void onTapPerApp() async {
    bool tunMode = await VPNService.getTunMode();
    if (!tunMode) {
      return;
    }
    if (Platform.isAndroid) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          settings: PerAppAndroidScreen.routeSettings(),
          builder: (context) => const PerAppAndroidScreen(),
        ),
      );
    } /*else if (Platform.isMacOS) {
      await Navigator.push(
          context,
          MaterialPageRoute(
              settings: PerAppMacosScreen.routeSettings(),
              builder: (context) => const PerAppMacosScreen()));
    }*/
    await checkAndReload("onTapPerApp");
    setState(() {});
  }

  void onTapDNS() async {
    await GroupHelper.showDns(context);
    await checkAndReload("onTapDNS");
    setState(() {});
  }

  void onTapDiversion() async {
    await GroupHelper.showDeversion(context);
    await checkAndReload("onTapDiversion");
    setState(() {});
  }

  void onTapDiversionRules() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: DiversionRulesScreen.routeSettings(),
        builder: (context) => const DiversionRulesScreen(),
      ),
    );
    await checkAndReload("onTapDiversionRules");
    setState(() {});
  }

  void onTapNetCheck() async {
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: NetCheckScreen.routeSettings(),
        builder: (context) => const NetCheckScreen(),
      ),
    );
  }

  void onTapOutletIp(BuildContext context) async {
    final tcontext = Translations.of(context);
    var widgets = [];
    widgets.add(
      ListTile(
        leading: Icon(Icons.copy),
        title: Text(tcontext.meta.copy),
        onTap: () async {
          Navigator.pop(context);
          try {
            await Clipboard.setData(
              ClipboardData(
                text: _widgetOptions
                    .outletIpByCurrentSelectedInfo!
                    .notifier
                    .value,
              ),
            );
          } catch (e) {}
        },
      ),
    );

    showSheetWidgets(context: context, widgets: widgets);
  }

  void onTapNotice(NoticeItem noticeItem) async {
    InAppNotifications.dismiss();
    if (noticeItem.url.isNotEmpty) {
      String url = await UrlLauncherUtils.reorganizationUrlWithAnchor(
        noticeItem.url,
      );
      if (!context.mounted) {
        return;
      }
      await WebviewHelper.loadUrl(
        context,
        url,
        "HSS_notice",
        title: noticeItem.title,
      );
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          settings: RichtextViewScreen.routeSettings(),
          builder: (context) => RichtextViewScreen(
            title: t.meta.notice,
            file: "",
            content: noticeItem.content,
          ),
        ),
      );
    }
    noticeItem.readed = true;
    NoticeManager.save();
    BoardProviderNoticeManager.save();

    setState(() {});
    Future.delayed(const Duration(seconds: 0), () async {
      if (!mounted) {
        return;
      }
      _showNotify();
    });
  }

  Future<String> getConnectionsUrl(bool noConnections) async {
    return await ClashApi.getConnectionsUrl(
      SettingManager.getConfig().proxy.controlPort,
      noConnections: noConnections,
    );
  }

  /// kav2：节点表格双击行设为当前节点。
  Future<void> _onTableSelectServer(ProxyConfig server) async {
    // kav2：用户双击节点就是真的要连接（aa 2026-12-09：只有双击
    // 节点才连接）。测延迟中途双击，清掉 test-only 标记，测完不再
    // 断开服务。
    Biz.isTestOnlyServiceStart = false;
    // kav2: 选 tsubasa 节点自动切 tsubasa规则，选 sing-box 节点
    // 自动切回上次 ka/v2 并恢复可选（aa 2026-12-26）。
    final ruleSets = SettingManager.getConfig().ruleSets;
    if (server.type == "tsubasa") {
      // kav2 (aa 2026-12-28): 专属填了默认 tsubasa 规则，
      // 没填默认上一次 ka/v2 并显示出来。
      var tr = TsubasaRouting.loadSync();
      if (tr.enable && !tr.isEmpty) {
        ruleSets.applyTsubasaRouting();
      } else {
        ruleSets.restoreNonTsubasaRouting();
      }
    } else {
      ruleSets.restoreNonTsubasaRouting();
    }
    SettingManager.setDirty(true);
    SettingManager.save();
    if (!_currentServer.isSame(server) || ServerManager.getDirty()) {
      _currentServer = server;
      // kav2：换了当前节点后表格跟随新节点所在分组。
      _tableGroupId = "";
      _currentServerForUrltest.clear();
      VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
      ServerManager.addRecent(server);
      var use = ServerManager.getUse();
      if (use.selectDefault != server.tag &&
          server.latency.isNotEmpty &&
          int.tryParse(server.latency) != null &&
          server.type != kOutboundTypeUrltest) {
        use.selectDefault = server.tag;
      }
      // kav2：双击选节点后要启动代理。setServerAndReload 在未连接时
      // 直接 return，之前双击只换了当前节点、代理没开、图标也不转；
      // 未连接时改调 start()（内部先 setServer 再启动服务，起来后
      // 离子圈转、系统代理按设置自动开）。
      // kav2：双击只启动服务、不碰电脑系统代理（aa 2026-12-09：
      // 双击开代理是绕过大陆模式上网，不是把电脑代理开关也开启——
      // 电脑代理一开就变成全局上网了。系统代理只由“连接后自动设置
      // 系统代理”开关（start()/restart() 里按开关决定）或顶栏代理
      // 开关手动控制，双击不绕过开关直接开）。
      // kav2 (aa 2026-12-27): same instant shield feedback on
      // double-click start as on the shield tap.
      if (mounted) {
        setState(() {
          _working = true;
        });
      }
      try {
        if (_state == FlutterVpnServiceState.connected) {
          SettingManager.getConfig().proxy.proxySwitchOn = true;
          SettingManager.save();
          await setServerAndReload("ServerTableCard");
        } else if (_state == FlutterVpnServiceState.disconnected ||
            _state == FlutterVpnServiceState.invalid) {
          await start("ServerTableCard");
        } else {
          // 连接/断开进行中：节点已换，先提示用户稍候，不静默丢单。
          await DialogUtils.showAlertDialog(context, "正在连接/断开中，请稍候再试");
        }
      } finally {
        _working = false;
      }
    } else {
      _currentServer = server;
      // kav2：双击已是当前的节点、未连接时同样启动代理。
      if (_state == FlutterVpnServiceState.disconnected ||
          _state == FlutterVpnServiceState.invalid) {
        if (mounted) {
          setState(() {
            _working = true;
          });
        }
        try {
          await start("ServerTableCard");
        } finally {
          _working = false;
        }
      } else if (_state != FlutterVpnServiceState.connected) {
        await DialogUtils.showAlertDialog(context, "正在连接/断开中，请稍候再试");
      }
    }
    VPNService.setCurrent(_currentServer);
    ServerManager.setDirty(false);
    ServerManager.setUpdateDirty(false);
    setState(() {});
  }

  Future<ReturnResultError?> checkAndReload(
    String from, {
    bool disableShowAlertDialog = false,
  }) async {
    if (_state != FlutterVpnServiceState.connected) {
      return null;
    }
    if (SettingManager.getDirty() || ServerManager.getDirty()) {
      if (_currentServer.groupid.isEmpty) {
        _currentServer = ServerManager.getUrltest();
        VPNService.setCurrent(_currentServer);

        ServerManager.addRecent(_currentServer);
        ServerManager.saveUse();
      }
      if (SettingManager.getDirty()) {
        SettingManager.setDirty(false);
        SettingManager.save();
      }

      ServerManager.setDirty(false);
      ServerManager.setUpdateDirty(false);

      return await setServerAndReload(
        from,
        disableShowAlertDialog: disableShowAlertDialog,
      );
    }
    return null;
  }

  // Shield is the only node-networking switch (aa 2026-12-14: the
  // proxy switch duplicated it, so it is removed). Click starts the
  // node (shield turns green with a pulse animation once connected),
  // click again stops it. Restarting the core stays on the refresh
  // icon in the function bar.
  Future<ReturnResultError?> onTapToggle(String from) async {
    bool started = await VPNService.getStarted();
    // kav2 (aa 2026-12-27): shield click is user intent to
    // connect. If the service is only running for a latency test,
    // do not stop it and do not leave the test-only flag on (that
    // skipped launching the tsubasa native tunnel while sing-box
    // showed green with no traffic): clear the flag and reload as
    // a real start so the tunnel/system proxy are set up.
    if (started && Biz.isTestOnlyServiceStart) {
      Biz.isTestOnlyServiceStart = false;
      SettingManager.getConfig().proxy.proxySwitchOn = true;
      SettingManager.save();
      return await setServerAndReload(from);
    }
    if (started) {
      SettingManager.getConfig().proxy.proxySwitchOn = false;
      SettingManager.save();
      await stop();
      return null;
    } else {
      Biz.isTestOnlyServiceStart = false;
      return await start(from);
    }
  }

  Future<void> stop() async {
    _currentServerForUrltest.clear();
    VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
    await ProxyCluster.stop();
    await Zashboard.stop();
    if (_currentServer.groupid == ServerManager.getUrltestGroupId()) {
      _currentServer.latency = "";
      _currentServerForUrltest.history.clear();
    }
    await VPNService.stop();
    final tcontext = Translations.of(context);
    AccessibilityUtils.announce(context, tcontext.meta.disconnected);
  }

  // Separate functions (aa 2026-12-14), never conflicting: proxy
  // switch and shield are the same node-networking on/off and sync
  // together; TUN switch is TUN capture on/off only; system proxy is
  // unrelated to the proxy switch and opens only with TUN on AND a
  // global routing rule, closing when TUN closes or global is left.
  // syncProxy=false (shield restart, background/test start) preserves
  // the proxy switch as it was.
  Future<ReturnResultError?> start(
    String from, {
    bool disableShowAlertDialog = false,
    bool syncProxy = true,
  }) async {
    final wantProxy = syncProxy && !Biz.isTestOnlyServiceStart;
    final isGlobal =
        SettingManager.getConfig().proxyMode ==
        SettingConfig.proxyModeGlobal;
    if (Platform.isAndroid) {
      // Android browser traffic only enters the core via TUN capture
      // or the proxy-only VPN http_proxy capture. Shield start must
      // network without TUN (aa 2026-12-14), so with TUN off the
      // proxy capture is on; with TUN on it follows the system-proxy
      // rule (global only). Windows registry system proxy is separate.
      SettingManager.getConfig().tun.appendHttpProxy =
          !Biz.isTestOnlyServiceStart &&
          (!SettingManager.getConfig().tun.enable || isGlobal);
    }
    _currentServerForUrltest.clear();
    VPNService.setCurrentServerForUrltest(_currentServerForUrltest);
    await ProxyCluster.stop();

    if (!_agreementApproved) {
      return ReturnResultError("agreement");
    }

    if (Platform.isWindows) {
      List<String> filePaths = [PathUtils.serviceExePath()];
      List<String> dirPaths = [PathUtils.flutterAssetsDir()];
      for (var filePath in filePaths) {
        var file = File(filePath);
        bool exist = await file.exists();
        if (!exist) {
          final tcontext = Translations.of(context);
          if (!disableShowAlertDialog) {
            DialogUtils.showAlertDialog(
              context,
              tcontext.fileNotExistReinstall(p: filePath),
              showCopy: true,
              showFAQ: true,
              withVersion: true,
            );
          }
          Log.w("start failed: ${tcontext.fileNotExistReinstall(p: filePath)}");
          return ReturnResultError(tcontext.fileNotExistReinstall(p: filePath));
        }
      }
      for (var filePath in dirPaths) {
        var file = Directory(filePath);
        bool exist = await file.exists();
        if (!exist) {
          final tcontext = Translations.of(context);
          if (!disableShowAlertDialog) {
            DialogUtils.showAlertDialog(
              context,
              tcontext.fileNotExistReinstall(p: filePath),
              showCopy: true,
              showFAQ: true,
              withVersion: true,
            );
          }
          Log.w("start failed: ${tcontext.fileNotExistReinstall(p: filePath)}");
          return ReturnResultError(tcontext.fileNotExistReinstall(p: filePath));
        }
      }
    }
    if (Platform.isIOS || Platform.isMacOS) {
      final List<ConnectivityResult> connectivityResult = await (Connectivity()
          .checkConnectivity());
      if (connectivityResult.contains(ConnectivityResult.none)) {
        final tcontext = Translations.of(context);
        if (!disableShowAlertDialog) {
          DialogUtils.showAlertDialog(context, tcontext.noNetworkConnect);
        }
        return ReturnResultError(tcontext.noNetworkConnect);
      }
    }

    var state = await VPNService.getState();
    // kav2: Android start while the core is already running (e.g.
    // latency test started it) must restart with the new config, not
    // fail with wrong state (aa 2026-12-13). stop() waits until the
    // native core is really down, so ports are free before start.
    if (Platform.isAndroid &&
        (state == FlutterVpnServiceState.connecting ||
            state == FlutterVpnServiceState.connected ||
            state == FlutterVpnServiceState.disconnecting ||
            state == FlutterVpnServiceState.reasserting)) {
      await stop();
      state = await VPNService.getState();
      // stop() clears appendHttpProxy; re-apply the capture intent or
      // the generated config has no http_proxy capture and Android
      // browser traffic goes direct (aa 2026-12-14 v2 mode reset).
      SettingManager.getConfig().tun.appendHttpProxy =
          !Biz.isTestOnlyServiceStart &&
          (!SettingManager.getConfig().tun.enable || isGlobal);
    }
    if (state == FlutterVpnServiceState.connecting ||
        state == FlutterVpnServiceState.connected ||
        state == FlutterVpnServiceState.disconnecting ||
        state == FlutterVpnServiceState.reasserting) {
      if (!disableShowAlertDialog) {
        DialogUtils.showAlertDialog(
          context,
          "start failed: wrong state $state",
          showCopy: true,
          showFAQ: true,
          withVersion: true,
        );
      }
      Log.w("start failed: wrong state $state");
      return ReturnResultError("start failed: wrong state $state");
    }

    setState(() {});
    if (Platform.isLinux && await VPNService.getTunMode()) {
      //String? installer = await AutoUpdateManager.checkReplace();
      //if (installer != null) {
      //  return null;
      //}
      final servicePath = PathUtils.serviceExePath();
      if (!await FlutterVpnService.isServiceAuthorized(servicePath)) {
        String? password = await DialogUtils.showPasswordInputDialog(context);
        if (password == null || password.isEmpty) {
          setState(() {});
          return null;
        }
        final result = await FlutterVpnService.authorizeService(
          servicePath,
          password,
        );
        if (result != null) {
          if (!disableShowAlertDialog) {
            await DialogUtils.showAlertDialog(context, result.message);
            return VPNService.convertErr(result);
          } else {
            setState(() {});
            return VPNService.convertErr(result);
          }
        }
      }
    }
    var result = await setServer();
    bool tunMode = await VPNService.getTunMode();
    if (result.item1 != null) {
      setState(() {});

      if (!disableShowAlertDialog) {
        CommonDialog.handleStartError(context, result.item1!);
      }
      return result.item1;
    }

    SettingManager.setDirty(false);
    ServerManager.setDirty(false);
    ServerManager.setUpdateDirty(false);
    final tcontext = Translations.of(context);
    AccessibilityUtils.announce(context, tcontext.meta.connecting);
    var err = await VPNService.start(
      VPNService.getTimeoutByOutboundCount(result.item2!, tunMode),
    );

    setState(() {});
    if (err != null) {
      if (err.message == "willCompleteAfterReboot") {
        err.message = t.meta.willCompleteAfterRebootInstall;
      } else if (err.message == "requestNeedsUserApproval") {
        err.message = t.meta.requestNeedsUserApproval;
      } else if (err.message.contains("FullDiskAccessPermissionRequired")) {
        /*try {
          String cmd = await getChmodCmd();
          await Clipboard.setData(ClipboardData(text: cmd));
          if (!context.mounted) {
            return err;
          }
        } catch (ex) {}*/
        Log.w("start failed: FullDiskAccessPermissionRequired ${err.message}");
        err.message = t.meta.FullDiskAccessPermissionRequired;
      }
      if (!disableShowAlertDialog) {
        CommonDialog.handleStartError(context, err);
      }
      AccessibilityUtils.announce(context, err.message);
      return err;
    }
    if (wantProxy) {
      SettingManager.getConfig().proxy.proxySwitchOn = true;
      SettingManager.save();
    }
    if (!Biz.isTestOnlyServiceStart && Platform.isWindows) {
      await VPNService.setSystemProxy(
        SettingManager.getConfig().proxyMode !=
            SettingConfig.proxyModeDirect,
      );
    }
    AccessibilityUtils.announce(context, tcontext.meta.connected);
    if (PlatformUtils.isPC()) {
      var settingConfig = SettingManager.getConfig();
      if (settingConfig.proxy.enableCluster) {
        String? error = await ProxyCluster.start();
        if (error != null) {
          if (!disableShowAlertDialog) {
            DialogUtils.showAlertDialog(
              context,
              error,
              showCopy: true,
              showFAQ: true,
              withVersion: true,
            );
          }
        }
      }
    }
    return null;
  }

  Future<String> getChmodCmd() async {
    Directory? sharedDirectory = await FlutterVpnService.getAppGroupDirectory(
      AppUtils.getGroupId(),
    );
    String dirPath = sharedDirectory!.path.replaceAll(' ', '\\ ');
    return "chmod g+rw $dirPath";
    /*String cmd = "chmod g+rw ${AppUtils.getGroupId()}";
    String workingDirectory = sharedDirectory!.parent.path;
    final result = await Process.run('zsh', ["-c", cmd],
        workingDirectory: workingDirectory);
    //await Process.run('zsh', ["chmod", "g+rw", sharedDirectory!.path]);
    print("${result.exitCode}, ${result.stderr}, ${result.stdout}");*/
  }

  Future<void> onOutboundModeChanged(Mode mode) async {
    await setServerAndReload("outbound_mode");
    // kav2：代理模式联动电脑系统代理（aa 2026-12-09：只有设置
    // 全局代理才打开电脑代理开关，设置别的模式（绕过大陆/规则/
    // 直连）这个开关自动关闭、电脑代理开关也关闭）。放重载后面，
    // 避免 restart() 里按 autoSetSystemProxy 设的代理盖掉这里的
    // 决定。只在服务已连接时改——服务没跑时开系统代理会指向没监听
    // 的本地端口、直接断网。
    final state = await VPNService.getState();
    if (state == FlutterVpnServiceState.connected && Platform.isWindows) {
      await VPNService.setSystemProxy(mode != Mode.direct);
    }
  }

  // TUN switch only controls TUN capture (aa 2026-12-14): it never
  // starts or stops node networking and never touches the proxy
  // switch/shield. While connected it reloads so TUN and the system
  // proxy (TUN on + global rule only) follow at once; while
  // disconnected it just saves the setting for the next start.
  Future<void> onTunChanged(bool value) async {
    if (await VPNService.getStarted()) {
      await setServerAndReload("tun");
    }
  }

  void onTunRouteExclusionChanged(bool value) async {
    await checkAndReload("tun_route_exclusion");
  }

  void onSystemProxyPressed() async {
    if (Platform.isMacOS || Platform.isLinux) {
      final rulePort = SettingManager.getConfig().proxy.mixedRulePort;
      final forwardPort = SettingManager.getConfig().proxy.mixedForwardPort;
      final rule =
          "export https_proxy=http://127.0.0.1:$rulePort http_proxy=http://127.0.0.1:$rulePort all_proxy=socks5://127.0.0.1:$rulePort";
      final forward =
          "export https_proxy=http://127.0.0.1:$forwardPort http_proxy=http://127.0.0.1:$forwardPort all_proxy=socks5://127.0.0.1:$forwardPort";
      List<Widget> widgets = [
        ListTile(
          title: Text("${t.meta.copy} $rule"),
          onTap: () async {
            Navigator.pop(context);

            try {
              await Clipboard.setData(ClipboardData(text: rule));
            } catch (e) {}
          },
        ),
        ListTile(
          title: Text("${t.meta.copy} $forward"),
          onTap: () async {
            Navigator.pop(context);

            try {
              await Clipboard.setData(ClipboardData(text: forward));
            } catch (e) {}
          },
        ),
      ];

      showSheetWidgets(context: context, widgets: widgets);
    }
  }

  void onConnectionsInfoPressed() async {
    String connectionsUrl = await getConnectionsUrl(false);
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: NetConnectionsScreen.routeSettings(),
        builder: (context) => NetConnectionsScreen(
          connectionsUrl: connectionsUrl,
          checkStarted: true,
        ),
      ),
    );
    await checkAndReload("onConnectionsInfoPressed");
  }

  void onConnectionsInfoLongPress() async {
    final port = SettingManager.getConfig().proxy.controlPort;
    await ClashApi.resetNetwork(port);
    await ClashApi.resetOutboundConnections(port);
  }

  @override
  void onProtocolUrlReceived(String url) {
    Log.i("onProtocolUrlReceived: $url");
    if (!mounted) {
      return;
    }
    if (!_onInitAllFinished) {
      _initUrl = url;
      return;
    }
    SchemeHandler.handle(context, url);
  }

  @override
  void dispose() {
    _topBarScrollController.dispose();
    _focusNodeSwitch.dispose();
    _widgetOptions.focusToKeys.clear();
    _focusNodeRuntimeInfo.dispose();
    _focusNodeMemoryInfo.dispose();
    _focusNodeConnectionsInfo.dispose();
    _focusNodeOutletIpByCurrentSelectedInfo.dispose();
    // _focusNodeOutletIpByDirectInfo.dispose();
    _focusNodeTrafficTotalInfo.dispose();
    _focusNodeTrafficProxyInfo.dispose();
    _focusNodeTrafficSpeedInfo.dispose();
    _focusNodeProfileSubTraffic.dispose();
    _focusNodeOutboundMode.dispose();
    _focusNodeTun.dispose();
    _focusNodeTunRouteExclusion.dispose();
    _focusNodeSystemProxy.dispose();
    _focusNodeSystemProxyBypass.dispose();
    _focusNodeMyProfiles.dispose();
    _focusNodeAddProfile.dispose();
    _focusNodePerApp.dispose();
    _focusNodeDns.dispose();
    _focusNodeDiversion.dispose();
    _focusNodeDiversionRules.dispose();
    _focusNodeNetCheck.dispose();
    _focusNodeSpeedTest.dispose();
    _focusNodeMyLink.dispose();
    _focusNodeAppleTv.dispose();
    _focusNodeHtmlBoard.dispose();
    _focusNodeNetshare.dispose();
    _focusNodeStatistics.dispose();
    _focusNodeBackupAndSync.dispose();

    VPNService.onEventStateChanged.remove(_onStateChanged);
    ServerManager.removeListener(hashCode);
    AppLifecycleStateNofity.onStateResumed(hashCode, null);
    AppLifecycleStateNofity.onStatePaused(hashCode, null);

    ErrorReporterUtils.register(null);
    _stopStateCheckTimer();
    _stopSpeedTestTimer();

    _disconnectToService();
    _disconnectToCurrent();

    protocolHandler.removeListener(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _effectiveLeftToolbar {
    final layout = ThemeDefine.appearanceLayout;
    if (layout == "topnav" || layout == "pro") return false;
    if (layout != "default") return true;
    return SettingManager.getConfig().ui.toolbarPosition == "left";
  }

  Widget _layoutStatusBar() {
    final layout = ThemeDefine.appearanceLayout;
    if (layout == "default") {
      return _buildStatusBar();
    }
    final proxy = SettingManager.getConfig().proxy;
    // aa 2026-12-31: bottom bar sample 2 (minimal thin line):
    // gradient line on top, small label above bold value, no
    // background boxes; shield toggle kept.
    if (layout == "glass") {
      // aa 2026-12-31: light glass bottom labels dark grey,
      // values dark ink (not green).
      final glassLight = ThemeDefine.isLightTheme(context);
      final fg = glassLight
          ? const Color(0xFF14201B)
          : ThemeDefine.bodyTextColor(context);
      final dim = glassLight
          ? const Color(0xFF5A6660)
          : ThemeDefine.webDim(context);
      Widget cell(String label, Widget value) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 10, letterSpacing: 1.2, color: dim)),
              const SizedBox(height: 2),
              value,
            ],
          );
      TextStyle val = TextStyle(
          fontSize: 13, fontWeight: FontWeight.w500, color: fg);
      // aa 2027-01-01: realtime latency right after the
      // current node name, same value as the node table;
      // a dead node shows red -1.
      final (latencyText, latencyColor) =
          ServerTableCard.latencyStyleOf(_currentServer.latency, context);
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          height: 2,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [
              Colors.transparent,
              ThemeDefine.accentColor(context),
              Colors.transparent,
            ]),
          ),
        ),
        SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              IconButton(
                tooltip: _connectedNow ? "已连接" : "未连接",
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints(minWidth: 40, minHeight: 40),
                onPressed: _working
                    ? null
                    : () async {
                        setState(() => _working = true);
                        await WidgetsBinding.instance.endOfFrame;
                        await onTapToggle("switch");
                        if (mounted) setState(() => _working = false);
                      },
                icon: _ShieldIcon(
                    connected: _connectedNow, working: _working, size: 28),
              ),
              const SizedBox(width: 4),
              cell("状态",
                  Text(_connectedNow ? "已连接" : "未连接", style: val)),
              const SizedBox(width: 28),
              cell(
                  "本地端口",
                  Text(
                      "socks:${proxy.socksLocalPort} | http:${proxy.httpLocalPort}",
                      style: val)),
              const SizedBox(width: 28),
              Flexible(
                child: cell(
                  "当前节点",
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (_currentServer.tag.isNotEmpty) ...[
                      ServerFlag(
                        tag: _currentServer.tag,
                        server: _currentServer.server,
                        outletRegion: _currentServer.outletregion,
                        height: 14,
                        fallbackColor: fg,
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                          _currentServer.tag.isEmpty
                              ? "未选择"
                              : _currentServer.tag,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: val),
                    ),
                    if (_currentServer.tag.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        latencyText == "—" || latencyText == "-1"
                            ? latencyText
                            : "$latencyText ms",
                        maxLines: 1,
                        style: val.copyWith(color: latencyColor),
                      ),
                    ],
                  ]),
                ),
              ),
              const SizedBox(width: 28),
              cell("路由分流", _routingPopup(bottom: true)),
              const Spacer(),
              cell(
                "PROXY 流量",
                ValueListenableBuilder<String>(
                  valueListenable: _statusTrafficNotifier,
                  builder: (context, traffic, _) => InkWell(
                    onTap: onConnectionsInfoPressed,
                    child: Text(
                        traffic.isEmpty ? "proxy ↑0 B/s ↓0 B/s" : traffic,
                        style: val),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]);
    }
    final darkBar = layout == "topnav";
    final fg = darkBar ? Colors.white : ThemeDefine.bodyTextColor(context);
    final bar = Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: darkBar
            ? const Color(0xFF2E2A7A)
            : layout == "glass"
                ? ThemeDefine.panelColor(const Color(0x8C031218))
                : ThemeDefine.webToolbar(context),
        border: layout == "forest"
            ? Border.all(color: ThemeDefine.webBorder(context))
            : Border(
                top: BorderSide(
                    color: layout == "glass"
                        ? ThemeDefine.panelColor(const Color(0x298CFFD7))
                        : ThemeDefine.webBorderSoft(context))),
        borderRadius:
            BorderRadius.circular(layout == "forest" ? 999 : 0),
      ),
      child: Row(children: [
        IconButton(
          tooltip: _connectedNow ? "已连接" : "未连接",
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          onPressed: _working
              ? null
              : () async {
                  setState(() => _working = true);
                  await WidgetsBinding.instance.endOfFrame;
                  await onTapToggle("switch");
                  if (mounted) setState(() => _working = false);
                },
          icon: _ShieldIcon(
              connected: _connectedNow, working: _working, size: 28),
        ),
        const SizedBox(width: 8),
        // aa 2026-12-31: 未连接/已连接与当前节点同字体设计。
        Text(_connectedNow ? "已连接" : "未连接",
            style: TextStyle(fontWeight: FontWeight.w900, color: fg)),
        const SizedBox(width: 16),
        // aa 2026-12-30 (A v23): bottom bar shows the selected
        // node as plain text with its flag, no background box.
        if (layout == "glass" && _currentServer.tag.isNotEmpty) ...[
          Text("当前节点：",
              style: TextStyle(fontWeight: FontWeight.w900, color: fg)),
          ServerFlag(
            tag: _currentServer.tag,
            server: _currentServer.server,
            outletRegion: _currentServer.outletregion,
            height: 14,
            fallbackColor: fg,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(_currentServer.tag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    TextStyle(fontWeight: FontWeight.w900, color: fg)),
          ),
          const SizedBox(width: 16),
        ],
        Flexible(
          child: Text(
              layout == "forest"
                  ? "${_currentServer.tag} · $_ruleLabel"
                  : "本地 socks:${proxy.socksLocalPort} | http:${proxy.httpLocalPort}",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg.withValues(alpha: 0.85))),
        ),
        const Spacer(),
        ValueListenableBuilder<String>(
          valueListenable: _statusTrafficNotifier,
          builder: (context, traffic, _) => InkWell(
            onTap: onConnectionsInfoPressed,
            child: Text(traffic.isEmpty ? "proxy ↑0 B/s ↓0 B/s" : traffic,
                style: TextStyle(color: fg.withValues(alpha: 0.85))),
          ),
        ),
      ]),
    );
    if (layout == "forest") {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760), child: bar),
        ),
      );
    }
    return bar;
  }



  String get _ruleLabel {
    final r = SettingManager.getConfig().ruleSets;
    if (r.selectedRule == "tsubasa") return "tsubasa · 隧道分流";
    if (r.selectedRule == "v2") {
      return "v2 · ${V2rayRoutingSchemes.loadSync().currentScheme.name}";
    }
    return SettingManager.getConfig().proxyMode ==
            SettingConfig.proxyModeGlobal
        ? "ka · 全局代理"
        : "ka · 预设分流";
  }

  bool get _connectedNow =>
      _state == FlutterVpnServiceState.connected &&
      !Biz.isTestOnlyServiceStart;

  // E data cards: current node / rule / download / upload.
  Widget _themedDataCards() {
    Widget card(String label, String value) => Expanded(
          child: Container(
            height: 78,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            decoration: BoxDecoration(
              color: ThemeDefine.webPanel(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontSize: 12,
                          color: ThemeDefine.webDim(context))),
                  const SizedBox(height: 5),
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: ThemeDefine.bodyTextColor(context))),
                ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: ValueListenableBuilder<String>(
        valueListenable: _statusTrafficNotifier,
        builder: (context, traffic, _) {
          var up = "0 B/s";
          var down = "0 B/s";
          final m = RegExp(r"↑(.+?)/s ↓(.+?)/s").firstMatch(traffic);
          if (m != null) {
            up = "${m.group(1)}/s";
            down = "${m.group(2)}/s";
          }
          return Row(children: [
            card("当前节点",
                _currentServer.tag.isEmpty ? "未选择" : _currentServer.tag),
            const SizedBox(width: 12),
            card("分流规则", _ruleLabel),
            const SizedBox(width: 12),
            card("下载", down),
            const SizedBox(width: 12),
            card("上传", up),
          ]);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Size windowSize = MediaQuery.of(context).size;
    AutoUpdateCheckVersion checkVersion = AutoUpdateManager.getVersionCheck();
    final notices = NoticeManager.getNotices();
    final providerNotices = BoardProviderNoticeManager.getNotices();
    NoticeItem? noticeItem;
    BoardProviderNoticeItem? providerNoticeItem;
    for (var notice in notices) {
      noticeItem = notice.getFirstUnread();
      if (noticeItem != null) {
        break;
      }
    }
    for (var notice in providerNotices) {
      var provider = BoardProviderManager.getBindedProvider();
      if (provider != null) {
        providerNoticeItem = notice.getFirstUnread(provider.id);
        if (providerNoticeItem != null) {
          break;
        }
      }
    }
    final hasSettingBadge =
        checkVersion.newVersion ||
        noticeItem != null ||
        providerNoticeItem != null;

    var themes = Provider.of<Themes>(context, listen: false);
    Color? color = theme.colorScheme.surface;
    final groupid = getCurrentGroupId();
    if (_widgetOptions.profileSubTraffic!.notifier.value != groupid) {
      _widgetOptions.profileSubTraffic!.notifier.value = groupid;
    }

    // kav2：节点表格数据（当前显示的分组），只读现有 ServerManager 数据。
    // _tableGroupId 为空时跟随当前节点所在分组；点分组胶囊后固定显示该分组；
    // 选“所有”时显示全部节点的合并列表。
    var tableGroupId = _tableGroupId.isEmpty ? groupid : _tableGroupId;
    // kav2: hide urltest_out placeholder (aa 2026-12-13, option A):
    // when current server is the auto-select placeholder, show all groups
    // instead of a list with only that useless row.
    if (tableGroupId == ServerManager.getUrltestGroupId()) {
      tableGroupId = ThemeDefine.kAllGroupsId;
    }
    final tableGroups = ServerManager.getConfig().items;
    List<ProxyConfig> tableServers = [];
    if (tableGroupId == ThemeDefine.kAllGroupsId) {
      for (final item in tableGroups) {
        tableServers.addAll(item.servers);
      }
    } else {
      for (final item in tableGroups) {
        if (item.groupid == tableGroupId) {
          tableServers = item.servers;
          break;
        }
      }
    }

    final isGlass = ThemeDefine.appearanceLayout == "glass";
    // aa 2026-12-30 (A v23): glass bottom data bar spans the
    // whole panel at the very bottom; left/main/right sit above
    // it. Same functions as default, only the panel layout.
    // aa 2026-12-31: info panel reaches the top like the
    // preview (level with the group pills), not below them.
    Widget glassMainColumn() => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: _buildPillsBar(),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 0, 8),
                      child: ServerTableCard(
                        key: _tableKey,
                        servers: tableServers,
                        groups: tableGroups,
                        currentGroupId: tableGroupId,
                        currentTag: _currentServer.tag,
                        isGridView: _isGridView,
                        scrollController: _scrollController,
                        onSelectServer: _onTableSelectServer,
                        onSelectGroup: (gid) {
                          setState(() {
                            _tableGroupId = gid;
                          });
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_showRightPanel)
              _buildRightPanelArea(windowSize.width, true),
          ],
        );
    final decoration = getBackgroundDecoration();
    return Focus(
      onKeyEvent: onKeyEvent,
      canRequestFocus: false,
      skipTraversal: true,
      child: Scaffold(
        // kav2：无壁纸时页面底色用网页版浅色 #f3f8f4 / 深色 #17171a。
        backgroundColor: decoration == null
            ? ThemeDefine.webBg(context)
            : null,
        appBar: PreferredSize(
          preferredSize: Size.zero,
          child: AppBar(
            systemOverlayStyle: SystemUiOverlayStyle(
              systemNavigationBarIconBrightness: decoration == null
                  ? themes.getStatusBarIconBrightness(context)
                  : Brightness
                        .light, //must be light if has decoration, or transparent does not work if light theme on android
              systemNavigationBarColor: decoration == null
                  ? color
                  : Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
              statusBarColor: decoration == null ? color : Colors.transparent,
              statusBarBrightness: themes.getStatusBarBrightness(context),
              statusBarIconBrightness: themes.getStatusBarIconBrightness(
                context,
              ),
              systemStatusBarContrastEnforced: true,
            ),
          ),
        ),
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: decoration ??
              (isGlass
                  // aa 2026-12-31: A v23 body is deep teal-black to
                  // navy (#06231F -> #071827 55% -> #101736), not an
                  // accent wash; the accent-alpha middle stop made
                  // the whole panel bright green on device.
                  ? BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          ThemeDefine.panelColor(ThemeDefine.isLightTheme(context)
                              ? const Color(0xFFE3F4EC)
                              : const Color(0xFF06231F)),
                          ThemeDefine.panelColor(ThemeDefine.isLightTheme(context)
                              ? const Color(0xFFE7F0F4)
                              : const Color(0xFF071827)),
                          ThemeDefine.panelColor(ThemeDefine.isLightTheme(context)
                              ? const Color(0xFFECEAF6)
                              : const Color(0xFF101736)),
                        ],
                        stops: const [0, 0.55, 1],
                      ),
                    )
                  : const {"neon", "forest"}
                          .contains(ThemeDefine.appearanceLayout)
                      ? BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              ThemeDefine.webBg(context),
                              ThemeDefine.accentColor(context)
                                  .withValues(alpha: 0.20),
                              ThemeDefine.webBg(context),
                            ],
                          ),
                        )
                      : null),
          child: DecoratedBox(
            decoration: isGlass && decoration == null
                ? BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-0.64, -1.2),
                      radius: 0.9,
                      colors: [
                        ThemeDefine.panelColor(const Color(0x4700FFBE)),
                        Colors.transparent
                      ],
                      stops: const [0, 0.6],
                    ),
                  )
                : const BoxDecoration(),
            child: DecoratedBox(
              decoration: isGlass && decoration == null
                  ? const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0.9, 1.2),
                        radius: 0.9,
                        colors: [Color(0x595A46FF), Colors.transparent],
                        stops: [0, 0.6],
                      ),
                    )
                  : const BoxDecoration(),
              child: SafeArea(
            // kav2：工具栏位置（aa 2026-12-09：设置里切置顶栏/
            // 左侧栏两种模式）。left 时工具栏竖着放左边、分组胶囊留
            // 在主区顶部；top 时就是原来的顶栏。表格/右侧栏/状态栏
            // 两边共用同一份，不分叉。
            child: _effectiveLeftToolbar
                ? isGlass
                    ? Column(
                        children: [
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildLeftToolbar(hasSettingBadge),
                                Expanded(child: glassMainColumn()),
                              ],
                            ),
                          ),
                          _layoutStatusBar(),
                        ],
                      )
                    : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // aa 2026-12-30: all themes restore the default
                      // left toolbar with every function item.
                      _buildLeftToolbar(hasSettingBadge),
                      Expanded(
                        child: Column(
                          children: [
                            // 左侧栏模式：分组胶囊放主区顶部，不带背景框
                            // （aa 2026-12-09：分组栏背景框取消、太难看——
                            // 胶囊直接放页面底色上，底边框也不要）。
                            // kav2：第 74 点：分组栏下边距缩小到与上边距
                            // 一样（aa 2026-12-11：分组栏上下边距不统一）。
                            // 上边距是容器顶 10；下边距原来是容器底 10 +
                            // 表格顶 6 = 16，比上面大。容器底改成 4，
                            // 4 + 6 = 10，跟上边距一样。表格顶 6 是
                            // 第 35 点定的，不动它。
                            if (ThemeDefine.appearanceLayout == "navy")
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(28, 22, 28, 2),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text.rich(TextSpan(children: [
                                        TextSpan(
                                            text: "KAV2  ·  ",
                                            style: TextStyle(
                                                fontSize: 30,
                                                fontWeight: FontWeight.w400,
                                                color: ThemeDefine
                                                    .bodyTextColor(context))),
                                        TextSpan(
                                            text: "Nocturne",
                                            style: TextStyle(
                                                fontSize: 30,
                                                fontStyle: FontStyle.italic,
                                                color: ThemeDefine
                                                    .accentColor(context))),
                                      ])),
                                      const SizedBox(height: 4),
                                      Text("深海军蓝 + 鎏金 · 轻奢夜曲",
                                          style: TextStyle(
                                              color:
                                                  ThemeDefine.webDim(context))),
                                    ]),
                              ),
                            Container(
                              padding: EdgeInsets.fromLTRB(
                                  ThemeDefine.appearanceLayout == "default"
                                      ? 12
                                      : 16,
                                  10,
                                  16,
                                  4),
                              child: _buildPillsBar(),
                            ),
                            Expanded(
                              child: Row(
                                crossAxisAlignment:
                                    CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    // kav2：表头/九宫格调整栏锁死——卡片不再包在
                                    // SingleChildScrollView 里整卡滚，滚动发生在卡片
                                    // 内部的行列表/九宫格上；_scrollController 下传给
                                    // 卡片，键盘上下键翻页行为不变。
                                    child: Padding(
                                      // kav2：节点面板边距（aa 2026-12-09：左右
                                      // 12→2，上边 8→6 再往上移 2px），下边 8 不动。
                                      padding: EdgeInsets.fromLTRB(
                                        ThemeDefine.isCardRowLayout ? 10 : 2,
                                        6,
                                        ThemeDefine.isCardRowLayout ? 10 : 2,
                                        8,
                                      ),
                                      child: ServerTableCard(
                                        key: _tableKey,
                                        servers: tableServers,
                                        groups: tableGroups,
                                        currentGroupId: tableGroupId,
                                        currentTag: _currentServer.tag,
                                        isGridView: _isGridView,
                                        scrollController: _scrollController,
                                        onSelectServer: _onTableSelectServer,
                                        onSelectGroup: (gid) {
                                          setState(() {
                                            _tableGroupId = gid;
                                          });
                                        },
                                      ),
                                    ),
                                  ),
                                  // kav2：右侧栏（宽屏），右上角 × 可关闭，顶栏按钮可重新打开。
                                  // aa 2026-12-30: all themes restore the
                                  // default right info panel.
                                  if (_showRightPanel)
                                    _buildRightPanelArea(
                                        windowSize.width, true),
                                ],
                              ),
                            ),
                            // kav2：底部状态栏（连接开关 + 当前节点与延迟 + 本地端口 +
                            // 测当前节点延迟）。
                            _layoutStatusBar(),
                          ],
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      // kav2：v2rayN 风格顶栏（品牌图标 + 视图切换 + 测延迟 +
                      // 代理/TUN 开关 + 代理模式 + 主题切换 + 设置）。
                      // aa 2026-12-30: E/G keep their top layout but
                      // restore every default toolbar function item
                      // (the default top bar already includes pills).
                      _buildTopBar(hasSettingBadge),
                      if (ThemeDefine.appearanceLayout == "topnav")
                        _themedDataCards(),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              // kav2：表头/九宫格调整栏锁死——卡片不再包在
                              // SingleChildScrollView 里整卡滚，滚动发生在卡片
                              // 内部的行列表/九宫格上；_scrollController 下传给
                              // 卡片，键盘上下键翻页行为不变。
                              child: Padding(
                                // kav2：节点面板边距 2/6/2/8（aa 2026-12-09）。
                                padding: EdgeInsets.fromLTRB(
                                    ThemeDefine.isCardRowLayout ? 10 : 2,
                                    6,
                                    ThemeDefine.isCardRowLayout ? 10 : 2,
                                    8),
                                child: ServerTableCard(
                                  key: _tableKey,
                                  servers: tableServers,
                                  groups: tableGroups,
                                  currentGroupId: tableGroupId,
                                  currentTag: _currentServer.tag,
                                  isGridView: _isGridView,
                                  scrollController: _scrollController,
                                  onSelectServer: _onTableSelectServer,
                                  onSelectGroup: (gid) {
                                    setState(() {
                                      _tableGroupId = gid;
                                    });
                                  },
                                ),
                              ),
                            ),
                            // kav2：右侧栏（宽屏），右上角 × 可关闭，顶栏按钮可重新打开。
                            if (_showRightPanel)
                              _buildRightPanelArea(windowSize.width, false),
                          ],
                        ),
                      ),
                      // kav2：底部状态栏（连接开关 + 当前节点与延迟 + 本地端口 +
                      // 测当前节点延迟）。
                      _layoutStatusBar(),
                    ],
                  ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// kav2：v2rayN 风格顶栏（网页版效果图）。
  /// 宽屏一行：品牌 → 分组胶囊 → 视图切换 → 代理/TUN 开关 → 代理模式下拉
  /// → 深色切换 → 右侧栏按钮 → 扫码添加 → 设置齿轮；窄屏自动换行
  /// （胶囊占满一行）。

  // aa 2026-12-31: routing entry extracted so A glass can
  // put it in the bottom bar (after local port / current
  // node) instead of the left bar; other layouts keep the
  // left/top entry. Same menu, same functions.
  Widget _routingPopup({bool vertical = false, bool bottom = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glass = ThemeDefine.appearanceLayout == "glass";
    final proxyRunning =
        _state == FlutterVpnServiceState.connected &&
        !Biz.isTestOnlyServiceStart &&
        _currentServer.tag.isNotEmpty;
    final globeColor = glass
        ? (isDark ? Colors.white : const Color(0xFF1A2420))
        : proxyRunning
            ? ThemeDefine.accentColor(context)
            : Colors.blue;
    final ruleSetsLabel = SettingManager.getConfig().ruleSets;
    final modeLabel = ruleSetsLabel.selectedRule == "tsubasa"
        ? "tsubasa · 隧道分流"
        : ruleSetsLabel.lastNonTsubasaV2
            ? "v2 · ${V2rayRoutingSchemes.loadSync().currentScheme.name}"
            : (SettingManager.getConfig().proxyMode ==
                    SettingConfig.proxyModeGlobal
                ? "ka · 全局代理"
                : "ka · 预设分流");
    return PopupMenuButton<String>(
      tooltip: "代理模式：$modeLabel",
      // kav2: menu opens to the right-below so it does not
      // cover the proxy icon (aa 2026-12-13).
      offset: bottom ? const Offset(0, -8) : const Offset(48, 0),
      onSelected: (value) {
        // kav2：切换分流规则弹选择面板自己选，不自动帮选好
        // （aa 2026-12-23）。点具体方案才切换，点标题不切换。
        if (value == "tsubasa") {
          _setTsubasaRule();
        } else if (value == "ka") {
          _setRuleType(false);
        } else if (value == "ka-global") {
          _setRuleType(false, mode: Mode.global);
        } else if (value.startsWith("scheme:")) {
          _setV2Scheme(value.substring(7));
        }
      },
      itemBuilder: (context) {
        final ruleSets = SettingManager.getConfig().ruleSets;
        final schemes = V2rayRoutingSchemes.loadSync();
        final isGlobal =
            SettingManager.getConfig().proxyMode ==
            SettingConfig.proxyModeGlobal;
        // kav2: only the rule in use is green+checked,
        // others black (aa 2026-12-26); switches all stay on.
        final activeTsubasa = ruleSets.selectedRule == "tsubasa";
        final activeV2 = ruleSets.selectedRule == "v2";
        final activeKa = !activeTsubasa && !activeV2;
        return [
          // kav2：分流选中谁谁变绿色，未选正常色不灰
          // （aa 2026-12-23）。标题行不再 enabled:false（那会
          // 变灰），点标题不切换、只关面板。
          PopupMenuItem(
            child: Text(
              "v2规则${activeV2 ? " ✓" : ""}",
              style: activeV2
                  ? const TextStyle(color: ThemeDefine.kColorGreenBright)
                  : null,
            ),
          ),
          for (final scheme in schemes.schemes)
            PopupMenuItem(
                value: "scheme:${scheme.id}",
              child: Text(
                "${scheme.name}${activeV2 && scheme.id == schemes.currentScheme.id ? " ✓" : ""}",
                style:
                    activeV2 &&
                        scheme.id == schemes.currentScheme.id
                    ? const TextStyle(
                        color: ThemeDefine.kColorGreenBright,
                      )
                    : null,
              ),
            ),
          const PopupMenuDivider(),
          PopupMenuItem(
            child: Text(
              "ka规则${activeKa ? " ✓" : ""}",
              style: activeKa
                  ? const TextStyle(color: ThemeDefine.kColorGreenBright)
                  : null,
            ),
          ),
          PopupMenuItem(
            value: "ka",
            child: Text(
              "预设分流${activeKa && !isGlobal ? " ✓" : ""}",
              style: activeKa && !isGlobal
                  ? const TextStyle(color: ThemeDefine.kColorGreenBright)
                  : null,
            ),
          ),
          PopupMenuItem(
            value: "ka-global",
            child: Text(
              "全局代理${activeKa && isGlobal ? " ✓" : ""}",
              style: activeKa && isGlobal
                  ? const TextStyle(color: ThemeDefine.kColorGreenBright)
                  : null,
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: "tsubasa",
            child: Text(
              "tsubasa规则${activeTsubasa ? " ✓" : (TsubasaRouting.loadSync().isEmpty ? "（未填）" : "")}",
              style: activeTsubasa
                  ? const TextStyle(color: ThemeDefine.kColorGreenBright)
                  : null,
            ),
          ),
        ];
      },
      // kav2：竖排时图标在上、全部字竖着排、箭头在下
      // （aa 2026-12-09：选方案二、图标+全部字体显示；横排时
      // 还是“文字+箭头”横着显示，不动）。
      // kav2：图标统一用网格地球图标（aa 2026-12-09：不分
      // 模式都用同一个地球图标；代理未启用蓝色、启用绿色并转动）。
      child: bottom
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // aa 2026-12-31: routing in bottom bar, medium
              // weight matching the rest of the panel (was
              // too bold in the left bar).
              Text(
                modeLabel.replaceAll(" · ", " ● "),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: ThemeDefine.isLightTheme(context) &&
                          ThemeDefine.appearanceLayout == "glass"
                      ? const Color(0xFF14201B)
                      : ThemeDefine.bodyTextColor(context),
                ),
              ),
              Icon(
                Icons.arrow_drop_down,
                size: 16,
                color: ThemeDefine.isLightTheme(context) &&
                        ThemeDefine.appearanceLayout == "glass"
                    ? const Color(0xFF14201B)
                    : ThemeDefine.bodyTextColor(context),
              ),
            ],
          )
        : vertical
            ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ModeGlobeIcon(spinning: proxyRunning, color: globeColor),
                const SizedBox(height: 2),
                // Rule type, green dot, selected scheme: no blank
                // line between them (aa 2026-12-14).
                Text(
                  modeLabel.split(" · ").first,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: ThemeDefine.scaledFontSize(14),
                    height: 1.0,
                    fontWeight: ThemeDefine.kFontWeightBody,
                    color: ThemeDefine.bodyTextColor(context),
                  ),
                ),
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  decoration: const BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                  ),
                ),
                Text(
                  modeLabel
                      .split(" · ")
                      .skip(1)
                      .join(" · ")
                      .replaceAllMapped(
                        RegExp(r"([A-Za-z0-9]+)|([^A-Za-z0-9\n])"),
                        (m) => "${m.group(0)}\n",
                      )
                      .trim(),
                  maxLines: 12,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: ThemeDefine.scaledFontSize(14),
                    height: 1.0,
                    fontWeight: ThemeDefine.kFontWeightBody,
                    color: ThemeDefine.bodyTextColor(context),
                  ),
                ),
                const SizedBox(height: 2),
                Icon(
                  Icons.arrow_drop_down,
                  size: 16,
                  color: ThemeDefine.bodyTextColor(context),
                ),
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // kav2：置顶栏也一样改（aa 2026-12-09：置顶栏功
                // 能图标向左侧栏一样设计；模式下拉前面也加网格地球
                // 图标，同样蓝色/绿色+转动）。
                _ModeGlobeIcon(spinning: proxyRunning, color: globeColor),
                const SizedBox(width: 4),
                Text(
                  modeLabel,
                  style: TextStyle(
                    fontSize: ThemeDefine.scaledFontSize(14),
                    fontWeight: ThemeDefine.kFontWeightBody,
                    color: ThemeDefine.bodyTextColor(context),
                  ),
                ),
                Icon(
                  Icons.arrow_drop_down,
                  size: 18,
                  color: ThemeDefine.bodyTextColor(context),
                ),
              ],
            ),
    );
  }

  /// kav2：顶栏中间控件（aa 2026-12-09：工具栏位置可切换）。
  /// 横向（top 置顶栏）时控件排成一行、间距用宽；竖向（left 左侧栏）
  /// 时控件上下叠、间距用高。其余逻辑（开关、视图、规则、下拉、深色、
  /// 右侧栏、扫码、设置）两边共用同一份，不分叉。
  List<Widget> _middleControlWidgets({
    bool vertical = false,
    required bool hasSettingBadge,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // aa 2026-12-31: A glass left-bar icons all white.
    final glass = ThemeDefine.appearanceLayout == "glass";
    // aa 2026-12-31: light glass icons dark ink, not green.
    Color iconColor(Color c) => glass && isDark
        ? Colors.white
        : (glass ? const Color(0xFF1A2420) : c);
    // kav2：左侧栏间距统一 8px（aa 2026-12-09 定 4px，
    // 2026-12-12 改：竖排图标加大、间距加宽到 8px）；
    // 置顶栏横排不动，还是原来传的 v。
    Widget gap(double v) =>
        vertical ? const SizedBox(height: 8) : SizedBox(width: v);
      // kav2：代理/TUN 两个开关放最前面、列表图标前面（aa 2026-12-07 定）。
      // 视图切换两个图标分开排，是两个独立按钮、中间留空隙
      // （原来两个紧挨着、像一个整体；aa 2026-12-06 要求分开）。
      // 列表放前面、九宫格放后面（aa 2026-12-06 定）。
      // 当前激活的那个用主题色高亮；点哪个切哪个。
      final inactiveColor = ThemeDefine.bodyTextColor(context);
      return [
        // kav2：工具栏位置切换（aa 2026-12-09：默认左侧栏；点这
        // 个图标在置顶栏/左侧栏之间切换，放在重启图标前面。图标按当
        // 前位置显示要去的那边：左侧栏时显示横向分栏（切到置顶栏），
        // 置顶栏时显示纵向分栏（切到左侧栏）；点完立即生效，不用重启）。
        _topIconBox(
          children: [
            _topIconButton(
              icon: vertical ? Icons.horizontal_split : Icons.vertical_split,
              color: iconColor(const Color(0xFF7E57C2)),
              tooltip: vertical ? "切换到置顶栏" : "切换到左侧栏",
              onPressed: () {
                SettingManager.getConfig().ui.toolbarPosition =
                    vertical ? "top" : "left";
                SettingManager.setDirty(true);
                setState(() {});
              },
            ),
          ],
        ),
        gap(2),
        // kav2：代理开关前加“重启服务器”图标（aa 2026-12-08：
        // v2rayN 同款重启服务器功能，不换节点、只把代理核心停掉再用
        // 当前配置重新拉起来；服务未运行时点它会提示“服务未在运行”）。
        // kav2：顶栏间距按预览收紧（aa 2026-12-08：真机与预览
        // 相差太多，几项间距太大）。重启图标后 4 → 2，两个开关后
        // 8 → 4，列表图标后 4 → 2；其余图标本来就紧贴着。
        _topIconBox(
          children: [
            _topIconButton(
              icon: Icons.refresh,
              color: iconColor(const Color(0xFF1E88E5)),
              tooltip: "重启服务器",
              onPressed: () => _tableKey.currentState?.restartService(),
            ),
          ],
        ),
        gap(2),
        // No proxy switch here (aa 2026-12-14): node on/off is the
        // shield in the status bar, this bar keeps only TUN.
        _TopBarSwitch(
          label: "TUN",
          getValue: VPNService.getTunSwitchValue,
          onChanged: _onTunToggle,
          pollOnWindows: true,
          // kav2：竖排时标签在上、开关在下（aa 2026-12-09）。
          vertical: vertical,
        ),
        gap(4),
        // kav2：列表/九宫格两个图表按钮为一组、共一个背景框
        // （aa 2026-12-08）。两按钮在框里紧挨着，原来中间 2px
        // 的空去掉了；框与测速组之间留 2px。
        // kav2：竖排时两个图标上下叠、不并排（aa 2026-12-09）。
        // aa 2026-12-30 (A v23): glass shows one icon only,
        // default list; tap switches to chart, tap again back.
        if (vertical && ThemeDefine.appearanceLayout == "glass")
          _topIconBox(
            children: [
              _topIconButton(
                icon: _isGridView ? Icons.grid_view : Icons.view_list,
                tooltip: _isGridView ? "图表视图（点切换列表）" : "列表视图（点切换图表）",
                color: isDark
                    ? Colors.white
                    : const Color(0xFF1A2420),
                onPressed: () => _setViewMode(!_isGridView),
              ),
            ],
          )
        else
        _topIconBox(
          vertical: vertical,
          children: [
            _topIconButton(
              icon: Icons.view_list,
              tooltip: "列表视图",
              color: !_isGridView ? const Color(0xFF00897B) : inactiveColor,
              onPressed: !_isGridView ? null : () => _setViewMode(false),
            ),
            _topIconButton(
              icon: Icons.grid_view,
              tooltip: "图表视图",
              color: const Color(0xFFFB8C00),
              onPressed: _isGridView ? null : () => _setViewMode(true),
            ),
          ],
        ),
        gap(2),
        // kav2：第 79 点：功能栏的两个测延迟图标都取消（aa
        // 2026-12-11）。测当前组延迟走表头“延迟”列那颗测速表
        // （第 78 点），测全部延迟暂无工具栏入口（切到“所有”分
        // 组再点表头那颗即测全部）。第 84 点（aa 2026-12-12）：
        // 功能栏测着时的转圈提示也取消，改成表头那颗测速表图标
        // 本身转圈（绿色，测完恢复），这里不再另显示一个转圈。
        // kav2：代理模式切换（aa 2026-12-08：折叠图标默认贴着前
        // 面文字，不要固定距离）。不用 DropdownButton——它按最宽的那
        // 项（全局代理/绕过大陆）定宽，选“规则”这种短词时箭头离文字
        // 老远；改成 PopupMenuButton，按钮是“文字+箭头”的紧凑 Row，
        // 宽跟着当前选项走，箭头永远贴着文字。
        // aa 2026-12-31: A glass routing moved to bottom bar.
        if (!(glass && vertical)) _routingPopup(vertical: vertical),
        // kav2：规则模式与深色切换之间竖排时留 4px（aa 2026-12-09：
        // 左侧栏间距统一 4px；原来竖排是 0px 紧挨着。横排不动）。
        if (vertical && !glass) gap(4),
        _topIconBox(
          children: [
            _topIconButton(
              icon: isDark ? Icons.light_mode : Icons.dark_mode,
              color: iconColor(const Color(0xFFFFB300)),
              tooltip: isDark ? "浅色模式" : "深色模式",
              onPressed: _toggleTheme,
            ),
          ],
        ),
        gap(2),
        // aa 2026-12-30: appearance theme icon in function bar.
        _topIconBox(
          children: [
            _topIconButton(
              icon: Icons.palette_outlined,
              color: iconColor(const Color(0xFF8E24AA)),
              tooltip: "外观主题",
              onPressed: onTapAppearanceTheme,
            ),
          ],
        ),
        gap(2),
        // kav2：右侧栏开关和设置齿轮也放进中间控件滚动区（aa
        // 2026-12-08：后面两个图标往下移了、全部对齐；设置图标在
        // 缩小版面时也要一样被隐藏、不是锁定不动）。原来它俩在滚动区
        // 外面、直接挂在顶栏 Row 上垂直居中，而滚动区里的图标被底部
        // 8px 留白顶到上面，两边差 6px 左右、看着就是后两个往下掉；
        // 现在全进同一个 Row，同一条基线对齐，窄屏时一起滑走、再
        // 滑回来，跟测延迟/规则/深色这些图标一个待遇。
        // kav2：右侧栏开关也加背景框（aa 2026-12-08：工具图标
        // 都加背景框），单个图标一个框。
        // kav2：功能栏右侧栏图标取消（aa 2026-12-23），
        // 右侧栏本身保留，靠绿色折叠开关收起/展开。
        // kav2：扫码添加（aa 2026-12-11：第 47 点）：设置图标前面
        // 加扫码图标，点它扫码加节点。左侧栏竖着排时在设置上面，置顶
        // 栏横着排时在设置左边；跟设置图标一样，两边共用这一份。
        _topIconBox(
          children: [
            _topIconButton(
              icon: Icons.qr_code_scanner,
              color: iconColor(const Color(0xFFD81B60)),
              tooltip: "扫码添加",
              onPressed: onTapScanQrcode,
            ),
          ],
        ),
        gap(2),
        // kav2：设置齿轮也加背景框（aa 2026-12-08：工具图标
        // 都加背景框），单个图标一个框。
        _topIconBox(
          children: [
            Tooltip(
              message: "设置",
              child: InkWell(
                onTap: onTapSetting,
                borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
                child: Stack(
                  children: [
                    // kav2：设置齿轮跟顶栏图标按钮同尺寸；
                    // 竖排时同步加大到 32px 框、20px 图标
                    // （aa 2026-12-12：最下面的设置图标没同步变大）。
                    SizedBox(
                      width: glass && vertical ? 30 : (vertical ? 32 : 24),
                      height: glass && vertical ? 30 : (vertical ? 32 : 24),
                      child: Icon(
                        Icons.settings_outlined,
                        size: vertical ? 20 : 16,
                        color: iconColor(const Color(0xFF546E7A)),
                      ),
                    ),
                    if (hasSettingBadge)
                      Positioned(
                        left: vertical ? 7 : 5,
                        top: vertical ? 3 : 2,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ];
  }


  /// kav2：分组胶囊栏（aa 2026-12-09：工具栏位置可切换）。
  /// 从 _buildTopBar 里抽出来，置顶栏模式放顶栏第二行、左侧栏模式
  /// 放主区顶部，两边共用同一份。
  Widget _buildPillsBar() {
    final tableGroups = ServerManager.getConfig().items;
    var tableGroupId = _tableGroupId.isEmpty
        ? getCurrentGroupId()
        : _tableGroupId;
    if (tableGroupId == ServerManager.getUrltestGroupId()) {
      tableGroupId = ThemeDefine.kAllGroupsId;
    }
    final showPills = SettingManager.getConfig().ui.showDiversionGroup;
    if (!showPills) {
      return const SizedBox.shrink();
    }
    return GroupPillsBar(
      groups: tableGroups,
      currentGroupId: tableGroupId,
      onSelectGroup: (gid) {
        setState(() {
          _tableGroupId = gid;
        });
      },
      onGroupsChanged: () => setState(() {}),
      // kav2：创建节点（aa 2026-12-07）：分组菜单“创建节点”
      // 里选协议/剪贴板导入，转给表格去建节点并打开编辑框。
      onCreateServer: (gid, type) {
        _tableKey.currentState?.createServer(gid, type);
      },
      onPasteServersToGroup: (gid) {
        _tableKey.currentState?.pasteServersToGroup(gid);
      },
      onImportTextToGroup: (gid, text) {
        _tableKey.currentState?.importTextToGroup(text, gid);
      },
    );
  }

  /// kav2：左侧工具栏（aa 2026-12-09：工具栏位置切到左侧栏）。
  /// 品牌放顶、中间控件竖着叠（共用 _middleControlWidgets 的竖向版），
  /// 控件太多时可上下拖动滚动；分组胶囊不在这里，留在主区顶部。
  Widget _buildLeftToolbar(bool hasSettingBadge) {
    // kav2：只为测延迟启动的服务不算已连接（aa 2026-12-09：
    // 只有双击节点才连接，测延迟时图标不转、状态不显示已连接）。
    final connected =
        _state == FlutterVpnServiceState.connected &&
        !Biz.isTestOnlyServiceStart;
    // kav2：左侧栏 KA-V2 字缩小（aa 2026-12-09：原来 22 号字
    // 在 64px 栏里放不下、折成“KA-”/“V2”两行；改 14 号、一行显示、
    // 居中）。品牌图标已在上面，字只是辅助。
    final titleStyle = TextStyle(
      fontSize: ThemeDefine.scaledFontSize(14),
      fontWeight: ThemeDefine.kFontWeightBody,
      color: ThemeDefine.bodyTextColor(context),
    );
    final layout = ThemeDefine.appearanceLayout;
    final glass = layout == "glass";
    final controls = _middleControlWidgets(
      vertical: true,
      hasSettingBadge: hasSettingBadge,
    );
    return Container(
      width: layout == "navy"
          ? 72
          : layout == "apple"
              ? 84
              : glass
                  ? 44
                  : 64,
      margin: const {"apple", "warm", "forest"}.contains(layout)
          ? const EdgeInsets.fromLTRB(10, 10, 0, 10)
          : EdgeInsets.zero,
      padding: glass
          ? const EdgeInsets.fromLTRB(6, 12, 6, 10)
          : const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: BoxDecoration(
        color: ThemeDefine.webToolbar(context),
        gradient: glass
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: ThemeDefine.isLightTheme(context)
                    ? [
                        ThemeDefine.panelColor(const Color(0x8CD9F2E6)),
                        ThemeDefine.panelColor(const Color(0xB8E4F0EE)),
                        ThemeDefine.panelColor(const Color(0xC7E8ECF8)),
                      ]
                    : [
                        ThemeDefine.panelColor(const Color(0x8C005A4B)),
                        ThemeDefine.panelColor(const Color(0xB8042326)),
                        ThemeDefine.panelColor(const Color(0xC7051622)),
                      ],
              )
            : null,
        borderRadius: const {"apple", "warm", "forest"}.contains(layout)
            ? BorderRadius.circular(ThemeDefine.appearanceRadius)
            : BorderRadius.zero,
        border: Border(
            right: BorderSide(
                color: layout == "navy" || layout == "neon"
                    ? ThemeDefine.accentColor(context)
                    : ThemeDefine.webBorder(context),
                width: layout == "navy" ? 1.5 : 1)),
      ),
      child: Column(
        children: [
          _BrandIcon(spinning: connected && _currentServer.tag.isNotEmpty),
          const SizedBox(height: 4),
          if (glass)
            // aa 2027-01-01: KAV2 normal weight, one horizontal
            // line, always fully shown in the 44px rail.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                "KAV2",
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
                style: titleStyle.copyWith(
                    fontSize: ThemeDefine.scaledFontSize(12),
                    fontWeight: FontWeight.w400,
                    color: ThemeDefine.isLightTheme(context)
                        ? const Color(0xFF1A2420)
                        : Colors.white),
              ),
            )
          else
            Text("KAV2", style: titleStyle, textAlign: TextAlign.center),
          const SizedBox(height: 10),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                // aa 2026-12-30 (A v23): scan sits under the
                // theme icon; settings alone at the bottom.
                children: glass ? controls.sublist(0, controls.length - 1) : controls,
              ),
            ),
          ),
          if (glass) controls.last,
        ],
      ),
    );
  }

  Widget _buildTopBar(bool hasSettingBadge) {
    // kav2：只为测延迟启动的服务不算已连接（aa 2026-12-09：
    // 只有双击节点才连接，测延迟时图标不转、状态不显示已连接）。
    final connected =
        _state == FlutterVpnServiceState.connected &&
        !Biz.isTestOnlyServiceStart;
    // kav2：顶栏中间控件（视图切换起，到深色切换止）。右侧栏开关和
    // 设置齿轮固定在顶栏最右、不参与横向滚动——之前它们排在可滚动 Row
    // 的末尾，窗口一窄就被挤出可视区，用户以为被删了。
    // 测延迟进行中时在按钮旁显示小转圈（之前表头栏里的转圈，栏删了后
    // 指示也没了，这里补回来）。
    List<Widget> buildMiddleControls() =>
        _middleControlWidgets(hasSettingBadge: hasSettingBadge);

    // kav2：分组胶囊单独一行，显示在置顶栏下面（之前跟顶栏挤在
    // 同一行，窗口一窄就把后面的齿轮/右侧栏开关挤出可视区）。
    // 胶囊栏抽成 _buildPillsBar，左侧栏模式也复用它。
    final pills = _buildPillsBar();
    final titleStyle = TextStyle(
      fontSize: ThemeDefine.scaledFontSize(22),
      fontWeight: ThemeDefine.kFontWeightBody,
      color: ThemeDefine.bodyTextColor(context),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: ThemeDefine.webToolbar(context),
        border: Border(bottom: BorderSide(color: ThemeDefine.webBorder(context))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 第一行：置顶栏——品牌固定在左，中间控件靠右排，右侧栏开关和
          // 设置齿轮固定在最右（不参与横向滚动），任何窗口宽度下都可见。
          // 中间控件单独一个横向滚动区：内容不满时靠右贴着齿轮，窗口缩
          // 窄内容超宽时可向左滚动，不会把齿轮挤出可视区、顶栏不换行。
          Row(
            children: [
              _BrandIcon(
                  spinning: connected && _currentServer.tag.isNotEmpty),
              const SizedBox(width: 8),
              Text("KAV2", style: titleStyle),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // kav2：顶栏滑条取消、改直接拖动工具栏（aa
                    // 2026-12-09：滑条占地方又不好看）。Scrollbar
                    // 整个去掉，底部给滑条留的 8px 空位也收掉；改
                    // 用 ScrollConfiguration 让鼠标也能按住拖动横
                    // 向滚动（默认只有触屏能拖、鼠标拖不动），按住
                    // 工具栏空白处左右拖、图标跟着滑动；点图标还是
                    // 点按，不冲突。
                    return ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.mouse,
                          PointerDeviceKind.trackpad,
                          PointerDeviceKind.stylus,
                        },
                      ),
                      child: SingleChildScrollView(
                        controller: _topBarScrollController,
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: constraints.maxWidth,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: buildMiddleControls(),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              // kav2：右侧栏开关和设置齿轮已移进中间控件滚动区
              // （buildMiddleControls 末尾），这里不再单独放一份，
              // 不然窄屏时它俩固定不动、还跟滚动区里的图标上下错位。
            ],
          ),
          // 第二行：分组胶囊单独一行，在置顶栏下面显示。
          if (SettingManager.getConfig().ui.showDiversionGroup) ...[
            const SizedBox(height: 8),
            pills,
          ],
        ],
      ),
    );
  }

  /// kav2：顶栏用的图标按钮——图标 16px 不动、背景框 24px
  /// （原来最小 28px，aa 2026-12-06 说图标间隔太宽）。
  /// 注意：应用主题把 platform 写死成 TargetPlatform.iOS，
  /// ThemeData 默认 materialTapTargetSize 就是 padded，IconButton
  /// 会被 _InputPadding 强行撑到 48×48——之前只传 constraints
  /// 改不掉它，图标之间才隔着 32px 空白。必须用 style 把
  /// tapTargetSize 显式设成 shrinkWrap，按钮才真正是 24×24。
  /// [color] 为空时用默认图标色，传了就用该色（视图切换
  /// 用主题色标出当前激活的那个）。
  Widget _topIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    // kav2：竖排（左侧栏）时图标加大（aa 2026-12-12）：
    // 图标 16→20、按钮 24→32、内边距 4→6；横排保持原样。
    final vertical =
        _effectiveLeftToolbar;
    return Tooltip(
      message: tooltip,
      child: IconButton(
        icon: Icon(icon, size: vertical ? 20 : 16, color: color),
        padding: EdgeInsets.all(vertical ? 6 : 4),
        constraints: BoxConstraints(
          minWidth: vertical ? 32 : 24,
          minHeight: vertical ? 32 : 24,
        ),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
      ),
    );
  }

  /// kav2：顶栏工具图标的背景框（aa 2026-12-08：图标都加背景框，
  /// 框不能太大）。盒子贴着图标走：底色 webPanel、边框 webBorder、
  /// 圆角 6，不加内边距；单个 24px 图标的盒子就是 26px（含边框），
  /// 两个图标一组的盒子就是 50px 宽。组内图标紧挨着、不留空。
  /// 竖排时（aa 2026-12-09：左侧栏里列表/九宫格、两个测速图标
  /// 不要并排、全部竖着叠），盒子改成 Column、图标上下叠。
  Widget _topIconBox({required List<Widget> children, bool vertical = false}) {
    final glass = ThemeDefine.appearanceLayout == "glass" && _effectiveLeftToolbar;
    // aa 2026-12-31: A left icon boxes shrink to 32x32 centered.
    return Container(
      width: glass ? 32 : null,
      height: glass ? 32 : null,
      alignment: glass ? Alignment.center : null,
      decoration: BoxDecoration(
        color: glass
            ? (ThemeDefine.isLightTheme(context)
                ? Colors.black.withValues(alpha: 0.05)
                : Colors.white.withValues(alpha: 0.065))
            : ThemeDefine.webPanel(context),
        border: Border.all(
            color: glass
                ? ThemeDefine.panelColor(const Color(0x218CFFD7))
                : ThemeDefine.webBorder(context)),
        borderRadius:
            BorderRadius.circular(glass ? 7 : ThemeDefine.appearanceRadius),
      ),
      child: vertical
          ? Column(mainAxisSize: MainAxisSize.min, children: children)
          : Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  /// kav2：底部状态栏（网页版效果图）——本地端口 + 当前节点与延迟 +
  /// 测当前节点延迟。点节点文字打开选节点页。
  /// 注意：网页版是静态预览、没有连接开关；Flutter 是真实客户端，盾牌按钮
  /// 是唯一启/停代理的入口（onTapToggle 只在这里调），删掉它用户就没法
  /// 启动代理——所以保留，只按网页版收紧成 28px 紧凑按钮（有意的偏差）。
  Widget _buildStatusBar() {
    final tcontext = Translations.of(context);
    // kav2：只为测延迟启动的服务不算已连接（aa 2026-12-09：
    // 只有双击节点才连接，测延迟时状态栏不显示已连接/连接中）。
    final working =
        _working ||
        (!Biz.isTestOnlyServiceStart &&
            (_state == FlutterVpnServiceState.connecting ||
                _state == FlutterVpnServiceState.disconnecting ||
                _state == FlutterVpnServiceState.reasserting));
    String stateTooltip = "";
    if (working) {
      stateTooltip = tcontext.meta.connecting;
    } else if (_state == FlutterVpnServiceState.connected &&
        !Biz.isTestOnlyServiceStart) {
      stateTooltip = tcontext.meta.connected;
    } else {
      stateTooltip = tcontext.meta.disconnected;
    }
    // kav2：盾牌图标/颜色也按同一口径（aa 2026-12-09：只为测
    // 延迟启动的服务不算已连接，盾牌也要显示红色断开态、不要绿盾）。
    final connected =
        _state == FlutterVpnServiceState.connected &&
        !Biz.isTestOnlyServiceStart;
    final ui = SettingManager.getConfig().ui;
    final proxy = SettingManager.getConfig().proxy;
    final (latencyText, latencyColor) =
        ServerTableCard.latencyStyleOf(_currentServer.latency, context);
    // kav2：状态栏延迟带 ms（表格/卡片只显示数字不带 ms）；
    // -1 / — 不加 ms。
    final latencySuffix = latencyText == "—" || latencyText == "-1"
        ? latencyText
        : "$latencyText ms";
    final isUrltestPlaceholder =
        _currentServer.groupid == ServerManager.getUrltestGroupId() &&
        _currentServer.tag == kOutboundTagUrltest;
    final serverText = _currentServer.tag.isEmpty || isUrltestPlaceholder
        ? "未选择节点"
        : "[${_currentServer.getShowType()}] ${_currentServer.tag} "
              "(${_currentServer.server}:${_currentServer.serverport})";
    // Bottom bar: tight rows, no empty lines (aa 2026-12-14). Row 1
    // local ports, row 2 node + latency on one line, row 3 big shield
    // before the proxy traffic, side by side with it.
    final shieldSize = Platform.isAndroid ? 36.0 : 26.0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "本地:[socks:${proxy.socksLocalPort}] | [http:${proxy.httpLocalPort}]",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: ThemeDefine.scaledFontSize(13),
              fontWeight: ThemeDefine.kFontWeightSecondary,
              color: ThemeDefine.webDim(context),
            ),
          ),
          if (ui.showCurrentServer || ui.showLatency)
            Text.rich(
                TextSpan(
                  children: [
                    if (ui.showCurrentServer)
                      TextSpan(
                        text: serverText,
                        style: TextStyle(
                          color: ThemeDefine.bodyTextColor(context),
                        ),
                      ),
                    if (ui.showLatency &&
                        _currentServer.tag.isNotEmpty &&
                        !isUrltestPlaceholder)
                      TextSpan(
                        text: " 延迟：$latencySuffix",
                        style: TextStyle(color: latencyColor),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: ThemeDefine.scaledFontSize(13),
                  fontWeight: ThemeDefine.kFontWeightBody,
                ),
              ),
          Row(
            children: [
              Tooltip(
                message: stateTooltip,
                child: Semantics(
                  label: stateTooltip,
                  button: true,
                  enabled: !working,
                  toggled: connected,
                  child: IconButton(
                    tooltip: stateTooltip,
                    focusNode: _focusNodeSwitch,
                    iconSize: shieldSize,
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints(
                      minWidth: shieldSize + 10,
                      minHeight: shieldSize + 10,
                    ),
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: working
                        ? null
                        : () async {
                            // kav2 (aa 2026-12-27): feedback
                            // the instant the shield is tapped.
                            // _working was set without setState, so
                            // nothing repainted until the whole
                            // start finished seconds later.
                            setState(() {
                              _working = true;
                            });
                            // kav2 (aa 2026-12-29): let the
                            // spinning ring actually paint before
                            // the synchronous config build in
                            // start() blocks the UI isolate.
                            await WidgetsBinding.instance.endOfFrame;
                            await onTapToggle("switch");
                            if (mounted) {
                              setState(() {
                                _working = false;
                              });
                            }
                          },
                    icon: _ShieldIcon(
                      connected: connected,
                      working: working,
                      size: shieldSize,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: _statusTrafficNotifier,
                  builder: (context, traffic, _) {
                    final latencyOk =
                        latencyText != "—" &&
                        latencyText != "-1" &&
                        latencyText.isNotEmpty;
                    if (!latencyOk || traffic.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    // kav2: tap proxy traffic opens current
                    // connections (aa 2026-12-16 needs the entry).
                    return InkWell(
                      onTap: onConnectionsInfoPressed,
                      child: Text(
                        traffic,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: ThemeDefine.scaledFontSize(13),
                          fontWeight: ThemeDefine.kFontWeightSecondary,
                          color: ThemeDefine.webDim(context),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Tooltip(
                message: "测当前节点延迟",
                child: IconButton(
                  icon: const Icon(Icons.bolt, size: 16),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 20,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () =>
                      _tableKey.currentState?.testCurrentServer(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// kav2：列表/九宫格切换（顶栏），选择记下来下次打开还是它。
  void _setViewMode(bool isGrid) {
    if (_isGridView == isGrid) {
      return;
    }
    setState(() {
      _isGridView = isGrid;
    });
    SettingManager.getConfig().ui.serverTableGridView = _isGridView;
    SettingManager.save();
  }

  /// kav2：浅色/深色切换（顶栏）。深色用默认的深色青。
  void _toggleTheme() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final next = isDark ? ThemeDefine.kThemeLight : ThemeDefine.kThemeDarkTeal;
    // aa 2026-12-31 (revised): light/dark flips the CURRENT
    // appearance theme itself (A glass gets a light variant),
    // it does not restore the default theme. appearanceTheme()
    // derives the variant from ui.theme, layout unchanged.
    if (next == SettingManager.getConfig().ui.theme) {
      return;
    }
    SettingManager.getConfig().ui.theme = next;
    SettingManager.setDirty(true);
    SettingManager.save();
    Provider.of<Themes>(context, listen: false).setTheme(next, true);
    Provider.of<Themes>(context, listen: false).refresh();
    setState(() {});
  }

  /// kav2：代理模式切换（顶栏下拉），逻辑与原 OutboundModeCard 一致。
  Future<void> _setOutboundMode(Mode mode) async {
    final state = await VPNService.getState();
    if (state == FlutterVpnServiceState.invalid ||
        state == FlutterVpnServiceState.connected ||
        state == FlutterVpnServiceState.disconnected) {
      if (mode == proxyModeFromSetting()) {
        return;
      }
      SettingManager.getConfig().setProxyMode(proxyModeName(mode));
      // kav2: leaving global mode turns TUN off (aa 2026-12-16).
      if (mode != Mode.global) {
        SettingManager.getConfig().tun.enable = false;
      }
      SettingManager.save();
      await onOutboundModeChanged(mode);
    }
    setState(() {});
  }

  // kav2: switch v2/ka rule type from mode menu, synced with
  // diversion settings; restart service so it takes effect at once.
  Future<void> _setTsubasaRule() async {
    final ruleSets = SettingManager.getConfig().ruleSets;
    ruleSets.applyTsubasaRouting();
    SettingManager.setDirty(true);
    SettingManager.save();
    setState(() {});
    if (await VPNService.getStarted()) {
      await stop();
      await start("switch", syncProxy: false);
    }
  }

  Future<void> _setRuleType(bool v2, {Mode mode = Mode.rule}) async {
    final ruleSets = SettingManager.getConfig().ruleSets;
    ruleSets.applyNonTsubasaRouting(v2);
    SettingManager.setDirty(true);
    SettingManager.save();
    await _setOutboundMode(mode);
    setState(() {});
    if (await VPNService.getStarted()) {
      await stop();
      await start("switch", syncProxy: false);
    }
  }

  Future<void> _setV2Scheme(String id) async {
    final schemes = V2rayRoutingSchemes.loadSync();
    schemes.currentSchemeId = id;
    await V2rayRoutingSchemes.save();
    // Global scheme opens the system proxy, others close ours
    // (aa 2026-12-14); the scheme rules themselves stay as copied.
    await _setRuleType(
      true,
      mode: id == V2rayRoutingSchemes.kPresetGlobalId
          ? Mode.global
          : Mode.rule,
    );
  }

  /// kav2：顶栏 TUN 开关，复用 TunCard 的完整逻辑。
  /// TUN 只在全局模式生效（aa 2026-12-16 定）：非全局不支持开启
  /// TUN，分流规则按所选规则走、国内直连；开 TUN + 全局才全走节点。
  Future<void> _onTunToggle(bool value) async {
    if (value &&
        SettingManager.getConfig().proxyMode !=
            SettingConfig.proxyModeGlobal) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("TUN 模式"),
          content: const Text(
            "非全局模式不支持开启 TUN。分流规则按所选规则走，"
            "国内网站和软件直连；要全部走节点，先选全局模式再开 TUN。",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("知道了"),
            ),
          ],
        ),
      );
      setState(() {});
      return;
    }
    await TunCard.setEnabled(context, value, onValueChanged: onTunChanged);
  }

  // kav2：右侧栏展开向右展开（aa 2026-12-24 纠正）：展开时
  // 窗口向右变宽露出右侧栏，不占用左边表格面积；折叠时窗口
  // 相应收回。最大化时窗口改不了宽，就在原窗口内展开。
  Future<void> _resizeWindowForRightPanel(double deltaWidth) async {
    if (!PlatformUtils.isPC()) {
      return;
    }
    try {
      if (await windowManager.isMaximized()) {
        return;
      }
      final bounds = await windowManager.getBounds();
      final double newWidth = max(
        SettingConfigItemWindow.kMinWindowSize.width,
        bounds.width + deltaWidth,
      );
      if (newWidth == bounds.width) {
        return;
      }
      await windowManager.setBounds(
        Rect.fromLTWH(bounds.left, bounds.top, newWidth, bounds.height),
      );
    } catch (_) {}
  }

  /// kav2：右侧栏区域（aa 2026-12-19）：默认宽度缩小（240）、
  /// 拖左边线随意调宽并记住、折叠按钮收起成窄条再展开。
  /// kav2：拉宽渐进显示（aa 2026-12-23 纠正）：右侧栏不是到某个
  /// 宽度突然跳出来覆盖/挤压前面内容；表格全部内容（含延迟图标）
  /// 显示全之后，窗口再拉宽多少，右侧栏就从左边一点点露出来多少，
  /// 表格保持全宽不被挤；拉到够宽右侧栏全显，再拉宽表格跟着变宽。
  /// 表格全宽区 = 表格 747 + 左右边距 4 = 751，左侧栏模式再加 64。
  /// 露出顺序：拖宽柄 8 → 右侧栏内容（与表格距离恢复原来，
  /// aa 2026-12-23 纠正：两个空格间距太宽、去掉）。
  Widget _buildRightPanelArea(double windowWidth, bool leftToolbar) {
    final theme = Theme.of(context);
    _rightPanelWidth ??=
        SettingManager.getConfig().ui.rightPanelWidth.toDouble();
    // aa 2026-12-30 (A v23): glass right panel defaults
    // narrower (210) instead of the stored default 240.
    if (ThemeDefine.appearanceLayout == "glass" &&
        _rightPanelWidth == 240) {
      _rightPanelWidth = 210;
    }
    // aa 2027-01-02 (v95 scheme 2): glass info panel minimum
    // 200px; an older stored narrower width is pulled back
    // to 200 on open so text never overlaps or overflows.
    if (ThemeDefine.appearanceLayout == "glass" &&
        _rightPanelWidth! < 200) {
      _rightPanelWidth = 200;
    }
    // aa 2026-12-31: glass node rows sit flush against the
    // info panel, so the drag handle overlays the seam
    // instead of taking an 8px gap; other themes unchanged.
    final bool glassFlush = ThemeDefine.appearanceLayout == "glass";
    // aa 2027-01-02 (v87): glass folded strip narrower so
    // the fold icon sits close to the right scrollbar
    // (about a 6px gap); saved width goes to the table.
    // aa 2027-01-02 (v88): 20 was too narrow and clipped
    // half the fold button; 28 shows the whole chevron
    // centred with a small right margin, gap unchanged.
    final double foldedWidth = glassFlush ? 28 : 36;
    final double totalWidth = _rightPanelFolded
        ? foldedWidth
        : (glassFlush ? _rightPanelWidth! : 8 + _rightPanelWidth!);
    final double tableFullWidth = (leftToolbar ? 64 : 0) + 751;
    // kav2 (aa 2026-12-28): 折叠符号始终贴最右展示，
    // 窗口放大缩小都不藏。
    // aa 2026-12-31: A glass fold button always visible at
    // the far right from first open, and dragging the left
    // edge moves it (progressive reveal clipped the button
    // and made the edge look stuck). Glass wide windows
    // always show the full panel; table yields width.
    final double revealWidth = _rightPanelFolded
        ? totalWidth
        : (_rightPanelForceFull || (glassFlush && windowWidth > 700)
              ? totalWidth
              : (windowWidth - tableFullWidth).clamp(0, totalWidth));
    if (revealWidth <= 0) {
      return const SizedBox.shrink();
    }
    final Widget panel = _rightPanelFolded
        ? Container(
            width: foldedWidth,
            decoration: BoxDecoration(
              // aa 2026-12-31: folded strip keeps the node
              // panel colour in A, not grey.
              gradient: glassFlush
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: ThemeDefine.isLightTheme(context)
                          ? [
                              ThemeDefine.panelColor(const Color(0xFFE3F4EC)),
                              ThemeDefine.panelColor(const Color(0xFFE7F0F4)),
                              ThemeDefine.panelColor(const Color(0xFFECEAF6)),
                            ]
                          : [
                              ThemeDefine.panelColor(const Color(0xFF06231F)),
                              ThemeDefine.panelColor(const Color(0xFF071827)),
                              ThemeDefine.panelColor(const Color(0xFF101736)),
                            ],
                    )
                  : null,
              color: glassFlush
                  ? null
                  : theme.colorScheme.surfaceContainerLow,
              border: Border(
                  left: BorderSide(
                      color: glassFlush
                          ? ThemeDefine.panelColor(const Color(0x298CFFD7))
                          : theme.dividerColor)),
            ),
            child: Column(
              children: [
                IconButton(
                  // aa 2027-01-02 (v88): whole fold button
                  // visible, centred in the strip, not clipped.
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 36),
                  icon: const Icon(
                    Icons.chevron_left,
                    size: 20,
                    color: ThemeDefine.kColorGreenBright,
                  ),
                  tooltip: "展开",
                  onPressed: () {
                    // 窗口向右变宽 (8+栏宽-36)，表格不被挤。
                    final double deltaWidth =
                        (glassFlush ? _rightPanelWidth! : 8 + _rightPanelWidth!) -
                            foldedWidth;
                    setState(() {
                      _rightPanelFolded = false;
                      _rightPanelForceFull = true;
                    });
                    unawaited(_resizeWindowForRightPanel(deltaWidth));
                  },
                ),
              ],
            ),
          )
        : glassFlush
            ? Stack(
                children: [
                  SizedBox(width: _rightPanelWidth, child: _buildRightPanel()),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 8,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.resizeLeftRight,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (details) {
                          setState(() {
                            _rightPanelForceFull = true;
                            _rightPanelWidth =
                                (_rightPanelWidth! - details.delta.dx)
                                    .clamp(200, 560);
                          });
                        },
                        onHorizontalDragEnd: (_) {
                          SettingManager.getConfig().ui.rightPanelWidth =
                              _rightPanelWidth!.round();
                          SettingManager.setDirty(true);
                          SettingManager.save();
                        },
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ],
              )
            : Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (details) {
                    setState(() {
                      _rightPanelForceFull = true;
                      _rightPanelWidth = (_rightPanelWidth! - details.delta.dx)
                          .clamp(180, 560);
                    });
                  },
                  onHorizontalDragEnd: (_) {
                    SettingManager.getConfig().ui.rightPanelWidth =
                        _rightPanelWidth!.round();
                    SettingManager.setDirty(true);
                    SettingManager.save();
                  },
                  child: Container(
                    width: 8,
                    color:
                        ThemeDefine.kColorGreenBright.withValues(alpha: 0.35),
                  ),
                ),
              ),
              SizedBox(width: _rightPanelWidth, child: _buildRightPanel()),
            ],
          );
    if (revealWidth >= totalWidth) {
      return panel;
    }
    // kav2：还没拉够宽时只露出一部分（aa 2026-12-23 渐进显示），
    // 内容保持原宽从左边露出，不挤压表格、不覆盖前面内容。
    return SizedBox(
      width: revealWidth,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: totalWidth,
          maxWidth: totalWidth,
          child: panel,
        ),
      ),
    );
  }

  /// kav2：右侧栏一栏显示全部内容（aa 2026-12-19：三栏改一栏、
  /// 每条信息横线分隔；连接信息也在这里显示）。
  Widget _buildRightPanel() {
    final glass = ThemeDefine.appearanceLayout == "glass";
    return Container(
      margin: ThemeDefine.isCardRowLayout && !glass
          ? const EdgeInsets.fromLTRB(0, 6, 10, 8)
          : EdgeInsets.zero,
      decoration: BoxDecoration(
        // aa 2027-01-02: dark glass info panel matches the
        // approved preview panel layer (deep teal
        // rgba(8,40,38,.72)); white 5% let the page
        // gradient navy show through and read blue.
        color: glass
            ? (ThemeDefine.isLightTheme(context)
                ? Colors.black.withValues(alpha: 0.04)
                : ThemeDefine.panelColor(const Color(0xB8082826)))
            : ThemeDefine.webPanel(context),
        border: ThemeDefine.isCardRowLayout && !glass
            ? Border.all(color: ThemeDefine.webBorderSoft(context))
            : glass
                ? Border(
                    left: BorderSide(
                        color: ThemeDefine.isLightTheme(context)
                            ? ThemeDefine.panelColor(
                                const Color(0x298CFFD7))
                            : ThemeDefine.panelColor(
                                const Color(0x5912D98F))))
                : null,
        borderRadius: BorderRadius.circular(
            ThemeDefine.isCardRowLayout && !glass
                ? ThemeDefine.appearanceRadius
                : 0),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
            ThemeDefine.isCardRowLayout && !glass
                ? ThemeDefine.appearanceRadius
                : 0),
        child: _buildRightPanelInner(),
      ),
    );
  }

  Widget _buildRightPanelInner() {
    return Container(
      decoration: BoxDecoration(
        // A v23: right bar is white 5% over the body gradient;
        // an opaque panel here hid it and read flat green.
        color: ThemeDefine.appearanceLayout == "glass"
            ? Colors.transparent
            : ThemeDefine.webPanel(context),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  // aa 2027-01-01: info panel rows were too
                  // spread out; tighten glass spacing only.
                  padding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical:
                          ThemeDefine.appearanceLayout == "glass" ? 6 : 10),
                  child: Text(
                    "信息",
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              // kav2：信息栏A/B面板一键切换（aa 2027-01-02）：
              // 点一下立刻换、不用进设置不用重启、记住上次选择；
              // 最右边折叠按键依然保留、全部显示。只 A 深色玻璃。
              if (ThemeDefine.appearanceLayout == "glass")
                _infoPanelSwitch(),
              // aa 2026-12-31: fold icon always shown, no
              // background frame.
              Container(
                margin: ThemeDefine.appearanceLayout == "glass"
                    ? const EdgeInsets.only(right: 8)
                    : EdgeInsets.zero,
                child: IconButton(
                icon: Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: ThemeDefine.appearanceLayout == "glass"
                      ? ThemeDefine.panelColor(const Color(0xFF19E59A))
                      : ThemeDefine.kColorGreenBright,
                ),
                tooltip: "折叠",
                onPressed: () {
                  // 窗口相应收回展开时加的宽度，表格宽度不变。
                  final double deltaWidth =
                      (ThemeDefine.appearanceLayout == "glass" ? 28 : 36) -
                          (ThemeDefine.appearanceLayout == "glass"
                              ? _rightPanelWidth!
                              : 8 + _rightPanelWidth!);
                  setState(() {
                    _rightPanelFolded = true;
                    _rightPanelForceFull = false;
                  });
                  unawaited(_resizeWindowForRightPanel(deltaWidth));
                },
                ),
              ),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: _buildRightPanelBody(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panelSection(String title, List<Widget> children) {
    final glass = ThemeDefine.appearanceLayout == "glass";
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(
              top: glass ? 6 : 12, bottom: glass ? 3 : 6),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: ThemeDefine.appearanceLayout == "glass"
                  ? (ThemeDefine.isLightTheme(context)
                      ? const Color(0xFF24352E)
                      : ThemeDefine.panelColor(const Color(0xFF19E59A)))
                  : ThemeDefine.kColorGreenBright,
            ),
          ),
        ),
        ...children,
        Divider(height: glass ? 8 : 16),
      ],
    );
  }

  // kav2：信息栏A面板｜B面板切换键（aa 2027-01-02），当前用的亮绿。
  Widget _infoPanelSwitch() {
    final style = SettingManager.getConfig().ui.infoPanelStyle;
    final light = ThemeDefine.isLightTheme(context);
    Widget seg(String value, String label) {
      final on = style == value;
      return InkWell(
        onTap: () {
          if (on) {
            return;
          }
          SettingManager.getConfig().ui.infoPanelStyle = value;
          SettingManager.setDirty(true);
          SettingManager.save();
          setState(() {});
        },
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: _infoNarrow ? 12 : 10, vertical: 5),
          color: on
              ? ThemeDefine.panelColor(const Color(0xFF12D98F))
              : Colors.transparent,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: on
                  ? const Color(0xFF04231A)
                  : (light
                      ? const Color(0xFF3D5A4E)
                      : ThemeDefine.panelColor(const Color(0xFF9FD8C3))),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: light
            ? Colors.black.withValues(alpha: 0.05)
            : Colors.white.withValues(alpha: 0.08),
        border: Border.all(
            color: ThemeDefine.panelColor(const Color(0x7312D98F))),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          seg("a", _infoNarrow ? "A" : "A 面板"),
          seg("b", _infoNarrow ? "B" : "B 面板"),
        ]),
      ),
    );
  }

  List<Widget> _buildRightPanelBody() {
    final glass = ThemeDefine.appearanceLayout == "glass";
    // kav2：A 深色玻璃信息栏图形化（aa 2027-01-02）：信息栏A面板
    // （圆环占比）/ 信息栏B面板（波浪曲线）一键切换、数据每秒实时
    // 跟随真实计数；其他主题保持原样不变。
    if (glass) {
      return [
        ValueListenableBuilder<int>(
          valueListenable: _infoTick,
          builder: (context, _, _) =>
              SettingManager.getConfig().ui.infoPanelStyle == "b"
                  ? _infoPanelB()
                  : _infoPanelA(),
        ),
        const SizedBox(height: 10),
      ];
    }
    final rowStyle = TextStyle(height: glass ? 1.3 : null);
    final ui = SettingManager.getConfig().ui;
    return [
      _panelSection("信息", [
        _labeledNotifier("运行时间", _widgetOptions.runtimeInfo),
        _labeledNotifier("内存", _widgetOptions.memoryInfo),
        _labeledNotifier("连接数", _widgetOptions.connectionsInfo),
      ]),
      _panelSection("当前代理", [
        if (ui.showCurrentServer)
          Text("当前节点：${_currentServer.tag}", style: rowStyle),
        if (ui.showLatency)
          Text(
            "延迟：${_currentServer.latency.isEmpty ? "—" : "${_currentServer.latency} ms"}",
            style: rowStyle,
          ),
        _labeledNotifier("出口 IP", _widgetOptions.outletIpByCurrentSelectedInfo),
      ]),
      _panelSection("当前连接", [
        ValueListenableBuilder<List<ConnectionIn>>(
          valueListenable: _connectionsNotifier,
          builder: (context, connections, _) {
            if (connections.isEmpty) {
              return Text("暂无连接", style: rowStyle);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final con in connections) ...[
                  _connectionItem(con),
                  Divider(height: glass ? 8 : 16),
                ],
              ],
            );
          },
        ),
      ]),
    ];
  }

  // ---- kav2 信息栏A/B面板（aa 2027-01-02）----
  // 两套共用同一份每秒真计数（_infoTick 驱动重建），切换只换样子。
  Color get _infoFg => ThemeDefine.isLightTheme(context)
      ? const Color(0xFF1E2E28)
      : const Color(0xFFEAFFF5);
  Color get _infoMuted => ThemeDefine.isLightTheme(context)
      ? const Color(0xFF5A7268)
      : ThemeDefine.panelColor(const Color(0xFF9FD8C3));
  static const Color _infoGreen = Color(0xFF12D98F);
  static const Color _infoBlue = Color(0xFF38BDF8);
  static const Color _infoYellow = Color(0xFFFBBF24);
  // aa 2027-01-02 (v95 scheme 2): below 240px the A/B info
  // panels switch to a narrow layout (stacked rows, smaller
  // ring/cells); widening restores the normal layout.
  bool get _infoNarrow => (_rightPanelWidth ?? 210) < 240;

  Widget _infoCard(Widget child) {
    final light = ThemeDefine.isLightTheme(context);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: light
            ? Colors.white.withValues(alpha: 0.55)
            : Colors.white.withValues(alpha: 0.06),
        border: Border.all(
            color: light
                ? Colors.black.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.09)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    );
  }

  String _fmtBytes(num v) =>
      ProxyConfUtils.convertTrafficToStringDouble(v);
  String _fmtSpeed(num v) => "${_fmtBytes(v)}/s";
  String get _infoLatencyText => _currentServer.latency.isEmpty
      ? "—"
      : "${_currentServer.latency} ms";
  String get _infoRuntimeText {
    final v = _widgetOptions.runtimeInfo?.notifier.value ?? "";
    return v.isEmpty ? "0:00:00" : v;
  }

  // Runtime progress within the current hour (mini-chart cell).
  double get _infoRuntimeFraction {
    final parts = _infoRuntimeText.split(":").map(int.tryParse).toList();
    if (parts.length != 3 || parts.any((e) => e == null)) {
      return 0;
    }
    final secs = parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    return (secs % 3600) / 3600;
  }

  String _connKind(ConnectionIn con) {
    for (final e in con.chains) {
      final s = e.toLowerCase();
      if (s.contains("block") || s.contains("reject")) {
        return "拦截";
      }
      if (s == "direct" || s.contains("direct")) {
        return "直连";
      }
    }
    return "走节点";
  }

  List<ConnectionIn> get _sortedConnections {
    final list = List<ConnectionIn>.from(_connectionsNotifier.value);
    list.sort((a, b) =>
        (b.upload + b.download).compareTo(a.upload + a.download));
    return list;
  }

  Widget _infoConnectionsCard({required bool withProcess}) {
    final conns = _sortedConnections;
    return _infoCard(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("当前连接 · ${conns.length} 条",
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: _infoFg)),
        const SizedBox(height: 6),
        if (conns.isEmpty)
          Text("暂无连接", style: TextStyle(fontSize: 12, color: _infoMuted)),
        for (final con in conns) ...[
          Builder(builder: (context) {
            final meta = con.metadata;
            final host =
                meta.host.isNotEmpty ? meta.host : meta.destinationIP;
            final process = meta.processPath.isNotEmpty
                ? meta.processPath.split(RegExp(r"[\\/]")).last
                : meta.packageName;
            final kind = _connKind(con);
            final kindColor = kind == "直连"
                ? _infoBlue
                : kind == "拦截"
                    ? _infoYellow
                    : _infoGreen;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        host.isEmpty
                            ? "—"
                            : (meta.destinationPort.isEmpty
                                ? host
                                : "$host:${meta.destinationPort}"),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: _infoFg),
                      ),
                      Text(
                        withProcess && process.isNotEmpty
                            ? "$process · $kind"
                            : kind,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: kindColor),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(_fmtBytes(con.upload + con.download),
                    style: TextStyle(fontSize: 12, color: _infoMuted)),
              ]),
            );
          }),
          Divider(
              height: 1,
              color: ThemeDefine.isLightTheme(context)
                  ? Colors.black.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0.07)),
        ],
      ],
    ));
  }

  // 信息栏A面板：今日流量去向圆环 + 当前节点（延迟上方）+ 六格 + 当前连接。
  Widget _infoPanelA() {
    final ui = SettingManager.getConfig().ui;
    final proxy = ui.infoTodayProxy;
    final direct = ui.infoTodayDirect;
    final block = ui.infoTodayBlock;
    final total = proxy + direct + block;
    String pct(num v) =>
        total <= 0 ? "0%" : "${(v * 100 / total).round()}%";
    final proxyCfg = SettingManager.getConfig().proxy;
    Widget legend(Color color, String name, num v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Container(
                width: 9,
                height: 9,
                decoration:
                    BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 7),
            Expanded(
              child: Text("$name ${pct(v)}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: _infoFg)),
            ),
            const SizedBox(width: 8),
            Text(_fmtBytes(v),
                style: TextStyle(fontSize: 12.5, color: _infoMuted)),
          ]),
        );
    // aa 2027-01-02: six cells become mini charts (scheme 1)
    // with icons; latency/memory curves, conn/down/up bars,
    // runtime progress bar. Same real per-second data.
    Widget cell(String label, String value, IconData icon, Color color,
            {List<num>? history, bool bars = false, double? progress}) =>
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(3),
            padding: EdgeInsets.fromLTRB(
                _infoNarrow ? 8 : 10, 7, _infoNarrow ? 8 : 10, 7),
            decoration: BoxDecoration(
              color: ThemeDefine.isLightTheme(context)
                  ? Colors.white.withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.06),
              border: Border.all(
                  color: ThemeDefine.isLightTheme(context)
                      ? Colors.black.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.09)),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(icon, size: 13, color: color),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: _infoMuted)),
                  ),
                ]),
                const SizedBox(height: 2),
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: _infoNarrow ? 13.5 : 15,
                        fontWeight: FontWeight.bold,
                        color: _infoFg)),
                const SizedBox(height: 4),
                if (progress != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: ThemeDefine.isLightTheme(context)
                          ? Colors.black.withValues(alpha: 0.08)
                          : Colors.white.withValues(alpha: 0.10),
                      color: color,
                    ),
                  )
                else
                  SizedBox(
                    height: 18,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _InfoMiniChartPainter(
                        history: history ?? const [],
                        color: color,
                        bars: bars,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _infoCard(Column(children: [
        Text("今日流量去向",
            style: TextStyle(fontSize: 12, color: _infoMuted)),
        const SizedBox(height: 4),
        _InfoRing(
          proxy: proxy.toDouble(),
          direct: direct.toDouble(),
          block: block.toDouble(),
          totalText: _fmtBytes(total),
          speed: (_infoUpSpeed + _infoDownSpeed).toDouble(),
          fg: _infoFg,
          muted: _infoMuted,
          light: ThemeDefine.isLightTheme(context),
          // aa 2027-01-02: ring a bit smaller (about
          // five sixths), layout unchanged.
          size: _infoNarrow ? 108 : 132,
        ),
        const SizedBox(height: 6),
        legend(_infoGreen, "走节点", proxy),
        legend(_infoBlue, "直连", direct),
        legend(_infoYellow, "拦截", block),
      ])),
      // 当前节点栏在延迟栏上方（aa 2027-01-02）：两排，
      // 第一排当前节点+名称，第二排本地端口+端口；
      // 分流那行取消（底部栏已有预设分流）。
      _infoCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text("当前节点",
                style: TextStyle(fontSize: 12, color: _infoMuted)),
            const SizedBox(width: 8),
            if (_currentServer.tag.isNotEmpty) ...[
              ServerFlag(
                tag: _currentServer.tag,
                server: _currentServer.server,
                outletRegion: _currentServer.outletregion,
                height: 14,
                fallbackColor: _infoFg,
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                  _currentServer.tag.isEmpty
                      ? "未选择"
                      : _currentServer.tag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: _infoFg)),
            ),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Text("本地端口",
                style: TextStyle(fontSize: 12, color: _infoMuted)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  "socks ${proxyCfg.socksLocalPort} · http ${proxyCfg.httpLocalPort}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 12.5, color: _infoFg)),
            ),
          ]),
        ],
      )),
      const SizedBox(height: 7),
      Row(children: [
        cell("延迟", _infoLatencyText, Icons.timer_outlined, _infoGreen,
            history: _infoLatencyHistory),
        cell("连接数", "${_infoConnCount.toInt()}", Icons.link,
            const Color(0xFF2DD4BF),
            history: _infoConnHistory, bars: true),
      ]),
      Row(children: [
        cell("↓ 下行", _fmtSpeed(_infoDownSpeed), Icons.arrow_downward,
            _infoGreen,
            history: _infoDownHistory, bars: true),
        cell("↑ 上行", _fmtSpeed(_infoUpSpeed), Icons.arrow_upward,
            _infoBlue,
            history: _infoUpHistory, bars: true),
      ]),
      Row(children: [
        cell("运行时间", _infoRuntimeText, Icons.schedule, _infoYellow,
            progress: _infoRuntimeFraction),
        cell("内存", _fmtBytes(_infoMemory), Icons.memory,
            const Color(0xFFA78BFA),
            history: _infoMemoryHistory),
      ]),
      _infoConnectionsCard(withProcess: true),
    ]);
  }

  // 信息栏B面板：顶部实时流量波浪（近60秒、实时运动）+ 图标行 + 当前连接。
  Widget _infoPanelB() {
    final ui = SettingManager.getConfig().ui;
    final proxyCfg = SettingManager.getConfig().proxy;
    final tunOn = SettingManager.getConfig().tun.enable;
    Widget iconRow(IconData icon, Widget content) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Icon(icon, size: 18, color: _infoMuted),
            const SizedBox(width: 10),
            Expanded(child: content),
          ]),
        );
    // aa 2027-01-02: down/up are separate cards (not merged),
    // coloured green/blue like the wave, each with its own
    // near-30-second bar chart (scheme 2) and today total.
    Widget speedCard(IconData icon, String label, num speed, num today,
        Color color, List<num> history) {
      return _infoCard(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text("$label ${_fmtSpeed(speed)}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: color)),
              ),
              const SizedBox(width: 8),
              Text("今日 ${_fmtBytes(today)}",
                  style: TextStyle(
                      fontSize: 11,
                      color: color.withValues(alpha: 0.75))),
            ]),
            const SizedBox(height: 6),
            SizedBox(
              height: 26,
              width: double.infinity,
              child: CustomPaint(
                painter: _InfoMiniChartPainter(
                  history: history.length > 30
                      ? history.sublist(history.length - 30)
                      : history,
                  color: color,
                  bars: true,
                ),
              ),
            ),
          ]));
    }

    final divider = Divider(
        height: 1,
        color: ThemeDefine.isLightTheme(context)
            ? Colors.black.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.07));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _infoCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("实时流量（近 60 秒）",
              style: TextStyle(fontSize: 12, color: _infoMuted)),
          const SizedBox(height: 6),
          _InfoWave(
            downHistory: List<num>.from(_infoDownHistory),
            upHistory: List<num>.from(_infoUpHistory),
            downSpeed: _infoDownSpeed.toDouble(),
            upSpeed: _infoUpSpeed.toDouble(),
            peakText: _infoDownHistory.isEmpty
                ? ""
                : "峰值 ${_fmtSpeed(_infoDownHistory.reduce((a, b) => a > b ? a : b))}",
          ),
          const SizedBox(height: 6),
          // aa 2027-01-02: the speed line under the wave
          // duplicated the icon rows below; cancelled,
          // today total stays.
          if (_infoNarrow)
            Text(
                "今日总量 ↓${_fmtBytes(ui.infoTodayDown)}  ↑${_fmtBytes(ui.infoTodayUp)}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: _infoFg))
          else
            Row(children: [
              Text("今日总量",
                  style: TextStyle(fontSize: 12, color: _infoMuted)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    "↓${_fmtBytes(ui.infoTodayDown)}  ↑${_fmtBytes(ui.infoTodayUp)}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12.5, color: _infoFg)),
              ),
            ]),
        ],
      )),
      _infoCard(Column(children: [
        // aa 2027-01-02: B panel node row shows only the
        // flag, node name and latency (no vless/ws/tls).
        Row(children: [
          if (_currentServer.tag.isNotEmpty) ...[
            ServerFlag(
              tag: _currentServer.tag,
              server: _currentServer.server,
              outletRegion: _currentServer.outletregion,
              height: 14,
              fallbackColor: _infoFg,
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
                _currentServer.tag.isEmpty ? "未选择" : _currentServer.tag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: _infoFg)),
          ),
          const SizedBox(width: 8),
          Text(_infoLatencyText,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: _infoGreen)),
        ]),
      ])),
      speedCard(Icons.arrow_downward, "下行", _infoDownSpeed,
          ui.infoTodayDown, _infoGreen, _infoDownHistory),
      speedCard(Icons.arrow_upward, "上行", _infoUpSpeed, ui.infoTodayUp,
          _infoBlue, _infoUpHistory),
      _infoCard(Column(children: [
        iconRow(
          Icons.schedule,
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text("运行时间 $_infoRuntimeText",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: _infoFg)),
            Text("连接数 ${_infoConnCount.toInt()} · 内存 ${_fmtBytes(_infoMemory)}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: _infoMuted)),
            const SizedBox(height: 5),
            SizedBox(
              height: 20,
              width: double.infinity,
              child: CustomPaint(
                painter: _InfoMiniChartPainter(
                  history: _infoConnHistory,
                  color: const Color(0xFF2DD4BF),
                  bars: true,
                ),
              ),
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: (_infoMemory / (256 * 1024 * 1024))
                    .clamp(0.0, 1.0)
                    .toDouble(),
                minHeight: 5,
                backgroundColor: ThemeDefine.isLightTheme(context)
                    ? Colors.black.withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.10),
                color: const Color(0xFFA78BFA),
              ),
            ),
          ]),
        ),
        divider,
        iconRow(
          Icons.alt_route,
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_ruleLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: _infoFg)),
            const SizedBox(height: 5),
            Builder(builder: (context) {
              final total =
                  ui.infoTodayProxy + ui.infoTodayDirect + ui.infoTodayBlock;
              double frac(num v) =>
                  total <= 0 ? 0 : (v / total).clamp(0.0, 1.0).toDouble();
              Widget seg(double f, Color c) => Expanded(
                    flex: (f * 1000).round().clamp(0, 1000),
                    child: Container(height: 6, color: c),
                  );
              return ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: total <= 0
                    ? Container(
                        height: 6,
                        color: ThemeDefine.isLightTheme(context)
                            ? Colors.black.withValues(alpha: 0.08)
                            : Colors.white.withValues(alpha: 0.10))
                    : Row(children: [
                        seg(frac(ui.infoTodayProxy), _infoGreen),
                        seg(frac(ui.infoTodayDirect), _infoBlue),
                        seg(frac(ui.infoTodayBlock), _infoYellow),
                      ]),
              );
            }),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final tag in [
                "socks ${proxyCfg.socksLocalPort}",
                "http ${proxyCfg.httpLocalPort}",
                "TUN ${tunOn ? "开" : "关"}",
              ])
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: ThemeDefine.isLightTheme(context)
                        ? Colors.black.withValues(alpha: 0.06)
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(tag,
                      style: TextStyle(fontSize: 11, color: _infoMuted)),
                ),
            ]),
          ]),
        ),
      ])),
      _infoConnectionsCard(withProcess: false),
    ]);
  }

  Widget _connectionItem(ConnectionIn con) {
    final meta = con.metadata;
    final host = meta.host.isNotEmpty ? meta.host : meta.destinationIP;
    final process = meta.processPath.isNotEmpty
        ? meta.processPath.split(RegExp(r"[\\/]")).last
        : meta.packageName;
    final lines = <String>[
      if (host.isNotEmpty) "$host:${meta.destinationPort}",
      if (meta.sourceIP.isNotEmpty)
        "${meta.sourceIP}:${meta.sourcePort} ${meta.protocol}".trim(),
      if (process.isNotEmpty) process,
      "↑ ${ProxyConfUtils.convertTrafficToStringDouble(con.upload)} "
          "↓ ${ProxyConfUtils.convertTrafficToStringDouble(con.download)}",
      if (con.rule.isNotEmpty)
        con.rulePayload.isEmpty ? con.rule : "${con.rule}=${con.rulePayload}",
      if (con.chains.isNotEmpty) con.chains.join(" → "),
    ];
    return Text(lines.join("\n"),
        style: TextStyle(
            fontSize: 12,
            height: ThemeDefine.appearanceLayout == "glass" ? 1.3 : null));
  }

  Widget _labeledNotifier(String label, HomeWidgetCard1Options? options) {
    if (options == null) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<String>(
      valueListenable: options.notifier,
      builder: (context, value, _) {
        if (value.isEmpty) {
          return const SizedBox.shrink();
        }
        final glass = ThemeDefine.appearanceLayout == "glass";
        return Padding(
          padding: EdgeInsets.only(bottom: glass ? 2 : 4),
          child: Text("$label：$value",
              style: TextStyle(height: glass ? 1.3 : null)),
        );
      },
    );
  }

  BoxDecoration? getBackgroundDecoration() {
    var settingConfig = SettingManager.getConfig();
    if (settingConfig.uiScreen.backgroundImageType ==
        SettingConfigItemUIScreen.backgroundTypeDisable) {
      return null;
    }
    if (settingConfig.uiScreen.backgroundImageType ==
            SettingConfigItemUIScreen.backgroundTypeLocal &&
        settingConfig.uiScreen.backgroundImageLocal.isNotEmpty) {
      return BoxDecoration(
        image: DecorationImage(
          fit: BoxFit.fitHeight,
          image: LocalImageProvider(
            settingConfig.uiScreen.backgroundImageLocal,
          ),
        ),
      );
    }
    if (settingConfig.uiScreen.backgroundImageType ==
            SettingConfigItemUIScreen.backgroundTypeRemote &&
        settingConfig.uiScreen.backgroundImageUrl.isNotEmpty &&
        SettingConfigItemUIScreen.fastCachedImageConfigInited) {
      final backgroundImageUrl = settingConfig.uiScreen.backgroundImageUrl;
      if (_invalidBackgroundImageUrl == backgroundImageUrl) {
        return null;
      }
      final tcontext = Translations.of(context);
      return BoxDecoration(
        image: DecorationImage(
          fit: BoxFit.fitHeight,
          image: FastCachedImageProvider(backgroundImageUrl),
          onError: (Object error, StackTrace? stackTrace) {
            Log.w(
              "fast_cached_network_image background image: $backgroundImageUrl error:${error.toString()}",
            );
            _showNotifyWarningContent(
              "${tcontext.SettingsScreen.backgroundImage}: ${error.toString()}",
              ignorePaused: true,
            );
            unawaited(
              FastCachedImageConfig.deleteCachedImage(
                imageUrl: backgroundImageUrl,
                showLog: false,
              ),
            );
            if (_invalidBackgroundImageUrl == backgroundImageUrl || !mounted) {
              return;
            }
            setState(() {
              _invalidBackgroundImageUrl = backgroundImageUrl;
            });
          },
        ),
      );
    }
    return null;
  }

  KeyEventResult onKeyEvent(FocusNode node, KeyEvent event) {
    //flutter\packages\flutter\lib\src\widgets\focus_traversal.dart  _findNextFocusInDirection
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final focus = FocusScope.of(context).focusedChild;
    if (event.logicalKey == LogicalKeyboardKey.contextMenu) {
      var focus = _focusNodeSwitch;
      focus.requestFocus();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      // kav2：控制器现挂在卡片内部滚动区上，切换列表/九宫格视图的
      // 瞬间可能短暂未挂载，先判 hasClients，免得那一刻按键抛错。
      if (!_scrollController.hasClients) {
        return KeyEventResult.ignored;
      }
      if (focus != null) {
        final key = _widgetOptions.focusToKeys[focus];
        if (key != null) {
          final BuildContext? currentContext = key.currentContext;
          if (currentContext != null) {
            final Size? size = currentContext.size;
            if (size != null) {
              final maxScroll =
                  _scrollController.offset + size.height + 10.ap >
                      _scrollController.position.maxScrollExtent
                  ? _scrollController.position.maxScrollExtent
                  : _scrollController.offset + size.height + 10.ap;
              final minScroll =
                  _scrollController.offset - size.height - 10.ap <
                      _scrollController.position.minScrollExtent
                  ? _scrollController.position.minScrollExtent
                  : _scrollController.offset - size.height - 10.ap;
              _scrollController.animateTo(
                event.logicalKey == LogicalKeyboardKey.arrowDown
                    ? maxScroll
                    : minScroll,
                duration: const Duration(milliseconds: 50),
                curve: Curves.easeOut,
              );
            }
          }
        }
      }
    }

    return KeyEventResult.ignored;
  }

  String getCurrentGroupId() {
    String groupid = _currentServer.groupid;
    if (groupid == ServerManager.getUrltestGroupId()) {
      List<ServerConfigGroupItem> items = ServerManager.getConfig().items;

      if (_currentServerForUrltest.now.isNotEmpty) {
        String newGroupId = "";
        for (var item in items) {
          if (!item.enable) {
            continue;
          }
          for (var server in item.servers) {
            if (server.tag == _currentServerForUrltest.now) {
              newGroupId = item.groupid;
              break;
            }
          }
          if (newGroupId.isNotEmpty) {
            groupid = newGroupId;
            break;
          }
        }
      } else if (items.length == 1) {
        groupid = items[0].groupid;
      }
    }
    return groupid;
  }

  void _showNotify() {
    if (AppLifecycleStateNofity.isPaused()) {
      return;
    }
    List<Notice> notices = NoticeManager.getNotices();
    NoticeItem? noticeItem;
    for (var notice in notices) {
      noticeItem = notice.getFirstUnread();
      if (noticeItem != null) {
        break;
      }
    }
    if (noticeItem == null) {
      return;
    }

    final tcontext = Translations.of(context);
    InAppNotifications.show(
      title: tcontext.meta.notice,
      duration: const Duration(seconds: 60),
      description: noticeItem.title,
      onTap: () {
        onTapNotice(noticeItem!);
      },
    );
  }

  void _showNotifyContent(String content, {bool ignorePaused = false}) {
    if (AppLifecycleStateNofity.isPaused() && !ignorePaused) {
      return;
    }

    final tcontext = Translations.of(context);
    InAppNotifications.show(
      title: tcontext.meta.tips,
      duration: const Duration(seconds: 3),
      description: content,
      onTap: () {
        InAppNotifications.dismiss();
      },
    );
  }

  void _showNotifyWarningContent(String content, {bool ignorePaused = false}) {
    if (AppLifecycleStateNofity.isPaused() && !ignorePaused) {
      return;
    }

    final tcontext = Translations.of(context);
    InAppNotifications.show(
      title: tcontext.meta.tips,
      duration: const Duration(seconds: 3),
      leading: const Icon(Icons.warning, color: Colors.yellow, size: 50),
      description: content,
      onTap: () {
        InAppNotifications.dismiss();
      },
    );
  }
}

/// kav2：顶栏品牌图标（4 号图标 + 离子圈）。
/// 离子圈只在代理开启且有节点生效时转动（网页版效果图），平时静止。
class _BrandIcon extends StatefulWidget {
  const _BrandIcon({required this.spinning});

  final bool spinning;

  @override
  State<_BrandIcon> createState() => _BrandIconState();
}

class _BrandIconState extends State<_BrandIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    duration: const Duration(seconds: 7),
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    if (widget.spinning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(_BrandIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.spinning && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // kav2：品牌图标改小（之前外框 44、核心 34，顶栏里显得太大）。
    return SizedBox(
      width: 32,
      height: 32,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RotationTransition(
            turns: _controller,
            child: CustomPaint(
              size: const Size(32, 32),
              painter: _IonRingPainter(),
            ),
          ),
          // kav2：4 号图标（地球+K，深绿底）直接用代码画，不读
          // assets 里的 app_icon_128.png——那张图是二进制、推不上 GitHub，
          // CI 打出来的包里还是旧紫蓝图标，顶栏一直显示旧图。
          const BrandIconCore(),
        ],
      ),
    );
  }
}

/// Shield node switch icon (aa 2026-12-14, style B): green check
/// shield with a dashed green ring rotating around it while the node
/// is connected, so it is clear at a glance that the node is on and
/// usable; red x shield when off.
class _ShieldIcon extends StatefulWidget {
  const _ShieldIcon({
    required this.connected,
    required this.size,
    this.working = false,
  });

  final bool connected;
  // kav2 (aa 2026-12-27): starting/stopping. Only the outer
  // dashed ring rotates from the tap; the shield icon stays still.
  final bool working;
  final double size;

  @override
  State<_ShieldIcon> createState() => _ShieldIconState();
}

class _ShieldIconState extends State<_ShieldIcon>
    with SingleTickerProviderStateMixin {
  // aa 2027-01-01: outer dashed ring one turn per 4 seconds
  // (was 1.2s, too fast); it still starts the instant tapped.
  late final AnimationController _controller = AnimationController(
    duration: const Duration(seconds: 4),
    vsync: this,
  );

  bool get _spinning => widget.connected || widget.working;

  @override
  void initState() {
    super.initState();
    if (_spinning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(_ShieldIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_spinning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!_spinning && _controller.isAnimating) {
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.connected && !widget.working) {
      return Icon(
        CupertinoIcons.xmark_shield,
        size: widget.size,
        color: Colors.red,
      );
    }
    final shield = Icon(
      CupertinoIcons.checkmark_shield,
      size: widget.size,
      color: Colors.green,
    );
    return SizedBox(
      width: widget.size + 10,
      height: widget.size + 10,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          RotationTransition(
            turns: _controller,
            child: CustomPaint(
              size: Size(widget.size + 8, widget.size + 8),
              painter: _DashedRingPainter(),
            ),
          ),
          // aa 2026-12-27: only the outer dashed ring rotates,
          // during connecting and while connected; the shield
          // icon inside never rotates.
          shield,
        ],
      ),
    );
  }
}

/// Dashed circle ring rotating around the connected shield.
class _DashedRingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.green
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final rect = Offset.zero & size;
    const dashCount = 10;
    const sweep = 3.141592653589793 * 2 / dashCount;
    for (int i = 0; i < dashCount; i++) {
      canvas.drawArc(rect.deflate(1), i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// kav2：模式地球图标（aa 2026-12-09：规则模式图标统一用预览图里
/// 的网格地球图标 Icons.public；代理未启用蓝色、启用绿色并转动）。
/// 停转时复位到 0 度，避免地球图标停在倾斜角度。
class _ModeGlobeIcon extends StatefulWidget {
  const _ModeGlobeIcon({required this.spinning, required this.color});

  final bool spinning;
  final Color color;

  @override
  State<_ModeGlobeIcon> createState() => _ModeGlobeIconState();
}

class _ModeGlobeIconState extends State<_ModeGlobeIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    duration: const Duration(seconds: 3),
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    if (widget.spinning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(_ModeGlobeIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.spinning && _controller.isAnimating) {
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: Icon(Icons.public, size: 18, color: widget.color),
    );
  }
}

/// kav2：离子圈——一圈轨道圆 + 五边形连线 + 5 个小圆点（网页版效果图）。
class _IonRingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 3;
    final orbitPaint = Paint()
      ..color = Colors.green.withAlpha(90)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(center, radius, orbitPaint);
    final dotPaint = Paint()..color = ThemeDefine.kColorGreenBright;
    // 五边形连线：把 5 个小圆点按顺序连起来。
    final linePaint = Paint()
      ..color = Colors.green.withAlpha(120)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final points = <Offset>[];
    for (int i = 0; i < 5; i++) {
      final angle = (i / 5) * 2 * pi - pi / 2;
      points.add(center + Offset(cos(angle) * radius, sin(angle) * radius));
    }
    final path = Path()..moveTo(points[0].dx, points[0].dy);
    for (int i = 1; i < 5; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    path.close();
    canvas.drawPath(path, linePaint);
    for (final pos in points) {
      canvas.drawCircle(pos, 2.2, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// kav2：顶栏用的紧凑开关（代理/TUN），直接读真实状态，不经过首页卡片。
class _TopBarSwitch extends StatefulWidget {
  const _TopBarSwitch({
    required this.label,
    required this.getValue,
    required this.onChanged,
    this.pollOnWindows = false,
    this.vertical = false,
  });

  final String label;
  final Future<bool> Function() getValue;
  final Future<void> Function(bool value) onChanged;
  final bool pollOnWindows;
  // kav2：竖排（aa 2026-12-09：左侧栏里标签和开关各占一行、
  // 不并排）。默认 false（置顶栏横排不变）。
  final bool vertical;

  @override
  State<_TopBarSwitch> createState() => _TopBarSwitchState();
}

class _TopBarSwitchState extends State<_TopBarSwitch> {
  bool _value = false;
  bool _loaded = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    // kav2：Windows 上系统代理可能被外部改掉，每秒轮询一次保持同步
    // （与原 SystemProxyCard 的做法一致）。
    if (widget.pollOnWindows && (Platform.isWindows || Platform.isAndroid)) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    }
  }

  Future<void> _refresh() async {
    final value = await widget.getValue();
    if (!mounted) {
      return;
    }
    setState(() {
      _value = value;
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labelWidget = InkWell(
      borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
      child: Text(widget.label,
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              // aa 2026-12-31: TUN white in dark glass,
              // dark in light glass; other panels keep orange.
              color: ThemeDefine.appearanceLayout == "glass"
                  ? (ThemeDefine.isLightTheme(context)
                      ? const Color(0xFF1A2420)
                      : Colors.white)
                  : const Color(0xFFFB8C00))),
    );
    // kav2：开关改成手绘迷你开关（原来 Switch.adaptive +
    // Transform.scale(0.7) 是错的：M3 原生开关布局约 60×48、轨道
    // 51×31，0.7 缩放后视觉仍约 42×34，塞在 26×20 的盒子里向左右
    // 各溢出约 8px——Transform 只缩放绘制、不裁剪，溢出的开关就盖
    // 住了左边的“代理/TUN”文字和右边的控件，这就是重叠的根因；之前
    // 注释写的“默认 36×20、缩放后 25×14”是错的）。
    // 迷你开关轨道 26×13，高度和 13px 标签字同高；点按区 30×20，
    // 视觉本身不溢出；开是主题绿、关是灰。
    final switchWidget = _MiniSwitch(
      value: _value,
      enabled: _loaded,
      onChanged: (value) async {
        await widget.onChanged(value);
        await _refresh();
      },
    );
    // kav2：竖排时标签在上、开关在下，各占一行、居中
    // （aa 2026-12-09：左侧栏里代理/TUN 标签和开关不要并排）。
    if (widget.vertical) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          labelWidget,
          const SizedBox(height: 2),
          switchWidget,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        labelWidget,
        const SizedBox(width: 4),
        switchWidget,
      ],
    );
  }
}

/// kav2：顶栏用的迷你开关——轨道 26×13（和 13px 标签字同高），
/// 白色圆点滑块，140ms 滑动动画；开是主题绿、关是灰。
/// 点按区 30×20（比视觉大一圈、好点中），视觉本身不溢出、不盖文字。
class _MiniSwitch extends StatelessWidget {
  const _MiniSwitch({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // aa 2026-12-31: light glass switch track dark, not green.
    final accent = ThemeDefine.appearanceLayout == "glass" &&
            ThemeDefine.isLightTheme(context)
        ? const Color(0xFF37423C)
        : ThemeDefine.accentColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final offColor = isDark ? Colors.white24 : Colors.black26;
    return Opacity(
      opacity: enabled ? 1.0 : 0.5,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged(!value) : null,
        child: SizedBox(
          width: 30,
          height: 20,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 26,
              height: 13,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
                color: value ? accent : offColor,
              ),
              child: Stack(
                children: [
                  AnimatedAlign(
                    duration: const Duration(milliseconds: 140),
                    alignment: value
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// kav2：信息栏A面板顶部圆环运动（aa 2027-01-02）：三色光点沿虚线
// 轨道绕行、环面流光扫过、中心呼吸发光；流量大时转快光晕亮，
// 没流量时变慢变暗。绿/蓝/黄三段比例固定不旋转、随占比平滑变化。
class _InfoRing extends StatefulWidget {
  const _InfoRing({
    required this.proxy,
    required this.direct,
    required this.block,
    required this.totalText,
    required this.speed,
    required this.fg,
    required this.muted,
    required this.light,
    this.size = 158,
  });
  final double proxy;
  final double direct;
  final double block;
  final String totalText;
  final double speed;
  final Color fg;
  final Color muted;
  final bool light;
  final double size;

  @override
  State<_InfoRing> createState() => _InfoRingState();
}

class _InfoRingState extends State<_InfoRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _angle = 0;
  Duration _last = Duration.zero;
  // 三色环显示值（aa 2027-01-02）：向真实累计值平滑靠拢，
  // 三段随占比平滑伸缩；数字与图例仍显示真实值。
  late double _shownProxy;
  late double _shownDirect;
  late double _shownBlock;

  @override
  void initState() {
    super.initState();
    _shownProxy = widget.proxy;
    _shownDirect = widget.direct;
    _shownBlock = widget.block;
    _controller = AnimationController(
        vsync: this, duration: const Duration(seconds: 1))
      ..addListener(_tick)
      ..repeat();
  }

  void _tick() {
    final now = _controller.lastElapsedDuration ?? Duration.zero;
    var dt = (now - _last).inMicroseconds / 1000000.0;
    _last = now;
    if (dt < 0 || dt > 0.5) {
      dt = 0.016;
    }
    // 约 9 秒一圈打底；速度越快转得越快（最高约 3 倍）。
    final boost = (widget.speed / (512 * 1024)).clamp(0.0, 2.0);
    _angle += dt * (2 * pi / 9) * (0.35 + boost);
    final f = 1 - exp(-dt * 4);
    _shownProxy += (widget.proxy - _shownProxy) * f;
    _shownDirect += (widget.direct - _shownDirect) * f;
    _shownBlock += (widget.block - _shownBlock) * f;
    if ((widget.proxy - _shownProxy).abs() < 0.5) {
      _shownProxy = widget.proxy;
    }
    if ((widget.direct - _shownDirect).abs() < 0.5) {
      _shownDirect = widget.direct;
    }
    if ((widget.block - _shownBlock).abs() < 0.5) {
      _shownBlock = widget.block;
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glow = (widget.speed / (512 * 1024)).clamp(0.15, 1.0).toDouble();
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: CustomPaint(
        painter: _InfoRingPainter(
          proxy: _shownProxy,
          direct: _shownDirect,
          block: _shownBlock,
          angle: _angle,
          glow: glow,
          light: widget.light,
        ),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(widget.totalText,
                style: TextStyle(
                    fontSize: 20 * widget.size / 158,
                    fontWeight: FontWeight.bold,
                    color: widget.fg)),
            Text("总流量",
                style: TextStyle(fontSize: 11, color: widget.muted)),
          ]),
        ),
      ),
    );
  }
}

class _InfoRingPainter extends CustomPainter {
  _InfoRingPainter({
    required this.proxy,
    required this.direct,
    required this.block,
    required this.angle,
    required this.glow,
    required this.light,
  });
  final double proxy;
  final double direct;
  final double block;
  final double angle;
  final double glow;
  final bool light;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final orbitR = size.width / 2 - 6;
    final ringR = orbitR - 16;
    const green = Color(0xFF12D98F);
    const blue = Color(0xFF38BDF8);
    const yellow = Color(0xFFFBBF24);
    // 虚线轨道
    final orbitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = green.withValues(alpha: light ? 0.35 : 0.45);
    for (var a = 0.0; a < 2 * pi; a += 0.16) {
      canvas.drawArc(Rect.fromCircle(center: center, radius: orbitR), a,
          0.08, false, orbitPaint);
    }
    // 圆环底
    final basePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 17
      ..color = light
          ? Colors.black.withValues(alpha: 0.07)
          : Colors.white.withValues(alpha: 0.08);
    canvas.drawCircle(center, ringR, basePaint);
    // 三色环（aa 2027-01-02）：绿=走节点、蓝=直连、黄=拦截，
    // 与图例三行同色，每段长度按该行占比；位置固定不旋转。
    // 占比极小但有流量的留一小段可见色（整圈 4%），如直连
    // 6.6 KB 对走节点 27.9 MB 时蓝段仍看得见；0 的不画。
    // 其余角度按真实占比分配，百分比与流量数字不改。
    final entries = [
      (proxy, green),
      (direct, blue),
      (block, yellow),
    ].where((e) => e.$1 > 0).toList();
    if (entries.isNotEmpty) {
      final sweeps = List<double>.filled(entries.length, 0);
      if (entries.length == 1) {
        sweeps[0] = 2 * pi;
      } else {
        const minSweep = 2 * pi * 0.04;
        var remainingAngle = 2 * pi;
        var remainingValue =
            entries.fold<double>(0, (sum, e) => sum + e.$1);
        final pending = List<int>.generate(entries.length, (i) => i);
        while (pending.isNotEmpty) {
          final small = pending
              .where((i) =>
                  remainingAngle * entries[i].$1 / remainingValue <
                  minSweep)
              .toList();
          if (small.isEmpty) {
            for (final i in pending) {
              sweeps[i] = remainingAngle * entries[i].$1 / remainingValue;
            }
            break;
          }
          for (final i in small) {
            sweeps[i] = minSweep;
            remainingAngle -= minSweep;
            remainingValue -= entries[i].$1;
            pending.remove(i);
          }
        }
      }
      var start = -pi / 2;
      for (var i = 0; i < entries.length; i++) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 17
          ..strokeCap = StrokeCap.butt
          ..color = entries[i].$2;
        canvas.drawArc(Rect.fromCircle(center: center, radius: ringR),
            start, sweeps[i], false, paint);
        start += sweeps[i];
      }
    }
    // 环面流光（约 3 秒一圈，跟随同一 angle 的 3 倍速）
    final sweepPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 17
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.35 * glow + 0.08);
    canvas.drawArc(Rect.fromCircle(center: center, radius: ringR),
        angle * 3, 0.55, false, sweepPaint);
    // 三色光点绕行
    for (final (offset, color) in [
      (0.0, green),
      (2 * pi / 3, blue),
      (4 * pi / 3, yellow),
    ]) {
      final a = angle + offset - pi / 2;
      final pos =
          center + Offset(cos(a) * orbitR, sin(a) * orbitR);
      canvas.drawCircle(
          pos,
          8,
          Paint()
            ..color = color.withValues(alpha: 0.35 * glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawCircle(pos, 4.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_InfoRingPainter old) =>
      old.angle != angle ||
      old.proxy != proxy ||
      old.direct != direct ||
      old.block != block ||
      old.glow != glow ||
      old.light != light;
}

// kav2：信息栏B面板顶部波浪曲线（aa 2027-01-02）：近 60 秒真实
// 上下行速度，波浪持续向左流动、右边冒出新数据；速度越快波峰
// 越高，没流量变平贴底；线头圆点跟当前速度浮动。
class _InfoWave extends StatefulWidget {
  const _InfoWave({
    required this.downHistory,
    required this.upHistory,
    required this.downSpeed,
    required this.upSpeed,
    this.peakText = "",
  });
  final List<num> downHistory;
  final List<num> upHistory;
  final double downSpeed;
  final double upSpeed;
  final String peakText;

  @override
  State<_InfoWave> createState() => _InfoWaveState();
}

class _InfoWaveState extends State<_InfoWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _phase = 0;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(seconds: 1))
      ..addListener(_tick)
      ..repeat();
  }

  void _tick() {
    final now = _controller.lastElapsedDuration ?? Duration.zero;
    var dt = (now - _last).inMicroseconds / 1000000.0;
    _last = now;
    if (dt < 0 || dt > 0.5) {
      dt = 0.016;
    }
    // 每秒左移一个数据点；有流量时流动感更明显。
    final boost =
        ((widget.downSpeed + widget.upSpeed) / (512 * 1024)).clamp(0.0, 1.0);
    _phase = (_phase + dt * (0.6 + boost)) % 1.0;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 74,
      width: double.infinity,
      child: CustomPaint(
        painter: _InfoWavePainter(
          downHistory: widget.downHistory,
          upHistory: widget.upHistory,
          phase: _phase,
          peakText: widget.peakText,
        ),
      ),
    );
  }
}

class _InfoWavePainter extends CustomPainter {
  _InfoWavePainter({
    required this.downHistory,
    required this.upHistory,
    required this.phase,
    this.peakText = "",
  });
  final List<num> downHistory;
  final List<num> upHistory;
  final double phase;
  final String peakText;

  List<double> _pts(List<num> history) => <double>[
        for (var i = history.length; i < 60; i++) 0,
        for (final v in history) v.toDouble(),
      ];

  Path _smoothPath(Size size, List<double> pts, double maxV) {
    final stepX = size.width / 59;
    Offset pointAt(int i) {
      final x = (i - phase) * stepX;
      final y = size.height - 4 - (pts[i] / maxV) * (size.height - 18);
      return Offset(x, y.clamp(10, size.height - 2));
    }

    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final pt = pointAt(i);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        final prev = pointAt(i - 1);
        final mid = Offset((prev.dx + pt.dx) / 2, (prev.dy + pt.dy) / 2);
        path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
        if (i == pts.length - 1) {
          path.lineTo(pt.dx, pt.dy);
        }
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // aa 2027-01-02 scheme 6: faint grid + green-yellow-blue
    // gradient glowing smooth wave, thin blue upload line,
    // peak marker. Real near-60s data, flows left.
    final grid = Paint()
      ..color = const Color(0xFF12D98F).withValues(alpha: 0.10)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var i = 1; i < 6; i++) {
      final x = size.width * i / 6;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    var maxV = 64 * 1024.0;
    for (final v in [...downHistory, ...upHistory]) {
      if (v > maxV) {
        maxV = v.toDouble();
      }
    }
    final downPts = _pts(downHistory);
    final upPts = _pts(upHistory);
    // Upload: thin blue line underneath.
    final upPath = _smoothPath(size, upPts, maxV);
    canvas.drawPath(
      upPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.85),
    );
    // Download: gradient fill + glowing gradient line.
    final downPath = _smoothPath(size, downPts, maxV);
    final rect = Offset.zero & size;
    const gradient = LinearGradient(colors: [
      Color(0xFF12D98F),
      Color(0xFFFACC15),
      Color(0xFF38BDF8),
    ]);
    final fill = Path.from(downPath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
        fill,
        Paint()
          ..shader = gradient.createShader(rect)
          ..color = Colors.white.withValues(alpha: 0.16));
    canvas.drawPath(
      downPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..shader = gradient.createShader(rect)
        ..color = Colors.white.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      downPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..shader = gradient.createShader(rect),
    );
    // Peak marker + label.
    var peakI = 0;
    for (var i = 0; i < downPts.length; i++) {
      if (downPts[i] > downPts[peakI]) {
        peakI = i;
      }
    }
    if (downPts[peakI] > 0 && peakText.isNotEmpty) {
      final stepX = size.width / 59;
      final px = ((peakI - phase) * stepX).clamp(4.0, size.width - 4);
      final py = (size.height - 4 - (downPts[peakI] / maxV) * (size.height - 18))
          .clamp(10.0, size.height - 2);
      canvas.drawCircle(Offset(px, py), 3.5,
          Paint()..color = const Color(0xFFFACC15));
      final tp = TextPainter(
        text: TextSpan(
          text: peakText,
          style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Color(0xFFFACC15)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tx = (px - tp.width / 2).clamp(0.0, size.width - tp.width);
      final ty = (py - tp.height - 4).clamp(0.0, size.height - tp.height);
      tp.paint(canvas, Offset(tx, ty));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InfoWavePainter old) =>
      old.phase != phase ||
      old.downHistory != downHistory ||
      old.upHistory != upHistory ||
      old.peakText != peakText;
}

// aa 2027-01-02: mini chart for A six cells / B bar cards.
// bars=true draws near-history bars, otherwise a smooth curve
// with fill. Empty/flat history draws a flat baseline.
class _InfoMiniChartPainter extends CustomPainter {
  _InfoMiniChartPainter({
    required this.history,
    required this.color,
    this.bars = false,
  });
  final List<num> history;
  final Color color;
  final bool bars;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }
    var maxV = 0.0;
    for (final v in history) {
      if (v > maxV) {
        maxV = v.toDouble();
      }
    }
    if (maxV <= 0) {
      canvas.drawLine(
        Offset(0, size.height - 1),
        Offset(size.width, size.height - 1),
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..strokeWidth = 1.5,
      );
      return;
    }
    if (bars) {
      final n = history.length.clamp(1, 60);
      final slot = size.width / n;
      final barW = (slot * 0.62).clamp(1.0, 8.0);
      for (var i = 0; i < n; i++) {
        final v = history[history.length - n + i].toDouble();
        final h = (v / maxV * (size.height - 2)).clamp(1.0, size.height);
        final x = i * slot + (slot - barW) / 2;
        final alpha = 0.35 + 0.65 * (i + 1) / n;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, size.height - h, barW, h),
            const Radius.circular(1.5),
          ),
          Paint()..color = color.withValues(alpha: alpha),
        );
      }
      return;
    }
    final pts = history.map((e) => e.toDouble()).toList();
    final stepX = pts.length <= 1 ? size.width : size.width / (pts.length - 1);
    Offset pointAt(int i) => Offset(
          i * stepX,
          (size.height - 2 - (pts[i] / maxV) * (size.height - 5))
              .clamp(1.0, size.height - 1),
        );
    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final pt = pointAt(i);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        final prev = pointAt(i - 1);
        final mid = Offset((prev.dx + pt.dx) / 2, (prev.dy + pt.dy) / 2);
        path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
        if (i == pts.length - 1) {
          path.lineTo(pt.dx, pt.dy);
        }
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
        fill, Paint()..color = color.withValues(alpha: 0.16));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_InfoMiniChartPainter old) =>
      old.history != history || old.color != color || old.bars != bars;
}
