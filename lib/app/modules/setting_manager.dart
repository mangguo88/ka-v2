// ignore_for_file: empty_catches

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:country/country.dart' as country;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:kav2/app/runtime/type_checker.dart';
import 'package:kav2/app/utils/accessibility_utils.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/cloudflare_warp_api.dart';
import 'package:kav2/app/utils/convert_utils.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/network_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/singbox_config_builder.dart';
import 'package:kav2/app/utils/singbox_outbound.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/widgets/text_field.dart';

Map<String, dynamic> removeNotMap(Map<String, dynamic> object) {
  object.removeWhere((key, value) {
    return value == null || value is! Map<String, dynamic>;
  });
  return object;
}

//UI
class SettingConfigItemUICloudflareWarp {
  // kav2：WARP 模式（网页版两档）：rule 规则模式（默认，WARP 参与
  // 分流规则、DNS 也走 WARP）/ global 全局（全部流量走 WARP）。
  static const String modeRule = "rule";
  static const String modeGlobal = "global";

  WarpAccount account = WarpAccount();
  String license = "";
  // kav2：全局 WARP 启用开关，默认关。
  bool enable = false;
  // kav2：WARP 模式，默认 rule（规则模式）。
  String mode = modeRule;
  Map<String, dynamic> toJson() => {
    //'account': warpAccount,
    'license': license,
    'enable': enable,
    'mode': mode,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    // account.fromJson(map["account"]);
    license = map["license"] ?? "";
    enable = map["enable"] ?? false;
    mode = map["mode"] ?? modeRule;
    // kav2：旧值 warp / warp+doh 都迁到 rule（规则模式）。
    if (mode == "warp" || mode == "warp+doh") {
      mode = modeRule;
    }
    if (mode != modeRule && mode != modeGlobal) {
      mode = modeRule;
    }
  }

  static SettingConfigItemUICloudflareWarp fromJsonStatic(
    Map<String, dynamic>? map,
  ) {
    SettingConfigItemUICloudflareWarp config =
        SettingConfigItemUICloudflareWarp();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemUITailscale {
  // kav2：启用开关（默认关）、主机名（默认 "" 表示用自动生成的
  // tailscaleDevice-<系统>）、出口节点（默认 "" 表示不指定；填出口节点名/IP）。
  // 出口节点对应 sing-box 1.12+ Endpoint 形态的 exit_node（string）；
  // advertise_exit_node 语义相反（把自己通告为出口节点），这里不用。
  bool enable = false;
  String authKey = "";
  String hostname = "";
  String exitNode = "";
  Map<String, dynamic> toJson() => {
    'enable': enable,
    'auth_key': authKey,
    'hostname': hostname,
    'exit_node': exitNode,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enable = map["enable"] ?? false;
    authKey = map["auth_key"] ?? "";
    hostname = map["hostname"] ?? "";
    exitNode = map["exit_node"] ?? "";
  }

  static SettingConfigItemUITailscale fromJsonStatic(
    Map<String, dynamic>? map,
  ) {
    SettingConfigItemUITailscale config = SettingConfigItemUITailscale();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemAutobackup {
  // kav2：总开关（默认开）与按天保留（默认 30 天），替代原来的按份数保留。
  bool enable = true;
  bool addProfile = true;
  bool removeProfile = false;
  int retentionDays = 30;

  Map<String, dynamic> toJson() => {
    'enable': enable,
    'add_profile': addProfile,
    'remove_profile': removeProfile,
    'retention_days': retentionDays,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    enable = map["enable"] ?? true;
    addProfile = map["add_profile"] ?? true;
    removeProfile = map["remove_profile"] ?? false;
    retentionDays = map["retention_days"] ?? 30;
  }

  static SettingConfigItemAutobackup fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemAutobackup config = SettingConfigItemAutobackup();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemStatistics {
  static int kMaxCacheDays = 30;
  bool enable = false;
  bool dataDesensitize = true;
  int cacheDays = 7;
  int? cacheSizeLimitMB = 1024; //1G

  Map<String, dynamic> toJson() => {
    'enable': enable,
    'data_desensitize': dataDesensitize,
    'cache_days': cacheDays,
    'cache_size_limit_mb': cacheSizeLimitMB,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enable = map["enable"] ?? false;
    dataDesensitize = map["data_desensitize"] ?? true;
    cacheDays = map["cache_days"] ?? 7;
    if (cacheDays < 1) {
      cacheDays = 1;
    }
    if (cacheDays > kMaxCacheDays) {
      cacheDays = kMaxCacheDays;
    }
    cacheSizeLimitMB = map["cache_size_limit_mb"] ?? 1024;
  }

  static SettingConfigItemStatistics fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemStatistics config = SettingConfigItemStatistics();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemUI {
  String theme = "light";
  // kav2：主题色（7 种拾取器，见 ThemeDefine.kThemeAccents），默认绿色。
  String themeAccent = "green";
  // kav2：外观主题（aa 2026-12-29 选定 8 套 + 默认主题）与自定义色彩。
  String appearanceTheme = "default";
  String customThemeColor = "";
  // kav2：创建主题（aa 2026-12-31）：保存为我的主题真保存，
  // JSON 数组字符串，每条 {name, theme, color}，在创建主题栏查看/使用。
  String createdThemes = "";
  bool autoOrientation = false;
  bool hideDockIcon = false; //macos
  bool excludeFromRecent = false; // android
  bool wakeLock = false; //android
  bool hideVpn =
      false; //ios https://github.com/seniorbruce721/surge/blob/0a53e57f23445a3e6f4f59b10a4c83eae4378e38/%E7%A5%9E%E6%9C%BApro#L52   Wi-Fi状态下正常生效，数据连接模式下需禁用IPV6 VIF设置才可生效?
  bool disableFontScaler = false;
  bool accessibility = AccessibilityUtils.getAccessibilityEnabled();
  bool hideAfterLaunch = false;
  String netCheckDomain = "google.com";
  String diversionRuleDetectDomain = "google.com";
  bool tvMode = false; // Initialize with a default value

  // kav2：首页节点表格各列宽度（JSON 字符串），拖动表头分隔线后保存。
  String serverTableColumnWidths = "";

  // kav2：首页节点表格视图模式（false=列表，true=九宫格）与九宫格卡片宽度。
  bool serverTableGridView = false;
  int serverGridCardWidth = 164;

  // kav2：首页显示开关（当前节点/实时速度/延迟/分流分组），默认全显。
  bool showCurrentServer = true;
  bool showSpeed = true;
  bool showLatency = true;
  bool showDiversionGroup = true;

  // kav2：字体大小倍率（设置页“界面”组“字体大小”：0.9 小 / 1.0 标准 /
  // 1.15 大 / 1.3 特大，默认 1.0 即现在字号不变；表格/九宫格/胶囊/
  // 状态栏的字号都乘这个倍率，改完立即生效，不用重启）。
  double fontScale = 1.0;

  // kav2：工具栏位置（aa 2026-12-09：设置里加工具栏位置切换，
  // 两种模式——left 左侧栏显示（默认）、top 置顶栏显示（工具栏竖着
  // 放左边）。改完立即生效，不用重启。
  String toolbarPosition = "left";

  // kav2：右侧信息栏宽度（aa 2026-12-19：默认缩小、拖边线调宽记住）。
  int rightPanelWidth = 240;

  // kav2：信息栏面板样式（aa 2027-01-02）：a=信息栏A面板（圆环占比），
  // b=信息栏B面板（波浪曲线），信息栏顶部一键切换、记住上次选择。
  String infoPanelStyle = "a";
  // kav2：今日流量累计（aa 2027-01-02 信息栏A/B面板）：底层只有本次
  // 运行总量，这里按每秒增量累加并存盘，按天清零。proxy/direct/block
  // 为上下行合计，up/down 为今日上行/下行总量。
  String infoTrafficDate = "";
  int infoTodayUp = 0;
  int infoTodayDown = 0;
  int infoTodayProxy = 0;
  int infoTodayDirect = 0;
  int infoTodayBlock = 0;

  Map<String, dynamic> toJson() => {
    'theme': theme,
    'theme_accent': themeAccent,
    'appearance_theme': appearanceTheme,
    'custom_theme_color': customThemeColor,
    'created_themes': createdThemes,
    'server_table_column_widths': serverTableColumnWidths,
    'server_table_grid_view': serverTableGridView,
    'server_grid_card_width': serverGridCardWidth,
    'show_current_server': showCurrentServer,
    'show_speed': showSpeed,
    'show_latency': showLatency,
    'show_diversion_group': showDiversionGroup,
    'font_scale': fontScale,
    'toolbar_position': toolbarPosition,
    'right_panel_width': rightPanelWidth,
    'info_panel_style': infoPanelStyle,
    'info_traffic_date': infoTrafficDate,
    'info_today_up': infoTodayUp,
    'info_today_down': infoTodayDown,
    'info_today_proxy': infoTodayProxy,
    'info_today_direct': infoTodayDirect,
    'info_today_block': infoTodayBlock,
    'auto_orientation': autoOrientation,
    'hide_dock_icon': hideDockIcon,
    'exclude_from_recent': excludeFromRecent,
    'wake_lock': wakeLock,
    'hide_vpn': hideVpn,
    'disable_font_scaler': disableFontScaler,
    'accessibility': accessibility,
    'hide_after_launch': hideAfterLaunch,
    'net_check_domain': netCheckDomain,
    'diversion_rule_detect_domain': diversionRuleDetectDomain,
    'tv_mode': tvMode,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    theme = map["theme"] ?? "";
    themeAccent = map["theme_accent"] ?? "green";
    appearanceTheme = map["appearance_theme"] ?? "default";
    customThemeColor = map["custom_theme_color"] ?? "";
    createdThemes = map["created_themes"] ?? "";
    serverTableColumnWidths = map["server_table_column_widths"] ?? "";
    serverTableGridView = map["server_table_grid_view"] ?? false;
    serverGridCardWidth = map["server_grid_card_width"] ?? 164;
    showCurrentServer = map["show_current_server"] ?? true;
    showSpeed = map["show_speed"] ?? true;
    showLatency = map["show_latency"] ?? true;
    showDiversionGroup = map["show_diversion_group"] ?? true;
    fontScale = (map["font_scale"] as num?)?.toDouble() ?? 1.0;
    // kav2：字体倍率只认 0.9/1.0/1.15/1.3 四档，非法值回落到 1.0。
    if (fontScale != 0.9 &&
        fontScale != 1.0 &&
        fontScale != 1.15 &&
        fontScale != 1.3) {
      fontScale = 1.0;
    }
    // kav2：工具栏位置只认 top/left，非法值回落到 left。
    toolbarPosition = map["toolbar_position"] ?? "left";
    rightPanelWidth = (map["right_panel_width"] as num?)?.toInt() ?? 240;
    infoPanelStyle = map["info_panel_style"] ?? "a";
    if (infoPanelStyle != "a" && infoPanelStyle != "b") {
      infoPanelStyle = "a";
    }
    infoTrafficDate = map["info_traffic_date"] ?? "";
    infoTodayUp = (map["info_today_up"] as num?)?.toInt() ?? 0;
    infoTodayDown = (map["info_today_down"] as num?)?.toInt() ?? 0;
    infoTodayProxy = (map["info_today_proxy"] as num?)?.toInt() ?? 0;
    infoTodayDirect = (map["info_today_direct"] as num?)?.toInt() ?? 0;
    infoTodayBlock = (map["info_today_block"] as num?)?.toInt() ?? 0;
    if (toolbarPosition != "top" && toolbarPosition != "left") {
      toolbarPosition = "left";
    }
    autoOrientation = map["auto_orientation"] ?? false; // Default value
    hideDockIcon = map["hide_dock_icon"] ?? false;
    excludeFromRecent = map["exclude_from_recent"] ?? false;
    wakeLock = map["wake_lock"] ?? false;
    hideVpn = map["hide_vpn"] ?? false;
    disableFontScaler = map["disable_font_scaler"] ?? false;
    accessibility =
        map["accessibility"] ?? AccessibilityUtils.getAccessibilityEnabled();
    hideAfterLaunch = map["hide_after_launch"] ?? false;
    netCheckDomain = map["net_check_domain"] ?? "google.com";
    diversionRuleDetectDomain =
        map["diversion_rule_detect_domain"] ?? "google.com";
    if (Platform.isAndroid) {
      tvMode = map["tv_mode"] ?? false; // Default value
      TextFieldEx.popupEdit = tvMode;
    }

    switch (theme) {
      case "black":
      case "dark":
        theme = "dark";
        break;
      case "white":
      case "light":
        theme = "light";
        break;
      case "system":
        theme = "system";
        break;
      // kav2 新增配色：原样保留，不被重置为 light。
      case "dark_teal":
      case "dark_green":
      case "dark_blue":
        break;
      default:
        theme = "light";
        break;
    }
  }

  static SettingConfigItemUI fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemUI config = SettingConfigItemUI();
    config.fromJson(map);
    return config;
  }

  static Future<bool> maybeTv() async {
    if (Platform.isAndroid) {
      final deviceInfo = await DeviceInfoPlugin().deviceInfo;
      if (deviceInfo is AndroidDeviceInfo) {
        final systemFeatures = deviceInfo.systemFeatures;
        if (systemFeatures.contains("android.hardware.type.television") ||
            systemFeatures.contains("android.software.leanback")) {
          return true;
        }
      }
    }
    return false;
  }
}

class SettingConfigItemWindow {
  static Size kMinWindowSize = Platform.isLinux
      ? const Size(400, 740)
      : const Size(400, 700);
  // kav2：Win 默认打开宽度（aa 2026-12-23）：横向刚好显示
  // 表格全部内容（延迟数值+图标完整露出），表格右边隔两个空格
  // 宽度再显示右侧栏。左侧栏 64 + 表格 747 + 边距 + 间距 16 +
  // 拖宽柄 8 + 右侧栏 240 ≈ 1080。
  static const Size kDefaultWindowSize = Size(1080, 700);
  double x = 0;
  double y = 0;
  double width = 0;
  double height = 0;

  Map<String, dynamic> toJson() => {
    'x': x.toInt(),
    'y': y.toInt(),
    'width': width.toInt(),
    'height': height.toInt(),
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    x = (map["x"] ?? 0).toDouble();
    y = (map["y"] ?? 0).toDouble();
    width = (map["width"] ?? 0).toDouble();
    height = (map["height"] ?? 0).toDouble();
  }

  static SettingConfigItemWindow fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemWindow config = SettingConfigItemWindow();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemUIScreen {
  static const String backgroundTypeLocal = "local";
  static const String backgroundTypeRemote = "remote";
  static const String backgroundTypeDisable = "";
  static bool fastCachedImageConfigInited = false;
  List<String> widgets = [];
  int widgetsAlpha = 255;
  // kav2：节点信息栏背景透明度（aa 2026-12-09：背景图被节点
  // 面板完全遮住，面板要在图片上展示、单独调透明度）。0=全透、
  // 255=不透明，默认 255（与原来一致）。
  int serverTableAlpha = 255;

  bool hideInvalidServerMyProfiles = false;
  bool hideInvalidServerSelectServer = false;
  bool hideInvalidServerDiversionRules = false;
  bool sortServerMyProfiles = false;
  bool sortServerSelectServer = false;
  bool sortServerDiversionRules = false;
  bool selectServerHideRecommand = false;
  bool selectServerHideRecent = false;
  bool selectServerHideFav = false;
  String myLink = "";
  String backgroundImageType = backgroundTypeDisable;
  String backgroundImageUrl = "";
  String backgroundImageLocal = "";

  Map<String, dynamic> toJson() => {
    'widgets': widgets,
    'widgets_alpha': widgetsAlpha,
    'server_table_alpha': serverTableAlpha,
    'hide_invalid_server_my_profiles': hideInvalidServerMyProfiles,
    'hide_invalid_server_select_server': hideInvalidServerSelectServer,
    'hide_invalid_server_diversion_rules': hideInvalidServerDiversionRules,
    'sort_server_my_profiles': sortServerMyProfiles,
    'sort_server_select_server': sortServerSelectServer,
    'sort_server_diversion_rules': sortServerDiversionRules,
    'select_server_hide_recommand': selectServerHideRecommand,
    'select_server_hide_recent': selectServerHideRecent,
    'select_server_hide_fav': selectServerHideFav,
    'my_link': myLink,
    'background_image_type': backgroundImageType,
    'background_image': backgroundImageUrl,
    'background_image_local': backgroundImageLocal,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    widgets = ConvertUtils.getListStringFromDynamic(map["widgets"], true, [])!;
    try {
      widgetsAlpha = map['widgets_alpha'] ?? 255;
    } catch (e) {
      widgetsAlpha = 255;
    }
    if (widgetsAlpha < 0 || widgetsAlpha > 255) {
      widgetsAlpha = 255;
    }
    try {
      serverTableAlpha = map['server_table_alpha'] ?? 255;
    } catch (e) {
      serverTableAlpha = 255;
    }
    if (serverTableAlpha < 0 || serverTableAlpha > 255) {
      serverTableAlpha = 255;
    }

    hideInvalidServerMyProfiles =
        map["hide_invalid_server_my_profiles"] ?? false;
    hideInvalidServerSelectServer =
        map["hide_invalid_server_select_server"] ?? false;
    hideInvalidServerDiversionRules =
        map["hide_invalid_server_diversion_rules"] ??
        map["hide_invalid_server_routing_group_strategy"] ??
        false;
    sortServerMyProfiles = map["sort_server_my_profiles"] ?? false;
    sortServerSelectServer = map["sort_server_select_server"] ?? false;
    sortServerDiversionRules = map["sort_server_diversion_rules"] ?? false;
    selectServerHideRecommand = map["select_server_hide_recommand"] ?? false;
    selectServerHideRecent = map["select_server_hide_recent"] ?? false;
    selectServerHideFav = map["select_server_hide_fav"] ?? false;
    myLink = map["my_link"] ?? "";

    final backgroundImageType_ = map["background_image_type"];
    backgroundImageUrl = map["background_image"] ?? "";
    backgroundImageLocal = map["background_image_local"] ?? "";
    if (backgroundImageType_ == null) {
      if (backgroundImageUrl.isNotEmpty) {
        backgroundImageType = backgroundTypeRemote;
      } else {
        backgroundImageType = backgroundTypeDisable;
      }
    } else {
      if ([
        backgroundTypeLocal,
        backgroundTypeRemote,
        backgroundTypeDisable,
      ].contains(backgroundImageType_)) {
        backgroundImageType = backgroundImageType_;
      }
    }
  }

  static SettingConfigItemUIScreen fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemUIScreen config = SettingConfigItemUIScreen();
    config.fromJson(map);
    return config;
  }

  String getMyLink() {
    const int kMaxLength = 30;
    if (myLink.length > kMaxLength) {
      return "${myLink.substring(0, kMaxLength)}...";
    }
    return myLink;
  }

  static List<int> widgetsAlphaInt = [0, 20, 50, 100, 255];

  int getWidgetAlpha() {
    if (backgroundImageType == backgroundTypeDisable) {
      return 255;
    }
    if (backgroundImageUrl.isEmpty && backgroundImageLocal.isEmpty) {
      return 255;
    }
    if (widgetsAlphaInt.contains(widgetsAlpha)) {
      return widgetsAlpha;
    }
    if (widgetsAlpha < 0 || widgetsAlpha > 255) {
      return 255;
    }
    if (widgetsAlpha >= 0 && widgetsAlpha < 20) {
      return 0;
    }
    if (widgetsAlpha >= 20 && widgetsAlpha < 50) {
      return 20;
    }
    if (widgetsAlpha >= 50 && widgetsAlpha < 100) {
      return 50;
    }
    if (widgetsAlpha >= 100 && widgetsAlpha < 255) {
      return 100;
    }
    return 255;
  }

  // kav2：节点信息栏背景透明度（同 widgetsAlpha 口径：没设背景
  // 图时一律不透明 255；有背景图时按设定值取整到 0/20/50/100/255）。
  static List<int> serverTableAlphaInt = [0, 20, 50, 100, 255];

  int getServerTableAlpha() {
    if (backgroundImageType == backgroundTypeDisable) {
      return 255;
    }
    if (backgroundImageUrl.isEmpty && backgroundImageLocal.isEmpty) {
      return 255;
    }
    if (serverTableAlphaInt.contains(serverTableAlpha)) {
      return serverTableAlpha;
    }
    if (serverTableAlpha < 0 || serverTableAlpha > 255) {
      return 255;
    }
    if (serverTableAlpha >= 0 && serverTableAlpha < 20) {
      return 0;
    }
    if (serverTableAlpha >= 20 && serverTableAlpha < 50) {
      return 20;
    }
    if (serverTableAlpha >= 50 && serverTableAlpha < 100) {
      return 50;
    }
    if (serverTableAlpha >= 100 && serverTableAlpha < 255) {
      return 100;
    }
    return 255;
  }
}

// 2026-12-03 补：SingboxLogLevel 的定义从未推上来，调用方
// setting_manager.dart:416/435-437 与 about_screen.dart:363-377 用到
// .error/.disable/.name 与 .names()。按 sing-box 日志级别
// （trace/debug/info/warn/error/fatal/panic）加调用方用到的 disable，
// 用 Dart 枚举实现，.name 是枚举自带，.names() 是静态辅助。
// 级别全集未能考证，disable 之外的取值按 sing-box 官方级别补。
enum SingboxLogLevel {
  trace,
  debug,
  info,
  warn,
  error,
  fatal,
  panic,
  disable;

  static List<String> names() => values.map((e) => e.name).toList();
}

//Dev
class SettingConfigItemDev {
  static int pprofPortDefault = 3060;
  bool devMode = false;

  String logLevel = SingboxLogLevel.error.name;
  int pprofPort = 0;
  bool enableDebugLog = false;
  bool allowRemoteAccessPprof = false;
  bool allowRemoteAccessHtmlBoard = false;
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'log_level': logLevel,
      'pprof_port': pprofPort,
      'enable_debug_log': enableDebugLog,
      'allow_remote_access_pprof': allowRemoteAccessPprof,
      'allow_remote_access_htmlboard': allowRemoteAccessHtmlBoard,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    logLevel = map["log_level"] ?? SingboxLogLevel.error.name;
    if (!SingboxLogLevel.names().contains(logLevel)) {
      logLevel = SingboxLogLevel.error.name;
    }
    pprofPort = map["pprof_port"] ?? 0;
    enableDebugLog = map["enable_debug_log"] ?? false;
    allowRemoteAccessPprof = map["allow_remote_access_pprof"] ?? false;
    allowRemoteAccessHtmlBoard = map["allow_remote_access_htmlboard"] ?? false;
  }

  static SettingConfigItemDev fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemDev config = SettingConfigItemDev();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemWebDev {
  String url = "";
  String user = "";
  String password = "";
  ProxyStrategy connectMode = ProxyStrategy.preferDirect;

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'url': url,
      'user': user,
      'password': password,
      'connect_mode': connectMode.name,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    url = map["url"] ?? "";
    user = map["user"] ?? "";
    password = map["password"] ?? "";
    connectMode = ProxyStrategy.values.firstWhere(
      (e) => e.name == map["connect_mode"],
      orElse: () => ProxyStrategy.preferDirect,
    );
  }

  static SettingConfigItemWebDev fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemWebDev config = SettingConfigItemWebDev();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemNTP {
  static const List<String> kNTPServerList = [
    "time.apple.com",
    "time.windows.com",
    "time.google.com",
    "pool.ntp.org",
    "ntp.aliyun.com",
    "ntp.iranet.ir",
  ];
  // kav2：NTP 默认开启、默认服务器 aliyun、同步间隔默认 6h（网页版）。
  bool enable = true;
  String server = getServer();
  int port = 123;
  String interval = "6h";

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable': enable,
      'server': server,
      'interval': interval,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enable = map["enable"] ?? true;
    server = map["server"] ?? getServer();
    interval = map["interval"] ?? "6h";
    // kav2：网页版 NTP 间隔只有 1/6/24 小时；旧值 12h 迁到 6h。
    if (interval == "12h") {
      interval = "6h";
    }
    if (interval != "1h" && interval != "6h" && interval != "24h") {
      interval = "6h";
    }
  }

  static SettingConfigItemNTP fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemNTP config = SettingConfigItemNTP();
    config.fromJson(map);
    return config;
  }

  static String getServer() {
    return "ntp.aliyun.com";
  }
}

class SettingConfigItemTUN {
  bool enable = getTun();
  String stack = getStack();
  Duration udpTimeout = const Duration(minutes: 5);
  String ipv4Address = SingboxInboundTunOptions.ipv4Address;
  String ipv6Address = SingboxInboundTunOptions.ipv6Address;
  int mtu = 4064;
  bool autoRoute = true;
  bool autoRedirect = false;
  bool strictRoute = false;
  bool includeAllNetworks = false;
  bool excludeLocalNetworks = false;
  bool excludeCellularServices = false;
  bool excludeApns = false;
  bool excludeDeviceCommunication = false;
  bool enforceRoutes = false;
  bool autoRouteUseSubRangesByDefault = false; // ios/macos
  bool overrideAndroidVPN = false; //android
  bool allowBypass = false; //android
  bool appendHttpProxy =
      getAppendHttp(); //android, ios: some apps skip tun route
  //bool allowBypassHttpProxy = true;
  //List<String> allowBypassHttpProxyDomains = proxyBypassDoaminsDefault.toList();
  bool hijackDns = true;
  String loopbackAddress = "";
  bool routeExclude = true;
  bool routeExcludeAddressTun = Platform.isWindows;
  bool routeExcludeAddressMulticast = false;
  List<String> routeExcludeAddress = [];
  bool macAddressInclude = false; //linux
  List<String> macAddress = []; //linux

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable': enable,
      'stack': stack,
      'udp_timeout': udpTimeout.inSeconds,
      'ipv4_address': ipv4Address,
      'ipv6_address': ipv6Address,
      'mtu': mtu,
      'auto_route': autoRoute,
      'auto_redirect': autoRedirect,
      'strict_route': strictRoute,
      'include_all_networks': includeAllNetworks,
      'exclude_local_networks': excludeLocalNetworks,
      'exclude_cellular_services': excludeCellularServices,
      'exclude_apns': excludeApns,
      'exclude_device_communication': excludeDeviceCommunication,
      'enforce_routes': enforceRoutes,
      'auto_route_use_sub_ranges_by_default': autoRouteUseSubRangesByDefault,
      'override_android_vpn': overrideAndroidVPN,
      'allow_bypass': allowBypass,
      'append_http_proxy': appendHttpProxy,
      //'allow_bypass_httpproxy': allowBypassHttpProxy,
      //'allow_bypass_httpproxy_domains': allowBypassHttpProxyDomains,
      'hijack_dns': hijackDns,
      'loopback_address': loopbackAddress,
      'route_exclude': routeExclude,
      'route_exclude_address_tun': routeExcludeAddressTun,
      'route_exclude_address_multicast': routeExcludeAddressMulticast,
      'route_exclude_address': routeExcludeAddress,
      'mac_address_include': macAddressInclude,
      'mac_address': macAddress,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enable = map["enable"] ?? map["tun"] ?? getTun();
    stack = map["stack"] ?? map["tun_stack"] ?? "";
    if (stack.isEmpty) {
      stack = getStack();
    }
    if (map["udp_timeout"] != null) {
      udpTimeout = Duration(seconds: map["udp_timeout"]);
      if (udpTimeout.inDays > 365) {
        udpTimeout = const Duration(days: 365);
      }
      if (udpTimeout.inSeconds < 5) {
        udpTimeout = const Duration(seconds: 15);
      }
    }
    ipv4Address =
        map["ipv4_address"] ??
        map["i4_address"] ??
        SingboxInboundTunOptions.ipv4Address;
    if (!NetworkUtils.isIpv4WithMask(ipv4Address)) {
      ipv4Address = SingboxInboundTunOptions.ipv4Address;
    }
    ipv6Address = map["ipv6_address"] ?? SingboxInboundTunOptions.ipv6Address;
    if (!NetworkUtils.isIpv6WithMask(ipv6Address)) {
      ipv6Address = SingboxInboundTunOptions.ipv6Address;
    }
    mtu = map["mtu"] ?? 4064;
    if (mtu == 0) {
      mtu = 4064;
    }
    autoRoute = map["auto_route"] ?? true;
    autoRedirect = map["auto_redirect"] ?? false;
    strictRoute = map["strict_route"] ?? false;
    includeAllNetworks = map["include_all_networks"] ?? false;
    excludeLocalNetworks = map["exclude_local_networks"] ?? false;
    excludeCellularServices = map["exclude_cellular_services"] ?? false;
    excludeApns = map["exclude_apns"] ?? false;
    excludeDeviceCommunication = map["exclude_device_communication"] ?? false;
    enforceRoutes = map["enforce_routes"] ?? false;
    autoRouteUseSubRangesByDefault =
        map["auto_route_use_sub_ranges_by_default"] ?? false;
    allowBypass = map["allow_bypass"] ?? false;
    overrideAndroidVPN = map["override_android_vpn"] ?? false;
    appendHttpProxy = map["append_http_proxy"] ?? getAppendHttp();
    //allowBypassHttpProxy = map["allow_bypass_httpproxy"] ?? true;
    //allowBypassHttpProxyDomains = ConvertUtils.getListStringFromDynamic(
    //  map["allow_bypass_httpproxy_domains"],
    //  true,
    //  proxyBypassDoaminsDefault.toList(),
    //)!;
    hijackDns = map["hijack_dns"] ?? true;
    loopbackAddress = map["loopback_address"] ?? "";
    if (!NetworkUtils.isIpv4(loopbackAddress) &&
        !NetworkUtils.isIpv6(loopbackAddress)) {
      loopbackAddress = "";
    }
    routeExclude = map["route_exclude"] ?? true;
    routeExcludeAddressTun =
        map["route_exclude_address_tun"] ?? Platform.isWindows;
    routeExcludeAddressMulticast =
        map["route_exclude_address_multicast"] ?? false;
    routeExcludeAddress = ConvertUtils.getListStringFromDynamic(
      map["route_exclude_address"],
      true,
      [],
    )!;
    macAddressInclude = map["mac_address_include"] ?? false;
    macAddress = ConvertUtils.getListStringFromDynamic(
      map["mac_address"],
      true,
      [],
    )!;
  }

  List<String> getAddress(IPStrategy ipStrategy) {
    int ipv4Mask = 30;
    int ipv6Mask = 126;
    if (ipv4Address.isNotEmpty) {
      if (NetworkUtils.isIpv4(ipv4Address)) {
        SingboxInboundTunOptions.ipv4Address = ipv4Address;
      } else if (NetworkUtils.isIpv4WithMask(ipv4Address)) {
        SingboxInboundTunOptions.ipv4Address = ipv4Address.split("/")[0];
        ipv4Mask = int.tryParse(ipv4Address.split("/").last) ?? 30;
        if (ipv4Mask > 30) {
          ipv4Mask = 30;
        }
        if (ipv4Mask < 24) {
          ipv4Mask = 24;
        }
      }
    }

    List<String> result = ["${SingboxInboundTunOptions.ipv4Address}/$ipv4Mask"];
    if (ipStrategy.index >= IPStrategy.preferIPv4.index) {
      if (NetworkUtils.isIpv6(ipv6Address)) {
        SingboxInboundTunOptions.ipv6Address = ipv6Address;
      } else if (NetworkUtils.isIpv6WithMask(ipv6Address)) {
        SingboxInboundTunOptions.ipv6Address = ipv6Address.split("/")[0];
        ipv6Mask = int.tryParse(ipv6Address.split("/").last) ?? 126;
        if (ipv6Mask > 126) {
          ipv6Mask = 126;
        }
        if (ipv6Mask < 64) {
          ipv6Mask = 64;
        }
      }
      result.add("${SingboxInboundTunOptions.ipv6Address}/$ipv6Mask");
    }
    return result;
  }

  static SettingConfigItemTUN fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemTUN config = SettingConfigItemTUN();
    config.fromJson(map);
    return config;
  }

  static bool getTun() {
    // kav2: TUN 默认关闭（aa 2026-12-12），所有平台一致。
    return false;
  }

  static String getStack() {
    if (Platform.isAndroid) {
      return "gvisor";
    }
    if (Platform.isWindows) {
      return "gvisor";
    }
    return "gvisor";
  }

  static bool getAppendHttp() {
    if (Platform.isAndroid) {
      return false;
    }
    return true;
  }
}

enum SettingConfigItemDNSProxyResolveMode {
  proxy(name: "proxy"),
  direct(name: "direct"),
  fakeip(name: "fakeip");

  const SettingConfigItemDNSProxyResolveMode({required this.name});
  final String name;
}

class SettingConfigItemDNS {
  static const int kDNSServerMax = 10;
  static const String kDNSIsp = "isp";
  static const String kDNSUrl = "url";
  static const String kDNSLocal =
      "local"; //windows tun :do not use local,https://github.com/SagerNet/sing-box/issues/1592
  static const String kDNSDHCP = "dhcp://auto"; //android
  static const String kDNSTestDomain = "gstatic.com";
  static const List<dynamic> kDNSList = [
    //https://dns.iui.im/
    {kDNSIsp: "Local", kDNSUrl: kDNSLocal},
    {kDNSIsp: "DHCP", kDNSUrl: kDNSDHCP},
    {kDNSIsp: "AliDNS", kDNSUrl: "udp://223.5.5.5"},
    {kDNSIsp: "AliDNS", kDNSUrl: "udp://223.6.6.6"},
    {kDNSIsp: "AliDNS", kDNSUrl: "tls://223.5.5.5"},
    {kDNSIsp: "AliDNS", kDNSUrl: "tls://223.6.6.6"},
    {kDNSIsp: "AliDNS", kDNSUrl: "tls://dns.alidns.com"},
    {kDNSIsp: "AliDNS", kDNSUrl: "https://223.5.5.5/dns-query"},
    {kDNSIsp: "AliDNS", kDNSUrl: "https://223.6.6.6/dns-query"},
    {kDNSIsp: "AliDNS", kDNSUrl: "https://dns.alidns.com/dns-query"},
    {kDNSIsp: "AliDNS", kDNSUrl: "udp://[2400:3200::1]"},
    {kDNSIsp: "DNSPod DNS", kDNSUrl: "tls://dot.pub"},
    {kDNSIsp: "DNSPod DNS", kDNSUrl: "tls://dns.pub"},
    {kDNSIsp: "DNSPod DNS", kDNSUrl: "https://1.12.12.12/dns-query"},
    {kDNSIsp: "DNSPod DNS", kDNSUrl: "https://120.53.53.53/dns-query"},
    {kDNSIsp: "DNSPod DNS", kDNSUrl: "https://doh.pub/dns-query"},
    {kDNSIsp: "DNSPod DNS", kDNSUrl: "udp://[2402:4e00::]"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "udp://1.0.0.1"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "udp://1.1.1.1"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "tls://1.0.0.1"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "tls://1.1.1.1"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "https://1.0.0.1/dns-query"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "https://1.1.1.1/dns-query"},
    {
      kDNSIsp: "Cloudflare DNS",
      kDNSUrl: "https://cloudflare-dns.com/dns-query",
    },
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "udp://[2606:4700:4700::1111]"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "udp://[2606:4700:4700::1001]"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "tls://[2606:4700:4700::1111]"},
    {kDNSIsp: "Cloudflare DNS", kDNSUrl: "tls://[2606:4700:4700::1001]"},
    {kDNSIsp: "Google DNS", kDNSUrl: "udp://8.8.8.8"},
    {kDNSIsp: "Google DNS", kDNSUrl: "udp://8.8.4.4"},
    {kDNSIsp: "Google DNS", kDNSUrl: "tls://8.8.8.8"},
    {kDNSIsp: "Google DNS", kDNSUrl: "tls://8.8.4.4"},
    {kDNSIsp: "Google DNS", kDNSUrl: "https://8.8.8.8/dns-query"},
    {kDNSIsp: "Google DNS", kDNSUrl: "https://8.8.4.4/dns-query"},
    {kDNSIsp: "Google DNS", kDNSUrl: "https://dns.google/dns-query"},
    {kDNSIsp: "Google DNS", kDNSUrl: "h3://8.8.4.4/dns-query"},
    {kDNSIsp: "Google DNS", kDNSUrl: "h3://8.8.8.8/dns-query"},
    {kDNSIsp: "Google DNS", kDNSUrl: "udp://[2001:4860:4860::8888]"},
    {kDNSIsp: "Google DNS", kDNSUrl: "udp://[2001:4860:4860::8844]"},
    {kDNSIsp: "Google DNS", kDNSUrl: "tls://[2001:4860:4860::8888]"},
    {kDNSIsp: "Google DNS", kDNSUrl: "tls://[2001:4860:4860::8844]"},
    {kDNSIsp: "TrafficRoute DNS", kDNSUrl: "udp://180.184.1.1"},
    {kDNSIsp: "TrafficRoute DNS", kDNSUrl: "udp://180.184.2.2"},
    {kDNSIsp: "OpenDNS", kDNSUrl: "udp://208.67.222.222"},
    {kDNSIsp: "OpenDNS", kDNSUrl: "udp://208.67.220.220"},
    {kDNSIsp: "Yandex DNS", kDNSUrl: "udp://77.88.8.1"},
    {kDNSIsp: "Yandex DNS", kDNSUrl: "udp://77.88.8.8"},
    {kDNSIsp: "Yandex DNS", kDNSUrl: "udp://dns.yandex.net"},
    {kDNSIsp: "Yandex DNS", kDNSUrl: "udp://[2a02:6b8::feed:0ff]"},
    {kDNSIsp: "Yandex DNS", kDNSUrl: "udp://[2a02:6b8:0:1::feed:0ff]"},
    {kDNSIsp: "Comodo DNS", kDNSUrl: "udp://8.26.56.26"},
    {kDNSIsp: "Comodo DNS", kDNSUrl: "udp://8.20.247.20"},
    {kDNSIsp: "AdGuard DNS", kDNSUrl: "udp://94.140.14.14"},
    {kDNSIsp: "AdGuard DNS", kDNSUrl: "udp://94.140.15.15"},
    {kDNSIsp: "AdGuard DNS", kDNSUrl: "quic://dns.adguard.com"},
    {kDNSIsp: "AdGuard DNS", kDNSUrl: "udp://[2a10:50c0::ad1:ff]"},
    {kDNSIsp: "AdGuard DNS", kDNSUrl: "udp://[2a10:50c0::ad2:ff]"},
  ];

  Duration ttl = const Duration(hours: 12);
  bool enableRule = false;
  String testDomain = kDNSTestDomain;
  bool enableClientSubnet = true;
  bool enableInboundDomainResolve = false;
  bool enableStaticIP = false;
  bool enableStaticIPForResolver = true;
  SettingConfigItemDNSProxyResolveMode proxyResolveMode =
      SettingConfigItemDNSProxyResolveMode.fakeip;

  List<String> _resolver = [];
  List<String> _outbound = [];
  List<String> _direct = [];
  List<String> _proxy = [];

  String clientSubnet = "";
  String clientSubnetLatestUpdate = "";

  Map<String, List<String>> staticIPs = {};
  List<dynamic> list = [];

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'ttl': ttl.inSeconds,
      'enable_rule': enableRule,
      'test_domain': testDomain,
      'enable_client_subnet': enableClientSubnet,
      'enable_inbound_domain_resolve': enableInboundDomainResolve,
      'enable_static_ip': enableStaticIP,
      'enable_static_ip_for_resolver': enableStaticIPForResolver,
      'proxy_resolve_mode': proxyResolveMode.name,
      'resolver_addresses': _resolver,
      'outbound_addresses': _outbound,
      'direct_addresses': _direct,
      'proxy_addresses': _proxy,
      'client_subnet': clientSubnet,
      'client_subnet_latest_update': clientSubnetLatestUpdate,
      'static_ips': staticIPs,
      'list': list,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    if (map["ttl"] != null) {
      ttl = Duration(seconds: map["ttl"]);
      if (ttl.inDays > 365) {
        ttl = const Duration(days: 365);
      }
      if (ttl.inSeconds < 5) {
        ttl = const Duration(seconds: 5);
      }
    }
    enableRule = map["enable_rule"] ?? false;
    testDomain = map["test_domain"] ?? "";
    if (testDomain.isEmpty) {
      testDomain = kDNSTestDomain;
    }
    enableClientSubnet = map["enable_client_subnet"] ?? true;
    enableInboundDomainResolve = map["enable_inbound_domain_resolve"] ?? false;
    enableStaticIP = map["enable_static_ip"] ?? false;
    enableStaticIPForResolver = map["enable_static_ip_for_resolver"] ?? true;
    String? proxyResolveMode_ = map["proxy_resolve_mode"];
    if (proxyResolveMode_ == null) {
      do {
        bool enableFakeIp = map["enable_fake_ip"] ?? false;
        if (enableFakeIp) {
          proxyResolveMode = SettingConfigItemDNSProxyResolveMode.fakeip;
          break;
        }
        bool enableProxyResolveByProxy =
            map["enable_final_resolve_by_proxy"] ??
            map["enable_proxy_resolve_by_proxy"] ??
            true;
        if (enableProxyResolveByProxy) {
          proxyResolveMode = SettingConfigItemDNSProxyResolveMode.proxy;
          break;
        }
      } while (false);
    } else if (proxyResolveMode_ ==
        SettingConfigItemDNSProxyResolveMode.proxy.name) {
      proxyResolveMode = SettingConfigItemDNSProxyResolveMode.proxy;
    } else if (proxyResolveMode_ ==
        SettingConfigItemDNSProxyResolveMode.direct.name) {
      proxyResolveMode = SettingConfigItemDNSProxyResolveMode.direct;
    } else if (proxyResolveMode_ ==
        SettingConfigItemDNSProxyResolveMode.fakeip.name) {
      proxyResolveMode = SettingConfigItemDNSProxyResolveMode.fakeip;
    } else {
      proxyResolveMode = SettingConfigItemDNSProxyResolveMode.fakeip;
    }

    _resolver = ConvertUtils.getListStringFromDynamic(
      map["resolver_addresses"],
      true,
      [],
    )!;
    _outbound = ConvertUtils.getListStringFromDynamic(
      map["outbound_addresses"],
      true,
      [],
    )!;
    _direct = ConvertUtils.getListStringFromDynamic(
      map["direct_addresses"],
      true,
      [],
    )!;
    _proxy = ConvertUtils.getListStringFromDynamic(
      map["final_addresses"] ?? map["proxy_addresses"],
      true,
      [],
    )!;

    clientSubnet = map["client_subnet"] ?? "";
    clientSubnetLatestUpdate = map["client_subnet_latest_update"] ?? "";
    if (clientSubnet.isNotEmpty) {
      if (!NetworkUtils.isIpv4(clientSubnet) &&
          !NetworkUtils.isIpv6(clientSubnet)) {
        clientSubnet = "";
        clientSubnetLatestUpdate = "";
      }
    }
    if (_resolver.isEmpty) {
      var resolver = map["resolver"] ?? "";
      if (resolver.isNotEmpty) {
        _resolver.add(resolver);
      }
    }

    if (_outbound.isEmpty) {
      var outbound = map["outbound"] ?? "";
      if (outbound.isNotEmpty) {
        _outbound.add(outbound);
      }
    }
    if (_direct.isEmpty) {
      var direct = map["direct"] ?? "";
      if (direct.isNotEmpty) {
        _direct.add(direct);
      }
    }
    if (_proxy.isEmpty) {
      var proxy =
          map["dns_proxy"] ??
          TypeChecker<String>().check(map["proxy"]) ??
          map["dns_remote"] ??
          "";
      if (proxy.isNotEmpty) {
        _proxy.add(proxy);
      }
    }

    if (Platform.isAndroid) {
      _resolver.remove(SettingConfigItemDNS.kDNSDHCP);
      _outbound.remove(SettingConfigItemDNS.kDNSDHCP);
      _direct.remove(SettingConfigItemDNS.kDNSDHCP);
      _proxy.remove(SettingConfigItemDNS.kDNSDHCP);
    }
    var dips = map["static_ips"] ?? {};
    var dl = map["list"] ?? map["dns_list"] ?? [];

    for (var i in dl) {
      if (i is Map) {
        var isp = i[kDNSIsp];
        var addr = i[kDNSUrl];
        if (isp is String && addr is String) {
          Uri? uri = Uri.tryParse(addr);
          if (uri != null && isDNSValidScheme(uri.scheme)) {
            list.add({kDNSIsp: isp, kDNSUrl: addr});
          }
        }
      }
    }
    dips.forEach((key, value) {
      var list = ConvertUtils.getListStringFromDynamic(value, true, [])!;
      if (list.isNotEmpty) {
        staticIPs[key] = list;
      }
    });
  }

  static SettingConfigItemDNS fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemDNS config = SettingConfigItemDNS();
    config.fromJson(map);
    return config;
  }

  static bool isDNSValidScheme(String scheme) {
    return ["udp", "tcp", "tls", "https", "quic", "h3"].contains(scheme);
  }

  static bool containsDNSURL(String url) {
    for (var dns in kDNSList) {
      var addr = dns[kDNSUrl];
      if (addr == url) {
        return true;
      }
    }
    return false;
  }

  void setResolverDns(List<String> dns) {
    _resolver = dns;
  }

  void setOutboundDns(List<String> dns) {
    _outbound = dns;
  }

  void setDirectDns(List<String> dns) {
    _direct = dns;
  }

  void setProxyDns(List<String> dns) {
    _proxy = dns;
  }

  void addOrRemoveResolverDns(String dns, bool add) {
    if (add) {
      _resolver.add(dns);
    } else {
      _resolver.remove(dns);
    }
  }

  void addOrRemoveOutboundDns(String dns, bool add) {
    if (add) {
      _outbound.add(dns);
    } else {
      _outbound.remove(dns);
    }
  }

  void addOrRemoveDirectDns(String dns, bool add) {
    if (add) {
      _direct.add(dns);
    } else {
      _direct.remove(dns);
    }
  }

  void addOrRemoveProxyDns(String dns, bool add) {
    if (add) {
      _proxy.add(dns);
    } else {
      _proxy.remove(dns);
    }
  }

  List<String> getOutboundDns(String regioncode, bool tunMode) {
    if (_outbound.isNotEmpty) {
      return _updateDns(_outbound, tunMode);
    }

    _outbound.add(SettingConfigItemDNS.kDNSLocal);
    if (!Platform.isAndroid) {
      _outbound.add(SettingConfigItemDNS.kDNSDHCP);
    }
    _outbound.add("udp://8.8.8.8");
    _outbound.add("udp://8.8.4.4");
    if (regioncode.toLowerCase() == "cn") {
      _outbound.add("udp://223.6.6.6");
    }
    return _updateDns(_outbound, tunMode);
  }

  List<String> getDirectDns(String regioncode, bool tunMode) {
    if (_direct.isNotEmpty) {
      return _updateDns(_direct, tunMode);
    }

    _direct.add(SettingConfigItemDNS.kDNSLocal);
    if (!Platform.isAndroid) {
      _direct.add(SettingConfigItemDNS.kDNSDHCP);
    }
    // kav2：直连 DNS 默认改成阿里 223.5.5.5（原来是 8.8.8.8/8.8.4.4）。
    _direct.add("udp://223.5.5.5");
    if (regioncode.toLowerCase() == "cn") {
      _direct.add("udp://223.6.6.6");
    }

    return _updateDns(_direct, tunMode);
  }

  List<String> getProxyDns(String regioncode, bool tunMode) {
    if (_proxy.isNotEmpty) {
      return _updateDns(_proxy, tunMode);
    }

    _proxy.add("https://1.1.1.1/dns-query");
    _proxy.add("https://8.8.8.8/dns-query");
    _proxy.add("https://dns.google/dns-query");

    return _updateDns(_proxy, tunMode);
  }

  List<String> getResolverDns(String regioncode, bool tunMode) {
    if (_resolver.isNotEmpty) {
      return _updateDns(_resolver, tunMode);
    }

    _resolver.add(SettingConfigItemDNS.kDNSLocal);
    if (!Platform.isAndroid) {
      _resolver.add(SettingConfigItemDNS.kDNSDHCP);
    }
    _resolver.add("https://1.1.1.1/dns-query");
    _resolver.add("https://8.8.8.8/dns-query");
    if (regioncode.toLowerCase() == "cn") {
      _resolver.add("udp://223.6.6.6");
    }
    return _updateDns(_resolver, tunMode);
  }

  List<String> _updateDns(List<String> dns, bool tunMode) {
    List<String> newDns = dns.toList();
    if (Platform.isAndroid) {
      newDns.remove(SettingConfigItemDNS.kDNSDHCP);
      // kav2：安卓跳过本地 DNS（aa 2026-12-15：分流后国内
      // 网站软件打不开）。安卓核心没接 localDNSTransport，本地 DNS
      // 解析不通，而它排在直连 DNS 第一位、规则只认第一条，国内
      // 域名全解析失败；有其它 DNS 时去掉本地那条，直连走
      // 223.5.5.5、解析走 DoH。
      if (newDns.any((e) => e != SettingConfigItemDNS.kDNSLocal)) {
        newDns.remove(SettingConfigItemDNS.kDNSLocal);
      }
      if (newDns.isEmpty ||
          newDns.every((e) => e == SettingConfigItemDNS.kDNSLocal)) {
        newDns = ["udp://223.5.5.5"];
      }
    }
    return newDns;
  }
}

class SettingConfigItemTLS {
  static String kFragmentSize = "100-200"; //[1,256]
  static String kFragmentSleep = "10-20"; //[0,1000],0:disable
  static String kPaddingSize = "1-1500";
  bool enableInsecure = false;
  bool enableFragment = false;
  String fragmentSize = SettingConfigItemTLS.kFragmentSize;
  String fragmentSleep = SettingConfigItemTLS.kFragmentSleep;
  bool enableMixedCaseSNI = false;
  bool enablePadding = false;
  String paddingSize = SettingConfigItemTLS.kPaddingSize;
  bool removeRealityX25519MLKEM768 = true;
  // kav2：全局 TLS 最低版本（网页版只有 1.2/1.3 两档，默认 1.2；
  // 写进全部出站的 tls.min_version）。
  String minVersion = "1.2";

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable_insecure': enableInsecure,
      'enable_fragment': enableFragment,
      'fragment_size': fragmentSize,
      'fragment_sleep': fragmentSleep,
      'enable_mixed_case_sni': enableMixedCaseSNI,
      'enable_padding': enablePadding,
      'padding_size': paddingSize,
      'remove_reality_x25519mlkem768': removeRealityX25519MLKEM768,
      'min_version': minVersion,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enableInsecure = map["enable_insecure"] ?? false;
    enableFragment = map["enable_fragment"] ?? false;
    fragmentSize = map["fragment_size"] ?? SettingConfigItemTLS.kFragmentSize;
    fragmentSleep =
        map["fragment_sleep"] ?? SettingConfigItemTLS.kFragmentSleep;
    enableMixedCaseSNI = map["enable_mixed_case_sni"] ?? false;
    enablePadding = map["enable_padding"] ?? false;
    paddingSize = map["padding_size"] ?? SettingConfigItemTLS.kPaddingSize;
    removeRealityX25519MLKEM768 = map["remove_reality_x25519mlkem768"] ?? true;
    minVersion = map["min_version"] ?? "1.2";
    // kav2：网页版只有 1.2/1.3 两档；旧值 ""/1.0/1.1 一律迁到 1.2。
    if (minVersion != "1.2" && minVersion != "1.3") {
      minVersion = "1.2";
    }
  }

  static SettingConfigItemTLS fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemTLS config = SettingConfigItemTLS();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemMux {
  bool enable = false;
  bool padding = false;
  // kav2：Mux 协议默认 smux（网页版默认值；可选 smux/yamux/h2mux）。
  String protocol = "smux";
  int? maxConnections;
  int? minStream = 1;
  int? maxStream = 8;

  SingboxOutboundMultiplexBrutalOptions? brutal;
  List<String> outboundTypes = []; //vmess,vless,trojan,shadowsocks

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable': enable,
      'padding': padding,
      'protocol': protocol,
      'max_connections': maxConnections,
      'max_streams': maxStream,
      'min_streams': minStream,
      'brutal': brutal?.toJson(),
      'outbound_types': outboundTypes,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enable = map["enable"] ?? false;
    padding = map["padding"] ?? false;
    protocol = map["protocol"] ?? "";
    if (protocol.isEmpty) {
      protocol = "smux";
    }
    maxConnections = map["max_connections"];
    minStream = map["min_streams"];
    maxStream = map["max_streams"];
    brutal = SingboxOutboundMultiplexBrutalOptions.fromJsonStatic(
      map["brutal"],
    );
    outboundTypes = ConvertUtils.getListStringFromDynamic(
      map["outbound_types"],
      true,
      [],
    )!;
  }

  static SettingConfigItemMux fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemMux config = SettingConfigItemMux();
    config.fromJson(map);
    return config;
  }
}

// kav2：系统代理绕过域名默认值，按网页版效果图对齐为本机三项。
// 只改默认值，已有用户配置里存的值不动。
const List<String> proxyBypassDoaminsDefault = [
  "localhost",
  "127.0.0.1",
  "*.local",
];

class SettingConfigItemProxy {
  static const String hostLocal = '127.0.0.1';
  static const String hostNetwork = '0.0.0.0';

  static int controlPortDefault = 3057;
  // kav2：端口默认值（混合 10810 不变；SOCKS/HTTP 默认改 10818/
  // 10819，aa 2026-12-09：10808/10809 跟 v2rayN 默认撞端口，每次都
  // 要手动改太麻烦）。
  // 规则/直连/转发三路混合端口只有规则端口在网页版设置里出现，默认 10810；
  // 直连/转发端口沿用原默认值。
  static int kMixedDirectPortDefault = 3065;
  static int kMixedForwardPortDefault = 3066;
  static int kMixedPortDefault = 10810;

  static int mixedDirectNetSharePortDefault = 4065;
  static int kMixedForwardNetSharePortDefault = 4066;
  static int kMixedNetSharePortDefault = 4067;
  static int clusterPortDefault = 3050;

  String host = hostLocal;
  bool enableCluster = false;
  String clusterHost = hostLocal;
  String clusterSecret = "";
  int mixedRulePort = kMixedPortDefault;
  int mixedDirectPort = kMixedDirectPortDefault;
  int mixedForwardPort = kMixedForwardPortDefault;
  //独立 SOCKS/HTTP 端口：0 表示不启用，>0 才启用并建对应入站。
  // kav2：独立 SOCKS/HTTP 端口（默认 SOCKS 10818、HTTP 10819）。
  // 0 = 不启用（回落到混合端口）；已有配置沿用存的值，新配置默认 10818/10819。
  int socksPort = 10818;
  int httpPort = 10819;
  //独立端口启用时优先用独立端口，否则沿用 mixed 规则端口。
  int get httpLocalPort => httpPort > 0 ? httpPort : mixedRulePort;
  int get socksLocalPort => socksPort > 0 ? socksPort : mixedRulePort;
  int get mixedForwordPort => mixedForwardPort;
  set mixedForwordPort(int value) {
    mixedForwardPort = value;
  }
  int mixedRuleNetSharePort = kMixedNetSharePortDefault;
  int mixedForwardNetSharePort = kMixedForwardNetSharePortDefault;
  int controlPort = controlPortDefault;
  int clusterPort = clusterPortDefault;
  bool autoSetSystemProxy = getAutoSetSystemProxyDefault();
  // Proxy switch intent, separate from TUN and from system proxy:
  // on = proxy core service wanted. Core runs while proxy or TUN is on.
  bool proxySwitchOn = false;
  bool bypassSystemProxy = true;
  List<String> systemProxyBypassDomain = proxyBypassDoaminsDefault.toList();
  bool disconnectWhenQuit = getDisconnectWhenQuitDefault();
  bool autoAddToFirewall = true;
  String socksLocalUsername = "";
  String socksLocalPassword = "";
  String socksUsername = "";
  String socksPassword = "";

  String getsocksLocalProxyUrl(int port) {
    String auth = "";
    if (socksLocalUsername.isNotEmpty && socksLocalPassword.isNotEmpty) {
      auth = "$socksLocalUsername:$socksLocalPassword@";
    }
    return "PROXY ${auth}127.0.0.1:$port";
  }

  //独立端口启用时用独立端口，否则沿用 mixed 规则端口。
  String getHttpLocalProxyUrl() {
    return getsocksLocalProxyUrl(httpLocalPort);
  }

  String getSocksLocalProxyUrl() {
    String auth = "";
    if (socksLocalUsername.isNotEmpty && socksLocalPassword.isNotEmpty) {
      auth = "$socksLocalUsername:$socksLocalPassword@";
    }
    return "SOCKS ${auth}127.0.0.1:$socksLocalPort";
  }

  void setAllowAllInbounds(bool allow) {
    host = allow ? hostNetwork : hostLocal;
  }

  bool getAllowAllInbounds() {
    return host == hostNetwork;
  }

  void setClusterAllowAllInbounds(bool allow) {
    clusterHost = allow ? hostNetwork : hostLocal;
  }

  bool getClusterAllowAllInbounds() {
    return clusterHost == hostNetwork;
  }

  Map<String, dynamic> toJson() => {
    'host': host,
    'enable_cluster': enableCluster,
    'cluster_host': clusterHost,
    'cluster_secret': clusterSecret,
    'mixed_port': mixedRulePort,
    'mixed_direct_port': mixedDirectPort,
    'mixed_forword_port': mixedForwardPort,
    'socks_port': socksPort,
    'http_port': httpPort,
    'mixed_net_share_port': mixedRuleNetSharePort,
    'mixed_forword_net_share_port': mixedForwardNetSharePort,
    'control_port': controlPort,
    'cluster_port': clusterPort,
    'auto_set_system_proxy': autoSetSystemProxy,
    'proxy_switch_on': proxySwitchOn,
    'bypass_system_proxy': bypassSystemProxy,
    'system_proxy_bypass_domain': systemProxyBypassDomain,
    'disconnect_when_quit': disconnectWhenQuit,
    'auto_add_to_firewall': autoAddToFirewall,
    'socks_local_username': socksLocalUsername,
    'socks_local_password': socksLocalPassword,
    'socks_username': socksUsername,
    'socks_password': socksPassword,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    host = map["host"] ?? hostLocal;
    enableCluster = map["enable_cluster"] ?? false;
    clusterHost = map["cluster_host"] ?? hostLocal;
    clusterSecret = map["cluster_secret"] ?? "";
    mixedRulePort = map["mixed_port"] ?? 0;
    mixedDirectPort = map["mixed_direct_port"] ?? 0;
    mixedForwardPort = map["mixed_forword_port"] ?? 0;
    //独立端口默认 10818/10819；已有配置沿用存的值。
    socksPort = map["socks_port"] ?? 10818;
    httpPort = map["http_port"] ?? 10819;
    mixedRuleNetSharePort = map["mixed_net_share_port"] ?? 0;
    mixedForwardNetSharePort = map["mixed_forword_net_share_port"] ?? 0;
    controlPort = map["control_port"] ?? 0;
    clusterPort = map["cluster_port"] ?? 0;

    if (mixedRulePort == 0) {
      mixedRulePort = kMixedPortDefault;
    }
    if (mixedDirectPort == 0) {
      mixedDirectPort = kMixedDirectPortDefault;
    }
    if (mixedForwardPort == 0) {
      mixedForwardPort = kMixedForwardPortDefault;
    }
    if (mixedRuleNetSharePort == 0) {
      mixedRuleNetSharePort = kMixedNetSharePortDefault;
    }
    if (mixedForwardNetSharePort == 0 ||
        mixedForwardNetSharePort == mixedForwardPort) {
      mixedForwardNetSharePort = kMixedForwardNetSharePortDefault;
    }
    if (controlPort == 0) {
      controlPort = controlPortDefault;
    }
    if (clusterPort == 0) {
      clusterPort = clusterPortDefault;
    }
    autoSetSystemProxy =
        map["auto_set_system_proxy"] ?? getAutoSetSystemProxyDefault();
    proxySwitchOn = map["proxy_switch_on"] ?? false;
    bypassSystemProxy = map["bypass_system_proxy"] ?? true;
    systemProxyBypassDomain = ConvertUtils.getListStringFromDynamic(
      map["system_proxy_bypass_domain"],
      true,
      proxyBypassDoaminsDefault.toList(),
    )!;
    disconnectWhenQuit =
        map["disconnect_when_quit"] ?? getDisconnectWhenQuitDefault();
    autoAddToFirewall = map["auto_add_to_firewall"] ?? true;
    socksLocalUsername = map["socks_local_username"] ?? "";
    socksLocalPassword = map["socks_local_password"] ?? "";
    socksUsername = map["socks_username"] ?? "";
    socksPassword = map["socks_password"] ?? "";
  }

  static SettingConfigItemProxy fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemProxy config = SettingConfigItemProxy();
    config.fromJson(map);
    return config;
  }

  static bool getAutoSetSystemProxyDefault() {
    // kav2：默认不自动开启系统代理（aa 2026-12-06 定：默认关闭，不要自动打开）。
    // 只影响新配置，已有配置里存的值不动；用户仍可在设置里手动打开。
    return false;
  }

  static bool getDisconnectWhenQuitDefault() {
    if (Platform.isWindows || Platform.isLinux) {
      return true;
    }
    return false;
  }
}

class SettingConfigItemRuleSets {
  bool enableGeoSite = true;
  bool enableGeoIp = true;
  bool enableAcl = true;
  // kav2：第 40 点 v2rayN 路由两个开关：A Karing 分流（默认开）、
  // B v2rayN 路由（默认关）。
  bool enableKaDiversion = true;
  bool enableV2rayRouting = true;
  // kav2: tsubasa规则（aa 2026-12-25），选中时 ka/v2 变灰。
  bool enableTsubasaRouting = true;
  // kav2: tsubasa 前上次用的 ka/v2，选回 sing-box 节点自动恢复。
  bool lastNonTsubasaV2 = false;
  // kav2 (aa 2026-12-28): 当前选中规则 tsubasa/v2/ka。
  String selectedRule = "ka";

  // aa 2026-12-26：三个开关全部默认打开、都能点不灰，不互斥关；
  // 生效哪套按当前节点类型（tsubasa 节点走隧道分流，sing-box
  // 节点走 v2+ka），开关只管这套规则启不启用。
  void applyTsubasaRouting() {
    enableTsubasaRouting = true;
    selectedRule = "tsubasa";
  }

  void applyNonTsubasaRouting(bool v2) {
    if (v2) {
      enableV2rayRouting = true;
    } else {
      enableKaDiversion = true;
    }
    lastNonTsubasaV2 = v2;
    selectedRule = v2 ? "v2" : "ka";
  }

  void restoreNonTsubasaRouting() =>
      applyNonTsubasaRouting(lastNonTsubasaV2);
  bool autoAppendRegionGeoSite = true;
  bool autoAppendRegionGeoIp = true;
  bool useRemoteGeoSite = false;
  bool useRemoteGeoIp = false;
  bool useRemoteAcl = false;
  Duration updateInterval = const Duration(hours: 24);
  bool disableCustomDiversionGroup = false;
  bool disableISPDiversionGroup = true;

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable_geosite': enableGeoSite,
      'enable_geoip': enableGeoIp,
      'enable_acl': enableAcl,
      'enable_karing_diversion': enableKaDiversion,
      'enable_v2ray_routing': enableV2rayRouting,
      'enable_tsubasa_routing': enableTsubasaRouting,
      'last_non_tsubasa_v2': lastNonTsubasaV2,
      'selected_rule': selectedRule,
      'rule_switches_all_on_v1': true,
      'auto_append_region_geosite': autoAppendRegionGeoSite,
      'auto_append_region_geoip': autoAppendRegionGeoIp,
      'use_remote_geosite': useRemoteGeoSite,
      'use_remote_geoip': useRemoteGeoIp,
      'use_remote_acl': useRemoteAcl,
      'update_interval': updateInterval.inSeconds,
      'disable_custom_diversion_group': disableCustomDiversionGroup,
      'disable_isp_diversion_group': disableISPDiversionGroup,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map, String regionCode) {
    if (map == null) {
      return;
    }

    enableGeoSite =
        map["enable_geosite"] ?? getEnableGeositeDefault(regionCode);
    enableGeoIp = map["enable_geoip"] ?? true;
    enableAcl = map["enable_acl"] ?? true;
    enableKaDiversion = map["enable_karing_diversion"] ?? true;
    enableV2rayRouting = map["enable_v2ray_routing"] ?? true;
    enableTsubasaRouting = map["enable_tsubasa_routing"] ?? true;
    // aa 2026-12-26：升级后三个开关先全部打开一次，之后手动关的
    // 选择正常保存。
    if (map["rule_switches_all_on_v1"] != true) {
      enableKaDiversion = true;
      enableV2rayRouting = true;
      enableTsubasaRouting = true;
    }
    lastNonTsubasaV2 = map["last_non_tsubasa_v2"] ?? enableV2rayRouting;
    selectedRule = ["tsubasa", "v2", "ka"].contains(map["selected_rule"])
        ? map["selected_rule"]
        : (lastNonTsubasaV2 ? "v2" : "ka");
    autoAppendRegionGeoSite = map["auto_append_region_geosite"] ?? true;
    autoAppendRegionGeoIp = map["auto_append_region_geoip"] ?? true;
    useRemoteGeoSite = map["use_remote_geosite"] ?? false;
    useRemoteGeoIp = map["use_remote_geoip"] ?? false;
    useRemoteAcl = map["use_remote_acl"] ?? false;
    if (map["update_interval"] != null) {
      updateInterval = Duration(seconds: map["update_interval"]);
      if (updateInterval.inHours < 1) {
        updateInterval = const Duration(hours: 1);
      }
    }

    disableCustomDiversionGroup =
        map["disable_custom_diversion_group"] ?? false;
    disableISPDiversionGroup = map["disable_isp_diversion_group"] ?? true;
  }

  static SettingConfigItemRuleSets fromJsonStatic(
    Map<String, dynamic>? map,
    String regioncode,
  ) {
    SettingConfigItemRuleSets config = SettingConfigItemRuleSets();
    config.fromJson(map, regioncode);
    return config;
  }

  static List<String> getGeoSiteDataRegionCodes() {
    return ["af", "br", "cn", "id", "ru", "ir", "tr"];
  }

  static bool hasGeoSiteData(String regioncode) {
    regioncode = regioncode.toLowerCase();
    var codes = getGeoSiteDataRegionCodes();
    if (codes.contains(regioncode)) {
      return true;
    }

    return false;
  }

  static bool getEnableGeositeDefault(String regioncode) {
    if (regioncode.isEmpty) {
      return true;
    }

    return hasGeoSiteData(regioncode);
  }
}

class SettingConfigItemPerapp {
  bool enable = true;
  bool isInclude = true; //android
  List<String> _listAndroid = [];
  List<String> _listMacos = [];
  bool hideSystemApp = true;
  bool hideAppIcon = false;

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable': enable,
      'is_include': isInclude,
      'list_android': _listAndroid,
      'list_macos': _listMacos,
      'hide_system_app': hideSystemApp,
      'hide_app_icon': hideAppIcon,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enable = map["enable"] ?? map["perapp_enable"] ?? true;
    isInclude = map["is_include"] ?? map["perapp_is_include"] ?? true;
    _listAndroid = ConvertUtils.getListStringFromDynamic(
      map["list_android"],
      true,
      [],
    )!;
    _listMacos = ConvertUtils.getListStringFromDynamic(
      map["list_macos"],
      true,
      [],
    )!;
    if (_listAndroid.isEmpty) {
      _listAndroid = ConvertUtils.getListStringFromDynamic(
        map["list"] ?? map["perapp"],
        true,
        [],
      )!;
      _listAndroid.removeWhere((element) => element == AppUtils.getId());
    }

    hideSystemApp = map["hide_system_app"] ?? true;
    hideAppIcon = map["hide_app_icon"] ?? false;
  }

  static SettingConfigItemPerapp fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemPerapp config = SettingConfigItemPerapp();
    config.fromJson(map);
    return config;
  }

  List<String> get list {
    if (Platform.isAndroid) {
      return _listAndroid;
    } else if (Platform.isMacOS) {
      return _listMacos;
    }
    return [];
  }

  set list(List<String> list) {
    if (Platform.isAndroid) {
      _listAndroid = list;
    } else if (Platform.isMacOS) {
      _listMacos = list;
    }
  }
}

class SettingConfigItemAutoSelect {
  // kav2：总开关（默认开；关时 urltest 出站 interval 写 "-1s"，即不自动复测）。
  bool enable = true;
  Duration interval = const Duration(hours: 8);
  // kav2：延迟容差默认 50ms、上限 1000ms（写进 urltest.tolerance）。
  Duration tolerance = const Duration(milliseconds: 50);
  bool prioritizeMyFav = false;
  bool filter = false;
  int limitedNum = 2000;
  Duration? selectedHealthCheckInterval;
  Duration timerInterval = Duration.zero;
  bool reTestIfNetworkUpdate = false;
  bool updateCurrentServerAfterManualUrltest = true;
  bool autoSelectServerIgnorePerProxyServer = false;

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable': enable,
      'interval': interval.inSeconds,
      'tolerance': tolerance.inMilliseconds,
      'prioritize_my_fav': prioritizeMyFav,
      'filter': filter,
      'limited_num': limitedNum,
      'selected_health_check_interval': selectedHealthCheckInterval?.inSeconds,
      'timer_interval': timerInterval.inSeconds,
      'retest_if_network_udpate': reTestIfNetworkUpdate,
      'update_current_server_after_manual_urltest':
          updateCurrentServerAfterManualUrltest,
      'ignore_perproxy_server': autoSelectServerIgnorePerProxyServer,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    enable = map["enable"] ?? true;
    if (map["interval"] != null) {
      interval = Duration(seconds: map["interval"]);
      if (interval.inDays > 365) {
        interval = const Duration(days: 365);
      }
      if (interval.inSeconds < 5) {
        interval = const Duration(seconds: 5);
      }
    }
    if (map["tolerance"] != null) {
      tolerance = Duration(milliseconds: map["tolerance"]);
      if (tolerance.inMilliseconds > 1000) {
        tolerance = const Duration(milliseconds: 1000);
      }
      if (tolerance.inMilliseconds < 0) {
        tolerance = const Duration(milliseconds: 0);
      }
    }

    prioritizeMyFav = map["prioritize_my_fav"] ?? false;
    filter = map["filter"] ?? false;
    final limitedNum_ = map["limited_num"] ?? 2000;
    if (limitedNum_ is int) {
      limitedNum = limitedNum_;
      if (limitedNum > 100000) {
        limitedNum = 100000;
      }
    }

    if (map["selected_health_check_interval"] != null) {
      selectedHealthCheckInterval = Duration(
        seconds: map["selected_health_check_interval"],
      );
      if (selectedHealthCheckInterval!.inSeconds >= 3600) {
        selectedHealthCheckInterval = const Duration(minutes: 59);
      }
      if (selectedHealthCheckInterval!.inSeconds < 3) {
        selectedHealthCheckInterval = const Duration(seconds: 3);
      }
    }
    reTestIfNetworkUpdate = map["retest_if_network_udpate"] ?? false;
    if (map["timer_interval"] != null) {
      timerInterval = Duration(seconds: map["timer_interval"]);
    }
    updateCurrentServerAfterManualUrltest =
        map["update_current_server_after_manual_urltest"] ?? true;
    autoSelectServerIgnorePerProxyServer =
        map["ignore_perproxy_server"] ?? false;
  }

  static SettingConfigItemAutoSelect fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemAutoSelect config = SettingConfigItemAutoSelect();
    config.fromJson(map);
    return config;
  }
}

enum DNSType { dnsTypeResolver, dnsTypeOutbound, dnsTypeDirect, dnsTypeProxy }

enum IPStrategy {
  ipv4Only(name: "ipv4_only"),
  preferIPv4(name: "prefer_ipv4"),
  preferIPv6(name: "prefer_ipv6"),
  ipv6Only(name: "ipv6_only");

  const IPStrategy({required this.name});
  final String name;
}

class SettingConfigItemSniff {
  bool enable = false;
  bool overrideDestination = false;

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'enable': enable,
      'override_destination': overrideDestination,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    enable = map["enable"] ?? false;
    overrideDestination = map["override_destination"] ?? false;
  }

  static SettingConfigItemSniff fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemSniff config = SettingConfigItemSniff();
    config.fromJson(map);
    return config;
  }
}

class SettingConfigItemAds {
  bool bannerEnable = false;

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {
      'banner_enable': bannerEnable,
    };
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    bannerEnable = map["banner_enable"] ?? false;
  }

  static SettingConfigItemAds fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfigItemAds config = SettingConfigItemAds();
    config.fromJson(map);
    return config;
  }
}

class SettingConfig {
  static const Duration kMaxDays = Duration(days: 21);
  static int htmlBoardPortDefault = 3072;
  static const String kCoreVersion = "1.14.0";
  static const List<String> kSpeedTestList = [
    // kav2：测速地址补下载参数（10MB），与网页版一致。
    "https://speed.cloudflare.com/__down?bytes=10485760",
    "https://speedtest.net/",
    "https://ipcheck.ing/",
    "https://web1.cachefly.net/speedtest/index.html",
  ];
  // kav2：测速间隔：manual 仅手动、hourly 每小时、daily 每天。
  static const String speedTestIntervalManual = "manual";
  static const String speedTestIntervalHourly = "hourly";
  static const String speedTestIntervalDaily = "daily";
  // kav2：代理模式：rule 规则 / global 全局 / bypass 绕过大陆 / direct 直连。
  static const String proxyModeRule = "rule";
  static const String proxyModeGlobal = "global";
  static const String proxyModeBypass = "bypass";
  static const String proxyModeDirect = "direct";
  static const List<String> proxyModes = [
    proxyModeRule,
    proxyModeGlobal,
    proxyModeBypass,
    proxyModeDirect,
  ];
  static const List<String> kUrlTestList = [
    // kav2：默认测延迟地址改谷歌（aa 2026-12-16）。
    "https://www.google.com/generate_204",
    "https://www.gstatic.com/generate_204",
    "http://www.msftconnecttest.com/connecttest.txt",
    "http://cp.cloudflare.com/generate_204",
    "https://checkip.amazonaws.com",
    "http://connectivity-check.ubuntu.com",
    "http://detectportal.firefox.com/success.txt",
  ];

  static const List<String> kUserAgentList = [
    "mihomo/1.19.28",
    "clash-verge",
    "FLClash",
    "mihomo.party/v2.0.0 (clash.meta)",
    "ClashMeta",
    "v2ray",
    "sing-box $kCoreVersion",
    "NekoBox/Android/1.4.1 (Prefer ClashMeta Format)",
    "HiddifyNext",
  ];
  static const Map<String, String> kUserAgentListOldUpgrade = {
    "sing-box": "sing-box $kCoreVersion",
    "mihomo/1.19.9": "mihomo/1.19.28",
    "mihomo/1.19.12": "mihomo/1.19.28",
    "mihomo/1.19.16": "mihomo/1.19.28",
    "mihomo/1.19.23": "mihomo/1.19.28",
    "mihomo/1.19.27": "mihomo/1.19.28",
    "NekoBox/Android/1.3.1 (Prefer ClashMeta Format)":
        "NekoBox/Android/1.4.1 (Prefer ClashMeta Format)",
    "NekoBox/Android/1.3.4 (Prefer ClashMeta Format)":
        "NekoBox/Android/1.4.1 (Prefer ClashMeta Format)",
  };

  String languageTag = "";
  String regionCode = "";

  SettingConfigItemDev dev = SettingConfigItemDev();
  SettingConfigItemUI ui = SettingConfigItemUI();
  SettingConfigItemUIScreen uiScreen = SettingConfigItemUIScreen();
  SettingConfigItemWindow window = SettingConfigItemWindow();
  SettingConfigItemProxy proxy = SettingConfigItemProxy();
  SettingConfigItemNTP ntp = SettingConfigItemNTP();
  SettingConfigItemTUN tun = SettingConfigItemTUN();
  SettingConfigItemDNS dns = SettingConfigItemDNS();
  SettingConfigItemTLS tls = SettingConfigItemTLS();
  SettingConfigItemMux mux = SettingConfigItemMux();
  SettingConfigItemRuleSets ruleSets = SettingConfigItemRuleSets();
  SettingConfigItemPerapp perapp = SettingConfigItemPerapp();
  SettingConfigItemAutoSelect autoSelect = SettingConfigItemAutoSelect();
  SettingConfigItemUICloudflareWarp warp = SettingConfigItemUICloudflareWarp();
  SettingConfigItemUITailscale tailscale = SettingConfigItemUITailscale();
  SettingConfigItemWebDev webdav = SettingConfigItemWebDev();
  SettingConfigItemAutobackup autoBackup = SettingConfigItemAutobackup();
  SettingConfigItemStatistics statistics = SettingConfigItemStatistics();
  SettingConfigItemSniff sniff = SettingConfigItemSniff();
  SettingConfigItemAds ads = SettingConfigItemAds();

  // kav2：开机自启默认关（aa 2026-12-09：没双击节点、服务不要
  // 自动显示已连接状态——开机后不自动连，只有双击节点用节点时才连）。
  bool autoConnectAfterLaunch = false;
  bool autoConnectAtBoot = false; //android
  List<String> allowedSenderPackages = []; //android
  IPStrategy ipStrategy = IPStrategy.ipv4Only;
  bool proxyAll = false;
  // kav2：代理模式（proxyMode* 四值之一，默认规则模式）。
  // proxyAll 只保留“全局代理”语义：proxyMode == global 时为 true，
  // 其余三种模式均为 false；两者由 setProxyMode()/fromJson() 同步维护，
  // 不要直接改 proxyAll（直接改会与 proxyMode 脱节）。
  String proxyMode = proxyModeRule;

  /// 设置代理模式，同时同步 proxyAll（mode == global 时 true）。
  /// 非法值回落到规则模式。
  void setProxyMode(String mode) {
    proxyMode = proxyModes.contains(mode) ? mode : proxyModeRule;
    proxyAll = proxyMode == proxyModeGlobal;
    if (!proxyAll) {
      tun.enable = false;
    }
  }
  List<String> chainProxy = [];
  List<String> frontProxy = [];
  bool front = true;
  bool privateDirect = true;
  bool quitWhenSwitchSystemUser = false;
  bool alwayOn = false;
  Duration? timeConnect;
  Duration? timeDisconnect;
  Duration? disconnectAfterSleep;
  bool disableAppImproveData = false;

  List<String> userAgents = [];
  List<String> speedTestList = [];
  String speedTest = kSpeedTestList[0];
  // kav2：测速间隔，默认 manual（仅手动，不自动跑）。
  String speedTestInterval = speedTestIntervalManual;
  // kav2：测速间隔换算成定时器周期；manual 返回 Duration.zero 表示不跑。
  Duration get speedTestIntervalDuration {
    switch (speedTestInterval) {
      case speedTestIntervalHourly:
        return const Duration(hours: 1);
      case speedTestIntervalDaily:
        return const Duration(days: 1);
      default:
        return Duration.zero;
    }
  }
  List<String> urlTestList = [];
  String urlTest = kUrlTestList[0];
  int urlTestTimeout = 15;
  bool urlTestAutoPick = false;
  int latencyCheckConcurrency = maxLatencyCheckConcurrency();
  bool latencyCheckResoveIP = false;

  String autoUpdateChannel = "stable"; //stable, beta
  bool checkByProxy = false;
  bool autoDownloadUpdatePkg = false;
  // kav2：证书校验默认开启（aa 2026-12-20）；自签订阅打不开时
  // 打开此开关放行不安全证书。
  bool allowInsecureCertificate = false;
  String originSBProfile = "";
  int htmlBoardPort = htmlBoardPortDefault;

  Map<String, dynamic> toJson() => {
    'language_tag': languageTag,
    'region_code': regionCode,
    'ui': ui,
    'dev': dev,
    'ui_screen': uiScreen,
    'window': window,
    'ntp': ntp,
    'proxy': proxy,
    'tun': tun,
    'dns': dns,
    'tls': tls,
    'mux': mux,
    'rule_sets': ruleSets,
    'perapp': perapp,
    'auto_select': autoSelect,
    'warp': warp,
    'tailscale': tailscale,
    'webdav': webdav,
    'auto_backup': autoBackup,
    'statistics': statistics,
    'sniff': sniff,
    'ads': ads,
    'auto_connect_after_launch': autoConnectAfterLaunch,
    'auto_connect_at_boot': autoConnectAtBoot,
    'allowed_sender_packages': allowedSenderPackages,
    'ip_strategy': ipStrategy.name,
    'proxy_all': proxyAll,
    'proxy_mode': proxyMode,
    'chain_proxy': chainProxy,
    'front_proxy': frontProxy,
    'front': front,
    'private_direct': privateDirect,
    'quit_when_switch_systemUser': quitWhenSwitchSystemUser,
    'alway_on': alwayOn,
    'time_connect': timeConnect?.inSeconds,
    'time_disconnect': timeDisconnect?.inSeconds,
    'disconnect_after_sleep_seconds': disconnectAfterSleep?.inSeconds,
    'disable_app_improve_data': disableAppImproveData,
    'user_agents': userAgents,
    'speed_test_list': speedTestList,
    'speed_test': speedTest,
    'speed_test_interval': speedTestInterval,
    'url_test_list': urlTestList,
    'url_test_timeout': urlTestTimeout,
    'url_test': urlTest,
    'url_test_auto_pick': urlTestAutoPick,
    'latency_check_concurrency': latencyCheckConcurrency,
    'latency_check_resolve_ip': latencyCheckResoveIP,
    'auto_update_channel': autoUpdateChannel,
    'check_by_proxy': checkByProxy,
    'auto_download_udpate_pkg': autoDownloadUpdatePkg,
    'allow_insecure_certificate': allowInsecureCertificate,
    'origin_sb_profile': originSBProfile,
    'html_board_port': htmlBoardPort,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    languageTag = map["language_tag"] ?? "";
    regionCode = map["region_code"] ?? "";

    ui = SettingConfigItemUI.fromJsonStatic(map["ui"]);
    dev = SettingConfigItemDev.fromJsonStatic(map["dev"]);
    uiScreen = SettingConfigItemUIScreen.fromJsonStatic(
      map["ui_screen"] ?? map,
    );
    window = SettingConfigItemWindow.fromJsonStatic(map["window"]);
    if (map["ntp"] is Map) {
      ntp = SettingConfigItemNTP.fromJsonStatic(map["ntp"]);
    } else {
      ntp.enable = map["ntp"] ?? false;
    }

    proxy = SettingConfigItemProxy.fromJsonStatic(map["proxy"]);
    if (map["tun"] is Map) {
      tun = SettingConfigItemTUN.fromJsonStatic(map["tun"]);
    } else {
      tun = SettingConfigItemTUN.fromJsonStatic(map);
    }
    dns = SettingConfigItemDNS.fromJsonStatic(map["dns"] ?? map);
    tls = SettingConfigItemTLS.fromJsonStatic(map["tls"]);
    mux = SettingConfigItemMux.fromJsonStatic(map["mux"]);
    ruleSets = SettingConfigItemRuleSets.fromJsonStatic(
      map["rule_sets"] ?? map,
      regionCode,
    );
    if (map["perapp"] is Map) {
      perapp = SettingConfigItemPerapp.fromJsonStatic(map["perapp"]);
    } else {
      perapp = SettingConfigItemPerapp.fromJsonStatic(map);
    }
    autoSelect = SettingConfigItemAutoSelect.fromJsonStatic(
      map["auto_select"] ?? map,
    );
    warp = SettingConfigItemUICloudflareWarp.fromJsonStatic(map["warp"] ?? map);
    tailscale = SettingConfigItemUITailscale.fromJsonStatic(
      map["tailscale"] ?? map,
    );
    webdav = SettingConfigItemWebDev.fromJsonStatic(map["webdav"]);
    autoBackup = SettingConfigItemAutobackup.fromJsonStatic(map["auto_backup"]);
    statistics = SettingConfigItemStatistics.fromJsonStatic(map["statistics"]);
    sniff = SettingConfigItemSniff.fromJsonStatic(map["sniff"]);
    ads = SettingConfigItemAds.fromJsonStatic(map["ads"]);

    autoConnectAfterLaunch = map["auto_connect_after_launch"] ?? false;
    autoConnectAtBoot = map["auto_connect_at_boot"] ?? true;
    allowedSenderPackages = ConvertUtils.getListStringFromDynamic(
      map["allowed_sender_packages"],
      true,
      [],
    )!;

    var name = map["ip_strategy"];
    if (name != null) {
      if (name == IPStrategy.ipv4Only.name) {
        ipStrategy = IPStrategy.ipv4Only;
      } else if (name == IPStrategy.preferIPv4.name) {
        ipStrategy = IPStrategy.preferIPv4;
      } else if (name == IPStrategy.preferIPv6.name) {
        ipStrategy = IPStrategy.preferIPv6;
      } else if (name == IPStrategy.ipv6Only.name) {
        ipStrategy = IPStrategy.ipv6Only;
      } else {
        ipStrategy = IPStrategy.ipv4Only;
      }
    } else {
      ipStrategy = map["enable_ipv6"] == true
          ? IPStrategy.preferIPv4
          : IPStrategy.ipv4Only;
    }

    // kav2：优先读 proxy_mode；老配置没有该字段时按 proxy_all 推导
    //（true → 全局代理，false/缺失 → 规则模式），行为与之前一致。
    var proxyMode_ = map["proxy_mode"];
    if (proxyMode_ is String && proxyModes.contains(proxyMode_)) {
      proxyMode = proxyMode_;
    } else {
      proxyMode = (map["proxy_all"] ?? false) == true
          ? proxyModeGlobal
          : proxyModeRule;
    }
    proxyAll = proxyMode == proxyModeGlobal;
    if (!proxyAll) {
      tun.enable = false;
    }
    var chainProxy_ = map["chain_proxy"] ?? map["front_proxy"];
    if (chainProxy_ is String) {
      if (chainProxy_.isNotEmpty) {
        chainProxy.add(chainProxy_);
      }
    } else {
      chainProxy = ConvertUtils.getListStringFromDynamic(
        chainProxy_,
        true,
        [],
      )!;
    }
    frontProxy = ConvertUtils.getListStringFromDynamic(
      map["front_proxy"],
      true,
      [],
    )!;
    front = map["front"] ?? true;

    privateDirect = map["private_direct"] ?? true;
    quitWhenSwitchSystemUser = map["quit_when_switch_systemUser"] ?? false;
    alwayOn = map["alway_on"] ?? false;

    if (map["disconnect_after_sleep_seconds"] != null) {
      disconnectAfterSleep = Duration(
        seconds: map["disconnect_after_sleep_seconds"],
      );
      if (disconnectAfterSleep!.inSeconds < 30) {
        disconnectAfterSleep = const Duration(seconds: 30);
      }
      if (disconnectAfterSleep!.inHours > 12) {
        disconnectAfterSleep = const Duration(hours: 12);
      }
    }

    if (map["time_connect"] != null) {
      timeConnect = Duration(seconds: map["time_connect"]);
    }
    if (map["time_disconnect"] != null) {
      timeDisconnect = Duration(seconds: map["time_disconnect"]);
    }

    disableAppImproveData =
        map["disable_app_improve_data"] ?? map["disable_ua_report"] ?? false;
    speedTestList = ConvertUtils.getListStringFromDynamic(
      map["speed_test_list"],
      true,
      [],
    )!;
    userAgents = ConvertUtils.getListStringFromDynamic(
      map["user_agents"],
      true,
      [],
    )!;

    speedTest = map["speed_test"] ?? "";
    if (speedTest.isEmpty) {
      speedTest = kSpeedTestList[0];
    }

    // kav2：测速间隔；非法值回落到 manual（仅手动）。
    speedTestInterval = map["speed_test_interval"] ?? speedTestIntervalManual;
    if (speedTestInterval != speedTestIntervalHourly &&
        speedTestInterval != speedTestIntervalDaily) {
      speedTestInterval = speedTestIntervalManual;
    }

    urlTestList = ConvertUtils.getListStringFromDynamic(
      map["url_test_list"],
      true,
      [],
    )!;
    urlTestTimeout = map["url_test_timeout"] ?? 15;
    urlTestAutoPick = map["url_test_auto_pick"] ?? false;
    if (urlTestTimeout < 1) {
      urlTestTimeout = 1;
    }
    if (urlTestTimeout > 15) {
      urlTestTimeout = 15;
    }

    urlTest = map["url_test"] ?? "";
    // kav2：小米/vivo/华为/苹果测延迟地址已取消（aa 2026-12-14），
    // 当前正选着其中一个的，更新后自动切回默认地址。
    const removedUrlTests = {
      "http://connect.rom.miui.com/generate_204",
      "http://wifi.vivo.com.cn/generate_204",
      "http://connectivitycheck.platform.hicloud.com/generate_204",
      "http://captive.apple.com/hotspot-detect.html",
      "https://www.apple.com/library/test/success.html",
    };
    if (urlTest.isEmpty || removedUrlTests.contains(urlTest)) {
      urlTest = kUrlTestList[0];
    }
    latencyCheckConcurrency =
        map["latency_check_concurrency"] ?? maxLatencyCheckConcurrency();
    if (latencyCheckConcurrency < 0 ||
        latencyCheckConcurrency > maxLatencyCheckConcurrency()) {
      latencyCheckConcurrency = maxLatencyCheckConcurrency();
    }

    latencyCheckResoveIP =
        map["latency_check_resolve_ip"] ??
        map["latency_check_resove_ip"] ??
        false;

    autoUpdateChannel = map["auto_update_channel"] ?? "";
    if (autoUpdateChannel.isEmpty) {
      autoUpdateChannel = Random().nextInt(10) < 3 ? "beta" : "stable";
    }
    checkByProxy =
        map["check_by_proxy"] ?? map["update_when_connected"] ?? false;
    autoDownloadUpdatePkg = map["auto_download_udpate_pkg"] ?? false;
    allowInsecureCertificate = map["allow_insecure_certificate"] ?? false;
    originSBProfile = map["origin_sb_profile"] ?? "";
    htmlBoardPort = map["html_board_port"] ?? htmlBoardPortDefault;
  }

  static SettingConfig fromJsonStatic(Map<String, dynamic>? map) {
    SettingConfig config = SettingConfig();
    config.fromJson(map);
    return config;
  }

  void reset() {
    var map = toJson();
    removeNotMap(map);
    final webdav_ = webdav;
    final warp_ = warp;
    map["language_tag"] = languageTag;
    map["region_code"] = regionCode;
    fromJson(map);
    webdav = webdav_;
    warp = warp_;
  }

  country.Country currentCountry() {
    final data = country.Countries.values.where((country) {
      if (country.alpha2 == regionCode) {
        return true;
      }

      return false;
    }).toList();
    if (data.isEmpty) {
      return country.Countries.values.first;
    }
    return data[0];
  }

  static String languageTagForCountry() {
    return LocaleSettings.currentLocale.languageTag.replaceAll("-", "_");
  }

  static int maxLatencyCheckConcurrency() {
    // kav2：测延迟并发降下来（aa 2026-12-20），安卓 10 并发互抢
    // 导致数值偏高；电脑 20->10，手机 10->5。
    return PlatformUtils.isPC() ? 10 : 5;
  }
}

class SettingManager {
  static bool _dirty = false;
  static final SettingConfig _config = SettingConfig();
  static final FileSaver _fileSaver = FileSaver();
  static Future<void> init({bool fromBackupRestore = false}) async {
    _fileSaver.setSavePath(await PathUtils.settingFilePath());
    await load();
    // kav2: sync the automation whitelist to where the Android
    // broadcast receiver reads it, so an already-saved whitelist
    // takes effect without waiting for the next settings save.
    await _syncAutomationWhitelist();
    // kav2: 恢复备份后也不强制开 TUN（默认关闭，aa 2026-12-12）。

    bool needSave = await parseConfig();
    if (needSave) {
      save();
    }
  }

  static Future<void> uninit() async {}
  static Future<bool> parseConfig() async {
    bool save = false;

    String languageTag = "en";
    if (_config.languageTag.isNotEmpty) {
      for (var locale in AppLocale.values) {
        if (locale.languageTag == _config.languageTag) {
          languageTag = locale.languageTag;
          break;
        }
      }
    } else {
      String planguageTag = [
        WidgetsBinding.instance.platformDispatcher.locale.languageCode,
        WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? "",
      ].join("-");
      for (var locale in AppLocale.values) {
        if (locale.languageTag == planguageTag) {
          languageTag = locale.languageTag;
          break;
        }
      }
    }

    if (languageTag.isEmpty) {
      languageTag = "en";
    }

    for (var locale in AppLocale.values) {
      if (languageTag == locale.languageTag) {
        save = true;
        _config.languageTag = languageTag;
        var current = LocaleSettings.currentLocale;
        if (current != locale) {
          await LocaleSettings.setLocale(locale);
        }

        break;
      }
    }

    if (_config.regionCode.isEmpty) {
      save = true;
      _config.regionCode =
          WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? "US";
    }

    return save;
  }

  static Future<void> load() async {
    String filePath = await PathUtils.settingFilePath();
    var file = File(filePath);
    bool exists = await file.exists();
    if (!exists) {
      _config.ui.autoOrientation = await SettingConfigItemUI.maybeTv();
      _config.ui.tvMode = _config.ui.autoOrientation;
      TextFieldEx.popupEdit = _config.ui.tvMode;
      return;
    }
    String content = "";
    try {
      content = await file.readAsString();
      if (content.isNotEmpty) {
        var config = jsonDecode(content);
        _config.fromJson(config);
        if (_config.uiScreen.backgroundImageType ==
                SettingConfigItemUIScreen.backgroundTypeLocal &&
            _config.uiScreen.backgroundImageLocal.isNotEmpty) {
          var file = File(_config.uiScreen.backgroundImageLocal);
          try {
            if (!await file.exists()) {
              _config.uiScreen.backgroundImageLocal = "";
            }
          } catch (err) {}
        }
      }
    } catch (err, stacktrace) {
      Log.w("SettingManager.load exception $filePath ${err.toString()}");
    }
  }

  static Future<void> save() async {
    // kav2: TUN only takes effect with global mode (aa
    // 2026-12-16); never persist a tun.enable residual in non-global
    // modes, whichever screen or import wrote it.
    if (_config.proxyMode != SettingConfig.proxyModeGlobal) {
      _config.tun.enable = false;
    }
    await _fileSaver.saveAsJson(_config);
    await _syncAutomationWhitelist();
  }

  // kav2: AutomationCommandReceiver (Android) cannot read the
  // Flutter profile dir reliably, so mirror allowed_sender_packages
  // into vpn_service.json in the setting file's directory and its
  // parent (filesDir on Android, where the receiver looks).
  static Future<void> _syncAutomationWhitelist() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      String settingPath = await PathUtils.settingFilePath();
      Directory dir = File(settingPath).parent;
      String content = jsonEncode({
        'allowed_sender_packages': _config.allowedSenderPackages,
      });
      await File('${dir.path}/vpn_service.json')
          .writeAsString(content, flush: true);
      await File('${dir.parent.path}/vpn_service.json')
          .writeAsString(content, flush: true);
    } catch (err) {}
  }

  static SettingConfig getConfig() {
    return _config;
  }

  static void reset() {
    _config.reset();
  }

  static Timer? _saveTimer;
  static void setDirty(bool dirty) {
    _dirty = dirty;
    if (dirty) {
      // kav2: persist promptly instead of only on dispose, so a
      // force-quit does not lose the change. Debounced 300ms.
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 300), () {
        if (_dirty) {
          _dirty = false;
          save();
        }
      });
    }
  }

  static bool getDirty() {
    return _dirty;
  }
}
