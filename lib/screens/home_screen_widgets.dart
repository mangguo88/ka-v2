// ignore_for_file: prefer_interpolation_to_compose_strings, use_build_context_synchronously, empty_catches, unused_catch_stack

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/biz.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/accessibility_utils.dart';
import 'package:kav2/app/utils/app_lifecycle_state_notify.dart';
import 'package:kav2/app/utils/clash_api.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/policy_group_utils.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/region_flag_utils.dart';
import 'package:kav2/app/utils/singbox_config_builder.dart';
import 'package:kav2/app/utils/tsubasa_core_manager.dart';
import 'package:kav2/app/utils/v2ray_txt_utils.dart';
import 'package:kav2/app/utils/xray_config_builder.dart';
import 'package:kav2/app/utils/xray_core_manager.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/add_profile_by_link_or_content_screen.dart';
import 'package:kav2/screens/add_profile_by_scan_qrcode_screen.dart';
import 'package:kav2/screens/common_widget.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/group_helper.dart';
import 'package:kav2/screens/policy_group_edit_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/theme_define.dart';
import 'package:kav2/screens/themes.dart';
import 'package:kav2/screens/widgets/card.dart';
import 'package:kav2/screens/widgets/constant.dart';
import 'package:kav2/screens/widgets/grid.dart';
import 'package:kav2/screens/widgets/sheet.dart';
import 'package:kav2/screens/widgets/tab.dart';
import 'package:kav2/screens/widgets/text.dart';
import 'package:kav2/screens/widgets/square_switch.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:tuple/tuple.dart';
import 'package:uuid/uuid.dart';
import 'package:vpn_service/state.dart';
import 'package:vpn_service/vpn_service.dart';

// kav2 (aa 2026-12-27): tsubasa latency never needs the
// sing-box service (running tunnel: direct request; not running:
// temporary yamabiko SOCKS instance). Starting sing-box test-only
// first was most of the 3-4s wait. No service start, no system
// proxy, no TUN: other proxy apps keep flowing.
final Set<String> _tsubasaTestingKeys = {};

Future<void> testTsubasaServersDirect(
  List<ProxyConfig> servers,
  void Function(ProxyConfig server) onDone,
) async {
  // Two temporary instances share inner address .4; never run the
  // same node twice at once (double click / overlapping entries).
  final todo = servers
      .where((s) => _tsubasaTestingKeys.add("${s.groupid}|${s.tag}"))
      .toList();
  if (todo.isEmpty) {
    return;
  }
  final settings = SettingManager.getConfig();
  try {
    await Future.wait(todo.map((server) async {
      try {
        final ms = await TsubasaCoreManager.testLatency(
                server, settings.urlTest, settings.urlTestTimeout)
            .timeout(const Duration(seconds: 20), onTimeout: () => null);
        ServerManager.updateByDelay(ms?.toString() ?? "-1", server);
      } finally {
        _tsubasaTestingKeys.remove("${server.groupid}|${server.tag}");
        onDone(server);
      }
    }));
  } finally {
    ServerManager.setDirty(true);
  }
}

abstract class SwitchCard extends StatefulWidget {
  const SwitchCard({
    super.key,
    this.icon,
    required this.title,
    this.text = "",
    this.tips = "",
    this.enable = false,
    this.onChanged,
    this.onPressed,
    this.focusNode,
  });

  final IconData? icon;
  final String title;
  final String text;
  final String tips;
  final bool enable;
  final bool Function(BuildContext context, bool)? onChanged;
  final Function()? onPressed;
  final FocusNode? focusNode;
}

abstract class SwitchCardState<T extends SwitchCard> extends State<T> {
  bool enable = false;
  @override
  void initState() {
    super.initState();
    enable = widget.enable;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: getWidgetHeight(1),
      child: CommonCard(
        focusNode: widget.focusNode,
        onPressed: widget.onPressed,
        alpha: SettingManager.getConfig().uiScreen.getWidgetAlpha(),
        info: Info(
          label: widget.title,
          iconData: widget.icon,
          tips: widget.tips,
        ),
        child: Container(
          padding: baseInfoEdgeInsets.copyWith(top: 4, bottom: 8, right: 8),
          child: Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                flex: 1,
                child: TooltipText(
                  text: Text(
                    widget.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.adjustSize(-2).toLight,
                  ),
                ),
              ),
              SquareSwitch(
                value: enable,
                activeThumbColor: Colors.white,
                activeTrackColor: ThemeDefine.kColorGreenBright,
                onChanged: (value) {
                  final statusText = value
                      ? Translations.of(context).meta.enable
                      : Translations.of(context).meta.disable;
                  AccessibilityUtils.announce(
                    context,
                    '${widget.title} $statusText',
                  );
                  enable = widget.onChanged?.call(context, value) ?? enable;
                  setState(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

abstract class FutureSwitchCard extends StatefulWidget {
  const FutureSwitchCard({
    super.key,
    this.icon,
    required this.title,
    this.tips = "",
    this.text = "",
    this.getEnable,
    this.onChanged,
    this.onPressed,
    this.onLongPress,
    this.focusNode,
  });
  final IconData? icon;
  final String title;
  final String tips;
  final String text;
  final Future<bool> Function()? getEnable;
  final Future<void> Function(BuildContext context, bool)? onChanged;
  final Function(BuildContext context)? onPressed;
  final Function()? onLongPress;
  final FocusNode? focusNode;
}

abstract class FutureSwitchCardState<T extends FutureSwitchCard>
    extends State<T> {
  bool enabled = false;
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: getWidgetHeight(1),
      child: CommonCard(
        alpha: SettingManager.getConfig().uiScreen.getWidgetAlpha(),
        focusNode: widget.focusNode,
        onPressed: widget.onPressed == null
            ? null
            : () {
                widget.onPressed!.call(context);
              },
        onLongPress: widget.onLongPress,
        info: Info(
          label: widget.title,
          iconData: widget.icon,
          tips: widget.tips,
        ),
        child: Container(
          padding: baseInfoEdgeInsets.copyWith(top: 4, bottom: 8, right: 8),
          child: Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                flex: 1,
                child: TooltipText(
                  text: Text(
                    widget.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.adjustSize(-2).toLight,
                  ),
                ),
              ),
              FutureBuilder(
                future: widget.getEnable?.call(),
                builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
                  enabled = snapshot.hasData && snapshot.data!;
                  return SquareSwitch(
                    value: enabled,
                    activeThumbColor: Colors.white,
                    activeTrackColor: ThemeDefine.kColorGreenBright,
                    onChanged: (value) {
                      final statusText = value
                          ? Translations.of(context).meta.enable
                          : Translations.of(context).meta.disable;
                      AccessibilityUtils.announce(
                        context,
                        '${widget.title} $statusText',
                      );
                      widget.onChanged?.call(context, value);
                      setState(() {});
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

abstract class TextCard0 extends StatefulWidget {
  const TextCard0({
    super.key,
    this.icon,
    required this.title,
    this.tips = "",
    this.focusNode,
    this.onPressed,
    this.onLongPress,
  });
  final IconData? icon;
  final String title;
  final String tips;

  final FocusNode? focusNode;
  final Function()? onPressed;
  final Function()? onLongPress;
}

abstract class TextCard0State<T extends TextCard0> extends State<T> {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: getWidgetHeight(0),
      child: CommonCard(
        alpha: SettingManager.getConfig().uiScreen.getWidgetAlpha(),
        info: Info(
          iconData: widget.icon,
          label: widget.title,
          tips: widget.tips,
        ),
        onPressed: widget.onPressed,
        onLongPress: widget.onLongPress,
        focusNode: widget.focusNode,
        child: Container(
          padding: baseInfoEdgeInsets.copyWith(top: 0),
          child: null,
        ),
      ),
    );
  }
}

abstract class TextCard1 extends StatefulWidget {
  const TextCard1({
    super.key,
    this.icon,
    required this.title,
    this.tips = "",
    required this.notifier,
    this.focusNode,
    this.onPressed,
    this.onLongPress,
  });
  final IconData? icon;
  final String title;
  final String tips;
  final ValueNotifier<String> notifier;
  final FocusNode? focusNode;
  final Function()? onPressed;
  final Function()? onLongPress;
}

abstract class TextCard1State<T extends TextCard1> extends State<T> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SizedBox(
      height: getWidgetHeight(1),
      child: CommonCard(
        alpha: SettingManager.getConfig().uiScreen.getWidgetAlpha(),
        info: Info(
          iconData: widget.icon,
          label: widget.title,
          tips: widget.tips,
        ),
        onPressed: widget.onPressed,
        onLongPress: widget.onLongPress,
        focusNode: widget.focusNode,
        child: Container(
          padding: baseInfoEdgeInsets.copyWith(top: 0),
          child: Column(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                //height: 30, // globalState.measure.bodyMediumHeight + 2,
                child: ValueListenableBuilder(
                  valueListenable: widget.notifier,
                  builder: (_, value, _) {
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.toLight
                              .adjustSize(1)
                              .copyWith(
                                fontFamily: Platform.isWindows ? 'Emoji' : null,
                              ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

abstract class TextCard2Line extends StatefulWidget {
  const TextCard2Line({
    super.key,
    this.icon,
    required this.title,
    this.tips = "",
    required this.notifier,
    required this.notifier2,
    this.onPressed,
    this.onLongPress,
    this.focusNode,
  });
  final IconData? icon;
  final String title;
  final String tips;
  final ValueNotifier<String> notifier;
  final ValueNotifier<String> notifier2;
  final Function()? onPressed;
  final Function()? onLongPress;
  final FocusNode? focusNode;
}

abstract class TextCard2LineState<T extends TextCard2Line> extends State<T> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: getWidgetHeight(2),
      child: CommonCard(
        alpha: SettingManager.getConfig().uiScreen.getWidgetAlpha(),
        info: Info(
          iconData: widget.icon,
          label: widget.title,
          tips: widget.tips,
        ),
        onPressed: widget.onPressed,
        onLongPress: widget.onLongPress,
        focusNode: widget.focusNode,
        child: Container(
          padding: baseInfoEdgeInsets.copyWith(top: 0),
          child: Column(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                //height: 30, // globalState.measure.bodyMediumHeight + 2,
                child: ValueListenableBuilder(
                  valueListenable: widget.notifier,
                  builder: (_, value, _) {
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        Text(
                          value,
                          style: theme.textTheme.bodyMedium?.toLight.adjustSize(
                            1,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              SizedBox(
                //height: 30, // globalState.measure.bodyMediumHeight + 2,
                child: ValueListenableBuilder(
                  valueListenable: widget.notifier2,
                  builder: (_, value, _) {
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        Text(
                          value,
                          style: theme.textTheme.bodyMedium?.toLight.adjustSize(
                            1,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeWidgetCard0Options {
  final GlobalKey key = GlobalKey();
  final Function()? onPressed;
  final Function()? onLongPress;
  final FocusNode? focusNode;

  HomeWidgetCard0Options(this.onPressed, this.onLongPress, this.focusNode);
}

class HomeWidgetCard1Options {
  final GlobalKey key = GlobalKey();
  ValueNotifier<String> notifier = ValueNotifier<String>("");
  final Function()? onPressed;
  final Function()? onLongPress;
  final FocusNode? focusNode;

  HomeWidgetCard1Options(this.onPressed, this.onLongPress, this.focusNode);
}

class HomeWidgetCard2Options {
  final GlobalKey key = GlobalKey();
  ValueNotifier<String> notifier = ValueNotifier<String>("");
  ValueNotifier<String> notifier2 = ValueNotifier<String>("");
  final Function()? onPressed;
  final Function()? onLongPress;
  final FocusNode? focusNode;

  HomeWidgetCard2Options(this.onPressed, this.onLongPress, this.focusNode);
}

class HomeWidgetSwitchOptions {
  final GlobalKey key = GlobalKey();
  final Function(bool value)? onChanged;
  final Function()? onAfterPressed;
  final FocusNode? focusNode;

  HomeWidgetSwitchOptions(this.onChanged, this.onAfterPressed, this.focusNode);
}

class HomeWidgetProfileSubTrafficOptions {
  final GlobalKey key = GlobalKey();
  ValueNotifier<String> notifier = ValueNotifier<String>("");
  final FocusNode? focusNode;
  HomeWidgetProfileSubTrafficOptions(this.focusNode);
}

/// kav2：代理模式（与 SettingConfig.proxyMode* 四值对应）。
/// 枚举顺序即界面上的显示顺序：全局代理、绕过大陆、规则模式、直连。
enum Mode { global, bypass, rule, direct }

/// setting.proxyMode（字符串）→ Mode；非法/缺失默认规则模式。
Mode proxyModeFromSetting() {
  switch (SettingManager.getConfig().proxyMode) {
    case SettingConfig.proxyModeGlobal:
      return Mode.global;
    case SettingConfig.proxyModeBypass:
      return Mode.bypass;
    case SettingConfig.proxyModeDirect:
      return Mode.direct;
    default:
      return Mode.rule;
  }
}

/// Mode → setting.proxyMode 字符串。
String proxyModeName(Mode mode) {
  switch (mode) {
    case Mode.global:
      return SettingConfig.proxyModeGlobal;
    case Mode.bypass:
      return SettingConfig.proxyModeBypass;
    case Mode.direct:
      return SettingConfig.proxyModeDirect;
    case Mode.rule:
      return SettingConfig.proxyModeRule;
  }
}

class HomeWidgetOutboundModeOptions {
  final GlobalKey key = GlobalKey();
  final Function(Mode)? onChanged;
  final FocusNode? focusNode;

  HomeWidgetOutboundModeOptions(this.onChanged, this.focusNode);
}

class HomeWidgetOptions {
  HomeWidgetCard1Options? runtimeInfo;
  HomeWidgetCard1Options? memoryInfo;
  HomeWidgetCard1Options? connectionsInfo;
  HomeWidgetCard1Options? outletIpByCurrentSelectedInfo;
  //HomeWidgetCard1Options? outletIpByDirectInfo;
  HomeWidgetCard2Options? trafficTotalInfo;
  HomeWidgetCard2Options? trafficProxyInfo;
  HomeWidgetCard2Options? trafficSpeedInfo;

  HomeWidgetProfileSubTrafficOptions? profileSubTraffic;
  HomeWidgetOutboundModeOptions? outboundMode;

  HomeWidgetSwitchOptions? tun;
  HomeWidgetSwitchOptions? tunRouteExclusion;
  HomeWidgetSwitchOptions? systemProxy;
  HomeWidgetSwitchOptions? systemProxyBypass;

  HomeWidgetCard0Options? myProfiles;
  HomeWidgetCard0Options? addProfile;
  HomeWidgetCard0Options? perapp;
  HomeWidgetCard0Options? dns;
  HomeWidgetCard0Options? diversion;
  HomeWidgetCard0Options? diversionRules;
  HomeWidgetCard0Options? netCheck;
  HomeWidgetCard0Options? speedtest;
  HomeWidgetCard0Options? myLink;
  HomeWidgetCard0Options? appleTv;
  HomeWidgetCard0Options? htmlBoard;
  HomeWidgetCard0Options? netshare;
  HomeWidgetCard0Options? statistics;
  HomeWidgetCard0Options? backupAndSync;

  final Map<FocusNode?, GlobalKey?> focusToKeys = {};
  HomeWidgetOptions({
    this.runtimeInfo,
    this.memoryInfo,
    this.connectionsInfo,
    this.outletIpByCurrentSelectedInfo,
    // this.outletIpByDirectInfo,
    this.trafficTotalInfo,
    this.trafficProxyInfo,
    this.trafficSpeedInfo,
    this.profileSubTraffic,
    this.outboundMode,
    this.tun,
    this.tunRouteExclusion,
    this.systemProxy,
    this.systemProxyBypass,
    this.myProfiles,
    this.addProfile,
    this.perapp,
    this.dns,
    this.diversion,
    this.diversionRules,
    this.netCheck,
    this.speedtest,
    this.myLink,
    this.appleTv,
    this.htmlBoard,
    this.netshare,
    this.statistics,
    this.backupAndSync,
  }) {
    focusToKeys[runtimeInfo?.focusNode] = runtimeInfo?.key;
    focusToKeys[memoryInfo?.focusNode] = memoryInfo?.key;
    focusToKeys[connectionsInfo?.focusNode] = connectionsInfo?.key;
    focusToKeys[outletIpByCurrentSelectedInfo?.focusNode] =
        outletIpByCurrentSelectedInfo?.key;
    //focusToKeys[outletIpByDirectInfo?.focusNode] = outletIpByDirectInfo?.key;
    focusToKeys[trafficTotalInfo?.focusNode] = trafficTotalInfo?.key;
    focusToKeys[trafficProxyInfo?.focusNode] = trafficProxyInfo?.key;
    focusToKeys[trafficSpeedInfo?.focusNode] = trafficSpeedInfo?.key;
    focusToKeys[profileSubTraffic?.focusNode] = profileSubTraffic?.key;
    focusToKeys[outboundMode?.focusNode] = outboundMode?.key;
    focusToKeys[tun?.focusNode] = tun?.key;
    focusToKeys[tunRouteExclusion?.focusNode] = tunRouteExclusion?.key;
    focusToKeys[systemProxy?.focusNode] = systemProxy?.key;
    focusToKeys[systemProxyBypass?.focusNode] = systemProxyBypass?.key;
    focusToKeys[myProfiles?.focusNode] = myProfiles?.key;
    focusToKeys[addProfile?.focusNode] = addProfile?.key;
    focusToKeys[perapp?.focusNode] = perapp?.key;
    focusToKeys[dns?.focusNode] = dns?.key;
    focusToKeys[diversion?.focusNode] = diversion?.key;
    focusToKeys[diversionRules?.focusNode] = diversionRules?.key;
    focusToKeys[netCheck?.focusNode] = netCheck?.key;
    focusToKeys[speedtest?.focusNode] = speedtest?.key;
    focusToKeys[myLink?.focusNode] = myLink?.key;
    focusToKeys[appleTv?.focusNode] = appleTv?.key;
    focusToKeys[htmlBoard?.focusNode] = htmlBoard?.key;
    focusToKeys[netshare?.focusNode] = netshare?.key;
    focusToKeys[statistics?.focusNode] = statistics?.key;
    focusToKeys[backupAndSync?.focusNode] = backupAndSync?.key;
  }
}

class RunTimeInfoCard extends TextCard1 {
  RunTimeInfoCard({
    super.key,
    required super.notifier,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.access_time_outlined, title: t.meta.runDuration);

  @override
  State<RunTimeInfoCard> createState() => _RunTimeInfoCardState();
  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "run_time_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _RunTimeInfoCardState extends TextCard1State<RunTimeInfoCard> {}

class MemoryInfoCard extends TextCard1 {
  MemoryInfoCard({
    super.key,
    required super.notifier,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.memory, title: t.meta.memory);

  @override
  State<MemoryInfoCard> createState() => _MemoryInfoCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "memory_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _MemoryInfoCardState extends TextCard1State<MemoryInfoCard> {}

class ConnectionsInfoCard extends TextCard1 {
  ConnectionsInfoCard({
    super.key,
    required super.notifier,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.monitor_outlined, title: t.meta.connect);

  @override
  State<ConnectionsInfoCard> createState() => _ConnectionsInfoCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "connections_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _ConnectionsInfoCardState extends TextCard1State<ConnectionsInfoCard> {}

class OutletIpByCurrentSelectedInfoCard extends TextCard1 {
  OutletIpByCurrentSelectedInfoCard({
    super.key,
    required super.notifier,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.location_pin, title: t.meta.outletIpByCurrentSelected);

  @override
  State<OutletIpByCurrentSelectedInfoCard> createState() =>
      _OutletIpByCurrentSelectedInfoCardState();
  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "outlet_ip_by_current_selected_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _OutletIpByCurrentSelectedInfoCardState
    extends TextCard1State<OutletIpByCurrentSelectedInfoCard> {}

/*
class OutletIpByDirectInfoCard extends TextCard1 {
  OutletIpByDirectInfoCard({
    super.key,
    required super.notifier,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(
          icon: Icons.location_pin,
          title: t.meta.outletIpByDirect,
        );

  @override
  State<OutletIpByDirectInfoCard> createState() =>
      _OutletIpByDirectInfoCardState();
  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "outlet_ip_by_direct_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _OutletIpByDirectInfoCardState
    extends TextCard1State<OutletIpByDirectInfoCard> {}
*/
class TrafficTotalInfoCard extends TextCard2Line {
  TrafficTotalInfoCard({
    super.key,
    required super.notifier,
    required super.notifier2,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.data_saver_off, title: t.meta.trafficTotal);

  @override
  State<TrafficTotalInfoCard> createState() => _TrafficTotalInfoCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "traffic_total_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _TrafficTotalInfoCardState
    extends TextCard2LineState<TrafficTotalInfoCard> {}

class TrafficProxyInfoCard extends TextCard2Line {
  TrafficProxyInfoCard({
    super.key,
    required super.notifier,
    required super.notifier2,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.data_saver_off, title: t.meta.trafficProxy);

  @override
  State<TrafficProxyInfoCard> createState() => _TrafficProxyInfoCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "traffic_proxy_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _TrafficProxyInfoCardState
    extends TextCard2LineState<TrafficProxyInfoCard> {}

class TrafficSpeedInfoCard extends TextCard2Line {
  TrafficSpeedInfoCard({
    super.key,
    required super.notifier,
    required super.notifier2,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.speed, title: t.meta.netSpeed);

  @override
  State<TrafficSpeedInfoCard> createState() => _TrafficSpeedInfoCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "traffic_speed_info";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _TrafficSpeedInfoCardState
    extends TextCard2LineState<TrafficSpeedInfoCard> {}

class ProfileSubTrafficInfoCard extends StatefulWidget {
  const ProfileSubTrafficInfoCard({
    super.key,
    required this.groupidNotifier,
    this.focusNode,
  });

  final ValueNotifier<String> groupidNotifier;
  final FocusNode? focusNode;

  @override
  State<ProfileSubTrafficInfoCard> createState() =>
      _ProfileSubTrafficInfoState();
  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "profile_sub_traffic_info";
  }

  static int crossAxisCellCount() {
    return 8;
  }
}

class _ProfileSubTrafficInfoState extends State<ProfileSubTrafficInfoCard> {
  @override
  void initState() {
    super.initState();
    ServerManager.onEventRemoteTrafficReload(
      hashCode,
      (String groupid) {
        setState(() {});
      },
      (String groupid) {
        setState(() {});
      },
    );
    ServerManager.onEventUpdateConfig(hashCode, (
      List<ServerConfigGroupItem> groups,
    ) async {
      bool refresh = false;
      for (var group in groups) {
        if (group.groupid == widget.groupidNotifier.value) {
          refresh = true;
          break;
        }
      }
      if (refresh) {
        if (!mounted) {
          return;
        }
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    ServerManager.removeListener(hashCode);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    num line = 1;
    final group = ServerManager.getByGroupId(widget.groupidNotifier.value);
    bool expiring = false;
    String expireTime = "";
    TextStyle? textStyle;
    if (group != null && group.traffic != null) {
      var settings = SettingManager.getConfig();
      Tuple2<bool, String> exp = group.traffic!.getExpireTime(
        settings.languageTag,
      );
      expiring = exp.item1;
      expireTime = exp.item2;
      line = 3;
      final ts = theme.textTheme.bodyMedium?.toLight.adjustSize(1);
      textStyle = TextStyle(
        fontSize: ts!.fontSize,
        color: expiring ? Colors.red : ts.color,
      );
    }

    return SizedBox(
      height: getWidgetHeight(line),
      child: CommonCard(
        alpha: SettingManager.getConfig().uiScreen.getWidgetAlpha(),
        info: Info(
          iconData: Icons.list_alt_outlined,
          label: t.meta.currentProfile,
        ),
        focusNode: widget.focusNode,
        onPressed: onPress,
        child: Container(
          padding: baseInfoEdgeInsets.copyWith(top: 0),
          child: group != null
              ? Column(
                  mainAxisSize: MainAxisSize.max,
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      //height: 30, // globalState.measure.bodyMediumHeight + 2,
                      child: Row(
                        children: [
                          if (ServerManager.isReloadingTraffic(group.groupid) ||
                              ServerManager.isReloading(group.groupid)) ...[
                            const SizedBox(
                              height: 20,
                              width: 20,
                              child: RepaintBoundary(
                                child: CircularProgressIndicator(),
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            group.remark,
                            style: theme.textTheme.bodyMedium?.toLight
                                .adjustSize(1),
                          ),
                        ],
                      ),
                    ),
                    if (group.traffic != null) ...[
                      SizedBox(
                        //height: 30, // globalState.measure.bodyMediumHeight + 2,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            Text(
                              "↑ ${group.traffic!.upload} ↓ ${group.traffic!.download} / ${group.traffic!.total}",
                              style: theme.textTheme.bodyMedium?.toLight
                                  .adjustSize(1),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        //height: 30, // globalState.measure.bodyMediumHeight + 2,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [Text(expireTime, style: textStyle)],
                        ),
                      ),
                    ],
                  ],
                )
              : SizedBox.shrink(),
        ),
      ),
    );
  }

  void onPress() async {
    final group = ServerManager.getByGroupId(widget.groupidNotifier.value);
    if (group == null || !group.isRemote()) {
      return;
    }
    List<Widget> widgets = [
      ListTile(
        title: Text("${t.meta.refresh} ${t.meta.traffic}"),
        onTap: () async {
          Navigator.pop(context);
          ServerManager.reloadTraffic(group.groupid);
        },
      ),
      ListTile(
        title: Text("${t.meta.update} ${t.meta.profile}"),
        onTap: () async {
          Navigator.pop(context);
          ServerManager.reload(group.groupid);
          setState(() {});
        },
      ),
    ];

    showSheetWidgets(context: context, widgets: widgets);
  }
}

class TunCard extends FutureSwitchCard {
  TunCard({
    super.key,
    this.onAfterPressed,
    this.onValueChanged,
    super.focusNode,
  }) : super(
         icon: Icons.stacked_line_chart,
         title: "TUN",
         text: t.meta.enable,
         getEnable: TunCard.getEnabled,
         onPressed: (context) async {
           await GroupHelper.showTun(context, "settings");
           onAfterPressed?.call();
         },
         onChanged: (context, value) async {
           await TunCard.setEnabled(
             context,
             value,
             onValueChanged: onValueChanged,
           );
         },
       );
  final Function()? onAfterPressed;
  final Function(bool value)? onValueChanged;

  /// kav2：TUN 开关的完整逻辑抽出来，首页顶栏的 TUN 开关复用同一份
  /// （Windows 管理员检查、Linux 服务授权、只在可切换状态下写配置）。
  static Future<void> setEnabled(
    BuildContext context,
    bool value, {
    Function(bool value)? onValueChanged,
  }) async {
    // kav2: same TUN semantics everywhere (aa 2026-12-16):
    // non-global modes cannot turn TUN on, from any switch.
    if (value &&
        SettingManager.getConfig().proxyMode !=
            SettingConfig.proxyModeGlobal) {
      await DialogUtils.showAlertDialog(
        context,
        "非全局模式不支持开启 TUN。分流规则按所选规则走，"
        "国内网站和软件直连；要全部走节点，先选全局模式再开 TUN。",
      );
      return;
    }
    if (value) {
      if (Platform.isWindows) {
        bool admin = VPNService.isRunAsAdmin();
        if (!admin) {
          final tcontext = Translations.of(context);
          await DialogUtils.showAlertDialog(
            context,
            tcontext.SettingsScreen.needRunAsAdmin,
          );
          return;
        }
      } else if (Platform.isLinux) {
        final servicePath = PathUtils.serviceExePath();
        if (!await FlutterVpnService.isServiceAuthorized(servicePath)) {
          String? password = await DialogUtils.showPasswordInputDialog(
            context,
          );
          if (password == null || password.isEmpty) {
            return;
          }
          final result = await FlutterVpnService.authorizeService(
            servicePath,
            password,
          );
          if (result != null) {
            await DialogUtils.showAlertDialog(
              context,
              "authorizeService: ${result.message}",
            );
            return;
          }
        }
      }
    }
    final state = await VPNService.getState();
    if (state == FlutterVpnServiceState.invalid ||
        state == FlutterVpnServiceState.connected ||
        state == FlutterVpnServiceState.disconnected) {
      SettingManager.getConfig().tun.enable = value;
      SettingManager.setDirty(true);
      SettingManager.save();
      onValueChanged?.call(value);
    }
  }

  @override
  State<TunCard> createState() => _TunSwitchCardState();

  static Future<bool> getEnabled() async {
    // kav2: show the user-facing TUN switch value (global mode
    // only), not the internal capture state; Android split mode
    // captures internally while this switch stays off.
    return VPNService.getTunSwitchValue();
  }

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "tun";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _TunSwitchCardState extends FutureSwitchCardState<TunCard> {
  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }
}

class TunRouteExclusionCard extends FutureSwitchCard {
  TunRouteExclusionCard({
    super.key,
    this.onAfterPressed,
    this.onValueChanged,
    super.focusNode,
  }) : super(
         icon: Icons.stacked_line_chart,
         title: "TUN-${t.SettingsScreen.tunRouteExclude}",
         text: t.meta.enable,
         getEnable: getEnabled,
         onChanged: (context, value) async {
           SettingManager.getConfig().tun.routeExclude = value;
           final state = await VPNService.getState();
           if (state == FlutterVpnServiceState.invalid ||
               state == FlutterVpnServiceState.connected ||
               state == FlutterVpnServiceState.disconnected) {
             bool enable = await VPNService.getTunMode();
             if (enable) {
               SettingManager.setDirty(true);
             }
             onValueChanged?.call(value);
           }
           SettingManager.save();
         },
       );
  final Function()? onAfterPressed;
  final Function(bool value)? onValueChanged;

  @override
  State<TunRouteExclusionCard> createState() =>
      _TunSwitchRouteExclusionCardState();

  static Future<bool> getEnabled() async {
    return SettingManager.getConfig().tun.routeExclude;
  }

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "tun-route-exclusion";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _TunSwitchRouteExclusionCardState
    extends FutureSwitchCardState<TunRouteExclusionCard> {
  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }
}

class SystemProxyCard extends FutureSwitchCard {
  SystemProxyCard({
    super.key,
    this.onAfterPressed,
    this.onValueChanged,
    super.focusNode,
  }) : super(
         icon: Icons.shuffle,
         title: t.meta.systemProxy,
         tips: t.HomeScreen.systemProxyTips(
           hp: SettingManager.getConfig().proxy.mixedRulePort,
           sp: SettingManager.getConfig().proxy.mixedRulePort,
         ),
         text: t.meta.enable,
         getEnable: VPNService.getSystemProxyEnable,
         onPressed: (context) {
           onAfterPressed?.call();
         },
         onChanged: (context, value) async {
           await VPNService.setSystemProxy(value);
           final newValue = await VPNService.getSystemProxyEnable();
           if (value != newValue) {
             onValueChanged?.call(value);
           }
         },
       );
  final Function()? onAfterPressed;
  final Function(bool value)? onValueChanged;
  @override
  State<SystemProxyCard> createState() => _SystemProxySwitchCardState();

  static bool supportedCurrentPlatfrom() {
    return [
      PlatformUtils.windows,
      PlatformUtils.macos,
      PlatformUtils.linux,
    ].contains(Platform.operatingSystem);
  }

  static String id() {
    return "system_proxy";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _SystemProxySwitchCardState
    extends FutureSwitchCardState<SystemProxyCard> {
  Timer? _timerChecker;
  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      createChecker();
      AppLifecycleStateNofity.onStateResumed(hashCode, _onStateResumed);
      AppLifecycleStateNofity.onStatePaused(hashCode, _onStatePaused);
    }
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      AppLifecycleStateNofity.onStateResumed(hashCode, null);
      AppLifecycleStateNofity.onStatePaused(hashCode, null);
    }
    destroyChecker();
    super.dispose();
  }

  Future<void> _onStateResumed() async {
    createChecker();
  }

  Future<void> _onStatePaused() async {
    destroyChecker();
  }

  void createChecker() {
    _timerChecker ??= Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (AppLifecycleStateNofity.isPaused()) {
        return;
      }

      bool systemProxyset = await VPNService.getSystemProxyEnable();
      if (systemProxyset != enabled) {
        enabled = systemProxyset;
        setState(() {});
      }
    });
  }

  void destroyChecker() {
    _timerChecker?.cancel();
    _timerChecker = null;
  }
}

class SystemProxyBypassCard extends FutureSwitchCard {
  SystemProxyBypassCard({
    super.key,
    this.onAfterPressed,
    this.onValueChanged,
    super.focusNode,
  }) : super(
         icon: Icons.shuffle,
         title: PlatformUtils.isPC()
             ? t.SettingsScreen.bypassSystemProxy
             : t.SettingsScreen.tunAllowBypassHttpProxy,

         text: t.meta.enable,
         getEnable: getEnabled,
         onPressed: (context) {
           onAfterPressed?.call();
         },
         onChanged: (context, value) async {
           SettingManager.getConfig().proxy.bypassSystemProxy = value;
           if (PlatformUtils.isPC()) {
             if (await VPNService.getSystemProxyEnable()) {
               await VPNService.setSystemProxy(true);
             }
           } else if (PlatformUtils.isMobile()) {
             if (SettingManager.getConfig().tun.appendHttpProxy) {
               SettingManager.setDirty(true);
             }
           }
           onValueChanged?.call(value);
           SettingManager.save();
         },
       );
  final Function()? onAfterPressed;
  final Function(bool value)? onValueChanged;
  @override
  State<SystemProxyBypassCard> createState() =>
      _SystemProxyBypassSwitchCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "system_proxy_bypass";
  }

  static int crossAxisCellCount() {
    return 4;
  }

  static Future<bool> getEnabled() async {
    return SettingManager.getConfig().proxy.bypassSystemProxy;
  }
}

class _SystemProxyBypassSwitchCardState
    extends FutureSwitchCardState<SystemProxyBypassCard> {
  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }
}

class StatisticsAndAnalysisCard extends TextCard0 {
  StatisticsAndAnalysisCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(
         icon: Icons.show_chart_outlined,
         title: t.meta.statisticsAndAnalysis,
       );

  @override
  State<StatisticsAndAnalysisCard> createState() => _StatisticsCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "statistics";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _StatisticsCardState extends TextCard0State<StatisticsAndAnalysisCard> {}

class BackupAndSyncCard extends TextCard0 {
  BackupAndSyncCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.cloud_sync_outlined, title: t.meta.backupAndSync);

  @override
  State<BackupAndSyncCard> createState() => _BackupAndSyncCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "backupandsync";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _BackupAndSyncCardState extends TextCard0State<BackupAndSyncCard> {}

class OutboundModeCard extends StatefulWidget {
  const OutboundModeCard({super.key, this.onChanged, this.focusNode});

  final Function(Mode mode)? onChanged;
  final FocusNode? focusNode;
  @override
  State<OutboundModeCard> createState() => _OutboundModeCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "outbound_mode";
  }

  static int crossAxisCellCount() {
    return 8;
  }
}

class _OutboundModeCardState extends State<OutboundModeCard> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = getWidgetHeight(0.72);
    int alpha = SettingManager.getConfig().uiScreen.getWidgetAlpha();
    int thumbColorAlpha = alpha + 100;
    if (thumbColorAlpha > 255) {
      thumbColorAlpha = 255;
    }
    final mode = proxyModeFromSetting();
    return SizedBox(
      height: height,
      child: CommonCard(
        alpha: SettingManager.getConfig().uiScreen.getWidgetAlpha(),
        padding: EdgeInsets.zero,
        focusNode: widget.focusNode,
        onPressed: () {},
        child: Container(
          constraints: BoxConstraints.expand(),
          child: CommonTabBar<Mode>(
            children: Map.fromEntries(
              Mode.values.map(
                (item) => MapEntry(
                  item,
                  Container(
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(),
                    height: height - 16,
                    child: Text(
                      getModeName(context, item),
                      style: theme.textTheme.titleSmall
                          ?.adjustSize(1)
                          .copyWith(
                            color: item == mode
                                ? theme.colorScheme.onSecondaryContainer
                                : null,
                          ),
                    ),
                  ),
                ),
              ),
            ),
            padding: EdgeInsets.symmetric(horizontal: 8),
            groupValue: mode,
            onValueChanged: (value) async {
              if (value == null) {
                return;
              }
              final state = await VPNService.getState();
              if (state == FlutterVpnServiceState.invalid ||
                  state == FlutterVpnServiceState.connected ||
                  state == FlutterVpnServiceState.disconnected) {
                if (value == proxyModeFromSetting()) {
                  return;
                }
                SettingManager.getConfig().setProxyMode(proxyModeName(value));
                SettingManager.save();
                widget.onChanged?.call(value);
              }

              setState(() {});
            },
            thumbColor: theme.colorScheme.secondaryContainer.withAlpha(
              thumbColorAlpha,
            ),
          ),
        ),
      ),
    );
  }

  String getModeName(BuildContext context, Mode mode) {
    final tcontext = Translations.of(context);
    switch (mode) {
      case Mode.global:
        return tcontext.meta.global;
      case Mode.bypass:
        // 硬编码：i18n 暂无“绕过大陆”词条，沿用顶栏下拉的硬编码写法。
        return "绕过大陆";
      case Mode.rule:
        return tcontext.meta.rule;
      case Mode.direct:
        return tcontext.outboundRuleMode.direct;
    }
  }
}

class MyProfilesCard extends TextCard0 {
  MyProfilesCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.list_alt_outlined, title: t.meta.myProfiles);

  @override
  State<MyProfilesCard> createState() => _MyProfilesCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "my_profiles";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _MyProfilesCardState extends TextCard0State<MyProfilesCard> {}

class AddProfileCard extends TextCard0 {
  AddProfileCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.add_outlined, title: t.meta.addProfile);

  @override
  State<AddProfileCard> createState() => _AddProfileCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "add_profile";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _AddProfileCardState extends TextCard0State<AddProfileCard> {}

class PerAppCard extends TextCard0 {
  PerAppCard({super.key, super.onPressed, super.onLongPress, super.focusNode})
    : super(
        icon: Icons.merge_type_outlined,
        title: t.PerAppAndroidScreen.title,
      );

  @override
  State<PerAppCard> createState() => _PerAppCardState();

  static bool supportedCurrentPlatfrom() {
    return [PlatformUtils.android].contains(Platform.operatingSystem);
  }

  static String id() {
    return "perapp";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _PerAppCardState extends TextCard0State<PerAppCard> {}

class DNSCard extends TextCard0 {
  DNSCard({super.key, super.onPressed, super.onLongPress, super.focusNode})
    : super(icon: Icons.dns_outlined, title: t.meta.dns);

  @override
  State<DNSCard> createState() => _DNSCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "dns";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _DNSCardState extends TextCard0State<DNSCard> {}

class DiversionCard extends TextCard0 {
  DiversionCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.alt_route_outlined, title: t.meta.diversion);

  @override
  State<DiversionCard> createState() => _DiversionCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "diversion";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _DiversionCardState extends TextCard0State<DiversionCard> {}

class DiversionRulesCard extends TextCard0 {
  DiversionRulesCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.alt_route_outlined, title: t.meta.diversionRules);

  @override
  State<DiversionRulesCard> createState() => _DiversionRulesCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "diversion_rules";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _DiversionRulesCardState extends TextCard0State<DiversionRulesCard> {}

class NetcheckCard extends TextCard0 {
  NetcheckCard({super.key, super.onPressed, super.onLongPress, super.focusNode})
    : super(icon: Icons.network_check_outlined, title: t.NetCheckScreen.title);

  @override
  State<NetcheckCard> createState() => _NetcheckCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "net_check";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _NetcheckCardState extends TextCard0State<NetcheckCard> {}

class SpeedTestCard extends TextCard0 {
  SpeedTestCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.speed_outlined, title: t.SettingsScreen.speedTest);

  @override
  State<SpeedTestCard> createState() => _SpeedTestCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "speed_test";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _SpeedTestCardState extends TextCard0State<SpeedTestCard> {}

class MyLinkCard extends TextCard0 {
  MyLinkCard({super.key, super.onPressed, super.onLongPress, super.focusNode})
    : super(icon: Icons.link_outlined, title: t.SettingsScreen.myLink);

  @override
  State<MyLinkCard> createState() => _MyLinkCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "my_link";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _MyLinkCardState extends TextCard0State<MyLinkCard> {}

class AppleTVCard extends TextCard0 {
  AppleTVCard({super.key, super.onPressed, super.onLongPress, super.focusNode})
    : super(icon: Icons.live_tv_outlined, title: t.meta.appleTV);

  @override
  State<AppleTVCard> createState() => _AppleTVCardState();

  static bool supportedCurrentPlatfrom() {
    return [
      PlatformUtils.ios,
      PlatformUtils.android,
    ].contains(Platform.operatingSystem);
  }

  static String id() {
    return "apple_tv";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _AppleTVCardState extends TextCard0State<AppleTVCard> {}

class HtmlBoardCard extends TextCard0 {
  HtmlBoardCard({
    super.key,
    super.onPressed,
    super.onLongPress,
    super.focusNode,
  }) : super(icon: Icons.dashboard_outlined, title: t.SettingsScreen.htmlBoard);

  @override
  State<HtmlBoardCard> createState() => _HtmlBoardCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "html_board";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _HtmlBoardCardState extends TextCard0State<HtmlBoardCard> {}

class NetShareCard extends TextCard0 {
  NetShareCard({super.key, super.onPressed, super.onLongPress, super.focusNode})
    : super(
        icon: Icons.cast_connected_outlined,
        title: t.SettingsScreen.networkShare,
      );

  @override
  State<NetShareCard> createState() => _NetShareCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "net_share";
  }

  static int crossAxisCellCount() {
    return 4;
  }
}

class _NetShareCardState extends TextCard0State<NetShareCard> {}

class ServerSelectCard extends StatefulWidget {
  const ServerSelectCard({
    super.key,
    required this.server,
    required this.serverUrltest,
    required this.onTap,
  });

  final ProxyConfig server;
  final CurrentServerForUrltest serverUrltest;
  final Function()? onTap;
  @override
  State<ServerSelectCard> createState() => _ServerSelectCardState();

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static String id() {
    return "server_select";
  }

  static int crossAxisCellCount() {
    return 8;
  }
}

class _ServerSelectCardState extends State<ServerSelectCard> {
  String _testingTag = "";
  @override
  void initState() {
    ServerManager.onEventTestLatency(hashCode, (
      String groupid,
      String tag,
      bool start,
      bool finish,
    ) {
      if (!mounted) {
        return;
      }

      if (_testingTag == "$groupid|$tag") {
        ServerConfigGroupItem? item = ServerManager.getByGroupId(groupid);
        bool isTesting = false;
        bool isWaitTesting = false;
        if (item != null && item.enable) {
          isTesting = ServerManager.isTestOutboundServerLatencying(
            groupid,
            tag,
          );
          isWaitTesting = item.testLatency.contains(tag);
        }
        if (!isTesting && !isWaitTesting) {
          _testingTag = "";
        }

        setState(() {});
      }
    });
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final themes = Provider.of<Themes>(context, listen: false);
    final tcontext = Translations.of(context);
    var setting = SettingManager.getConfig();

    String text = "";
    String delay = widget.server.latency;
    String groupid = "";
    String tag = "";

    if (widget.server.groupid == ServerManager.getUrltestGroupId()) {
      text = tcontext.outboundRuleMode.urltest;
      if (widget.server.tag != kOutboundTagUrltest) {
        text += "[${widget.server.tag}]";
      }

      if (widget.serverUrltest.now.isNotEmpty) {
        if (widget.serverUrltest.now == kOutboundTagDirect) {
          text += "[${tcontext.outboundRuleMode.direct}]";
          delay = "";
        } else if (widget.serverUrltest.now == kOutboundTagBlock) {
          text += "[${tcontext.outboundRuleMode.block}]";
          delay = "";
        } else {
          text += "[${widget.serverUrltest.now}]";
        }

        ProxyConfig? proxy = ServerManager.getConfig().getByTag(
          widget.serverUrltest.now,
        );
        if (proxy != null) {
          tag = widget.serverUrltest.now;
          groupid = proxy.groupid;
        }
      } else {
        delay = "";
      }
    } else if (widget.server.groupid == ServerManager.getDirectGroupId()) {
      text = tcontext.outboundRuleMode.direct;
      tag = widget.server.tag;
      groupid = widget.server.groupid;
    } else if (widget.server.groupid == ServerManager.getBlockGroupId()) {
      text = tcontext.outboundRuleMode.block;
      tag = widget.server.tag;
      groupid = widget.server.groupid;
    } else {
      text = widget.server.tag;
      tag = widget.server.tag;
      groupid = widget.server.groupid;
    }

    if (setting.originSBProfile.isNotEmpty) {
      text = path.basename(setting.originSBProfile);
      delay = "";
      tag = "";
      groupid = "";
    }
    if (_testingTag.isNotEmpty && _testingTag != "$groupid|$tag") {
      _testingTag = "";
    }

    Size windowSize = MediaQuery.of(context).size;
    int alpha = SettingManager.getConfig().uiScreen.getWidgetAlpha();
    const double arrowWidth = 25;
    double width = windowSize.width - 10 * 2 - arrowWidth * 2;
    if (delay.isNotEmpty) {
      width -= CommonWidget.kLatencyWidget + 5;
    }
    ServerConfigGroupItem? item = ServerManager.getByGroupId(groupid);
    bool isTesting = false;
    bool isWaitTesting = false;
    if (item != null && item.enable) {
      isTesting = ServerManager.isTestOutboundServerLatencying(groupid, tag);
      isWaitTesting = item.testLatency.contains(tag);
    }

    return Material(
      color: theme.colorScheme.surfaceContainerLow.withAlpha(alpha),
      child: Tooltip(
        message: tcontext.ServerSelectScreen.title,
        child: InkWell(
          onTap: setting.originSBProfile.isNotEmpty
              ? null
              : () async {
                  widget.onTap?.call();
                },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            width: double.infinity,
            height: 60,
            child: Row(
              children: [
                Row(
                  children: [
                    const SizedBox(width: arrowWidth),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              alignment: Alignment.center,
                              width: width,
                              height: 60,
                              child: Text(
                                text,
                                style: TextStyle(
                                  fontWeight:
                                      ThemeConfig.kFontWeightListSubItem,
                                  fontSize: ThemeConfig.kFontSizeListSubItem,
                                  fontFamily: Platform.isWindows
                                      ? 'Emoji'
                                      : null,
                                ),
                              ),
                            ),
                            if (delay.isNotEmpty) ...[
                              const SizedBox(width: 5),
                              CommonWidget.createLatencyWidget(
                                context,
                                themes,
                                null,
                                isTesting ||
                                    isWaitTesting ||
                                    _testingTag.isNotEmpty,
                                isWaitTesting,
                                delay,
                                onTapLatencyReload:
                                    tag.isEmpty || groupid.isEmpty
                                    ? null
                                    : () async {
                                        // kav2 (aa 2026-12-27):
                                        // tsubasa tests directly, no
                                        // service start (was 3-4s wait).
                                        final directServer = ServerManager
                                            .getByGroupId(groupid)
                                            ?.getByTag(tag);
                                        if (directServer != null &&
                                            directServer.type == "tsubasa") {
                                          directServer.latency = "";
                                          _testingTag = "$groupid|$tag";
                                          setState(() {});
                                          await testTsubasaServersDirect(
                                              [directServer], (_) {});
                                          _testingTag = "";
                                          if (mounted) {
                                            setState(() {});
                                          }
                                          return;
                                        }
                                        // kav2 (aa 2026-12-26): latency
                                        // test must not take over traffic.
                                        final wasStarted =
                                            await VPNService.getStarted();
                                        if (!wasStarted) {
                                          Biz.isTestOnlyServiceStart = true;
                                        }
                                        bool ok =
                                            await Biz.startOrRestartIfDirtyVPN(
                                              context,
                                              "ServerSelectCard",
                                              showConnecting: false,
                                            );
                                        if (!ok) {
                                          if (!wasStarted) {
                                            Biz.isTestOnlyServiceStart =
                                                false;
                                          }
                                          return;
                                        }
                                        _testingTag = "$groupid|$tag";
                                        setState(() {});
                                        ServerManager.testOutboundLatencyForServer(
                                          tag,
                                          groupid,
                                        ).then((err) {
                                          if (!mounted) {
                                            return;
                                          }
                                          if (err != null) {
                                            _testingTag = "";
                                            setState(() {});
                                            DialogUtils.showAlertDialog(
                                              context,
                                              err.message,
                                              showCopy: true,
                                              showFAQ: true,
                                              withVersion: true,
                                            );
                                          }
                                        });
                                      },
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                const Spacer(),
                SizedBox(
                  width: arrowWidth,
                  child: setting.originSBProfile.isNotEmpty
                      ? null
                      : const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// kav2：分组胶囊栏（放首页顶栏，网页版布局：品牌后面、视图切换前面）。
/// - 第一颗是“所有”（显示全部节点，不可拖、不可被插到前面）；
///   后面每颗是“分组名[节点数]”，可点切换、可拖动排序、右键改名/删除/新建；
///   末尾“+”新建分组。内置“自定义”分组不渲染胶囊（网页版同款，
///   它的节点在“所有”里看）。
/// - _groupOrder 与 widget.groups 每帧对账（保留已有顺序、追加新增、
///   去掉已删），根治旧代码 didUpdateWidget 同对象比较失效导致胶囊
///   一直是空的问题（配置异步加载完首页先以空列表构建，之后再也不更新）。
class GroupPillsBar extends StatefulWidget {
  const GroupPillsBar({
    super.key,
    required this.groups,
    required this.currentGroupId,
    required this.onSelectGroup,
    required this.onGroupsChanged,
    this.onCreateServer,
    this.onPasteServersToGroup,
    this.onImportTextToGroup,
  });

  final List<ServerConfigGroupItem> groups;
  final String currentGroupId;
  final void Function(String groupid) onSelectGroup;

  /// 分组增/删/改名后通知父级重建（父级的表格数据在 build 里现算，
  /// 不通知则表格里的分组列/分组数不会刷新）。
  final VoidCallback onGroupsChanged;

  /// kav2：创建节点（aa 2026-12-07）：分组菜单“创建节点”里选
  /// 了一个协议后调，父级转给表格去建节点并打开编辑框。
  final void Function(String groupid, String type)? onCreateServer;

  /// kav2：从剪贴板导入分享链接到指定分组（aa 2026-12-07）：
  /// 分组菜单“创建节点”里的剪贴板导入。
  final void Function(String groupid)? onPasteServersToGroup;
  final void Function(String groupid, String text)? onImportTextToGroup;

  /// 新建分组（表格头“新建分组”按钮与胶囊“+”共用）：弹输入框，
  /// 建一个空的新分组，建好后调 onCreated(新分组 id)。
  /// kav2：v2rayN 订阅分组设置（aa 2026-12-07）：建好分组后
  /// 直接打开分组编辑页（完整设置弹窗：订阅链接、更新间隔、转换
  /// 目标、前置/落地代理、Socks 端口、排序都在里面），填完保存
  /// 才算建好；只填名字不保存也能留着空分组。
  @override
  State<GroupPillsBar> createState() => _GroupPillsBarState();
}

class _GroupPillsBarState extends State<GroupPillsBar> {
  List<String> _groupOrder = [];
  Offset _groupTapPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    _syncGroupOrder();
  }

  @override
  void didUpdateWidget(GroupPillsBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncGroupOrder();
  }

  void _syncGroupOrder() {
    final ids = widget.groups
        .where((g) => g.groupid != ServerManager.getCustomGroupId())
        .map((e) => e.groupid)
        .toList();
    _groupOrder = [
      ..._groupOrder.where(ids.contains),
      ...ids.where((id) => !_groupOrder.contains(id)),
    ];
  }

  String _groupRemark(String groupid) {
    for (final group in widget.groups) {
      if (group.groupid == groupid) {
        final remark = group.remark.trim();
        return remark.isEmpty ? groupid : remark;
      }
    }
    return groupid;
  }

  int _groupCount(String groupid) {
    for (final group in widget.groups) {
      if (group.groupid == groupid) {
        return group.servers.length;
      }
    }
    return 0;
  }

  /// 分组胶囊拖动排序后：把胶囊顺序写回 ServerManager 的分组顺序并保存。
  Future<void> _saveGroupOrder() async {
    final items = ServerManager.getConfig().items;
    final ordered = <ServerConfigGroupItem>[];
    for (final id in _groupOrder) {
      for (final item in items) {
        if (item.groupid == id) {
          ordered.add(item);
          break;
        }
      }
    }
    for (final item in items) {
      if (!_groupOrder.contains(item.groupid)) {
        ordered.add(item);
      }
    }
    if (ordered.length != items.length) {
      return;
    }
    items
      ..clear()
      ..addAll(ordered);
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
  }

  /// 右键点分组胶囊弹出菜单：改名 / 删除 / 新建分组。
  /// 内置“自定义”分组不渲染胶囊，这里也不会收到它的右键。
  Future<void> _showGroupMenu(String groupid) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      // kav2: menu at group's right-below, not covering it
      // (aa 2026-12-13).
      Rect.fromLTWH(
        _groupTapPosition.dx + 40,
        _groupTapPosition.dy + 30,
        1,
        1,
      ),
      Offset.zero & overlay.size,
    );
    final isBuiltin = groupid == ServerManager.getCustomGroupId();
    // kav2：“所有”是虚拟分组（aa 2026-12-08：右键所有分组
    // 同样实现）。它没有改名/删除/隐藏-1（按分组的设置不适用）；
    // 创建节点/加订阅落到内置“自定义”分组。
    final isAll = groupid == ThemeDefine.kAllGroupsId;
    // kav2：“所有”右键/安卓双击菜单改成与“+”菜单一致的
    // 快捷入口（aa 2026-12-19）：创建节点/添加订阅链接/创建新分组/
    // 创建策略组/创建负载均衡/创建分流规则/创建链式代理/测试延迟。
    if (isAll) {
      await _createGroup(forGroupId: groupid);
      return;
    }
    final createGroupId =
        isAll ? ServerManager.getCustomGroupId() : groupid;
    final group = ServerManager.getByGroupId(groupid);
    // kav2：订阅分组显示改名/隐藏-1节点/创建节点/删除四项
    // （aa 2026-12-08：订阅分组也要能在当前分组创建节点）；创建的
    // 本地分组同样四项。新建分组、添加订阅链接是全局操作，只留在
    // “所有”里。分组菜单各项行距收紧（每行 36px，“所有”仍用默认
    // 48px）。
    final menuItemHeight =
        isAll ? kMinInteractiveDimension : 36.0;
    final result = await showMenu<String>(
      context: context,
      position: position,
      items: [
        // kav2：分组菜单“改名”改为“编辑”（aa 2026-12-08）：
        // 点编辑进添加配置链接页，改链接/备注/设置，保存后更新本分
        // 组（订阅按新链接重新拉取），不再是只改名字的小弹窗。
        if (!isAll)
          PopupMenuItem(
            value: "edit",
            height: menuItemHeight,
            child: const Text("编辑"),
          ),
        // kav2：新建分组（只在“所有”里；本地/订阅分组的菜单
        // 不再放全局操作）。
        if (isAll) const PopupMenuItem(value: "create", child: Text("新建分组")),
        // kav2：给分组添加订阅链接（aa 2026-12-07；只在“所有”里）。
        if (isAll)
          const PopupMenuItem(
            value: "addSubscribe",
            child: Text("添加订阅链接"),
          ),
        // kav2：创建节点（aa 2026-12-07）：弹出 v2rayN 同款新
        // 建节点列表（剪贴板导入/扫码/自定义/各协议），选一个就建。
        // 在当前分组创建（aa 2026-12-08：订阅分组也要有，节点落在
        // 右键点的这个分组里；“所有”里点它落到内置“自定义”分组）。
        PopupMenuItem(
          value: "createServer",
          height: menuItemHeight,
          child: const Text("创建节点"),
        ),
        // kav2: test this group's latency from group menu
        // (aa 2026-12-13, Android double-tap and Windows right-click).
        PopupMenuItem(
          value: "testLatency",
          height: menuItemHeight,
          child: const Text("测试延迟"),
        ),
        // kav2：本分组隐藏 -1 节点（aa 2026-12-07：分组菜单里按
        // 分组开关，只影响本分组；aa 2026-12-08：改名“隐藏-1节点”，
        // 文字靠左对齐）。不用 CheckedPopupMenuItem——它左边会留一
        // 块打勾区，把这行文字顶到比别的行靠右、对不齐；改成普通项，
        // 开启时在文字后面加 ✓，所有行文字都从同一位置开始。
        if (!isAll)
          PopupMenuItem(
            value: "hideInvalid",
            height: menuItemHeight,
            child: Text(
              "隐藏-1节点${(group?.hideInvalidServer ?? false) ? " ✓" : ""}",
            ),
          ),
        if (!isBuiltin && !isAll)
          PopupMenuItem(
            value: "delete",
            height: menuItemHeight,
            child: const Text("删除"),
          ),
      ],
    );
    if (!mounted || result == null) {
      return;
    }
    switch (result) {
      case "edit":
        await _editGroup(groupid);
        break;
      case "delete":
        await _deleteGroup(groupid);
        break;
      case "create":
        await _createGroup();
        break;
      case "hideInvalid":
        await _toggleGroupHideInvalid(groupid);
        break;
      case "addSubscribe":
        await _addSubscribeLink();
        break;
      case "createServer":
        await _showCreateServerMenu(createGroupId);
        break;
      case "testLatency":
        await _testGroupLatency(groupid);
        break;
    }
  }

  // kav2: test this group's latency from the group menu
  // (aa 2026-12-13, Android double-tap and Windows right-click).
  Future<void> _testGroupLatency(String groupid) async {
    // kav2 (aa 2026-12-27): all-tsubasa group needs no service.
    final directGroups = groupid == ThemeDefine.kAllGroupsId
        ? ServerManager.getConfig().items
        : [ServerManager.getByGroupId(groupid)].nonNulls.toList();
    final directServers = directGroups
        .where((g) =>
            g.enable &&
            !g.groupid.startsWith(PolicyGroups.kServerGroupIdPrefix))
        .expand((g) => g.servers)
        .toList();
    if (directServers.isNotEmpty &&
        directServers.every((s) => s.type == "tsubasa")) {
      for (final server in directServers) {
        server.latency = "";
      }
      if (mounted) {
        setState(() {});
      }
      await testTsubasaServersDirect(directServers, (_) {
        if (mounted) {
          setState(() {});
        }
      });
      return;
    }
    final wasStarted = await VPNService.getStarted();
    if (!wasStarted) {
      Biz.isTestOnlyServiceStart = true;
    }
    final ok = await Biz.startOrRestartIfDirtyVPN(context, "GroupPillsBar", showConnecting: false);
    if (!ok || !mounted) {
      if (!wasStarted) {
        Biz.isTestOnlyServiceStart = false;
      }
      return;
    }
    final groups = groupid == ThemeDefine.kAllGroupsId
        ? ServerManager.getConfig().items
        : [ServerManager.getByGroupId(groupid)].nonNulls.toList();
    for (final group in groups) {
      for (final server in group.servers) {
        server.latency = "";
      }
    }
    // Wait until the service is really running before queueing.
    var started = false;
    for (int i = 0; i < 25 && !started; i++) {
      started = await VPNService.getStarted();
      if (!started) {
        await Future.delayed(const Duration(milliseconds: 200));
      }
    }
    ReturnResultError? err;
    var testedAny = false;
    for (final group in groups) {
      if (group.groupid.startsWith(PolicyGroups.kServerGroupIdPrefix) ||
          group.servers.isEmpty ||
          !group.enable) {
        continue;
      }
      err = await ServerManager.testOutboundLatencyForGroup(group.groupid);
      if (err == null) {
        testedAny = true;
      }
    }
    if (testedAny) {
      err = null;
    }
    if (!mounted) {
      return;
    }
    if (err != null) {
      if (Biz.isTestOnlyServiceStart) {
        Biz.isTestOnlyServiceStart = false;
        VPNService.stop(clearSystemProxy: false, stopTsubasa: false);
      }
      DialogUtils.showAlertDialog(
        context,
        err.message,
        showCopy: true,
        showFAQ: true,
        withVersion: true,
      );
    }
  }

  /// kav2：创建节点列表（aa 2026-12-07）：v2rayN 新建节点同款
  /// 列表。剪贴板导入/扫码/自定义走各自的入口；选一个协议就新建一个
  /// 该协议的空节点并打开编辑框，填完点确定才算建成。
  Future<void> _showCreateServerMenu(String groupid) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(
        _groupTapPosition.dx,
        _groupTapPosition.dy,
        1,
        1,
      ),
      Offset.zero & overlay.size,
    );
    final result = await showMenu<String>(
      context: context,
      position: position,
      items: const [
        PopupMenuItem(
          value: "paste",
          child: Text("从剪贴板导入分享链接"),
        ),
        PopupMenuItem(
          value: "qrcode",
          child: Text("扫描屏幕上的二维码"),
        ),
        PopupMenuItem(
          value: "custom",
          child: Text("添加自定义配置服务器"),
        ),
        PopupMenuDivider(),
        PopupMenuItem(value: "vmess", child: Text("添加[VMess]服务器")),
        PopupMenuItem(value: "vless", child: Text("添加[VLESS]服务器")),
        PopupMenuItem(
          value: "shadowsocks",
          child: Text("添加[Shadowsocks]服务器"),
        ),
        PopupMenuItem(value: "socks", child: Text("添加[SOCKS]服务器")),
        PopupMenuItem(value: "http", child: Text("添加[HTTP]服务器")),
        PopupMenuItem(value: "trojan", child: Text("添加[Trojan]服务器")),
        PopupMenuItem(
          value: "hysteria2",
          child: Text("添加[Hysteria2]服务器"),
        ),
        PopupMenuItem(value: "tuic", child: Text("添加[TUIC]服务器")),
        PopupMenuItem(
          value: "wireguard",
          child: Text("添加[WireGuard]服务器"),
        ),
        // kav2：第 82 点：Anytls 与 Naive（aa 2026-12-11：一比一
        // 补全；创建菜单里原来没有这两个协议，sing-box 1.14 原生支持）。
        PopupMenuItem(value: "anytls", child: Text("添加[Anytls]服务器")),
        PopupMenuItem(value: "naive", child: Text("添加[Naive]服务器")),
      ],
    );
    if (!mounted || result == null) {
      return;
    }
    switch (result) {
      case "paste":
        widget.onPasteServersToGroup?.call(groupid);
        break;
      case "qrcode":
        await _scanQrcodeToGroup(groupid);
        break;
      case "custom":
        await _addCustomServer(groupid);
        break;
      default:
        // 协议类型：vmess/vless/shadowsocks/socks/http/trojan/
        // hysteria2/tuic/wireguard/anytls/naive。
        widget.onCreateServer?.call(groupid, result);
        break;
    }
  }

  /// kav2：扫码添加节点到指定分组（aa 2026-12-07）：打开扫码页，
  /// 扫到链接后解析进该分组。
  Future<void> _scanQrcodeToGroup(String groupid) async {
    // kav2 (aa 2026-12-28 全面排查)：以前扫完不接返回值，
    // 扫到的链接直接丢弃；现在接住结果解析进该分组。
    final result = await Navigator.push<QrcodeScanResult>(
      context,
      MaterialPageRoute(
        settings: AddProfileByScanQrcodeScanScreen.routeSettings(),
        builder: (context) => const AddProfileByScanQrcodeScanScreen(),
      ),
    );
    final text = result?.qrcode?.trim() ?? "";
    if (text.isNotEmpty && mounted) {
      widget.onImportTextToGroup?.call(groupid, text);
    }
    widget.onGroupsChanged();
  }

  /// kav2：添加自定义配置服务器（aa 2026-12-07）：弹输入框让
  /// 用户粘贴一段 sing-box 出站 JSON，解析出 type/tag 后建成节点；
  /// 解析失败就提示，不建垃圾节点。
  Future<void> _addCustomServer(String groupid) async {
    final jsonText = await DialogUtils.showTextInputDialog(
      context,
      "添加自定义配置服务器",
      "",
      "粘贴 sing-box 出站 JSON",
      TextInputType.multiline,
      null,
      (value) => value.trim().isNotEmpty,
    );
    if (jsonText == null || !context.mounted) {
      return;
    }
    Map<String, dynamic>? map;
    try {
      final decoded = jsonDecode(jsonText.trim());
      if (decoded is Map<String, dynamic>) {
        map = decoded;
      } else if (decoded is Map) {
        map = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      map = null;
    }
    if (map == null ||
        (map["type"] is! String) ||
        (map["type"] as String).isEmpty) {
      if (!context.mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(
        context,
        "JSON 解析失败：需要一段带 type 的 sing-box 出站 JSON",
      );
      return;
    }
    final group = ServerManager.getByGroupId(groupid);
    if (group == null) {
      return;
    }
    final server = ProxyConfig();
    server.fromJson(map);
    server.groupid = groupid;
    if (server.tag.isEmpty) {
      server.tag = "自定义-${group.servers.length + 1}";
      server.raw["tag"] = server.tag;
    }
    group.servers.add(server);
    server.index = group.servers.length - 1;
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
    widget.onGroupsChanged();
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("已添加自定义节点「${server.tag}」"),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// kav2：分组隐藏 -1 无效节点开关（本分组）：翻转后保存配置、
  /// 刷新表格；当前分组就是这个分组时立即生效。
  Future<void> _toggleGroupHideInvalid(String groupid) async {
    final group = ServerManager.getByGroupId(groupid);
    if (group == null) {
      return;
    }
    group.hideInvalidServer = !group.hideInvalidServer;
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
    widget.onGroupsChanged();
    if (mounted) {
      setState(() {});
    }
  }

  /// kav2：添加订阅链接：打开订阅添加页，粘贴订阅链接后自动读
  /// 取解析节点信息生成分组，更新间隔在那页设置（默认 12 小时）。
  Future<void> _addSubscribeLink() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: AddProfileByLinkOrContentScreen.routeSettings(),
        builder: (context) => const AddProfileByLinkOrContentScreen(
          name: null,
          urlOrContent: "",
        ),
      ),
    );
    widget.onGroupsChanged();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _createGroup({String? forGroupId}) async {
    final effectiveGroupId = forGroupId ?? widget.currentGroupId;
    // kav2：快捷入口改在右键/点击分组栏下方直接显示
    // （aa 2026-12-20），不用底部大弹窗。Win/安卓同步。
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(_groupTapPosition.dx, _groupTapPosition.dy + 30, 1, 1),
      Offset.zero & overlay.size,
    );
    final result = await showMenu<int>(
      context: context,
      position: position,
      items: [
        for (final (index, title) in [
          "创建节点",
          "创建分组/订阅",
          "创建策略组",
          "创建负载均衡",
          "创建分流规则",
          "创建链式代理",
          "测试延迟",
        ].indexed)
          PopupMenuItem(value: index, child: Text(title)),
      ],
    );
    if (!mounted || result == null) {
      return;
    }
    switch (result) {
      case 0: // 创建节点
        final groupid = effectiveGroupId == ThemeDefine.kAllGroupsId
            ? ServerManager.getCustomGroupId()
            : effectiveGroupId;
        await _showCreateServerMenu(groupid);
        break;
      case 1: // 创建分组/订阅（aa 2026-12-20 合并入口）
        await _addSubscribeLink();
        break;
      case 2: // 创建策略组
        var result = await Navigator.push(
          context,
          MaterialPageRoute(
            settings: PolicyGroupEditScreen.routeSettings(),
            builder: (context) =>
                PolicyGroupEditScreen(group: PolicyGroup()),
          ),
        );
        if (result is PolicyGroup) {
          PolicyGroups data = await PolicyGroups.load();
          data.groups.add(result);
          PolicyGroups.setCache(data);
          await PolicyGroups.save();
          // 第 60 点：策略组同步到节点面板。
          await PolicyGroups.syncToServerGroups();
        }
        widget.onGroupsChanged();
        if (mounted) {
          setState(() {});
        }
        break;
      case 3: // 创建负载均衡
        var result = await Navigator.push(
          context,
          MaterialPageRoute(
            settings: PolicyGroupEditScreen.routeSettings(),
            builder: (context) =>
                PolicyGroupEditScreen(group: PolicyGroup(), loadBalance: true),
          ),
        );
        if (result is PolicyGroup) {
          PolicyGroups data = await PolicyGroups.load();
          data.groups.add(result);
          PolicyGroups.setCache(data);
          await PolicyGroups.save();
          // 第 60 点：策略组同步到节点面板。
          await PolicyGroups.syncToServerGroups();
        }
        widget.onGroupsChanged();
        if (mounted) {
          setState(() {});
        }
        break;
      case 4: // 创建分流规则
        await GroupHelper.showDeversion(context);
        widget.onGroupsChanged();
        if (mounted) {
          setState(() {});
        }
        break;
      case 5: // 创建链式代理
        await GroupHelper.showChainProxySettings(context);
        widget.onGroupsChanged();
        if (mounted) {
          setState(() {});
        }
        break;
      case 6: // 测试延迟
        await _testGroupLatency(effectiveGroupId);
        break;
    }
  }

  /// kav2：编辑分组（aa 2026-12-08：分组右键菜单“改名”改为
  /// “编辑”，点编辑进添加配置链接页）。打开那页时带上本分组的备
  /// 注和订阅链接，保存后更新本分组（订阅按新链接重新拉取），不
  /// 新建分组；链接留空就是只改备注。改完刷新胶囊和表格。
  Future<void> _editGroup(String groupid) async {
    final group = ServerManager.getByGroupId(groupid);
    if (group == null) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: AddProfileByLinkOrContentScreen.routeSettings(),
        builder: (context) => AddProfileByLinkOrContentScreen(
          name: group.remark,
          urlOrContent: group.urlOrPath,
          editGroupId: groupid,
        ),
      ),
    );
    widget.onGroupsChanged();
    if (mounted) {
      setState(() {});
    }
  }

  /// 删除分组：确认后调 ServerManager.removeGroup，删完切到“所有”。
  Future<void> _deleteGroup(String groupid) async {
    if (groupid == ServerManager.getCustomGroupId()) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(
        context,
        "不能删除内置分组「${_groupRemark(groupid)}」",
      );
      return;
    }
    final ok = await DialogUtils.showConfirmDialog(
      context,
      "确定删除分组「${_groupRemark(groupid)}」吗？该分组下的节点会一起删除。",
    );
    if (ok != true || !mounted) {
      return;
    }
    final wasCurrent = groupid == widget.currentGroupId;
    final deleted = await ServerManager.removeGroup(groupid, true);
    if (!deleted) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "删除分组失败");
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _groupOrder.remove(groupid);
    });
    widget.onGroupsChanged();
    if (wasCurrent) {
      widget.onSelectGroup(ThemeDefine.kAllGroupsId);
    }
  }

  bool get _themedPill => ThemeDefine.appearanceLayout != "default";
  double get _pillRadius =>
      ThemeDefine.appearanceLayout == "glass"
          ? 4
          : const {"pro", "navy"}.contains(ThemeDefine.appearanceLayout)
          ? 4
          : _themedPill
              ? 999
              : 4;

  Widget _pill(String label, String groupid, {bool isAll = false}) {
    final selected = groupid == widget.currentGroupId;
    final accent = ThemeDefine.accentColor(context);
    // kav2：key 只给“所有”（它是 ReorderableListView 的直接子项，
    // 必须有 key）；分组胶囊外面包了 _RowDragStartListener，
    // key 在监听器上，这里不再重复设（重复 key 会报错）。
    return InkWell(
      key: isAll ? ValueKey("group-$groupid") : null,
      onTap: () => widget.onSelectGroup(groupid),
      // kav2：右键菜单所有分组都有（aa 2026-12-08：鼠标右键
      // 所有分组同样实现）。“所有”是虚拟分组，菜单里只留新建分组/
      // 添加订阅链接/创建节点（改名/删除/隐藏-1 是按分组的，不适用），
      // 创建节点落到内置“自定义”分组（见 _showGroupMenu）。
      onSecondaryTapDown: (details) {
        _groupTapPosition = details.globalPosition;
      },
      onSecondaryTap: () => _showGroupMenu(groupid),
      // kav2：安卓双击分组弹功能弹窗（aa 2026-12-12）：安卓没有
      // 右键，双击胶囊弹与桌面右键相同的分组菜单。只在安卓挂双击，
      // 桌面单击不被双击等待拖慢。双击的第一下会先切到该分组，
      // 第二下弹菜单，菜单操作的就是这个分组。
      onTapDown: Platform.isAndroid
          ? (details) {
              _groupTapPosition = details.globalPosition;
            }
          : null,
      onDoubleTap: Platform.isAndroid ? () => _showGroupMenu(groupid) : null,
      borderRadius: BorderRadius.circular(_pillRadius),
      child: Container(
        constraints: BoxConstraints(minHeight: ThemeDefine.appearanceLayout == "glass" ? 26 : (_themedPill ? 34 : 26)),
        margin: const EdgeInsets.only(right: 6),
        padding: EdgeInsets.symmetric(
            horizontal: ThemeDefine.appearanceLayout == "glass" ? 12 : (_themedPill ? 16 : 12),
            vertical: ThemeDefine.appearanceLayout == "glass" ? 2 : (_themedPill ? 7 : 2)),
        decoration: BoxDecoration(
          // A v23 pill: unselected white 9% no border, selected
          // #12D98F; opaque panel read as solid green on device.
          color: selected
              ? accent
              : ThemeDefine.appearanceLayout == "glass"
                  ? (ThemeDefine.isLightTheme(context)
                      ? Colors.black.withValues(alpha: 0.06)
                      : Colors.white.withValues(alpha: 0.09))
                  : ThemeDefine.webPanel(context),
          borderRadius: BorderRadius.circular(_pillRadius),
          border: Border.all(
            color: selected
                ? accent
                : ThemeDefine.appearanceLayout == "glass"
                    ? Colors.transparent
                    : ThemeDefine.webBorder(context),
          ),
        ),
        // kav2：这里不能写 alignment: Alignment.center——
        // Container 带 alignment 时在 Wrap 里会撑满整行宽，一个
        // 分组占一整行（aa 2026-12-08 晚真机验出，d76306c2 同款
        // bug 重犯）。不写 alignment，胶囊只按文字+padding 宽，
        // 一行放多个、放不下才折行；文字靠 padding 上下 2px 基本
        // 居中（26 高里只差约 1px，看不出来）。
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: ThemeDefine.scaledFontSize(14),
            fontWeight: ThemeDefine.kFontWeightBody,
            color: selected
                ? ThemeDefine.appearanceLayout == "glass"
                    ? const Color(0xFF03251A)
                    : ThemeDefine.selectedTextColor(context)
                : ThemeDefine.appearanceLayout == "glass"
                    ? ThemeDefine.bodyTextColor(context)
                    : ThemeDefine.bodyTextColor(context),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 每帧对账一次：配置异步加载完重建时胶囊能跟上。
    _syncGroupOrder();
    final accent = ThemeDefine.accentColor(context);
    // kav2：分组栏窄屏自动换行（aa 2026-12-08：页面缩小，分组栏
    // 自动换行显示，不要把后面的分组藏在横向滚动里）。之前是横向
    // ReorderableListView，窄屏时后面的分组要横滑才看得到；现在改
    // 成 Wrap，一行放不下就折到第二行、全部看得见。拖动排序还在，
    // 用 Draggable/DragTarget 实现（ReorderableListView 不能换行）；
    // “所有”不可拖，拖到它上面插到最前面。_pill 自带右边 6px 间距，
    // Wrap 的 spacing 用 0、只用 runSpacing 6 隔开两行，不然横向
    // 间距会翻倍。
    // kav2：“所有”胶囊显示全部节点数量（aa 2026-12-09：所有
    // 这里能显示所有节点数量吗。跟“所有”视图一致：全部组
    // 的节点数相加，不按 enable 过滤）。
    // kav2：第 60 点：策略组分组是快照，不计入“所有”（否则节点重复算两遍）。
    final allCount = widget.groups.fold<int>(
      0,
      (sum, g) => g.groupid.startsWith(PolicyGroups.kServerGroupIdPrefix)
          ? sum
          : sum + g.servers.length,
    );
    return Wrap(
      spacing: 0,
      runSpacing: 6,
      children: [
        _groupDropTarget(
          ThemeDefine.kAllGroupsId,
          _pill("所有 ($allCount)", ThemeDefine.kAllGroupsId, isAll: true),
        ),
        for (final groupid in _groupOrder)
          _groupDropTarget(groupid, _groupDraggable(groupid)),
        Tooltip(
          message: "新建分组",
          child: InkWell(
            onTapDown: (details) {
              _groupTapPosition = details.globalPosition;
            },
            onTap: _createGroup,
            borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
            child: Container(
              // kav2：加号定死 32x26（原来只写 minWidth/minHeight
              // 又带 alignment: center，在 Wrap 里会撑满整行宽、
              // 一个加号占一整行，跟 _pill 同款 bug）；定死尺寸后
              // alignment 只把加号居中在 32x26 框里，不再撑宽。
              width: ThemeDefine.appearanceLayout == "glass" ? 32 : (_themedPill ? 36 : 32),
              height: ThemeDefine.appearanceLayout == "glass" ? 26 : (_themedPill ? 36 : 26),
              decoration: BoxDecoration(
                // kav2：“+”新建分组默认绿色底、白加号，跟激活的
                // “所有”胶囊同色（aa 2026-12-06 定）。
                color: accent,
                borderRadius: BorderRadius.circular(
                    ThemeDefine.appearanceLayout == "glass"
                        ? 4
                        : ThemeDefine.appearanceRadius),
                border: Border.all(color: accent),
              ),
              alignment: Alignment.center,
              // kav2：加号用 Icon 不用 Text("+")——Text 的
              // “+”按字体行高排版，墨迹偏上、看起来不在框正中；
              // Icons.add 是居中画的，加号正好落在背景框正中。
              child: Icon(
                Icons.add,
                size: ThemeDefine.scaledFontSize(18),
                color: ThemeDefine.appearanceLayout == "glass"
                    ? const Color(0xFF03251A)
                    : ThemeDefine.selectedTextColor(context),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// kav2：分组胶囊拖动排序（aa 2026-12-12 安卓长按拖）：桌面
  /// 鼠标按住直接拖（Draggable）；安卓手指长按才拖起
  /// （LongPressDraggable），不然单击切换、双击弹菜单、横滑都会
  /// 跟立即拖打架。拖动时原位留半透明胶囊占位，布局不跳。
  Widget _groupDraggable(String groupid) {
    final label = "${_groupRemark(groupid)}[${_groupCount(groupid)}]";
    final childWhenDragging = Opacity(
      opacity: 0.4,
      child: _pill(label, groupid),
    );
    final feedback = Material(
      color: Colors.transparent,
      child: Transform.scale(scale: 1.08, child: _pill(label, groupid)),
    );
    final child = _pill(label, groupid);
    if (Platform.isAndroid) {
      return LongPressDraggable<String>(
        key: ValueKey("group-$groupid"),
        data: groupid,
        childWhenDragging: childWhenDragging,
        feedback: feedback,
        child: child,
      );
    }
    return Draggable<String>(
      key: ValueKey("group-$groupid"),
      data: groupid,
      childWhenDragging: childWhenDragging,
      feedback: feedback,
      child: child,
    );
  }

  /// kav2：分组胶囊的拖放落点。拖一个分组到另一个胶囊上，就插
  /// 到那个胶囊前面；拖到“所有”上插到最前面（第一个分组）。“所有”
  /// 不可拖，也不能往自己身上放。
  Widget _groupDropTarget(String targetGroupId, Widget child) {
    return DragTarget<String>(
      // kav2：拖到落点胶囊上时它放大一点，提示松手会插到它前面。
      builder: (context, candidateData, rejectedData) =>
          candidateData.isEmpty
              ? child
              : Transform.scale(scale: 1.12, child: child),
      onWillAcceptWithDetails: (details) {
        final dragged = details.data;
        return dragged != ThemeDefine.kAllGroupsId &&
            dragged != targetGroupId;
      },
      onAcceptWithDetails: (details) {
        _moveGroupTo(details.data, targetGroupId);
      },
    );
  }

  /// kav2：把分组拖到目标胶囊前面（目标是“所有”时插到最前面）。
  /// 移走后目标位置会前移一位，要先算好再插。
  void _moveGroupTo(String draggedId, String targetId) {
    final order = List<String>.from(_groupOrder);
    final oldIndex = order.indexOf(draggedId);
    if (oldIndex < 0) {
      return;
    }
    int targetIndex;
    if (targetId == ThemeDefine.kAllGroupsId) {
      targetIndex = 0;
    } else {
      targetIndex = order.indexOf(targetId);
      if (targetIndex < 0) {
        return;
      }
    }
    order.removeAt(oldIndex);
    if (oldIndex < targetIndex) {
      targetIndex -= 1;
    }
    order.insert(targetIndex, draggedId);
    setState(() {
      _groupOrder = order;
    });
    // kav2：胶囊拖完把新顺序写回 ServerManager 并保存。
    _saveGroupOrder();
  }
}

/// kav2：v2rayN 风格节点表格（仅显示方式改动，不改代理/路由/订阅逻辑）。
///
/// 列：类型 / 别名 / 地址 / 端口 / 协议 / 分组 / 延迟。
/// - 每列之间有竖分隔线，拖动表头分隔线改列宽，松开即保存到设置里。
/// - 分组胶囊、节点行可拖动排序，只改界面上的显示顺序，不改订阅/数据模型。
/// - “测试全部延迟”接 ServerManager.testOutboundLatencyForGroup，
///   每行延迟旁的单测按钮接 testOutboundLatencyForServer，
///   延迟 -1 仍按失败标红，不编造延迟值。
/// - 不画任何教学提示横条；主题选择不在这里，在设置页。
/// kav2：九宫格长按拖动排序的手势识别器——按住 400ms 后拖动
/// 才开始拖（和立即拖动的滚动、快速点选区分开）；按住不动松开则
/// 当作长按（打开右键菜单），不排序。400ms 比 InkWell 长按的
/// 500ms 早一点，避免两个长按识别器同时触发抢输赢。
class _GridDragRecognizer extends OneSequenceGestureRecognizer {
  _GridDragRecognizer();

  ProxyConfig? dragServer;
  void Function(ProxyConfig server, Offset position)? onDragStart;
  ValueChanged<Offset>? onDragUpdate;
  VoidCallback? onDragEnd;
  VoidCallback? onDragCancel;
  void Function(Offset position)? onLongPress;

  Timer? _timer;
  Offset? _downPosition;
  bool _dragging = false;
  bool _moved = false;

  @override
  void addPointer(PointerDownEvent event) {
    if ((event.buttons & kPrimaryButton) == 0 || dragServer == null) {
      return;
    }
    _downPosition = event.position;
    _dragging = false;
    _moved = false;
    startTrackingPointer(event.pointer);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), () {
      if (_downPosition == null || dragServer == null) {
        return;
      }
      resolve(GestureDisposition.accepted);
      _dragging = true;
      onDragStart?.call(dragServer!, _downPosition!);
    });
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      if (!_dragging) {
        if (_downPosition != null &&
            (event.position - _downPosition!).distance > kTouchSlop) {
          // 没按住就拖：拒绝，让滚动接手。
          _timer?.cancel();
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
        }
        return;
      }
      if (_downPosition != null &&
          (event.position - _downPosition!).distance > kTouchSlop) {
        _moved = true;
      }
      onDragUpdate?.call(event.position);
    } else if (event is PointerUpEvent) {
      _timer?.cancel();
      if (_dragging) {
        if (_moved) {
          onDragEnd?.call();
        } else {
          onDragCancel?.call();
          onLongPress?.call(event.position);
        }
      } else {
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
    } else if (event is PointerCancelEvent) {
      _timer?.cancel();
      if (_dragging) {
        onDragCancel?.call();
      } else {
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  String get debugDescription => 'grid drag';
}

/// kav2：列表行拖动排序的启动器——ReorderableDelayedDragStartListener
/// 的按设备区分版（aa 2026-12-07：列表拖动排序失效）。
/// 根因：Delayed 要求指针在行上按住 500ms 不动才开始拖，500ms 前一动
/// 就直接判负；aa 按 v2rayN 的习惯按住就拖，拖从来没启动过，看起来
/// 就是功能没了（不是功能被删了）。最小复现已在 flutter test 里验过：
/// 不按住直接拖，Delayed 下顺序纹丝不动；Immediate 下一拖就换位，
/// 单击选中、双击设为当前都还在。
/// 鼠标（Windows）用 Immediate：按住直接拖，和 v2rayN 一样；
/// 触屏仍用 Delayed 长按拖，不然手指一滑列表就变成拖排序、滚不动了。
/// 做法和 ReorderableDragStartListener 一样：Listener 收到 pointerDown
/// 就调 SliverReorderableList.startItemDragReorder，只换识别器。
class _RowDragStartListener extends StatelessWidget {
  const _RowDragStartListener({
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (PointerDownEvent event) {
        if ((event.buttons & kPrimaryButton) == 0) {
          return;
        }
        final list = SliverReorderableList.maybeOf(context);
        if (list == null) {
          return;
        }
        final recognizer = event.kind == PointerDeviceKind.mouse
            ? ImmediateMultiDragGestureRecognizer(debugOwner: this)
            : DelayedMultiDragGestureRecognizer(debugOwner: this);
        recognizer.gestureSettings =
            MediaQuery.maybeGestureSettingsOf(context);
        list.startItemDragReorder(
          index: index,
          event: event,
          recognizer: recognizer,
        );
      },
      child: child,
    );
  }
}

class ServerTableCard extends StatefulWidget {
  const ServerTableCard({
    super.key,
    required this.servers,
    required this.groups,
    required this.currentGroupId,
    required this.currentTag,
    required this.isGridView,
    required this.onSelectServer,
    required this.onSelectGroup,
    this.onTestingChanged,
    this.scrollController,
  });

  final List<ProxyConfig> servers;
  final List<ServerConfigGroupItem> groups;
  final String currentGroupId;
  final String currentTag;
  // kav2：九宫格视图开关（顶栏列表/九宫格切换，状态由首页持有）。
  final bool isGridView;
  final Future<void> Function(ProxyConfig server) onSelectServer;
  final void Function(String groupid) onSelectGroup;
  // kav2：测延迟进行中状态变化时通知首页（顶栏测延迟按钮据此禁用）。
  final ValueChanged<bool>? onTestingChanged;
  // kav2：首页传下来的滚动控制器（原来挂在包卡片外面的
  // SingleChildScrollView 上，键盘上下键翻页用）：表头/调整栏锁死后，
  // 滚动发生在卡片内部的行列表/九宫格上，控制器改挂内部滚动区，翻页不变。
  final ScrollController? scrollController;

  static String id() {
    return "server_table";
  }

  static bool supportedCurrentPlatfrom() {
    return true;
  }

  static int crossAxisCellCount() {
    return 8;
  }

  /// kav2：延迟文字与颜色（列表/九宫格/首页状态栏共用，网页版阈值与色值）。
  /// <300ms 绿、300–600ms（含 600）黄、>600ms 与 -1 红；表格/卡片只显示
  /// 数字不带单位（状态栏才加 ms）；选中行里延迟也不变色。
  static (String, Color) latencyStyleOf(String latency, BuildContext context) {
    final value = int.tryParse(latency);
    if (latency.isEmpty) {
      return ("—", Colors.grey);
    }
    // A v23 latency colors: #22E59A / #FFC53D / #FF5C5C.
    final glass = ThemeDefine.appearanceLayout == "glass";
    // aa 2026-12-31: light glass latency colours go dark
    // (deep green/gold/red) so they read on the pale cells.
    final glassLight =
        glass && !(ThemeDefine.appearanceTheme()?.dark ?? true);
    if (value == null || value < 0) {
      return (
        "-1",
        glassLight
            ? const Color(0xFFC62828)
            : glass
                ? const Color(0xFFFF5C5C)
                : ThemeDefine.webLatBad(context)
      );
    }
    if (value < 300) {
      return (
        latency,
        glassLight
            ? const Color(0xFF147A3D)
            : glass
                ? const Color(0xFF22E59A)
                : ThemeDefine.webLatGood(context)
      );
    }
    if (value <= 600) {
      return (
        latency,
        glassLight
            ? const Color(0xFF9A6B00)
            : glass
                ? const Color(0xFFFFC53D)
                : ThemeDefine.webLatMid(context)
      );
    }
    return (
      latency,
      glassLight
          ? const Color(0xFFC62828)
          : glass
              ? const Color(0xFFFF5C5C)
              : ThemeDefine.webLatBad(context)
    );
  }

  @override
  State<ServerTableCard> createState() => ServerTableCardState();
}

// kav2：状态类公开，首页通过 GlobalKey 调测延迟（顶栏/状态栏按钮）。
// kav2：延迟排序三档（aa 2026-12-07）：未排序 → 从低到高 →
// 从高到低 → 恢复原样，每点一下换一档。
enum _LatencySortMode { none, ascending, descending }

class ServerTableCardState extends State<ServerTableCard> {
  // kav2：表格列宽默认值（数列 40 / 类型 56 / 别名 120 / 地址 140 /
  // 端口 64 / 协议 52 / TLS 76 / 分组 60 / 延迟 105，总宽 713；
  // aa 2026-12-08：类型前面加排序数字栏，表头叫“数列”、默认 3 位
  // 数字宽；数列栏不给拖列宽手柄、左右留白 4px；协议栏 64 还是太宽、
  // 只留到能显示 tcp/ws/grpc（4 个字母）就够，收到 52；分组栏 76
  // 太宽（组名一般就“33”“自定义”几个字）、收到 60，组名长了省
  // 略号截断、可以再拖宽；用户拖过的列宽存配置里，不走这组默认值）。
  static const List<(String, String, double)> _columns = [
    ("index", "数列", 40),
    ("type", "类型", 90),
    ("alias", "别名", 120),
    ("address", "地址", 140),
    ("port", "端口", 64),
    ("transport", "协议", 52),
    ("tls", "TLS", 76),
    ("group", "分组", 60),
    ("latency", "延迟", 105),
  ];

  // Themed panels (aa 2026-12-29): preview layouts show only
  // index/type/alias/address/port/latency; transport/TLS/group
  // columns belong to the default panel only.
  static bool get _themed => ThemeDefine.appearanceLayout != "default";
  static List<(String, String, double)> get _visibleColumns => _glass
      ? [
          // aa 2026-12-31: A gets transport/TLS/group columns
          // back, same data and function as the default panel.
          for (final c in _columns)
            (
              c.$1,
              switch (c.$1) {
                "transport" => "传输协议",
                "group" => "订阅分组",
                _ => c.$2,
              },
              c.$3
            ),
          ("bolt", "", 40),
        ]
      : _themed
          ? _columns
              .where((c) => !{"transport", "tls", "group"}.contains(c.$1))
              .toList()
          : _columns;

  // aa 2026-12-30 (A v23): glass columns narrower, address
  // flexes so the row right edge stays flush with the right
  // panel (aa 2026-12-31: no one-character gap).
  static bool get _glass => ThemeDefine.appearanceLayout == "glass";
  static const Map<String, double> _glassWidths = {
    "index": 30,
    "type": 82,
    "alias": 132,
    "port": 50,
    "transport": 76,
    "tls": 64,
    "group": 84,
    "latency": 42,
    "bolt": 40,
  };
  // aa 2026-12-31: glass column borders drag to resize;
  // user widths override the v23 defaults and persist.
  // aa 2027-01-01: node panel keeps exactly one character
  // (14px) gap on both sides when fully shown, at any window
  // size and after reopening. Left gap is the 14px padding in
  // home_screen; this right gutter is the matching 14px and
  // doubles as the scrollbar lane inside the gap.
  static const double _glassRightGutter = 14;
  final Map<String, double> _glassUserWidths = {};
  // aa 2026-12-31: address base width persists once dragged;
  // alias/address fill (below) absorbs window size changes.
  double? _glassAddressWidth;
  // aa 2026-12-31: enlarging/fullscreen must not leave blank
  // space beside the table. Alias + address absorb the extra
  // width (proportional to their base widths); every other
  // column keeps its width and index is fixed.
  // aa 2027-01-01: the saved drag offset that used to grow or
  // shrink the total (leaving a remembered side gap after
  // fullscreen/shrink/reopen) is gone: the fill always makes
  // the table exactly fill the width between the one-char
  // gaps, and any old saved offset is ignored and dropped on
  // the next width save.
  // aa 2027-01-01: dragging a column border changes only
  // that column; the table total grows/shrinks by the same
  // amount (right gap shrinks / empty space grows / bottom
  // scrollbar takes over), other columns never rebalance.
  // The drag total is kept apart from the window fill:
  // alias/address fill only follows window size changes,
  // frozen while dragging, and the drag offset persists.
  double _glassDragOffset = 0;
  double _glassFillAlias = 0;
  double _glassFillAddress = 0;
  double? _glassLastAvail;
  double _glassBaseWidth(String key) {
    if (key == "index") return _glassWidths[key]!;
    if (key == "address") {
      return _glassAddressWidth ?? _widths[key] ?? 140;
    }
    if (key == "bolt") {
      final w = _glassUserWidths[key] ?? _glassWidths[key]!;
      return w < 40 ? 40 : w;
    }
    return _glassUserWidths[key] ?? _glassWidths[key] ?? _widths[key] ?? 100;
  }

  double _effWidth(String key) {
    if (_glass && _glassWidths.containsKey(key) || _glass && key == "address") {
      final base = _glassBaseWidth(key);
      // aa 2027-01-01: every column can shrink to two
      // characters (40px); alias/address included, fill
      // must not hold them wider than the dragged width.
      if (key == "alias") {
        return (base + _glassFillAlias).clamp(40.0, 2000.0);
      }
      if (key == "address") {
        return (base + _glassFillAddress).clamp(40.0, 2000.0);
      }
      return base;
    }
    return _widths[key] ?? 100;
  }
  // aa 2026-12-31: glass row states 0 normal / 1 hover /
  // 2 clicked-or-multi-selected / 3 current node. The cell
  // gradient used to know only "current", so hover, click
  // and marquee multi-select showed no colour in A.
  int _glassRowState = 0;
  static bool get _glassLight =>
      _glass && !(ThemeDefine.appearanceTheme()?.dark ?? true);

  final Map<String, double> _widths = {};
  List<ProxyConfig> _orderedServers = [];
  // kav2：延迟排序三档循环（表头延迟列 + 九宫格自定义滑条旁的
  // 排序图标共用状态）：未排序 → 从低到高 → 从高到低 → 恢复原样，
  // 每点一下换一档；-1/测不通的两种排序都垫底。_originalOrder 是第
  // 一次点排序时快照的顺序，恢复原样就回到它；手动拖动或切分组后
  // 恢复未排序状态、快照作废。
  _LatencySortMode _latencySortMode = _LatencySortMode.none;
  List<ProxyConfig> _originalOrder = [];
  String _testingTag = "";
  // kav2：正在测延迟的节点集合，延迟格显示转圈圈（aa 2026-12-19）。
  final Set<String> _testingTags = {};
  String _selectedTag = "";
  // kav2：表格行悬停的 tag（aa 2026-12-09：点节点后行变黑、鼠
  // 标离开才变绿——InkWell 的 hover 遮罩在点选前就按旧色生成、点选
  // 后重建也不更新，绿底被黑遮罩盖住。改用 MouseRegion 跟踪悬停、
  // _rowBg 里算背景，选中行永远绿、悬停只对未选中的行生效）。
  String _hoveredTag = "";
  // kav2：Ctrl+A 多选——当前页显示的节点 tag 集合（当前分组、
  // 当前视图里显示的全部节点；列表和九宫格共用同一份 _orderedServers，
  // 所以两个视图行为一致）。和 _selectedTag（单击高亮的单行，供
  // Ctrl+C 用）分开记：当前节点是实心主题色底，多选节点是浅色主题色底，
  // 两者视觉不冲突；单击单行会清掉多选（标准行为）。
  final Set<String> _multiSelectedTags = {};
  // aa 2027-01-02: Shift anchor stays on the first plain-clicked
  // row; modifier state is captured on tap-down (below), because
  // onTap waits ~300ms for double-tap and a quick Shift/Ctrl
  // release was read as a plain click, clearing the selection.
  String _shiftAnchorTag = "";
  bool _tapDownCtrl = false;
  bool _tapDownShift = false;
  void _captureModifiers() {
    _tapDownCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    _tapDownShift = HardwareKeyboard.instance.isShiftPressed;
  }

  void _handleNodeTap(ProxyConfig server) {
    _tableFocusNode.requestFocus();
    final ctrl = _tapDownCtrl;
    final shift = _tapDownShift;
    setState(() {
      if (ctrl) {
        // Include the previously plain-clicked row so the first
        // Ctrl+click already makes two and shows the action bar.
        if (_multiSelectedTags.isEmpty && _selectedTag.isNotEmpty) {
          for (final e in _orderedServers) {
            if (e.tag == _selectedTag) {
              _multiSelectedTags.add(_selKey(e));
              break;
            }
          }
        }
        if (_multiSelectedTags.contains(_selKey(server))) {
          _multiSelectedTags.remove(_selKey(server));
        } else {
          _multiSelectedTags.add(_selKey(server));
        }
        _selectedTag = server.tag;
      } else if (shift &&
          (_shiftAnchorTag.isNotEmpty || _selectedTag.isNotEmpty)) {
        final anchorTag =
            _shiftAnchorTag.isNotEmpty ? _shiftAnchorTag : _selectedTag;
        final anchorIndex =
            _orderedServers.indexWhere((e) => e.tag == anchorTag);
        final clickedIndex =
            _orderedServers.indexWhere((e) => e.tag == server.tag);
        if (anchorIndex >= 0 && clickedIndex >= 0) {
          final start =
              anchorIndex < clickedIndex ? anchorIndex : clickedIndex;
          final end =
              anchorIndex < clickedIndex ? clickedIndex : anchorIndex;
          for (var i = start; i <= end; i++) {
            _multiSelectedTags.add(_selKey(_orderedServers[i]));
          }
        } else {
          _multiSelectedTags
            ..clear()
            ..add(_selKey(server));
        }
        _selectedTag = server.tag;
      } else {
        _selectedTag = server.tag;
        _shiftAnchorTag = server.tag;
        _multiSelectedTags.clear();
      }
    });
  }
  // kav2 (aa 2026-12-28 全面排查)：多选键用 groupid|tag，
  // “所有”页两组同名节点不再串选/误删另一组。
  static String _selKey(ProxyConfig server) =>
      "${server.groupid}|${server.tag}";
  // kav2：框选/九宫格拖动共用——行/卡片的 GlobalKey（按 tag 索引），
  // 供框选命中测试和九宫格拖动落点判断用；只建可见项的 key。
  final Map<String, GlobalKey> _itemKeys = {};
  // kav2：框选状态（矩形是 Stack 局部坐标）。
  final GlobalKey _marqueeAreaKey = GlobalKey();
  // kav2：框选进行中时锁住列表滚动，不然拖框选的同时列表
  // 跟着滚、框和行对不上。框选结束即恢复。
  bool _marqueeScrollLock = false;
  // kav2：表头 GlobalKey——框选识别器按在表头上时不抢手势，
  // 否则表头列宽拖动柄（和延迟排序按钮）一按就被框选赢下竞技场、
  // 拖列宽没反应（aa 2026-12-07：表格拖动列宽失效）。
  final GlobalKey _headerKey = GlobalKey();
  bool _marqueeActive = false;
  Offset _marqueeStart = Offset.zero;
  Offset _marqueeCurrent = Offset.zero;
  // kav2：九宫格长按拖动排序状态（_gridDropIndex 是悬停卡片
  // 在 _orderedServers 里的下标，-1 表示没悬停在卡片上）。
  String _gridDragTag = "";
  int _gridDropIndex = -1;
  OverlayEntry? _gridDragOverlay;
  Offset _gridDragPointer = Offset.zero;
  Offset _secondaryTapPosition = Offset.zero;
  // kav2：表格键盘快捷键（Ctrl+C 复制选中节点、Ctrl+V 粘贴节点），
  // 只在表格获得焦点时生效，不全局抢快捷键。
  final FocusNode _tableFocusNode = FocusNode();
  // kav2：表格横向滚动条的控制器——窄屏时表格比窗口宽，底部
  // 的横向滚动条（thumbVisibility 常显）靠它才能拖动。
  final ScrollController _tableHorizontalController = ScrollController();
  // kav2：九宫格卡片宽度（默认 164，紧凑 120，宽松 198，自定义滑块 105–340）。
  double _gridCardWidth = ThemeDefine.kGridCardWidthDefault;

  /// kav2：测延迟进行中状态变化时同步给首页（顶栏按钮据此禁用）。
  void _setTestingAll(bool value) {
    widget.onTestingChanged?.call(value);
  }

  /// kav2：只为测延迟启动的服务用完即断开（aa 2026-12-09：
  /// 点测延迟不应变成已连接；只有双击节点才连接）。测试排队失败、
  // 全部测完时调；已连接状态下测延迟不调（那时服务不是只为测试起的）。
  void _stopTestOnlyService() {
    if (Biz.isTestOnlyServiceStart) {
      Biz.isTestOnlyServiceStart = false;
      // kav2 (aa 2026-12-26): test-only stop must not touch
      // the system proxy; another proxy app may own it.
      VPNService.stop(clearSystemProxy: false, stopTsubasa: false);
    }
  }

  // kav2: before every latency test, clear old results and make
  // sure the service is really running (aa 2026-12-13: second test
  // showed "service is not running"). Wait for connected state, and
  // restart once if it never came up.
  Future<bool> _ensureServiceForTest() async {
    for (int i = 0; i < 100; i++) {
      if (await VPNService.getStarted()) {
        return true;
      }
      await Future.delayed(const Duration(milliseconds: 50));
    }
    final ok = await Biz.startOrRestartIfDirtyVPN(context, "ServerTableCard", showConnecting: false);
    if (ok) {
      await ServerManager.autoPickUrlTest();
    }
    if (!ok) {
      return false;
    }
    for (int i = 0; i < 100; i++) {
      if (await VPNService.getStarted()) {
        return true;
      }
      await Future.delayed(const Duration(milliseconds: 50));
    }
    return await VPNService.getStarted();
  }

  void _clearLatency(Iterable<ProxyConfig> servers) {
    for (final server in servers) {
      server.latency = "";
      _testingTags.add("${server.groupid}|${server.tag}");
    }
    if (mounted) {
      setState(() {});
    }
  }

  /// kav2：顶栏/状态栏调测延迟的公开入口（首页经 GlobalKey 调用）。
  Future<void> testAll() => _testAll();

  Future<void> testCurrentGroup() => _testCurrentGroup();

  /// kav2：顶栏“重启服务器”按钮的公开入口（首页经 GlobalKey
  /// 调用；aa 2026-12-08：代理开关前加 v2rayN 同款重启服务器图标）。
  Future<void> restartService() => _restartService();

  Future<void> testCurrentServer() async {
    ProxyConfig? server;
    for (final item in _orderedServers) {
      if (item.tag == widget.currentTag) {
        server = item;
        break;
      }
    }
    if (server == null) {
      // kav2：当前节点不在本分组时不要静默测列表第一个节点，
      // 明确提示用户。
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "当前节点不在本分组");
      return;
    }
    await _testOne(server);
  }

  @override
  void initState() {
    super.initState();
    for (final column in _columns) {
      _widths[column.$1] = column.$3;
    }
    try {
      final saved = SettingManager.getConfig().ui.serverTableColumnWidths;
      if (saved.isNotEmpty) {
        final decoded = jsonDecode(saved);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            if (key is String && value is num && _widths.containsKey(key)) {
              _widths[key] = value.toDouble().clamp(key == "type" ? 90.0 : 44.0, 420.0);
            } else if (key == "glass_drag_offset" && value is num) {
              _glassDragOffset = value.toDouble().clamp(-2000.0, 2000.0);
            } else if (key is String &&
                value is num &&
                key.startsWith("glass_") &&
                (_glassWidths.containsKey(key.substring(6)) ||
                    key == "glass_address")) {
              if (key == "glass_address") {
                // Base sits under the window fill, so it can
                // be below the 40px two-character minimum.
                _glassAddressWidth = value.toDouble().clamp(-900.0, 900.0);
              } else if (key == "glass_alias") {
                _glassUserWidths[key.substring(6)] =
                    value.toDouble().clamp(-900.0, 900.0);
              } else {
                _glassUserWidths[key.substring(6)] =
                    value.toDouble().clamp(40.0, 420.0);
              }
            }
          });
        }
      }
    } catch (_) {}
    try {
      _gridCardWidth = SettingManager.getConfig().ui.serverGridCardWidth
          .toDouble()
          .clamp(
            ThemeDefine.kGridCardWidthMin,
            ThemeDefine.kGridCardWidthMax,
          );
    } catch (_) {}
    _orderedServers = List.of(widget.servers);
    _selectedTag = widget.currentTag;
    ServerManager.onEventTestLatency(hashCode, (groupid, tag, start, finish) {
      if (!mounted) {
        return;
      }
      setState(() {
        // kav2：谁先测完谁先显示数值停转圈（aa 2026-12-23），
        // 不等全部测完。单节点完成回调 tag 非空，立即移除该节点。
        if (tag.isNotEmpty) {
          _testingTags.remove("$groupid|$tag");
          if (_testingTag == "$groupid|$tag") {
            _testingTag = "";
          }
        }
        if (finish && groupid.isEmpty && tag.isEmpty) {
          _testingTags.clear();
          _testingTag = "";
        }
      });
      _setTestingAll(ServerManager.isTestLatency(widget.currentGroupId));
      // kav2：全部测完、且服务是只为这次测试启动的，断开服务恢
      // 复未连接（aa 2026-12-09：点测延迟不应变成已连接；只有双击
      // 节点才连接。finish 且 groupid/tag 为空是全部测完的信号）。
      if (finish && groupid.isEmpty && tag.isEmpty) {
        _stopTestOnlyService();
      }
    });
  }

  /// kav2：九宫格卡片宽度改完保存（滑块拖完才写一次）。
  void _saveGridCardWidth() {
    try {
      SettingManager.getConfig().ui.serverGridCardWidth =
          _gridCardWidth.round();
      SettingManager.setDirty(true);
    } catch (_) {}
  }

  @override
  void dispose() {
    ServerManager.removeListener(hashCode);
    _tableFocusNode.dispose();
    _tableHorizontalController.dispose();
    _hideGridDragOverlay();
    super.dispose();
  }

  @override
  void didUpdateWidget(ServerTableCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncOrderedServers();
    if (_selectedTag.isEmpty) {
      _selectedTag = widget.currentTag;
    }
  }

  /// kav2：_orderedServers 与 widget.servers 对账（根治 didUpdateWidget
  /// 同对象比较失效的问题：widget.servers 与 ServerManager 的分组列表是
  /// 同一个被原地改过的对象，集合比较恒相等，_groupOrder 因此一直是空、
  /// 分组胶囊一个都不显示）。只按 tag 集合对账：保留已有顺序、追加新增、
  /// 去掉已删，拖动排序的顺序不受影响。build() 里每帧也调一次兜底。
  /// kav2：无效节点——延迟 -1（测不通）或非数字。没测过（空）
  /// 的不算无效，照常显示。
  static bool _isInvalidServer(ProxyConfig server) {
    if (server.latency.isEmpty) {
      return false;
    }
    final value = int.tryParse(server.latency);
    return value == null || value < 0;
  }

  void _syncOrderedServers() {
    // kav2：隐藏无效服务器（aa 2026-12-07：开关开了 -1 节点还
    // 显示）。全局开关在设置页；分组菜单里还能按分组单独开（分组的
    // hideInvalidServer 字段）。两个只要有一个开着，本分组就藏 -1/
    // 非数字延迟的节点，不进 _orderedServers；都关了就全显示。拿过
    // 滤后的集合比 tag，节点有效/无效一变就重新同步，不然只靠 tag
    // 集合比，延迟从 -1 变回来也不会重新出现。
    // 注意：隐藏开着时 _orderedServers 比分组少人，拖动排序的保存
    // 会因长度对不上跳过（_saveServerOrder 有长度保护，不丢数据），
    // 想改顺序先把隐藏关了。
    final currentGroup = ServerManager.getByGroupId(
      widget.currentGroupId,
    );
    final hideInvalid =
        SettingManager.getConfig()
            .uiScreen
            .hideInvalidServerSelectServer ||
        (currentGroup?.hideInvalidServer ?? false);
    // kav2：在“所有”页粘贴节点后不自动显示（aa 2026-12-09：
    // 粘贴完得点一次“所有”才出来）。根因是 widget.servers 是父级
    // 上次 build 传下来的旧列表，粘贴只改了 ServerManager 里的
    // 数据、父级没重建，widget.servers 里没有新节点，比 tag 认为
    // 没变就直接 return。改成每次从 ServerManager 现取（“所有”=
    // 全部分组合并，其他=该分组的 servers），父级没重建也能跟上。
    final List<ProxyConfig> freshServers;
    if (widget.currentGroupId == ThemeDefine.kAllGroupsId) {
      freshServers = [];
      for (final item in ServerManager.getConfig().items) {
        // kav2：第 60 点：策略组分组是快照，不计入“所有”（否则节点重复出现两遍）。
        if (item.groupid.startsWith(PolicyGroups.kServerGroupIdPrefix)) {
          continue;
        }
        freshServers.addAll(item.servers);
      }
    } else {
      freshServers = currentGroup?.servers ?? [];
    }
    final effectiveServers = hideInvalid
        ? freshServers.where((s) => !_isInvalidServer(s)).toList()
        : freshServers;
    final newTags = effectiveServers.map(_selKey).toSet();
    final oldTags = _orderedServers.map(_selKey).toSet();
    if (newTags.length == oldTags.length &&
        newTags.containsAll(oldTags)) {
      return;
    }
    final byTag = <String, ProxyConfig>{
      for (final s in effectiveServers) _selKey(s): s,
    };
    // kav2：分组换了/节点集合变了，顺序是新列表的原始顺序，
    // 不再是按延迟排过的，排序图标恢复未激活、恢复原样的快照作废。
    _latencySortMode = _LatencySortMode.none;
    _originalOrder = [];
    _orderedServers = [
      ..._orderedServers
          .where((s) => byTag.containsKey(_selKey(s)))
          .map((s) => byTag[_selKey(s)]!),
      ...effectiveServers
          .where((s) => !_orderedServers.any((o) => _selKey(o) == _selKey(s))),
    ];
    // kav2：多选集合跟着剪枝——切分组/删节点后不在当前页的
    // tag 自动掉出多选，不留僵尸选中；行/卡片的 key 也一起剪掉。
    _multiSelectedTags.retainAll(effectiveServers.map(_selKey).toSet());
    _itemKeys.removeWhere(
        (tag, _) => !effectiveServers.any((e) => e.tag == tag));
  }

  void _saveWidths() {
    try {
      SettingManager.getConfig().ui.serverTableColumnWidths = jsonEncode({
        ..._widths.map((key, value) => MapEntry(key, value.round())),
        ..._glassUserWidths
            .map((key, value) => MapEntry("glass_$key", value.round())),
        if (_glassAddressWidth != null)
          "glass_address": _glassAddressWidth!.round(),
        "glass_drag_offset": _glassDragOffset.round(),
      });
      SettingManager.setDirty(true);
      // kav2：setDirty 只置标志位不落盘，必须调 save() 写文件，
      // 否则重启后列宽恢复默认（之前拖完列宽只 setDirty 就是丢列宽的根因）。
      SettingManager.save();
    } catch (_) {}
  }

  String _groupRemark(String groupid) {
    for (final group in widget.groups) {
      if (group.groupid == groupid) {
        final remark = group.remark.trim();
        return remark.isEmpty ? groupid : remark;
      }
    }
    return groupid;
  }

  /// 传输协议：ProxyConfig 没有单独的 transport 字段，从原始配置里取，
  /// 取不到就显示“—”，不编造。
  String _transportOf(ProxyConfig server) {
    try {
      final raw = server.raw;
      if (raw is Map) {
        final transport = raw["transport"];
        if (transport is Map && transport["type"] is String) {
          return transport["type"] as String;
        }
        if (transport is String && transport.isNotEmpty) {
          return transport;
        }
      }
    } catch (_) {}
    return "—";
  }

  /// TLS 类型：从原始配置的 tls 段取，跟编辑弹窗的判定口径一致——
  /// tls.enabled 不是 true 显示“—”（没开 TLS）；reality 子段 enabled
  /// 为 true 显示“reality”，否则显示“tls”。不编造。
  String _tlsOf(ProxyConfig server) {
    try {
      final raw = server.raw;
      if (raw is Map) {
        final tls = _asMap(raw["tls"]);
        if (tls["enabled"] != true) {
          return "—";
        }
        final reality = _asMap(tls["reality"]);
        if (reality["enabled"] == true) {
          return "reality";
        }
        return "tls";
      }
    } catch (_) {}
    return "—";
  }

  // kav2 (aa 2026-12-27): tsubasa latency never needs the
  // sing-box service (running tunnel: direct request; not running:
  // temporary yamabiko SOCKS instance). Starting sing-box test-only
  // first was most of the 3-4s wait and touched nothing useful.
  // Test directly instead: no service start, no system proxy, no
  // TUN, other proxy apps keep flowing.
  Future<void> _testTsubasaDirect(List<ProxyConfig> servers) async {
    _clearLatency(servers);
    setState(() {
      _testingTag = servers.length == 1
          ? "${servers.first.groupid}|${servers.first.tag}"
          : "";
    });
    await testTsubasaServersDirect(servers, (server) {
      _testingTags.remove("${server.groupid}|${server.tag}");
      if (mounted) {
        setState(() {});
      }
    });
    for (final server in servers) {
      _testingTags.remove("${server.groupid}|${server.tag}");
    }
    if (!mounted) {
      return;
    }
    _testingTag = "";
    setState(() {});
  }

  Future<void> _testOne(ProxyConfig server) async {
    if (server.type == "tsubasa") {
      await _testTsubasaDirect([server]);
      return;
    }
    // kav2: Xray 节点单测走临时 xray 实例本地入口计时，
    // 不启动主服务、不碰系统代理（aa 2026-12-17 第一期）。
    if (XrayCoreManager.useXray(server)) {
      _clearLatency([server]);
      setState(() {
        _testingTag = "${server.groupid}|${server.tag}";
      });
      final ms = await XrayCoreManager.testLatency(
        server,
        SettingManager.getConfig().urlTest,
      );
      if (!mounted) return;
      server.latency = ms.toString();
      ServerManager.setDirty(true);
      _testingTags.remove("${server.groupid}|${server.tag}");
      _testingTag = "";
      setState(() {});
      return;
    }
    // kav2：测延迟不应变成已连接（aa 2026-12-09：只有双击节点
    // 才连接）。测试前服务没跑时，服务是只为这次测试启动的：启动前
    // 先记 test-only（首页据此不显示已连接、不转图标），启动后不碰
    // 系统代理，测完再断开恢复未连接。
    // kav2 (aa 2026-12-29): spin first, then start the service.
    // The spinner used to appear only after the whole core start
    // (seconds), so the tap looked dead for 3-4s.
    _clearLatency([server]);
    setState(() {
      _testingTag = "${server.groupid}|${server.tag}";
    });
    final wasStarted = await VPNService.getStarted();
    if (!wasStarted) {
      Biz.isTestOnlyServiceStart = true;
    }
    final ok = await Biz.startOrRestartIfDirtyVPN(context, "ServerTableCard", showConnecting: false);
    if (!ok || !mounted) {
      _testingTags.remove("${server.groupid}|${server.tag}");
      _testingTag = "";
      if (mounted) setState(() {});
      if (!wasStarted) {
        Biz.isTestOnlyServiceStart = false;
      }
      return;
    }
    if (!await _ensureServiceForTest()) {
      _testingTags.remove("${server.groupid}|${server.tag}");
      _testingTag = "";
      if (mounted) setState(() {});
      _stopTestOnlyService();
      return;
    }
    final err = await ServerManager.testOutboundLatencyForServer(
      server.tag,
      server.groupid,
    );
    if (!mounted) {
      return;
    }
    _testingTag = "";
    setState(() {});
    if (err != null) {
      // kav2：测试没排队成功时不会有全部测完的回调，这里直接
      // 把只为测试启动的服务断开（aa 2026-12-09：测延迟不应变成
      // 已连接）。
      _stopTestOnlyService();
      DialogUtils.showAlertDialog(
        context,
        err.message,
        showCopy: true,
        showFAQ: true,
        withVersion: true,
      );
    }
  }

  Future<void> _testAll() async {
    // kav2 (aa 2026-12-27): all-tsubasa test needs no service.
    final allServers = ServerManager.getConfig()
        .items
        .where((g) => g.enable)
        .expand((g) => g.servers)
        .toList();
    if (allServers.isNotEmpty &&
        allServers.every((s) => s.type == "tsubasa")) {
      setState(() {
        _setTestingAll(true);
      });
      await _testTsubasaDirect(allServers);
      if (mounted) {
        setState(() {
          _setTestingAll(false);
        });
      }
      return;
    }
    // kav2：测延迟不应变成已连接（aa 2026-12-09：只有双击节点
    // 才连接）。测试前服务没跑时，服务是只为这次测试启动的：启动前
    // 先记 test-only（首页据此不显示已连接、不转图标），启动后不碰
    // 系统代理，测完再断开恢复未连接。
    setState(() {
      _setTestingAll(true);
    });
    _clearLatency(
      ServerManager.getConfig().items.expand((g) => g.servers),
    );
    final wasStarted = await VPNService.getStarted();
    if (!wasStarted) {
      Biz.isTestOnlyServiceStart = true;
    }
    final ok = await Biz.startOrRestartIfDirtyVPN(context, "ServerTableCard", showConnecting: false);
    if (!ok || !mounted) {
      _testingTags.clear();
      if (mounted) {
        setState(() {
          _setTestingAll(false);
        });
      }
      if (!wasStarted) {
        Biz.isTestOnlyServiceStart = false;
      }
      return;
    }
    // kav2：并行排队各分组，收集立即失败的错误；全部失败时没有
    // 测试事件能把转圈翻回来，这里显式复位并提示。至少一组排队成功时，
    // onEventTestLatency 回调会把测试状态翻回来。
    if (!await _ensureServiceForTest()) {
      _testingTags.clear();
      if (mounted) {
        setState(() {
          _setTestingAll(false);
        });
      }
      _stopTestOnlyService();
      return;
    }
    final results = await Future.wait(
      ServerManager.getConfig().items.map(
        (group) => ServerManager.testOutboundLatencyForGroup(group.groupid),
      ),
    );
    if (!mounted) {
      return;
    }
    final errors = results.nonNulls.toList();
    if (results.isNotEmpty && errors.length == results.length) {
      setState(() {
        _testingTags.clear();
        _setTestingAll(false);
      });
      // kav2：全部排队失败时不会有全部测完的回调，这里直接把
      // 只为测试启动的服务断开（aa 2026-12-09：测延迟不应变成已连接）。
      _stopTestOnlyService();
      DialogUtils.showAlertDialog(
        context,
        errors.first.message,
        showCopy: true,
        showFAQ: true,
        withVersion: true,
      );
    }
  }

  /// 测当前分组延迟：只测当前显示分组的节点（顶栏“测当前分组延迟”按钮）。
  Future<void> _testCurrentGroup() async {
    // kav2 (aa 2026-12-27): all-tsubasa group needs no service.
    if (_orderedServers.isNotEmpty &&
        _orderedServers.every((s) => s.type == "tsubasa")) {
      setState(() {
        _setTestingAll(true);
      });
      await _testTsubasaDirect(List.of(_orderedServers));
      if (mounted) {
        setState(() {
          _setTestingAll(false);
        });
      }
      return;
    }
    // kav2：测延迟不应变成已连接（aa 2026-12-09：只有双击节点
    // 才连接）。测试前服务没跑时，服务是只为这次测试启动的：启动前
    // 先记 test-only（首页据此不显示已连接、不转图标），启动后不碰
    // 系统代理，测完再断开恢复未连接。
    setState(() {
      _setTestingAll(true);
    });
    _clearLatency(_orderedServers);
    final wasStarted = await VPNService.getStarted();
    if (!wasStarted) {
      Biz.isTestOnlyServiceStart = true;
    }
    final ok = await Biz.startOrRestartIfDirtyVPN(context, "ServerTableCard", showConnecting: false);
    if (!ok || !mounted) {
      _testingTags.clear();
      if (mounted) {
        setState(() {
          _setTestingAll(false);
        });
      }
      if (!wasStarted) {
        Biz.isTestOnlyServiceStart = false;
      }
      return;
    }
    if (!await _ensureServiceForTest()) {
      _testingTags.clear();
      if (mounted) {
        setState(() {
          _setTestingAll(false);
        });
      }
      _stopTestOnlyService();
      return;
    }
    ReturnResultError? err;
    if (widget.currentGroupId == ThemeDefine.kAllGroupsId) {
      // kav2: "all" page tests every group (aa 2026-12-13 invalid group).
      var testedAny = false;
      for (final item in ServerManager.getConfig().items) {
        if (item.groupid.startsWith(PolicyGroups.kServerGroupIdPrefix) ||
            item.servers.isEmpty ||
            !item.enable) {
          continue;
        }
        err = await ServerManager.testOutboundLatencyForGroup(item.groupid);
        if (err == null) {
          testedAny = true;
        }
      }
      if (testedAny) {
        err = null;
      }
    } else {
      err = await ServerManager.testOutboundLatencyForGroup(
        widget.currentGroupId,
      );
    }
    if (!mounted) {
      return;
    }
    if (err != null) {
      setState(() {
        _testingTags.clear();
        _setTestingAll(false);
      });
      // kav2：测试没排队成功时不会有全部测完的回调，这里直接
      // 把只为测试启动的服务断开（aa 2026-12-09：测延迟不应变成
      // 已连接）。
      _stopTestOnlyService();
      DialogUtils.showAlertDialog(
        context,
        err.message,
        showCopy: true,
        showFAQ: true,
        withVersion: true,
      );
    }
    // err 为 null 时测试已排队，onEventTestLatency 回调会把测试状态翻回来。
  }

  /// kav2：Ctrl+A 全选当前页节点——当前显示的全部节点
  /// （_orderedServers：当前分组；选“所有”时是全部分组的合并列表；
  /// 按延迟排过序时按排过的顺序）。列表和九宫格共用同一份
  /// _orderedServers，所以两个视图行为一致；当前没有搜索/过滤，
  /// 全选范围就是当前显示的全部节点。
  void _selectAll() {
    if (_orderedServers.isEmpty) {
      return;
    }
    setState(() {
      _multiSelectedTags
        ..clear()
        ..addAll(_orderedServers.map(_selKey));
    });
  }

  GlobalKey _itemKeyFor(String tag) =>
      _itemKeys.putIfAbsent(tag, () => GlobalKey());

  Rect? _itemRect(String tag) {
    final box =
        _itemKeys[tag]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return null;
    }
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// 命中测试：全局坐标落在某个行/卡片上就返回它的 tag，否则返回 null
  /// （空白处）。只查已挂载的可见项。
  String? _hitItemAt(Offset globalPosition) {
    for (final server in _orderedServers) {
      final rect = _itemRect(server.tag);
      if (rect != null && rect.contains(globalPosition)) {
        return server.tag;
      }
    }
    return null;
  }

  /// kav2：按下的点是否落在表头里（列宽拖动柄、延迟排序按钮
  /// 都在表头上，框选不该抢这些地方的手势）。
  bool _isInHeader(Offset globalPosition) {
    final box =
        _headerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return false;
    }
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.contains(globalPosition);
  }

  // ------------------------------------------------------------------
  // kav2：框选——空白处按住左键拖动，画橡皮筋矩形，框住多少选
  // 多少，松开确认。手势区分：空白处按下 → 框选；节点上按下 →
  // 行/卡片自己的手势（单击选中、双击设为当前、长按拖动排序、滚动）。
  // ------------------------------------------------------------------

  Offset _marqueeToLocal(Offset globalPosition) {
    final box =
        _marqueeAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return globalPosition;
    }
    return box.globalToLocal(globalPosition);
  }

  Rect? get _marqueeRect {
    if (!_marqueeActive) {
      return null;
    }
    return Rect.fromPoints(_marqueeStart, _marqueeCurrent);
  }

  void _onMarqueeStart(Offset globalPosition) {
    _marqueeStart = _marqueeToLocal(globalPosition);
    _marqueeCurrent = _marqueeStart;
    _marqueeActive = true;
    // 空白处点一下就清多选（标准行为：点空白处取消选中）；
    // 抢表格焦点，框完直接 Ctrl+C 能复制。
    _tableFocusNode.requestFocus();
    _multiSelectedTags.clear();
    setState(() {});
  }

  void _onMarqueeUpdate(Offset globalPosition) {
    _marqueeCurrent = _marqueeToLocal(globalPosition);
    _updateMarqueeSelection();
    setState(() {});
  }

  void _onMarqueeEnd() {
    _marqueeActive = false;
    // aa 2027-01-01: only 2+ boxed nodes keep the
    // selection (and batch bar); boxing 1 or none
    // shows nothing.
    if (_multiSelectedTags.length < 2) {
      _multiSelectedTags.clear();
    }
    setState(() {});
  }

  // aa 2027-01-01: Esc cancels multi-select.
  void _clearMultiSelection() {
    if (_multiSelectedTags.isEmpty) {
      return;
    }
    setState(() {
      _multiSelectedTags.clear();
    });
  }

  /// 框选实时计算：框和行/卡片有一点重叠就算选中（标准框选行为）。
  void _updateMarqueeSelection() {
    final areaBox =
        _marqueeAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (areaBox == null || !areaBox.hasSize) {
      return;
    }
    final origin = areaBox.localToGlobal(Offset.zero);
    final globalRect =
        Rect.fromPoints(_marqueeStart, _marqueeCurrent).shift(origin);
    final selected = <String>{};
    for (final server in _orderedServers) {
      final rect = _itemRect(server.tag);
      if (rect != null && globalRect.overlaps(rect)) {
        selected.add(_selKey(server));
      }
    }
    _multiSelectedTags
      ..clear()
      ..addAll(selected);
  }

  /// kav2：框选层——Listener 包住节点区（不用手势竞技场那套
  /// 识别器：之前 _MarqueeRecognizer 在空白处按住拖动没反应，竞技场
  /// 里抢不过滚动识别器）。Listener 的 behavior 设成 opaque，整个
  /// 节点区（包括行下面/行之间的空白）都收得到指针事件；按下时跳过
  /// 表头和“类型”栏（拖动排序手柄）才开始框选，同时锁住列表滚动；
  /// 松开结束并恢复滚动。节点行上也能起拖（aa 2026-12-08：自由框选
  /// 恢复），空白处当然也能起拖。
  /// Stack 上盖一层选框（IgnorePointer，不挡点击）。
  Widget _marqueeArea(Widget child) {
    final accent = ThemeDefine.accentColor(context);
    final rect = _marqueeRect;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        // aa 2027-01-01: box-select only from holding
        // the left button in the blank area on the
        // right of the node panel, not the right
        // button. Left click, double click and
        // left-drag on rows never start it, so the
        // batch bar no longer pops up.
        if ((event.buttons & kPrimaryButton) == 0) {
          return;
        }
        // kav2：触屏手指滑动是上下滚动浏览节点，不进框选、不锁
        // 滚动（aa 2026-12-15）；框选保留给鼠标/触控笔（电脑端）。
        if (event.kind == PointerDeviceKind.touch) {
          return;
        }
        // kav2：右侧滑动条区域不进框选，拖滑动条就是滚动。
        final areaBox =
            _marqueeAreaKey.currentContext?.findRenderObject() as RenderBox?;
        if (areaBox != null && areaBox.hasSize) {
          final local = areaBox.globalToLocal(event.position);
          if (local.dx >= areaBox.size.width - 14) {
            return;
          }
          // aa 2026-12-31: bottom horizontal scrollbar lane
          // (18px) must not start marquee selection; dragging
          // the thumb showed a green selection frame.
          if ((_glass ||
                  (_tableHorizontalController.hasClients &&
                      _tableHorizontalController.position.maxScrollExtent >
                          0)) &&
              local.dy >= areaBox.size.height - 20) {
            return;
          }
        }
        final position = event.position;
        // aa 2027-01-01: start point must be blank
        // (not on a node row/card, not the header)
        // and in the right half of the panel.
        if (_isInHeader(position) || _hitItemAt(position) != null) {
          return;
        }
        if (areaBox != null && areaBox.hasSize) {
          final local = areaBox.globalToLocal(position);
          if (local.dx < areaBox.size.width / 2) {
            return;
          }
        }
        _marqueeScrollLock = true;
        _onMarqueeStart(position);
      },
      onPointerMove: (event) {
        if (!_marqueeActive ||
            (event.buttons & kPrimaryButton) == 0) {
          return;
        }
        _onMarqueeUpdate(event.position);
      },
      onPointerUp: (event) {
        if (!_marqueeActive) {
          return;
        }
        _onMarqueeEnd();
        _marqueeScrollLock = false;
        setState(() {});
      },
      onPointerCancel: (event) {
        if (!_marqueeActive) {
          return;
        }
        _onMarqueeEnd();
        _marqueeScrollLock = false;
        setState(() {});
      },
      child: Stack(
        key: _marqueeAreaKey,
        children: [
          child,
          if (rect != null)
            Positioned.fromRect(
              rect: rect,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    border: Border.all(color: accent),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // kav2：九宫格长按拖动排序——卡片上按住 400ms 后拖动，被拖的
  // 卡片跟鼠标走（悬浮层），悬停的卡片描粗边框当落点指示；松开换位
  // 写回分组保存。按住不动松开是长按（打开右键菜单），不是排序。
  // ------------------------------------------------------------------

  void _onGridDragStart(ProxyConfig server, Offset globalPosition) {
    _gridDragTag = server.tag;
    _gridDragPointer = globalPosition;
    _gridDropIndex =
        _orderedServers.indexWhere((e) => e.tag == server.tag);
    _showGridDragOverlay(server);
    setState(() {});
  }

  void _onGridDragUpdate(Offset globalPosition) {
    _gridDragPointer = globalPosition;
    final hoverTag = _hitItemAt(globalPosition);
    final hoverIndex = hoverTag == null
        ? -1
        : _orderedServers.indexWhere((e) => e.tag == hoverTag);
    if (hoverIndex != _gridDropIndex) {
      _gridDropIndex = hoverIndex;
      setState(() {});
    }
    _gridDragOverlay?.markNeedsBuild();
  }

  void _onGridDragEnd() {
    final dragIndex =
        _orderedServers.indexWhere((e) => e.tag == _gridDragTag);
    final dropIndex = _gridDropIndex;
    _hideGridDragOverlay();
    _gridDragTag = "";
    _gridDropIndex = -1;
    if (dragIndex < 0 || dropIndex < 0 || dropIndex == dragIndex) {
      setState(() {});
      return;
    }
    setState(() {
      final server = _orderedServers.removeAt(dragIndex);
      // 落点按“移走后”的下标算：往下拖插到悬停卡片后面，
      // 往上拖插到悬停卡片前面（和 ReorderableListView 同口径）。
      _orderedServers.insert(dropIndex, server);
      // kav2：九宫格手动拖动后顺序就是拖出来的，不再是按延迟排
      // 的，排序图标恢复未激活、恢复原样的快照作废。
      _latencySortMode = _LatencySortMode.none;
      _originalOrder = [];
    });
    _saveServerOrder();
  }

  void _onGridDragCancel() {
    _hideGridDragOverlay();
    _gridDragTag = "";
    _gridDropIndex = -1;
    setState(() {});
  }

  void _showGridDragOverlay(ProxyConfig server) {
    _hideGridDragOverlay();
    _gridDragOverlay = OverlayEntry(
      builder: (overlayContext) {
        final accent = ThemeDefine.accentColor(overlayContext);
        return Positioned(
          left: _gridDragPointer.dx - _gridCardWidth / 2,
          top: _gridDragPointer.dy - 46,
          width: _gridCardWidth,
          child: IgnorePointer(
            child: Material(
              elevation: 8,
              color: accent,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    ServerFlag(
                      tag: server.tag,
                      server: server.server,
                      outletRegion: server.outletregion,
                      height: _gridFlagHeight,
                      fallbackColor:
                          ThemeDefine.selectedTextColor(overlayContext),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        server.tag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: ThemeDefine.scaledFontSize(13),
                          fontWeight: ThemeDefine.kFontWeightBody,
                          color: ThemeDefine.selectedTextColor(overlayContext),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    Overlay.of(context).insert(_gridDragOverlay!);
  }

  void _hideGridDragOverlay() {
    _gridDragOverlay?.remove();
    _gridDragOverlay = null;
  }

  /// Ctrl+C：复制当前选中节点；Ctrl+A 多选后复制全部所选节点的
  /// 分享链接（每行一个），不支持导出的跳过并在提示里报个数。
  Future<void> _copySelected() async {
    if (_orderedServers.isEmpty) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "当前分组没有可复制的节点");
      return;
    }
    if (_multiSelectedTags.isNotEmpty) {
      final selected = _orderedServers
          .where((e) => _multiSelectedTags.contains(_selKey(e)))
          .toList();
      final links = <String>[];
      var skipped = 0;
      for (final server in selected) {
        final link = _shareLinkOf(server);
        if (link == null || link.isEmpty) {
          skipped++;
        } else {
          links.add(link);
        }
      }
      if (links.isEmpty) {
        if (!mounted) {
          return;
        }
        await DialogUtils.showAlertDialog(context, "所选节点暂不支持导出");
        return;
      }
      await Clipboard.setData(ClipboardData(text: links.join("\n")));
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            skipped > 0
                ? "已复制 ${links.length} 个节点链接（$skipped 个不支持导出，已跳过）"
                : "已复制 ${links.length} 个节点链接到剪贴板",
          ),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    final server = _orderedServers.firstWhere(
      (e) => e.tag == _selectedTag,
      orElse: () => _orderedServers.firstWhere(
        (e) => e.tag == widget.currentTag,
        orElse: () => _orderedServers.first,
      ),
    );
    await _copyServer(server);
  }

  // kav2：表格右键菜单 / 粘贴节点 / 新建分组（v2rayN 式直接管理）。
  // 只改这张表格的管理入口，不改其他行为。

  static String _b64Url(String s) =>
      base64Url.encode(utf8.encode(s)).replaceAll("=", "");

  static String _urlHost(String host) {
    if (host.contains(":") && !host.startsWith("[")) {
      return "[$host]";
    }
    return host;
  }

  static Map<String, dynamic> _asMap(dynamic v) {
    if (v is Map<String, dynamic>) {
      return v;
    }
    if (v is Map) {
      return Map<String, dynamic>.from(v);
    }
    return <String, dynamic>{};
  }

  static String _s(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v == null) {
      return "";
    }
    return v.toString();
  }

  static String _q(Map<String, String> params) {
    final filtered = <String, String>{};
    params.forEach((key, value) {
      if (value.isNotEmpty) {
        filtered[key] = value;
      }
    });
    return Uri(queryParameters: filtered).query;
  }

  /// ws/http 传输里的 Host 头（sing-box 里是 headers.Host 列表）。
  static String _transportHost(Map<String, dynamic> transport) {
    final headers = _asMap(transport["headers"]);
    final h = headers["Host"];
    if (h is List && h.isNotEmpty) {
      return h.first.toString();
    }
    if (h != null) {
      return h.toString();
    }
    return "";
  }

  // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）。以下几个是
  // 列表型字段读成逗号分隔文本的帮手，写回时再拆回列表。
  // ALPN：sing-box 里 tls.alpn 是字符串列表，编辑框里用逗号分隔。
  static String _alpnText(Map<String, dynamic> tls) {
    final v = tls["alpn"];
    if (v is List) {
      return v.map((e) => e.toString()).join(",");
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  // WireGuard 本地地址：sing-box 里 local_address 是字符串列表。
  static String _wgLocalAddressText(Map<String, dynamic> raw) {
    final v = raw["local_address"];
    if (v is List) {
      return v.map((e) => e.toString()).join(",");
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  // WireGuard reserved：sing-box 里 reserved 是整数列表。
  static String _wgReservedText(Map<String, dynamic> raw) {
    final v = raw["reserved"];
    if (v is List) {
      return v.map((e) => e.toString()).join(",");
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  // WireGuard DNS：sing-box 里 dns 是字符串或列表。
  static String _wgDnsText(Map<String, dynamic> raw) {
    final v = raw["dns"];
    if (v is List) {
      return v.map((e) => e.toString()).join(",");
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  // kav2：第 82 点：HY2 跳跃端口范围。sing-box 里 server_ports
  // 是冒号范围列表，如 ["1000:2000", "3000:3000"]（已用 sing-box
  // 1.14.0 实测：连字符 "1000-2000"、单端口 "3000"、逗号拼在一个
  // 串里都会报 bad port range）；编辑框里按 v2rayN 的样子显示
  // "1000-2000,3000,4000"，保存时再转回冒号列表。
  static String _serverPortsText(Map<String, dynamic> raw) {
    final v = raw["server_ports"];
    if (v is List) {
      final parts = <String>[];
      for (final e in v) {
        final s = e.toString();
        final idx = s.indexOf(":");
        if (idx > 0) {
          final a = s.substring(0, idx);
          final b = s.substring(idx + 1);
          parts.add(a == b ? a : "$a-$b");
        } else if (s.isNotEmpty) {
          parts.add(s);
        }
      }
      return parts.join(",");
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  // 编辑框文字 → sing-box server_ports 列表；空返回 []，
  // 有非法段返回 null（调用方提示格式错误）。
  static List<String>? _parseServerPorts(String text) {
    final out = <String>[];
    for (final part in text.split(",")) {
      final t = part.trim();
      if (t.isEmpty) {
        continue;
      }
      final sep = t.contains("-")
          ? "-"
          : (t.contains(":") ? ":" : null);
      if (sep == null) {
        final n = int.tryParse(t);
        if (n == null || n < 1 || n > 65535) {
          return null;
        }
        out.add("$n:$n");
      } else {
        final seg = t.split(sep);
        if (seg.length != 2) {
          return null;
        }
        final a = int.tryParse(seg[0].trim());
        final b = int.tryParse(seg[1].trim());
        if (a == null || b == null || a < 1 || b > 65535 || a > b) {
          return null;
        }
        out.add("$a:$b");
      }
    }
    return out;
  }

  // kav2：第 82 点：HY2 Realm URL。v2rayN 的格式是
  // realm://<token>@<host>[:port]/<realm_id>?stun=<s1>&stun=<s2>
  // （或 realm+http:// 开头走 http）；sing-box 里 realm 是对象
  // {server_url, token, realm_id, stun_servers}。以下两个函数
  // 在“编辑框文字”和“sing-box 对象”之间来回转。
  static String _realmUrlText(Map<String, dynamic> raw) {
    final v = raw["realm"];
    if (v is String) {
      return v;
    }
    if (v is Map) {
      final m = _asMap(v);
      final serverUrl = _s(m, "server_url");
      if (serverUrl.isEmpty) {
        return "";
      }
      final uri = Uri.tryParse(serverUrl);
      if (uri == null || uri.host.isEmpty) {
        return serverUrl;
      }
      final isHttp = uri.scheme == "http";
      final prefix = isHttp ? "realm+http://" : "realm://";
      final host = uri.host;
      final port = uri.hasPort
          ? uri.port
          : (isHttp ? 80 : 443);
      final hostPort = (isHttp && port == 80) || (!isHttp && port == 443)
          ? host
          : "$host:$port";
      final token = _s(m, "token");
      final realmId = _s(m, "realm_id");
      final stuns = m["stun_servers"];
      final buf = StringBuffer(prefix);
      if (token.isNotEmpty) {
        buf.write(Uri.encodeComponent(token));
        buf.write("@");
      }
      buf.write(hostPort);
      if (realmId.isNotEmpty) {
        buf.write("/");
        buf.write(Uri.encodeComponent(realmId));
      }
      if (stuns is List && stuns.isNotEmpty) {
        buf.write("?");
        buf.write(stuns
            .map((e) => "stun=${Uri.encodeComponent(e.toString())}")
            .join("&"));
      }
      return buf.toString();
    }
    return "";
  }

  // Realm URL 文字 → sing-box realm 对象；空返回 null（表示不填），
  // 格式不对也返回 null（调用方提示格式错误）。
  static Map<String, dynamic>? _parseRealmUrl(String text) {
    final t = text.trim();
    if (t.isEmpty) {
      return null;
    }
    final isHttp = t.startsWith("realm+http://");
    final prefix = isHttp ? "realm+http://" : "realm://";
    if (!t.startsWith(prefix)) {
      return null;
    }
    final uri = Uri.tryParse(t);
    if (uri == null || uri.host.isEmpty) {
      return null;
    }
    final port = uri.hasPort ? uri.port : (isHttp ? 80 : 443);
    final scheme = isHttp ? "http" : "https";
    final out = <String, dynamic>{
      "server_url": "$scheme://${uri.host}:$port",
    };
    final token = Uri.decodeComponent(uri.userInfo);
    if (token.isNotEmpty) {
      out["token"] = token;
    }
    final realmId = uri.path.replaceAll(RegExp(r"^/+"), "");
    if (realmId.isNotEmpty) {
      out["realm_id"] = Uri.decodeComponent(realmId);
    }
    final stuns = uri.queryParametersAll["stun"]
            ?.map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        [];
    if (stuns.isNotEmpty) {
      out["stun_servers"] = stuns;
    }
    return out;
  }

  // kav2：第 82 点：HTTP 请求头。sing-box 里 http 出站的
  // headers 是 JSON 对象（值是字符串或字符串列表），编辑框里
  // 直接写 JSON 文本；读出来格式化显示，保存时再解析回去。
  static String _headersText(Map<String, dynamic> raw) {
    final v = raw["headers"];
    if (v is Map) {
      try {
        return const JsonEncoder.withIndent("  ").convert(v);
      } catch (_) {
        return v.toString();
      }
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  // kav2：第 82 点：TLS 的 EchConfigList。sing-box 里
  // tls.ech.config 是字符串列表，编辑框里用逗号分隔。
  static String _echText(Map<String, dynamic> tls) {
    final ech = _asMap(tls["ech"]);
    final v = ech["config"];
    if (v is List) {
      return v.map((e) => e.toString()).join(",");
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  // kav2：第 82 点：TLS 的固定证书。sing-box 里 tls.certificate
  // 是 PEM 字符串列表，编辑框里直接贴 PEM 全文（多行）。
  static String _certText(Map<String, dynamic> tls) {
    final v = tls["certificate"];
    if (v is List) {
      return v.map((e) => e.toString()).join("\n");
    }
    if (v != null) {
      return v.toString();
    }
    return "";
  }

  static int? _leadingNumber(dynamic v) {
    if (v is int) {
      return v;
    }
    if (v is num) {
      return v.toInt();
    }
    if (v is String) {
      final m = RegExp(r"\d+").firstMatch(v);
      if (m != null) {
        return int.tryParse(m.group(0)!);
      }
    }
    return null;
  }

  /// kav2：把节点导出成标准分享链接。
  /// raw 是 sing-box outbound JSON（见 ProxyConfig.fromJson），按各协议常规格式拼；
  /// 关键字段缺失或类型不支持时返回 null，调用方提示用户，不编造链接。
  static String? _shareLinkOf(ProxyConfig server) {
    final Map<String, dynamic> map = _asMap(server.raw);
    final type = _s(map, "type").isNotEmpty ? _s(map, "type") : server.type;
    final host = server.server;
    final port = server.serverport;
    if (host.isEmpty || port <= 0) {
      return null;
    }
    final name = server.tag;
    final hostPart = _urlHost(host);
    final frag = Uri.encodeComponent(name);
    final tls = _asMap(map["tls"]);
    final tlsEnabled = tls["enabled"] == true;
    final reality = _asMap(tls["reality"]);
    final realityEnabled = reality["enabled"] == true;
    final utls = _asMap(tls["utls"]);
    final transport = _asMap(map["transport"]);
    final transportType = _s(transport, "type");
    final sni = _s(tls, "server_name");
    final fp = _s(utls, "fingerprint");

    switch (type) {
      case "vless":
        final uuid = _s(map, "uuid");
        if (uuid.isEmpty) {
          return null;
        }
        final params = <String, String>{
          "encryption": "none",
          "security":
              realityEnabled ? "reality" : (tlsEnabled ? "tls" : "none"),
          "type": transportType.isEmpty ? "tcp" : transportType,
        };
        final flow = _s(map, "flow");
        if (flow.isNotEmpty) {
          params["flow"] = flow;
        }
        if (sni.isNotEmpty) {
          params["sni"] = sni;
        }
        if (fp.isNotEmpty) {
          params["fp"] = fp;
        }
        if (realityEnabled) {
          final pbk = _s(reality, "public_key");
          if (pbk.isNotEmpty) {
            params["pbk"] = pbk;
          }
          final sid = _s(reality, "short_id");
          if (sid.isNotEmpty) {
            params["sid"] = sid;
          }
        }
        if (tls["insecure"] == true) {
          params["allowInsecure"] = "1";
        }
        if (transportType == "ws" || transportType == "http") {
          final path = _s(transport, "path");
          if (path.isNotEmpty) {
            params["path"] = path;
          }
          final hostHeader = _transportHost(transport);
          if (hostHeader.isNotEmpty) {
            params["host"] = hostHeader;
          }
        } else if (transportType == "grpc") {
          final serviceName = _s(transport, "service_name");
          if (serviceName.isNotEmpty) {
            params["serviceName"] = serviceName;
          }
        }
        return "vless://$uuid@$hostPart:$port?${_q(params)}#$frag";
      case "vmess":
        final uuid = _s(map, "uuid");
        if (uuid.isEmpty) {
          return null;
        }
        final net = transportType.isEmpty ? "tcp" : transportType;
        final path = net == "grpc"
            ? _s(transport, "service_name")
            : _s(transport, "path");
        final alpn = tls["alpn"];
        final json = <String, dynamic>{
          "v": "2",
          "ps": name,
          "add": host,
          "port": port.toString(),
          "id": uuid,
          "aid": map["alter_id"] ?? 0,
          "scy": _s(map, "security").isEmpty ? "auto" : _s(map, "security"),
          "net": net,
          "type": "none",
          "host": _transportHost(transport),
          "path": path,
          "tls": tlsEnabled ? "tls" : "",
          "sni": sni,
          "alpn": alpn is List ? alpn.join(",") : "",
        };
        return "vmess://${_b64Url(jsonEncode(json))}";
      case "trojan":
        final password = _s(map, "password");
        if (password.isEmpty) {
          return null;
        }
        final params = <String, String>{};
        if (tlsEnabled) {
          params["security"] = "tls";
        }
        if (sni.isNotEmpty) {
          params["sni"] = sni;
        }
        if (tls["insecure"] == true) {
          params["allowInsecure"] = "1";
        }
        if (fp.isNotEmpty) {
          params["fp"] = fp;
        }
        if (transportType.isNotEmpty) {
          params["type"] = transportType;
        }
        if (transportType == "ws" || transportType == "http") {
          final path = _s(transport, "path");
          if (path.isNotEmpty) {
            params["path"] = path;
          }
          final hostHeader = _transportHost(transport);
          if (hostHeader.isNotEmpty) {
            params["host"] = hostHeader;
          }
        } else if (transportType == "grpc") {
          final serviceName = _s(transport, "service_name");
          if (serviceName.isNotEmpty) {
            params["serviceName"] = serviceName;
          }
        }
        final query = _q(params);
        return "trojan://${Uri.encodeComponent(password)}@$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      case "shadowsocks":
        final method = _s(map, "method");
        final password = _s(map, "password");
        if (method.isEmpty || password.isEmpty) {
          return null;
        }
        final userinfo = _b64Url("$method:$password@$host:$port");
        final plugin = _s(map, "plugin");
        String query = "";
        if (plugin.isNotEmpty) {
          final opts = _s(map, "plugin_opts");
          query =
              "?plugin=${Uri.encodeQueryComponent(opts.isEmpty ? plugin : "$plugin;$opts")}";
        }
        return "ss://$userinfo$query#$frag";
      case "socks":
        final user = _s(map, "username");
        final password = _s(map, "password");
        final inner = user.isNotEmpty
            ? "$user:$password@$host:$port"
            : "$host:$port";
        return "socks://${_b64Url(inner)}#$frag";
      case "hysteria2":
        final password = _s(map, "password");
        final params = <String, String>{};
        if (sni.isNotEmpty) {
          params["sni"] = sni;
        }
        if (tls["insecure"] == true) {
          params["insecure"] = "1";
        }
        final obfs = _asMap(map["obfs"]);
        final obfsType = _s(obfs, "type");
        if (obfsType.isNotEmpty) {
          params["obfs"] = obfsType;
        }
        final obfsPassword = _s(obfs, "password");
        if (obfsPassword.isNotEmpty) {
          params["obfs-password"] = obfsPassword;
        }
        final up = _leadingNumber(map["up_mbps"]);
        if (up != null) {
          params["upmbps"] = up.toString();
        }
        final down = _leadingNumber(map["down_mbps"]);
        if (down != null) {
          params["downmbps"] = down.toString();
        }
        final query = _q(params);
        final userinfo =
            password.isEmpty ? "" : "${Uri.encodeComponent(password)}@";
        return "hysteria2://$userinfo$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      case "hysteria":
        final auth = _s(map, "auth_str").isEmpty
            ? _s(map, "auth")
            : _s(map, "auth_str");
        final params = <String, String>{"protocol": "udp"};
        if (auth.isNotEmpty) {
          params["auth"] = auth;
        }
        if (sni.isNotEmpty) {
          params["peer"] = sni;
        }
        if (tls["insecure"] == true) {
          params["insecure"] = "1";
        }
        final obfs = _s(map, "obfs");
        if (obfs.isNotEmpty) {
          params["obfs"] = obfs;
        }
        final up = _leadingNumber(
            map["up_mbps"] ?? _s(map, "up").replaceAll(" ", ""));
        if (up != null) {
          params["upmbps"] = up.toString();
        }
        final down = _leadingNumber(
            map["down_mbps"] ?? _s(map, "down").replaceAll(" ", ""));
        if (down != null) {
          params["downmbps"] = down.toString();
        }
        final query = _q(params);
        return "hysteria://$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      case "tuic":
        final uuid = _s(map, "uuid");
        final password = _s(map, "password");
        if (uuid.isEmpty && password.isEmpty) {
          return null;
        }
        final params = <String, String>{};
        final congestionControl = _s(map, "congestion_control");
        if (congestionControl.isNotEmpty) {
          params["congestion_control"] = congestionControl;
        }
        final udpRelayMode = _s(map, "udp_relay_mode");
        if (udpRelayMode.isNotEmpty) {
          params["udp_relay_mode"] = udpRelayMode;
        }
        if (sni.isNotEmpty) {
          params["sni"] = sni;
        }
        if (tls["insecure"] == true) {
          params["allow_insecure"] = "1";
        }
        final alpn = tls["alpn"];
        if (alpn is List && alpn.isNotEmpty) {
          params["alpn"] = alpn.join(",");
        }
        final userinfo =
            "${Uri.encodeComponent(uuid)}:${Uri.encodeComponent(password)}";
        final query = _q(params);
        return "tuic://$userinfo@$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      case "wireguard":
        final privateKey = _s(map, "private_key");
        final peerPublicKey = _s(map, "peer_public_key");
        if (privateKey.isEmpty) {
          return null;
        }
        final params = <String, String>{};
        if (peerPublicKey.isNotEmpty) {
          params["publicKey"] = peerPublicKey;
        }
        final localAddress = map["local_address"];
        if (localAddress is List && localAddress.isNotEmpty) {
          params["address"] = localAddress.join(",");
        }
        final reserved = map["reserved"];
        if (reserved is List && reserved.isNotEmpty) {
          params["reserved"] = reserved.join(",");
        }
        final mtu = map["mtu"];
        if (mtu != null) {
          params["mtu"] = mtu.toString();
        }
        final query = _q(params);
        return "wireguard://${Uri.encodeComponent(privateKey)}@$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      case "anytls":
        // kav2：第 82 点：Anytls 分享链接（格式按 v2rayN 的
        // AnytlsFmt.ToUri：anytls://密码@地址:端口?sni=...&insecure=1#备注）。
        final password = _s(map, "password");
        if (password.isEmpty) {
          return null;
        }
        final params = <String, String>{};
        if (sni.isNotEmpty) {
          params["sni"] = sni;
        }
        if (fp.isNotEmpty) {
          params["fp"] = fp;
        }
        if (tls["insecure"] == true) {
          params["insecure"] = "1";
        }
        final alpn = tls["alpn"];
        if (alpn is List && alpn.isNotEmpty) {
          params["alpn"] = alpn.join(",");
        }
        if (realityEnabled) {
          final pbk = _s(reality, "public_key");
          if (pbk.isNotEmpty) {
            params["pbk"] = pbk;
          }
          final sid = _s(reality, "short_id");
          if (sid.isNotEmpty) {
            params["sid"] = sid;
          }
        }
        final query = _q(params);
        return "anytls://${Uri.encodeComponent(password)}@$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      case "naive":
        // kav2：第 82 点：Naive 分享链接（格式按 v2rayN 的
        // NaiveFmt.ToUri：naive+https://用户名:密码@地址:端口?
        // insecure-concurrency=N#备注；QUIC 开着时用 naive+quic://）。
        final user = _s(map, "username");
        final password = _s(map, "password");
        if (password.isEmpty && user.isEmpty) {
          return null;
        }
        final params = <String, String>{};
        if (sni.isNotEmpty) {
          params["sni"] = sni;
        }
        final insecureConcurrency = map["insecure_concurrency"];
        if (insecureConcurrency != null) {
          params["insecure-concurrency"] = insecureConcurrency.toString();
        }
        final query = _q(params);
        final userinfo = user.isNotEmpty
            ? "${Uri.encodeComponent(user)}:${Uri.encodeComponent(password)}"
            : Uri.encodeComponent(password);
        final scheme = map["quic"] == true ? "naive+quic" : "naive+https";
        return "$scheme://$userinfo@$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      case "tsubasa":
        // kav2 (aa 2026-12-28)：隧道节点也能复制导出。格式与
        // 导入解析一一对应（v2ray_txt_utils 的 tsubasa 分支）：
        // tsubasa://密码@服务器:端口?obfs/look/sni/ip/速度参数#备注，
        // 存了的参数全带上，复制出去再导入不丢速度参数。
        final password = _s(map, "password");
        if (password.isEmpty) {
          return null;
        }
        final params = <String, String>{
          "obfs": _s(map, "obfs"),
          "look": _s(map, "look"),
          "sni": _s(map, "sni"),
          "ip": _s(map, "tun_addr"),
          "x-transport": _s(map, "transport").isNotEmpty
              ? _s(map, "transport")
              : _s(map, "x-transport"),
          "fec": _s(map, "fec"),
          "cc": _s(map, "cc"),
          "streams": _s(map, "streams"),
          "hop": _s(map, "hop"),
          "paths": _s(map, "paths"),
          "hello": _s(map, "hello"),
        };
        final query = _q(params);
        return "tsubasa://${Uri.encodeComponent(password)}@$hostPart:$port${query.isEmpty ? "" : "?$query"}#$frag";
      default:
        return null;
    }
  }

  /// 右键点某一行，统一弹出单节点菜单：启动/编辑/复制/克隆/
  /// 测延迟/重启服务/删除节点（aa 2026-12-20 取消批量三项弹窗）。
  Future<void> _showRowMenu(ProxyConfig server, {bool forceSingle = false}) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    // kav2: Android double-tap menu centered (aa 2026-12-13).
    final centerMenu = forceSingle && Platform.isAndroid;
    final position = centerMenu
        ? RelativeRect.fromRect(
            Rect.fromCenter(
              center: Offset(overlay.size.width / 2, overlay.size.height / 2),
              width: 1,
              height: 1,
            ),
            Offset.zero & overlay.size,
          )
        : RelativeRect.fromRect(
            Rect.fromLTWH(
              _secondaryTapPosition.dx,
              _secondaryTapPosition.dy,
              1,
              1,
            ),
            Offset.zero & overlay.size,
          );
    // kav2：全选/多选时右键菜单作用于全部选中节点，其他情况
    // 只作用于单个（aa 2026-12-22）。右键的节点不在多选里时按单节点。
    final selected = _multiSelectedTags.contains(_selKey(server)) &&
            _multiSelectedTags.length > 1
        ? _orderedServers
            .where((e) => _multiSelectedTags.contains(_selKey(e)))
            .toList()
        : [server];
    final batch = selected.length > 1;
    final suffix = batch ? " (${selected.length}个)" : "";
    final result = await showMenu<String>(
      context: context,
      position: position,
      items: [
        const PopupMenuItem(value: "start", child: Text("启动节点")),
        PopupMenuItem(value: "edit", child: Text("编辑节点$suffix")),
        PopupMenuItem(value: "copy", child: Text("复制节点$suffix")),
        PopupMenuItem(value: "clone", child: Text("克隆节点$suffix")),
        PopupMenuItem(value: "latency", child: Text("测延迟$suffix")),
        const PopupMenuItem(value: "restart", child: Text("重启服务")),
        PopupMenuItem(value: "delete", child: Text("删除节点$suffix")),
      ],
    );
    if (!mounted || result == null) {
      return;
    }
    switch (result) {
      case "start":
        // 启动只能启动一个：启动右键点的这个节点。
        widget.onSelectServer(server);
        break;
      case "edit":
        for (final item in selected) {
          if (!mounted) {
            break;
          }
          await _editServer(item);
        }
        break;
      case "copy":
        if (batch) {
          await _copySelected();
        } else {
          await _copyServer(server);
        }
        break;
      case "clone":
        for (final item in selected) {
          await _cloneServer(item, silent: batch);
        }
        if (batch && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text("已克隆 ${selected.length} 个节点"),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        break;
      case "latency":
        if (batch) {
          await _testSelected(selected);
        } else {
          await _testOne(server);
        }
        break;
      case "restart":
        await _restartService();
        break;
      case "delete":
        if (batch) {
          await _deleteSelected(selected);
        } else {
          await _deleteServer(server);
        }
        break;
    }
  }

  /// 重启服务（v2rayN 同款）：不换节点、不动系统代理开关本身的状态，
  /// 只把代理核心停掉再用当前配置重新拉起来（调现成的 VPNService.restart，
  /// 它按 autoSetSystemProxy 补设代理，失败时报错里带 stderr 真实原因）。
  Future<void> _restartService() async {
    if (!await VPNService.getStarted()) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("服务未在运行"),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    int count = 0;
    for (final item in ServerManager.getConfig().items) {
      count += item.servers.length;
    }
    final tunMode = await VPNService.getTunMode();
    final err = await VPNService.restart(
      VPNService.getTimeoutByOutboundCount(count, tunMode),
    );
    if (!mounted) {
      return;
    }
    if (err != null) {
      await DialogUtils.showAlertDialog(context, err.message);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("服务已重启"),
        duration: Duration(seconds: 2),
      ),
    );
  }

  /// 复制节点：导出成分享链接，写进剪贴板。
  Future<void> _copyServer(ProxyConfig server) async {
    final link = _shareLinkOf(server);
    if (link == null || link.isEmpty) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(
        context,
        "暂不支持导出该类型节点（${server.getShowType()}）",
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("节点链接已复制到剪贴板"),
        duration: Duration(seconds: 2),
      ),
    );
  }

  /// kav2：第 80 点：克隆节点（aa 2026-12-11：右键菜单加克隆当前
  /// 节点，克隆的节点自动添加到当前组节点列表的最末尾）。跟“复制节点”
  /// 不是一回事：复制是把分享链接拷到剪贴板，克隆是在列表里新建一个
  /// 一模一样的节点。clone() 是浅拷（raw 共用同一个 Map，改克隆
  /// 会改到原节点），所以这里用 JSON 来回一趟把 raw 深拷一份；
  /// 名字取“原名 副本”，重名就往后加数字；延迟/出口信息清掉
  /// （新节点还没测过）；加到同分组末尾、保存、刷新表格。
  Future<void> _cloneServer(ProxyConfig server, {bool silent = false}) async {
    final group = ServerManager.getByGroupId(server.groupid);
    if (group == null) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "找不到该节点所在分组");
      return;
    }
    final cloned = server.clone();
    if (server.raw != null) {
      cloned.raw = jsonDecode(jsonEncode(server.raw));
    }
    final existingTags = group.servers.map((e) => e.tag).toSet();
    final baseTag = "${server.tag} 副本";
    var newTag = baseTag;
    var n = 2;
    while (existingTags.contains(newTag)) {
      newTag = "$baseTag $n";
      n++;
    }
    cloned.tag = newTag;
    if (cloned.raw is Map) {
      (cloned.raw as Map)["tag"] = newTag;
    }
    cloned.latency = "";
    cloned.outletip = "";
    cloned.outletregion = "";
    cloned.groupid = server.groupid;
    group.servers.add(cloned);
    cloned.index = group.servers.length - 1;
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
    if (!mounted) {
      return;
    }
    setState(() {
      _orderedServers = List.of(widget.servers);
    });
    if (!silent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("已克隆节点「$newTag」，已添加到列表末尾"),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// kav2：批量测延迟（aa 2026-12-22 多选右键）：选中节点
  /// 逐个排队测，Xray 节点走单测路。
  Future<void> _testSelected(List<ProxyConfig> selected) async {
    final xrayServers =
        selected.where((e) => XrayCoreManager.useXray(e)).toList();
    // kav2 (aa 2026-12-28 全面排查)：多选测延迟把 tsubasa
    // 分出来直测，不起 test-only 服务（同单测/分组口径）。
    final tsubasaServers =
        selected.where((e) => e.type == "tsubasa").toList();
    final normalServers = selected
        .where((e) => !XrayCoreManager.useXray(e) && e.type != "tsubasa")
        .toList();
    for (final item in tsubasaServers) {
      if (!mounted) {
        return;
      }
      await _testOne(item);
    }
    for (final item in xrayServers) {
      if (!mounted) {
        return;
      }
      await _testOne(item);
    }
    if (normalServers.isEmpty) {
      return;
    }
    _clearLatency(normalServers);
    final wasStarted = await VPNService.getStarted();
    if (!wasStarted) {
      Biz.isTestOnlyServiceStart = true;
    }
    final ok = await Biz.startOrRestartIfDirtyVPN(context, "ServerTableCard", showConnecting: false);
    if (!ok || !mounted) {
      for (final item in normalServers) {
        _testingTags.remove("${item.groupid}|${item.tag}");
      }
      if (mounted) setState(() {});
      if (!wasStarted) {
        Biz.isTestOnlyServiceStart = false;
      }
      return;
    }
    if (!await _ensureServiceForTest()) {
      for (final item in normalServers) {
        _testingTags.remove("${item.groupid}|${item.tag}");
      }
      if (mounted) setState(() {});
      _stopTestOnlyService();
      return;
    }
    var queuedAny = false;
    ReturnResultError? firstError;
    for (final item in normalServers) {
      final err = await ServerManager.testOutboundLatencyForServer(
        item.tag,
        item.groupid,
      );
      if (err == null) {
        queuedAny = true;
      } else {
        firstError ??= err;
        _testingTags.remove("${item.groupid}|${item.tag}");
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {});
    if (!queuedAny) {
      _stopTestOnlyService();
      if (firstError != null) {
        DialogUtils.showAlertDialog(
          context,
          firstError.message,
          showCopy: true,
          showFAQ: true,
          withVersion: true,
        );
      }
    }
  }

  /// kav2：批量删除选中节点（aa 2026-12-22 多选右键）：
  /// 一次确认删全部，清收藏/最近，清多选。
  // kav2 (aa 2026-12-28 全面排查)：删掉正在运行的节点先
  // 停服务（含 yamabiko 隧道）并清当前节点，不然删完还在跑、
  // 再点盾牌能把已删节点复活。
  Future<void> _stopIfDeletingCurrent(List<ProxyConfig> deleting) async {
    final current = VPNService.getCurrent();
    final hit = deleting.any(
        (e) => e.groupid == current.groupid && e.tag == current.tag);
    if (!hit) {
      return;
    }
    if (await VPNService.getStarted()) {
      await VPNService.stop();
    } else {
      await TsubasaCoreManager.stop();
    }
    VPNService.setCurrent(ProxyConfig());
  }

  Future<void> _deleteSelected(List<ProxyConfig> selected) async {
    final ok = await DialogUtils.showConfirmDialog(
      context,
      "确定删除选中的 ${selected.length} 个节点吗？",
    );
    if (ok != true || !mounted) {
      return;
    }
    await _stopIfDeletingCurrent(selected);
    final use = ServerManager.getUse();
    for (final item in selected) {
      final group = ServerManager.getByGroupId(item.groupid);
      group?.servers.removeWhere((e) => e.tag == item.tag);
      use.fav.removeWhere(
        (e) => e.tag == item.tag && e.groupid == item.groupid,
      );
      use.recent.removeWhere(
        (e) => e.tag == item.tag && e.groupid == item.groupid,
      );
    }
    _multiSelectedTags.clear();
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
    await ServerManager.saveUse();
    if (!mounted) {
      return;
    }
    setState(() {
      _orderedServers = List.of(widget.servers);
    });
  }

  /// 删除节点：从所在分组删掉，保存配置，刷新表格。
  Future<void> _deleteServer(ProxyConfig server) async {
    final ok = await DialogUtils.showConfirmDialog(
      context,
      "确定删除节点「${server.tag}」吗？",
    );
    if (ok != true || !mounted) {
      return;
    }
    final group = ServerManager.getByGroupId(server.groupid);
    if (group == null) {
      await DialogUtils.showAlertDialog(context, "找不到该节点所在分组");
      return;
    }
    await _stopIfDeletingCurrent([server]);
    group.servers.removeWhere((e) => e.tag == server.tag);
    final use = ServerManager.getUse();
    use.fav.removeWhere(
      (e) => e.tag == server.tag && e.groupid == server.groupid,
    );
    use.recent.removeWhere(
      (e) => e.tag == server.tag && e.groupid == server.groupid,
    );
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
    await ServerManager.saveUse();
    if (!mounted) {
      return;
    }
    setState(() {
      _orderedServers = List.of(widget.servers);
    });
  }

  /// 编辑节点：弹出 v2rayN 式单节点编辑框，改了保存回该节点。
  /// 字段按协议来，字段名以 singbox_json.dart 的实际字段为准；
  /// 传输方式只在 raw 里已有 transport 结构时显示，TLS 只在已有 tls 结构时显示。
  // kav2：新建节点时复用（创建节点菜单里选协议后调）：返回 true
  // 表示用户点了确定并已保存，false 表示取消。调用方（创建节点）据
  // 此决定新建的节点是留下还是删掉。
  Future<bool> _editServer(ProxyConfig server) async {
    // raw 归一化成 Map<String, dynamic>，保证写回能持久化。
    final Map<String, dynamic> raw = _asMap(server.raw);
    server.raw = raw;
    final type = server.type;
    // transport/tls 各取一份拷贝，确定时再写回 raw；raw 里原来没有这两段
    // 也不影响显示——段是否出现按协议能力定，不看 raw 里有没有。
    final Map<String, dynamic> transport =
        Map<String, dynamic>.from(_asMap(raw["transport"]));
    final Map<String, dynamic> tls =
        Map<String, dynamic>.from(_asMap(raw["tls"]));
    final Map<String, dynamic> utls =
        Map<String, dynamic>.from(_asMap(tls["utls"]));
    final Map<String, dynamic> reality =
        Map<String, dynamic>.from(_asMap(tls["reality"]));

    // 按协议决定显示哪些账号字段。
    // kav2：编辑弹窗按 v2ray 的样子补全——以前只读 raw 里已有的字段，
    // 有些字段（如 VLESS 的 flow、Reality 的 public_key）根本没地方改，
    // 而且 transport/tls 段只在 raw 里已有时才出现，没法给纯 TCP/无 TLS
    // 的节点新加上。以下各段按协议能力决定是否出现，不看 raw 里有没有。
    final isVless = type == "vless";
    final isVmess = type == "vmess";
    final isTrojan = type == "trojan";
    final isHy2 = type == "hysteria2";
    final isHy1 = type == "hysteria";
    final isTuic = type == "tuic";
    final isWireguard = type == "wireguard";
    // kav2：第 82 点：Anytls 与 Naive（aa 2026-12-11：一比一
    // 补全；创建菜单里原来没有这两个协议）。
    final isAnytls = type == "anytls";
    final isNaive = type == "naive";
    final isTsubasa = type == "tsubasa";
    final showUserPass = type == "socks" || type == "http" || isNaive;
    final showMethodPass = type == "shadowsocks" || type == "shadowsocksr";
    final showPasswordOnly =
        isTrojan || isHy2 || type == "shadowtls" || isAnytls || isTsubasa;
    final showAuth = isHy1;
    final showUuid = isVless || isVmess || isTuic;
    final showTuicPass = isTuic;
    // kav2：第 82 点：底层传输段按 v2rayN 补到六个协议——
    // SS/SOCKS/HTTP 的 transport 只是照 v2rayN 样子显示、只存不发
    // （sing-box 的这三个出站没有 transport 字段，buildOutbound
    // 里剥掉，见 singbox_config_builder.dart）。
    final hasTransportSection = isVless ||
        isVmess ||
        isTrojan ||
        type == "shadowsocks" ||
        type == "socks" ||
        type == "http";
    // kav2：第 82 点：TLS 段按 v2rayN 补到九个协议——HTTP 的
    // tls 是真字段（sing-box 的 http 出站有 tls）；Anytls 与
    // Naive 的 tls 也是真字段；SS/SOCKS 的 tls 只是显示、只存不
    // 发（buildOutbound 里剥掉）。Naive 的 tls 只认 server_name/
    // 证书/ECH，指纹/Alpn/跳过证书验证/Reality 在 TLS 段里另行
    // 隐藏（sing-box 实测：naive 写 insecure 直接报
    // "insecure is not supported on naive outbound"）。
    final hasTlsSection = isVless ||
        isVmess ||
        isTrojan ||
        isHy2 ||
        isTuic ||
        type == "http" ||
        isAnytls ||
        isNaive ||
        type == "shadowsocks" ||
        type == "socks";

    final remarkCtl = TextEditingController(text: server.tag);
    final addressCtl = TextEditingController(text: server.server);
    final portCtl = TextEditingController(
      text: server.serverport > 0 ? server.serverport.toString() : "",
    );
    final userCtl = TextEditingController(text: _s(raw, "username"));
    final passCtl = TextEditingController(text: _s(raw, "password"));
    // kav2 (aa 2026-12-28)：tsubasa 参数编辑框，值就是导入
    // 链接里那套，保存写回 raw 同名字段，不丢速度参数。
    final tsubasaObfsCtl = TextEditingController(text: _s(raw, "obfs"));
    final tsubasaLookCtl = TextEditingController(text: _s(raw, "look"));
    final tsubasaSniCtl = TextEditingController(text: _s(raw, "sni"));
    final tsubasaIpCtl = TextEditingController(text: _s(raw, "tun_addr"));
    final tsubasaTransportCtl = TextEditingController(
      text: _s(raw, "transport").isNotEmpty
          ? _s(raw, "transport")
          : _s(raw, "x-transport"),
    );
    final tsubasaFecCtl = TextEditingController(text: _s(raw, "fec"));
    final tsubasaCcCtl = TextEditingController(text: _s(raw, "cc"));
    final tsubasaStreamsCtl = TextEditingController(text: _s(raw, "streams"));
    final tsubasaHopCtl = TextEditingController(text: _s(raw, "hop"));
    final tsubasaPathsCtl = TextEditingController(text: _s(raw, "paths"));
    final tsubasaHelloCtl = TextEditingController(text: _s(raw, "hello"));
    final uuidCtl = TextEditingController(text: _s(raw, "uuid"));
    final authCtl = TextEditingController(
      text: _s(raw, "auth_str").isNotEmpty
          ? _s(raw, "auth_str")
          : _s(raw, "auth"),
    );
    final alterIdCtl = TextEditingController(
      // kav2：VMess 额外 ID 默认 0（aa 2026-12-08：v2rayN
      // 面板里额外 ID 默认就是 0，空着新建时不好认）。
      text: _s(raw, "alter_id").isEmpty ? "0" : _s(raw, "alter_id"),
    );
    final sniCtl = TextEditingController(text: _s(tls, "server_name"));
    final hostCtl = TextEditingController(text: _transportHost(transport));
    final pathCtl = TextEditingController(text: _s(transport, "path"));
    final serviceCtl =
        TextEditingController(text: _s(transport, "service_name"));
    final publicKeyCtl =
        TextEditingController(text: _s(reality, "public_key"));
    final shortIdCtl = TextEditingController(text: _s(reality, "short_id"));
    final obfsPassCtl =
        TextEditingController(text: _s(_asMap(raw["obfs"]), "password"));
    final upCtl = TextEditingController(text: _s(raw, "up_mbps"));
    final downCtl = TextEditingController(text: _s(raw, "down_mbps"));
    // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：ALPN、
    // KCP/XHTTP、VLESS 加密、HY 跳跃间隔、WireGuard。
    final alpnCtl = TextEditingController(
      text: _alpnText(tls),
    );
    final hopIntervalCtl =
        TextEditingController(text: _s(raw, "hop_interval"));
    final kcpSeedCtl = TextEditingController(
      text: _s(transport, "seed"),
    );
    // kav2：VMess Finalmask（aa 2026-12-08：v2rayN 面板里
    // 传输方式那块有这个框；sing-box 不认它，只存下来、编辑时照
    // 样显示，不影响代理）。
    final finalmaskCtl = TextEditingController(
      text: _s(raw, "finalmask"),
    );
    final xhttpExtraCtl = TextEditingController(
      text: _s(transport, "extra"),
    );
    final vlessEncryptionCtl = TextEditingController(
      text: _s(raw, "encryption"),
    );
    final wgPrivateKeyCtl =
        TextEditingController(text: _s(raw, "private_key"));
    final wgPeerPublicKeyCtl =
        TextEditingController(text: _s(raw, "peer_public_key"));
    final wgPresharedKeyCtl =
        TextEditingController(text: _s(raw, "pre_shared_key"));
    final wgLocalAddressCtl = TextEditingController(
      text: _wgLocalAddressText(raw),
    );
    final wgMtuCtl = TextEditingController(text: _s(raw, "mtu"));
    final wgReservedCtl = TextEditingController(
      text: _wgReservedText(raw),
    );
    final wgDnsCtl = TextEditingController(
      text: _wgDnsText(raw),
    );
    // kav2：第 82 点：HY2 跳跃端口范围（aa 2026-12-11：一比一
    // 补全；没有它端口跳跃开不起来，hop_interval 单独存在无意义）。
    // 编辑框里按 v2rayN 的样子写 "1000-2000,3000,4000"，保存时
    // 转成 sing-box 的冒号列表。
    final serverPortsCtl = TextEditingController(
      text: _serverPortsText(raw),
    );
    // kav2：第 82 点：HY2 的 Gecko 包大小（sing-box 1.14 新增；
    // 只在混淆类型选 gecko 时显示）。
    final obfsMap = _asMap(raw["obfs"]);
    final geckoMinCtl = TextEditingController(
      text: _s(obfsMap, "min_packet_size"),
    );
    final geckoMaxCtl = TextEditingController(
      text: _s(obfsMap, "max_packet_size"),
    );
    // kav2：第 82 点：HY2 的 Realm URL（sing-box 1.14 新增；
    // 填了 realm 就不用填地址端口，见下面的保存逻辑）。
    final realmCtl = TextEditingController(
      text: _realmUrlText(raw),
    );
    // kav2：第 82 点：HTTP 请求头（aa 2026-12-11：一比一补全；
    // v2rayN 里是 JSON 文本框，sing-box 的 http 出站有 headers 字段）。
    final headersCtl = TextEditingController(
      text: _headersText(raw),
    );
    // kav2：第 82 点：TLS 的 EchConfigList 与固定证书（只加
    // sing-box 认的这两项；VerifyPeerCertByName/SpiderX/
    // Mldsa65Verify 是 Xray 专属，不加）。
    final echCtl = TextEditingController(
      text: _echText(tls),
    );
    final certCtl = TextEditingController(
      text: _certText(tls),
    );
    // kav2：第 82 点：Naive 的不安全并发（aa 2026-12-11：
    // 一比一补全）。
    final naiveInsecureConcurrencyCtl = TextEditingController(
      text: _s(raw, "insecure_concurrency"),
    );

    // 下拉类状态。选项表以 sing-box 的 SingboxJson*Options.getAttributes() 为准。
    const flowOptions = ["", "xtls-rprx-vision"];
    const securityOptions = [
      "auto",
      "none",
      "zero",
      "aes-128-gcm",
      "chacha20-poly1305",
      "aes-128-ctr",
    ];
    const ssMethodOptions = [
      "2022-blake3-aes-128-gcm",
      "2022-blake3-aes-256-gcm",
      "2022-blake3-chacha20-poly1305",
      "none",
      "aes-128-gcm",
      "aes-192-gcm",
      "aes-256-gcm",
      "chacha20-ietf-poly1305",
      "xchacha20-ietf-poly1305",
      "aes-128-ctr",
      "aes-192-ctr",
      "aes-256-ctr",
      "aes-128-cfb",
      "aes-192-cfb",
      "aes-256-cfb",
      "rc4-md5",
      "chacha20-ietf",
      "xchacha20",
    ];
    const fingerprintOptions = [
      "",
      "chrome",
      "chrome_psk",
      "chrome_psk_shuffle",
      "chrome_padding_psk_shuffle",
      "chrome_pq",
      "chrome_pq_psk",
      "firefox",
      "edge",
      "safari",
      "360",
      "qq",
      "ios",
      "android",
      "random",
      "randomized",
    ];
    const congestionOptions = ["", "cubic", "new_reno", "bbr"];
    const udpRelayOptions = ["", "native", "quic"];
    // kav2：第 82 点：混淆类型加 gecko（sing-box 1.14 新增；
    // 选 gecko 时下面出现最小/最大包大小两个输入框）。
    const obfsTypeOptions = ["", "salamander", "gecko"];
    // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：传输协议
    // 加 xhttp；TCP/KCP 伪装类型、XHTTP 模式、VLESS 加密。
    // kav2：第 82 点：下拉里去掉 kcp——sing-box 没有 KCP
    // transport，选了的节点生成配置时核心直接拒绝（已用 sing-box
    // 1.14.0 实测）；旧节点 transport 是 kcp 时，buildOutbound
    // 里整个 transport 段去掉、当纯 TCP 用，编辑器打开时 network
    // 回落到 tcp、保存时 transport 一并清掉。
    const networks = [
      "tcp",
      "ws",
      "http",
      "grpc",
      "quic",
      "httpupgrade",
      "xhttp",
    ];
    const tcpHeaderTypeOptions = ["", "none", "http"];
    const kcpHeaderTypeOptions = [
      "",
      "none",
      "srtp",
      "utp",
      "wechat-video",
      "dtls",
      "wireguard",
    ];
    const xhttpModeOptions = [
      "",
      "auto",
      "stream-one",
      "stream-up",
      "packet-up",
    ];
    // kav2：第 82 点：gRPC 模式（v2rayN 的 grpc 段有这项；
    // gun 是默认，multi 是多路模式；只存不发，sing-box 的 grpc
    // transport 只有 service_name）。
    const grpcModeOptions = ["", "gun", "multi"];
    const vlessEncryptionOptions = ["", "none"];

    String inList(String v, List<String> options, String fallback) =>
        options.contains(v) ? v : fallback;
    String flow = inList(_s(raw, "flow"), flowOptions, "");
    String security = inList(_s(raw, "security"), securityOptions, "auto");
    String ssMethod = inList(_s(raw, "method"), ssMethodOptions, "aes-128-gcm");
    String fingerprint =
        inList(_s(utls, "fingerprint"), fingerprintOptions, "");
    String congestion =
        inList(_s(raw, "congestion_control"), congestionOptions, "");
    // kav2：第 82 点：Naive 的拥塞控制存在另一个字段
    // quic_congestion_control 里（sing-box 的 naive 出站字段），
    // 不跟 TUIC 的 congestion_control 共用一个变量。
    String naiveCongestion = inList(
      _s(raw, "quic_congestion_control"),
      congestionOptions,
      "",
    );
    String udpRelay = inList(_s(raw, "udp_relay_mode"), udpRelayOptions, "");
    String obfsType =
        inList(_s(_asMap(raw["obfs"]), "type"), obfsTypeOptions, "");
    String network = inList(_s(transport, "type"), networks, "tcp");
    // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）。
    String tcpHeaderType = inList(
      _s(_asMap(transport["header"]), "type"),
      tcpHeaderTypeOptions,
      "",
    );
    String kcpHeaderType = inList(
      _s(_asMap(transport["header"]), "type"),
      kcpHeaderTypeOptions,
      "",
    );
    String xhttpMode = inList(
      _s(transport, "mode"),
      xhttpModeOptions,
      "",
    );
    // kav2：第 82 点：gRPC 的模式与 Authority（v2rayN 的 grpc
    // 段有这两项；只存不发，见 transport 段末尾的 Finalmask 注释）。
    String grpcMode = inList(
      _s(transport, "mode"),
      grpcModeOptions,
      "",
    );
    final grpcAuthorityCtl = TextEditingController(
      text: _s(transport, "authority"),
    );
    String vlessEncryption = inList(
      _s(raw, "encryption"),
      vlessEncryptionOptions,
      "",
    );
    // SS 的 UDP over TCP（v2rayN 叫 UoT）：sing-box 里叫 uot。
    bool uot = raw["uot"] == true;
    // kav2：第 82 点：Naive 的 QUIC 开关与 UDP over TCP
    // （aa 2026-12-11：一比一补全；sing-box 的 naive 出站有
    // quic 与 udp_over_tcp 两个字段）。
    bool naiveQuic = raw["quic"] == true;
    bool naiveUot = raw["udp_over_tcp"] == true;
    // kav2：第 82 点：节点 Mux 改存 sing-box 认的 multiplex
    // （aa 2026-12-11：一比一补全；之前存 raw["mux"]，sing-box
    // 1.14 严格校验报 unknown field "mux"、整个配置失效——已
    // 用 sing-box 1.14.0 实测）。读的时候先认 multiplex，再兼
    // 容旧的 mux（老节点升级后第一次打开还能读到开关状态）。
    bool mux = _asMap(raw["multiplex"])["enabled"] == true ||
        _asMap(raw["mux"])["enabled"] == true;
    // TLS 安全类型：none=不启用，tls=普通 TLS，reality=Reality。
    String tlsMode;
    if (tls["enabled"] != true) {
      tlsMode = "none";
    } else if (reality["enabled"] == true) {
      tlsMode = "reality";
    } else {
      tlsMode = "tls";
    }
    bool tlsInsecure = tls["insecure"] == true;
    // kav2: Xray 内核切换第一期（Windows，aa 2026-12-17）。
    // Core 类型下拉对照 v2rayN；Xray 不支持的协议锁定 sing_box。
    // kav2: Xray core is Windows-only for now; on Android lock
    // to sing_box with a visible note instead of silently running
    // sing-box while the dropdown says Xray.
    final xraySupported =
        XrayConfigBuilder.supportsType(type) && Platform.isWindows;
    // kav2 (aa 2026-12-28)：tsubasa 隧道由 yamabiko 核心跑，
    // 不是 sing_box 更不能选 Xray，编辑页如实显示 tsubasa。
    String coreType = isTsubasa
        ? "tsubasa"
        : xraySupported
            ? XrayConfigBuilder.coreTypeOf(raw)
            : XrayConfigBuilder.kCoreSingBox;
    String? error;

    // kav2：编辑窗按 v2rayN 的样子居中显示（aa 2026-12-08：原
    // 来贴着被点的行弹，行在下面时窗被压得很矮、内容要滚着看；改成
    // 居中窗口，加长到屏高的 88%，一次展现全部编辑内容）。
    // kav2：第 77 点：加长到屏高的 96%（aa 2026-12-11：创建
    // 节点面板加长、显示出全部内容，不要老是滑动鼠标查看下面的内
    // 容）。88% 时 VMess 整面板（服务器 7 行 + 传输 3 行 + TLS 5
    // 行 + 按钮）仍比窗高，底部要滚着看；96% 是能留在屏内的上限，
    // 上下各留约 2% 边，再高就贴到屏边了。内容比窗矮时窗照样按内
    // 容收窄，不会硬撑满 96%。
    // 宽 640（屏窄时留 16px 边）。
    final screenSize = MediaQuery.of(context).size;
    const dialogWidth = 640.0;
    final width = dialogWidth < screenSize.width - 16
        ? dialogWidth
        : screenSize.width - 16;
    final dialogMaxHeight = screenSize.height * 0.96;

    final saved = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      barrierLabel: "编辑节点",
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Center(
          child: SizedBox(
            width: width,
            child: Material(
                color: DialogTheme.of(dialogContext).backgroundColor ??
                    Theme.of(dialogContext).colorScheme.surface,
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
                ),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: dialogMaxHeight),
                  child: StatefulBuilder(
                    builder: (dialogContext, setDialogState) {
                      // kav2：第 76 点：节点编辑面板按 v2rayN 的样子排
                      // （aa 2026-12-11：不要胶囊长框，左边是名称、右边是
                      // 填入项/选择项）。每行左边固定宽放名称、右边是输入
                      // 框/下拉框/开关；输入框只留底线、不要浮动标签。
                      // 名称列宽 170（对话框宽 640、内容宽 600，名称约占
                      // 三成；长名称自动换行、与输入框上下居中对齐）。
                      Widget fieldRow(String label, Widget child) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 170,
                                child: Text(label),
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: child),
                            ],
                          ),
                        );
                      }

                      Widget field(
                        String label,
                        TextEditingController ctl, {
                        TextInputType? keyboardType,
                        bool obscure = false,
                      }) {
                        return fieldRow(
                          label,
                          TextField(
                            controller: ctl,
                            keyboardType: keyboardType,
                            obscureText: obscure,
                            decoration: const InputDecoration(
                              border: UnderlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        );
                      }

                      // kav2：第 82 点：多行输入框（HTTP 请求头是
                      // JSON 文本、固定证书是 PEM 全文，都要多行才好填）。
                      Widget fieldArea(
                        String label,
                        TextEditingController ctl, {
                        int maxLines = 4,
                      }) {
                        return fieldRow(
                          label,
                          TextField(
                            controller: ctl,
                            maxLines: maxLines,
                            decoration: const InputDecoration(
                              border: UnderlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        );
                      }

                      // kav2：数字微调框（aa 2026-12-08：端口框里加
                      // 上下箭头微调数值）。上箭头 +1、下箭头 -1，夹在
                      // min~max 之间；点箭头直接改 controller 的文字，
                      // 保存时照常从 controller 读数，不用额外刷新。
                      Widget numberField(
                        String label,
                        TextEditingController ctl, {
                        int min = 1,
                        int max = 65535,
                      }) {
                        void step(int delta) {
                          final current =
                              int.tryParse(ctl.text.trim()) ?? min;
                          final next = (current + delta).clamp(min, max);
                          ctl.text = next.toString();
                          ctl.selection = TextSelection.collapsed(
                            offset: ctl.text.length,
                          );
                        }

                        return fieldRow(
                          label,
                          TextField(
                            controller: ctl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              border: const UnderlineInputBorder(),
                              isDense: true,
                              suffixIcon: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  InkWell(
                                    onTap: () => step(1),
                                    child: const Icon(
                                      Icons.keyboard_arrow_up,
                                      size: 16,
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => step(-1),
                                    child: const Icon(
                                      Icons.keyboard_arrow_down,
                                      size: 16,
                                    ),
                                  ),
                                ],
                              ),
                              suffixIconConstraints: const BoxConstraints(
                                minWidth: 24,
                                minHeight: 32,
                              ),
                            ),
                          ),
                        );
                      }

                      Widget dropdown(
                        String label,
                        String value,
                        List<String> options,
                        ValueChanged<String> onChanged, {
                        Map<String, String>? labels,
                      }) {
                        return fieldRow(
                          label,
                          DropdownButtonFormField<String>(
                            initialValue: options.contains(value)
                                ? value
                                : options.first,
                            decoration: const InputDecoration(
                              border: UnderlineInputBorder(),
                              isDense: true,
                            ),
                            items: options
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e,
                                    child: Text(
                                      labels?[e] ?? (e.isEmpty ? "无" : e),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                onChanged(v);
                              }
                            },
                          ),
                        );
                      }

                      // kav2：第 76 点：开关行也走左右两栏（名称在左、
                      // 开关在右），不用 SwitchListTile 的通栏样式。
                      Widget switchRow(
                        String label,
                        bool value,
                        ValueChanged<bool> onChanged,
                      ) {
                        return fieldRow(
                          label,
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SquareSwitch(
                              value: value,
                              onChanged: onChanged,
                            ),
                          ),
                        );
                      }

                      return Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "编辑节点（${server.getShowType()}）",
                              style: Theme.of(dialogContext)
                                  .textTheme
                                  .titleLarge,
                            ),
                            const SizedBox(height: 16),
                            Flexible(
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                    const Text(
                      "服务器",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    field("别名(remarks)", remarkCtl),
                    field("地址(address)", addressCtl),
                    numberField("端口(port)", portCtl),
                    dropdown(
                      "Core类型",
                      coreType,
                      isTsubasa
                          ? const ["tsubasa"]
                          : xraySupported
                              ? const [
                                  XrayConfigBuilder.kCoreSingBox,
                                  XrayConfigBuilder.kCoreXray,
                                ]
                              : const [XrayConfigBuilder.kCoreSingBox],
                      (v) => setDialogState(() => coreType = v),
                      labels: const {
                        XrayConfigBuilder.kCoreSingBox: "sing_box",
                        XrayConfigBuilder.kCoreXray: "Xray",
                        "tsubasa": "tsubasa（yamabiko 核心）",
                      },
                    ),
                    if (isTsubasa)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text(
                          "隧道由 yamabiko 核心运行，sing-box 只负责分流，不能选 Xray",
                          style: TextStyle(color: Colors.orange),
                        ),
                      ),
                    if (!Platform.isWindows &&
                        XrayConfigBuilder.supportsType(type))
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text(
                          "Xray 内核第一期只支持 Windows，安卓已锁定 sing_box",
                          style: TextStyle(color: Colors.orange),
                        ),
                      ),
                    // kav2：VMess 的用户 ID 带“生成”按钮、字段顺序
                    // 按 v2rayN 来（aa 2026-12-08：一比一复制 v2 的
                    // VMess 面板），所以 VMess 不走这里的通用用户 ID 框，
                    // 在下面 isVmess 那块单独排；VLESS 第 81 点也单独
                    // 排（带生成按钮）；TUIC 仍走这里。
                    if (showUuid && !isVmess && !isVless)
                      field("用户ID(uuid)", uuidCtl),
                    if (isVless) ...[
                      // kav2：第 81 点：VLESS 的用户 ID 也带“生成”
                      // 按钮（aa 2026-12-11：v2 的 VLESS 面板里用户 ID
                      // 后面有个生成按钮）。跟 VMess 那行一样：左边名
                      // 称、右边输入框 + 绿色“生成”按钮，点一下随机生
                      // 成一个 UUID 填进去。
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 170,
                              child: Text("用户 ID (id)"),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: uuidCtl,
                                decoration: const InputDecoration(
                                  border: UnderlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    const Color(0xFF4CAF50),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () {
                                uuidCtl.text = const Uuid().v4();
                                uuidCtl.selection =
                                    TextSelection.collapsed(
                                  offset: uuidCtl.text.length,
                                );
                              },
                              child: const Text("生成"),
                            ),
                          ],
                        ),
                      ),
                      dropdown(
                        "流控(flow)",
                        flow,
                        flowOptions,
                        (v) => setDialogState(() => flow = v),
                        labels: const {"": "无"},
                      ),
                      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：
                      // VLESS 加密（v2rayN 叫 VlessEncryption，一般是 none）。
                      dropdown(
                        "加密(encryption)",
                        vlessEncryption,
                        vlessEncryptionOptions,
                        (v) => setDialogState(() => vlessEncryption = v),
                        labels: const {"": "无"},
                      ),
                      // kav2：第 81 点：VLESS 也加“开启 Mux 多路
                      // 复用”开关（aa 2026-12-11：v2 的 VLESS 面板里
                      // 有这个开关；sing-box 出站认 mux.enabled）。
                      switchRow(
                        "开启 Mux 多路复用",
                        mux,
                        (v) => setDialogState(() => mux = v),
                      ),
                    ],
                    if (isVmess) ...[
                      // kav2：VMess 面板按 v2rayN 一比一排
                      // （aa 2026-12-08）：用户 ID 带绿色“生成”按钮
                      // （点一下随机生成一个 UUID 填进去）→ 额外 ID →
                      // 加密方式 → 开启 Mux 多路复用。
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 170,
                              child: Text("用户 ID (id)"),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: uuidCtl,
                                decoration: const InputDecoration(
                                  border: UnderlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    const Color(0xFF4CAF50),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () {
                                uuidCtl.text = const Uuid().v4();
                                uuidCtl.selection =
                                    TextSelection.collapsed(
                                  offset: uuidCtl.text.length,
                                );
                              },
                              child: const Text("生成"),
                            ),
                          ],
                        ),
                      ),
                      field(
                        "额外 ID (alterId)",
                        alterIdCtl,
                        keyboardType: TextInputType.number,
                      ),
                      dropdown(
                        "加密方式(security)",
                        security,
                        securityOptions,
                        (v) => setDialogState(() => security = v),
                      ),
                      switchRow(
                        "开启 Mux 多路复用",
                        mux,
                        (v) => setDialogState(() => mux = v),
                      ),
                    ],
                    if (showUserPass) ...[
                      field("用户名", userCtl),
                      field("密码", passCtl, obscure: true),
                    ],
                    // kav2：第 82 点：HTTP 请求头（aa 2026-12-11：
                    // 一比一补全；v2rayN 里是 JSON 文本框，sing-box
                    // 的 http 出站有 headers 字段，值是字符串或字符
                    // 串列表，如 {"User-Agent": ["Mozilla/5.0"]}）。
                    if (type == "http")
                      fieldArea(
                        "HTTP 请求头(headers，JSON 对象)",
                        headersCtl,
                      ),
                    // kav2：第 82 点：Naive（aa 2026-12-11：一比
                    // 一补全；用户名/密码走上面 showUserPass 那两行，
                    // 这里只排 Naive 专属的四项，顺序按 v2rayN 来）。
                    if (isNaive) ...[
                      switchRow(
                        "QUIC",
                        naiveQuic,
                        (v) => setDialogState(() => naiveQuic = v),
                      ),
                      dropdown(
                        "拥塞控制算法(congestion_control)",
                        naiveCongestion,
                        congestionOptions,
                        (v) => setDialogState(() => naiveCongestion = v),
                        labels: const {"": "默认"},
                      ),
                      field(
                        "不安全并发(insecure_concurrency)",
                        naiveInsecureConcurrencyCtl,
                        keyboardType: TextInputType.number,
                      ),
                      switchRow(
                        "UDP over TCP (uot)",
                        naiveUot,
                        (v) => setDialogState(() => naiveUot = v),
                      ),
                    ],
                    if (showMethodPass) ...[
                      dropdown(
                        "加密方法(method)",
                        ssMethod,
                        ssMethodOptions,
                        (v) => setDialogState(() => ssMethod = v),
                      ),
                      field("密码", passCtl, obscure: true),
                      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：
                      // SS 的 UDP over TCP（v2rayN 叫 UoT）。
                      switchRow(
                        "UDP over TCP (uot)",
                        uot,
                        (v) => setDialogState(() => uot = v),
                      ),
                      // kav2：第 82 点：SS 也加“开启 Mux 多路复用”
                      // 开关（aa 2026-12-11：一比一补全；sing-box
                      // 的 shadowsocks 出站认 multiplex，走 A 批修
                      // 好的 multiplex 路径）。
                      switchRow(
                        "开启 Mux 多路复用",
                        mux,
                        (v) => setDialogState(() => mux = v),
                      ),
                    ],
                    if (showPasswordOnly)
                      field("密码", passCtl, obscure: true),
                    if (isTsubasa) ...[
                      field("混淆(obfs，如 tls)", tsubasaObfsCtl),
                      field("伪装(look，如 quic)", tsubasaLookCtl),
                      field("伪装域名(sni)", tsubasaSniCtl),
                      field("隧道内层地址(ip)", tsubasaIpCtl),
                      field("传输(x-transport)", tsubasaTransportCtl),
                      field("FEC(fec，1开0关)", tsubasaFecCtl),
                      field("拥塞控制(cc)", tsubasaCcCtl),
                      field("Streams(streams，1开0关)", tsubasaStreamsCtl),
                      field("端口跳跃(hop，如 10m)", tsubasaHopCtl),
                      field("多通道(paths)", tsubasaPathsCtl),
                      field("Hello(hello)", tsubasaHelloCtl),
                    ],
                    // kav2：第 82 点：Trojan 也加“开启 Mux 多路
                    // 复用”开关（aa 2026-12-11：一比一补全；v2rayN
                    // 的 Trojan 面板没有 flow，别补流控）。
                    if (isTrojan)
                      switchRow(
                        "开启 Mux 多路复用",
                        mux,
                        (v) => setDialogState(() => mux = v),
                      ),
                    if (showAuth) field("密码(auth)", authCtl, obscure: true),
                    if (showTuicPass) field("密码", passCtl, obscure: true),
                    if (isHy2) ...[
                      dropdown(
                        "混淆类型(obfs)",
                        obfsType,
                        obfsTypeOptions,
                        (v) => setDialogState(() => obfsType = v),
                        labels: const {"": "无"},
                      ),
                      field(
                        "混淆密码(obfs password)",
                        obfsPassCtl,
                        obscure: true,
                      ),
                      // kav2：第 82 点：Gecko 包大小（sing-box
                      // 1.14 新增；只在混淆类型选 gecko 时显示）。
                      if (obfsType == "gecko") ...[
                        field(
                          "Gecko 最小包大小(min_packet_size)",
                          geckoMinCtl,
                          keyboardType: TextInputType.number,
                        ),
                        field(
                          "Gecko 最大包大小(max_packet_size)",
                          geckoMaxCtl,
                          keyboardType: TextInputType.number,
                        ),
                      ],
                      // kav2：第 82 点：跳跃端口范围（aa 2026-12-11：
                      // 一比一补全；没有它端口跳跃开不起来。格式如
                      // 1000-2000,3000,4000，保存时转成 sing-box 的
                      // 冒号列表；格式不对保存时提示）。
                      field(
                        "跳跃端口范围(server_ports)",
                        serverPortsCtl,
                      ),
                      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：
                      // HY2 跳跃间隔（hop_interval，如 30s）。
                      field("跳跃间隔(hop_interval)", hopIntervalCtl),
                      field(
                        "上传带宽(up_mbps)",
                        upCtl,
                        keyboardType: TextInputType.number,
                      ),
                      field(
                        "下载带宽(down_mbps)",
                        downCtl,
                        keyboardType: TextInputType.number,
                      ),
                      // kav2：第 82 点：Realm URL（sing-box 1.14
                      // 新增；格式如 realm://token@host/realm_id，
                      // 填了 realm 就不用填地址端口，见保存逻辑）。
                      field("Realm URL(realm)", realmCtl),
                      // kav2：第 82 点：Finalmask（v2rayN 的 HY2
                      // 面板里有；只存不发，sing-box 不认它）。
                      field("Finalmask", finalmaskCtl),
                    ],
                    // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：
                    // HY1 之前只有密码没有带宽和跳跃间隔，补上。
                    if (isHy1) ...[
                      field(
                        "上传带宽(up_mbps)",
                        upCtl,
                        keyboardType: TextInputType.number,
                      ),
                      field(
                        "下载带宽(down_mbps)",
                        downCtl,
                        keyboardType: TextInputType.number,
                      ),
                      field("跳跃间隔(hop_interval)", hopIntervalCtl),
                    ],
                    if (isTuic) ...[
                      dropdown(
                        "拥塞控制(congestion_control)",
                        congestion,
                        congestionOptions,
                        (v) => setDialogState(() => congestion = v),
                        labels: const {"": "默认"},
                      ),
                      dropdown(
                        "UDP转发模式(udp_relay_mode)",
                        udpRelay,
                        udpRelayOptions,
                        (v) => setDialogState(() => udpRelay = v),
                        labels: const {"": "默认"},
                      ),
                    ],
                    // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：
                    // WireGuard 之前整个协议没有编辑字段，只能改别名地址
                    // 端口；补上私钥、对端公钥、预共享密钥、本地地址、
                    // MTU、reserved、DNS。
                    if (isWireguard) ...[
                      field(
                        "私钥(private_key)",
                        wgPrivateKeyCtl,
                        obscure: true,
                      ),
                      field("对端公钥(peer_public_key)", wgPeerPublicKeyCtl),
                      field(
                        "预共享密钥(pre_shared_key)",
                        wgPresharedKeyCtl,
                        obscure: true,
                      ),
                      field(
                        "本地地址(local_address，多个用逗号隔开)",
                        wgLocalAddressCtl,
                      ),
                      field(
                        "MTU",
                        wgMtuCtl,
                        keyboardType: TextInputType.number,
                      ),
                      field(
                        "Reserved（多个用逗号隔开）",
                        wgReservedCtl,
                      ),
                      field(
                        "DNS（多个用逗号隔开）",
                        wgDnsCtl,
                      ),
                      // kav2：第 82 点：Finalmask（v2rayN 的 WG
                      // 面板里有；只存不发，sing-box 不认它）。
                      field("Finalmask", finalmaskCtl),
                    ],
                    if (hasTransportSection) ...[
                      const Divider(),
                      const Text(
                        "底层传输方式(transport)",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      dropdown(
                        "传输协议(network)",
                        network,
                        networks,
                        (v) => setDialogState(() => network = v),
                      ),
                      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：
                      // TCP 伪装类型（v2rayN 叫 RawHeaderType）。
                      if (network == "tcp") ...[
                        dropdown(
                          "伪装类型(type)",
                          tcpHeaderType,
                          tcpHeaderTypeOptions,
                          (v) => setDialogState(() => tcpHeaderType = v),
                          labels: const {"": "无"},
                        ),
                        // kav2：第 82 点：TCP + http 伪装时的伪装
                        // 域名与路径（v2rayN 选 raw + http 伪装类型后
                        // 出现这两个框；只存不发，sing-box 的 tcp
                        // transport 没有这两个字段，buildOutbound 里剥掉）。
                        if (tcpHeaderType == "http") ...[
                          field("伪装域名(host)", hostCtl),
                          field("路径(path)", pathCtl),
                        ],
                      ],
                      // kav2：KCP 伪装类型 + 种子。
                      if (network == "kcp") ...[
                        dropdown(
                          "伪装类型(type)",
                          kcpHeaderType,
                          kcpHeaderTypeOptions,
                          (v) => setDialogState(() => kcpHeaderType = v),
                          labels: const {"": "无"},
                        ),
                        field("种子(seed)", kcpSeedCtl),
                      ],
                      if (network == "ws" ||
                          network == "http" ||
                          network == "httpupgrade") ...[
                        field("伪装域名(host)", hostCtl),
                        field("路径(path)", pathCtl),
                      ],
                      if (network == "grpc") ...[
                        field("服务名(service_name)", serviceCtl),
                        // kav2：第 82 点：gRPC 的模式与 Authority
                        // （v2rayN 的 grpc 段有这两项；只存不发，
                        // sing-box 的 grpc transport 只有 service_name，
                        // buildOutbound 里剥掉）。
                        dropdown(
                          "模式(mode)",
                          grpcMode,
                          grpcModeOptions,
                          (v) => setDialogState(() => grpcMode = v),
                          labels: const {"": "无"},
                        ),
                        field("Authority", grpcAuthorityCtl),
                      ],
                      // kav2：XHTTP 模式 + 额外配置。
                      if (network == "xhttp") ...[
                        field("伪装域名(host)", hostCtl),
                        field("路径(path)", pathCtl),
                        dropdown(
                          "模式(mode)",
                          xhttpMode,
                          xhttpModeOptions,
                          (v) => setDialogState(() => xhttpMode = v),
                          labels: const {"": "默认"},
                        ),
                        field("额外配置(extra)", xhttpExtraCtl),
                      ],
                      // kav2：第 82 点：Finalmask 独立一栏、跟
                      // network 无关（v2rayN 里 VMess/VLESS/SS/
                      // SOCKS/HTTP/Trojan 六个协议都有；只存不发，
                      // sing-box 不认它，buildOutbound 里剥掉）。
                      // 之前 VMess 的 Finalmask 只在 tcp 时显示、
                      // VLESS 的在传输区末尾，这里统一到传输区末尾，
                      // 六个协议都有（传输段本身就是这六个协议）。
                      field("Finalmask", finalmaskCtl),
                    ],
                    if (hasTlsSection) ...[
                      const Divider(),
                      const Text(
                        "传输层安全(TLS)",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      dropdown(
                        "安全类型(security)",
                        tlsMode,
                        // kav2：第 82 点：Naive 的 tls 只认
                        // server_name/证书/ECH，没有 Reality 选项
                        // （sing-box 的 naive 出站 tls 不支持 reality）。
                        isNaive
                            ? const ["none", "tls"]
                            : const ["none", "tls", "reality"],
                        (v) => setDialogState(() => tlsMode = v),
                        labels: const {
                          "none": "不启用",
                          "tls": "TLS",
                          "reality": "Reality",
                        },
                      ),
                      if (tlsMode != "none") ...[
                        field("SNI(server_name)", sniCtl),
                        // kav2：第 82 点：Naive 藏起指纹、Alpn
                        // 与跳过证书验证（sing-box 的 naive 出站 tls
                        // 只认 server_name/证书/ECH，写 insecure 直
                        // 接报 "insecure is not supported on naive
                        // outbound"，已用 sing-box 1.14.0 实测）。
                        if (!isNaive) ...[
                          dropdown(
                            "Fingerprint",
                            fingerprint,
                            fingerprintOptions,
                            (v) => setDialogState(() => fingerprint = v),
                            labels: const {"": "无"},
                          ),
                          // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：
                          // ALPN（截图里 v2rayN 就有，Karing 之前没有；多个
                          // 用逗号隔开，如 h2,http/1.1）。
                          field("Alpn（多个用逗号隔开）", alpnCtl),
                          switchRow(
                            "允许不安全的证书(insecure)",
                            tlsInsecure,
                            (v) => setDialogState(() => tlsInsecure = v),
                          ),
                        ],
                        // kav2：第 82 点：EchConfigList 与固定证
                        // 书（aa 2026-12-11：一比一补全；只加 sing-box
                        // 认的这两项。ECH 是逗号分隔的配置列表；固定
                        // 证书是 PEM 全文。TLS 模式下显示，Reality
                        // 模式下不显示；Naive 的 tls 也认这两项）。
                        if (tlsMode == "tls") ...[
                          field("EchConfigList（多个用逗号隔开）", echCtl),
                          fieldArea(
                            "固定证书(certificate，PEM 全文)",
                            certCtl,
                          ),
                        ],
                        if (tlsMode == "reality") ...[
                          field("PublicKey", publicKeyCtl),
                          field("ShortId", shortIdCtl),
                        ],
                      ],
                    ],
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              // kav2：确定/取消都做成绿色、居中排
                              // （aa 2026-12-08：一比一复制 v2 的面板，
                              // v2 底部两个按钮都是绿的、居中）。
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        const Color(0xFF4CAF50),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () {
                                    final remark = remarkCtl.text.trim();
                                    final address = addressCtl.text.trim();
                                    final port =
                                        int.tryParse(portCtl.text.trim());
                                    // kav2：第 82 点：HY2 填了 Realm
                                    // URL 就不用填地址端口（sing-box 里
                                    // realm 与 server/server_port/
                                    // server_ports 互斥，填了 realm 地址
                                    // 端口留空；见下面的保存逻辑）。
                                    final useRealm = isHy2 &&
                                        realmCtl.text.trim().isNotEmpty;
                                    if (remark.isEmpty) {
                                      setDialogState(() => error = "别名不能为空");
                                      return;
                                    }
                                    // kav2 (aa 2026-12-28 全面排查)：
                                    // 改名撞同组已有名字会让删除/测延迟/
                                    // 多选按 tag 串到另一个节点，拦下。
                                    final sameGroup =
                                        ServerManager.getByGroupId(
                                            server.groupid);
                                    if (remark != server.tag &&
                                        sameGroup != null &&
                                        sameGroup.servers.any(
                                            (e) => e.tag == remark)) {
                                      setDialogState(
                                          () => error = "同组已有同名节点，请换个别名");
                                      return;
                                    }
                                    if (isTsubasa &&
                                        passCtl.text.isEmpty) {
                                      setDialogState(
                                          () => error = "tsubasa 密码不能为空");
                                      return;
                                    }
                                    if (address.isEmpty && !useRealm) {
                                      setDialogState(() => error = "地址不能为空");
                                      return;
                                    }
                                    if (!useRealm &&
                                        (port == null ||
                                            port < 1 ||
                                            port > 65535)) {
                                      setDialogState(
                                        () => error = "端口必须是 1~65535 的数字",
                                      );
                                      return;
                                    }
                                    if (isHy2 &&
                                        serverPortsCtl.text.trim().isNotEmpty &&
                                        _parseServerPorts(
                                                serverPortsCtl.text.trim()) ==
                                            null) {
                                      setDialogState(
                                        () => error =
                                            "跳跃端口范围格式不对，如 1000-2000,3000,4000",
                                      );
                                      return;
                                    }
                                    if (isHy2 &&
                                        realmCtl.text.trim().isNotEmpty &&
                                        _parseRealmUrl(
                                                realmCtl.text.trim()) ==
                                            null) {
                                      setDialogState(
                                        () => error =
                                            "Realm URL 格式不对，如 realm://token@host/realm_id",
                                      );
                                      return;
                                    }
                                    if (type == "http" &&
                                        headersCtl.text.trim().isNotEmpty) {
                                      try {
                                        final decoded = jsonDecode(
                                            headersCtl.text.trim());
                                        if (decoded is! Map) {
                                          throw const FormatException(
                                              "not a JSON object");
                                        }
                                      } catch (_) {
                                        setDialogState(
                                          () => error =
                                              "HTTP 请求头必须是 JSON 对象，如 {\"User-Agent\": [\"Mozilla/5.0\"]}",
                                        );
                                        return;
                                      }
                                    }
                                    if (showUuid &&
                                        uuidCtl.text.trim().isEmpty) {
                                      setDialogState(
                                        () => error = "用户ID(UUID)不能为空",
                                      );
                                      return;
                                    }
                                    if (hasTlsSection &&
                                        tlsMode == "reality" &&
                                        publicKeyCtl.text.trim().isEmpty) {
                                      setDialogState(
                                        () => error = "Reality 需要填写 PublicKey",
                                      );
                                      return;
                                    }
                                    Navigator.of(dialogContext).pop(true);
                                  },
                                  child: const Text("确定"),
                                ),
                                const SizedBox(width: 16),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        const Color(0xFF4CAF50),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () =>
                                      Navigator.of(dialogContext).pop(false),
                                  child: const Text("取消"),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
        );
      },
    );

    // 先把输入抄到局部变量再释放控制器，取消时不改任何东西。
    final remark = remarkCtl.text.trim();
    final address = addressCtl.text.trim();
    final portText = portCtl.text.trim();
    final username = userCtl.text;
    final password = passCtl.text;
    final tsubasaParams = <String, String>{
      "obfs": tsubasaObfsCtl.text.trim(),
      "look": tsubasaLookCtl.text.trim(),
      "sni": tsubasaSniCtl.text.trim(),
      "tun_addr": tsubasaIpCtl.text.trim(),
      "transport": tsubasaTransportCtl.text.trim(),
      "fec": tsubasaFecCtl.text.trim(),
      "cc": tsubasaCcCtl.text.trim(),
      "streams": tsubasaStreamsCtl.text.trim(),
      "hop": tsubasaHopCtl.text.trim(),
      "paths": tsubasaPathsCtl.text.trim(),
      "hello": tsubasaHelloCtl.text.trim(),
    };
    final uuid = uuidCtl.text.trim();
    final auth = authCtl.text;
    final alterId = int.tryParse(alterIdCtl.text.trim());
    final sni = sniCtl.text.trim();
    final host = hostCtl.text.trim();
    final path = pathCtl.text;
    final serviceName = serviceCtl.text.trim();
    final publicKey = publicKeyCtl.text.trim();
    final shortId = shortIdCtl.text.trim();
    final obfsPassword = obfsPassCtl.text;
    final upMbps = int.tryParse(upCtl.text.trim());
    final downMbps = int.tryParse(downCtl.text.trim());
    // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：读新字段的值。
    final alpn = alpnCtl.text
        .split(",")
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final hopInterval = hopIntervalCtl.text.trim();
    final kcpSeed = kcpSeedCtl.text.trim();
    final xhttpExtra = xhttpExtraCtl.text.trim();
    final wgPrivateKey = wgPrivateKeyCtl.text.trim();
    final wgPeerPublicKey = wgPeerPublicKeyCtl.text.trim();
    final wgPresharedKey = wgPresharedKeyCtl.text.trim();
    final wgLocalAddress = wgLocalAddressCtl.text
        .split(",")
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final wgMtu = int.tryParse(wgMtuCtl.text.trim());
    final wgReserved = wgReservedCtl.text
        .split(",")
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .toList();
    final wgDns = wgDnsCtl.text
        .split(",")
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    // kav2：第 82 点：读新字段的值。
    final serverPorts = _parseServerPorts(serverPortsCtl.text.trim()) ?? [];
    final geckoMin = int.tryParse(geckoMinCtl.text.trim());
    final geckoMax = int.tryParse(geckoMaxCtl.text.trim());
    final realmText = realmCtl.text.trim();
    final realmObj =
        realmText.isEmpty ? null : _parseRealmUrl(realmText);
    final echList = echCtl.text
        .split(",")
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final certText = certCtl.text.trim();
    final naiveInsecureConcurrency =
        int.tryParse(naiveInsecureConcurrencyCtl.text.trim());
    final grpcAuthority = grpcAuthorityCtl.text.trim();
    for (final ctl in [
      remarkCtl,
      addressCtl,
      portCtl,
      userCtl,
      passCtl,
      uuidCtl,
      authCtl,
      alterIdCtl,
      sniCtl,
      hostCtl,
      pathCtl,
      serviceCtl,
      publicKeyCtl,
      shortIdCtl,
      obfsPassCtl,
      upCtl,
      downCtl,
      alpnCtl,
      hopIntervalCtl,
      kcpSeedCtl,
      finalmaskCtl,
      xhttpExtraCtl,
      vlessEncryptionCtl,
      wgPrivateKeyCtl,
      wgPeerPublicKeyCtl,
      wgPresharedKeyCtl,
      wgLocalAddressCtl,
      wgMtuCtl,
      wgReservedCtl,
      wgDnsCtl,
      serverPortsCtl,
      geckoMinCtl,
      geckoMaxCtl,
      realmCtl,
      headersCtl,
      echCtl,
      certCtl,
      naiveInsecureConcurrencyCtl,
      grpcAuthorityCtl,
      tsubasaObfsCtl,
      tsubasaLookCtl,
      tsubasaSniCtl,
      tsubasaIpCtl,
      tsubasaTransportCtl,
      tsubasaFecCtl,
      tsubasaCcCtl,
      tsubasaStreamsCtl,
      tsubasaHopCtl,
      tsubasaPathsCtl,
      tsubasaHelloCtl,
    ]) {
      ctl.dispose();
    }
    if (saved != true || !mounted) {
      return false;
    }

    final port = int.tryParse(portText) ?? 0;
    server.tag = remark;
    server.server = address;
    server.serverport = port;
    raw["tag"] = remark;
    raw["server"] = address;
    raw["server_port"] = port;
    if (coreType == XrayConfigBuilder.kCoreXray && xraySupported) {
      raw["core_type"] = XrayConfigBuilder.kCoreXray;
    } else {
      raw.remove("core_type");
    }
    if (showUserPass) {
      raw["username"] = username;
      raw["password"] = password;
    }
    if (showMethodPass) {
      raw["method"] = ssMethod;
      raw["password"] = password;
    }
    if (showPasswordOnly || showTuicPass) {
      raw["password"] = password;
    }
    if (isTsubasa) {
      tsubasaParams.forEach((key, value) {
        raw[key] = value;
      });
      raw.remove("x-transport");
    }
    if (showAuth) {
      raw["auth_str"] = auth;
    }
    if (showUuid) {
      raw["uuid"] = uuid;
    }
    if (isVless) {
      if (flow.isEmpty) {
        raw.remove("flow");
      } else {
        raw["flow"] = flow;
      }
      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：VLESS 加密。
      if (vlessEncryption.isEmpty) {
        raw.remove("encryption");
      } else {
        raw["encryption"] = vlessEncryption;
      }
    }
    if (isVmess) {
      raw["security"] = security;
      if (alterId == null) {
        raw.remove("alter_id");
      } else {
        raw["alter_id"] = alterId;
      }
    }
    // kav2：第 81 点：Mux 与 Finalmask 的保存从只认 VMess 改
    // 成 VMess 与 VLESS 都存（aa 2026-12-11：v2 的 VLESS 面板里
    // 也有这两项）。
    // kav2：第 82 点：Mux 改存 multiplex（sing-box 出站认的
    // 字段名，之前存的 mux 会让 sing-box 1.14 校验失败）；旧的
    // mux 键顺手删掉，buildOutbound 里也有安全网。Finalmask 只存
    // 下来、编辑时照样显示，sing-box 不认它，buildOutbound 里剥掉。
    // Mux 开关扩到 SS 与 Trojan（aa 2026-12-11：一比一补全）；
    // Finalmask 扩到 v2rayN 里有的全部八个协议（TUIC/Anytls/
    // Naive 没有，不存）。
    final hasMuxSwitch = isVmess ||
        isVless ||
        isTrojan ||
        type == "shadowsocks";
    if (hasMuxSwitch) {
      if (mux) {
        raw["multiplex"] = {"enabled": true};
      } else {
        raw.remove("multiplex");
      }
      raw.remove("mux");
    }
    final showFinalmask = isVmess ||
        isVless ||
        isTrojan ||
        isHy2 ||
        isWireguard ||
        type == "shadowsocks" ||
        type == "socks" ||
        type == "http";
    if (showFinalmask) {
      final finalmask = finalmaskCtl.text.trim();
      if (finalmask.isEmpty) {
        raw.remove("finalmask");
      } else {
        raw["finalmask"] = finalmask;
      }
    }
    if (showMethodPass) {
      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：SS 的
      // UDP over TCP（uot）。
      if (uot) {
        raw["uot"] = true;
      } else {
        raw.remove("uot");
      }
    }
    if (isHy2) {
      // 混淆密码填了但类型没选时按 salamander 写，core 只认这一种。
      final obfsT =
          obfsType.isEmpty && obfsPassword.isNotEmpty ? "salamander" : obfsType;
      if (obfsT.isEmpty && obfsPassword.isEmpty) {
        raw.remove("obfs");
      } else {
        final obfs = <String, dynamic>{"type": obfsT, "password": obfsPassword};
        // kav2：第 82 点：Gecko 包大小（sing-box 1.14 新增；
        // 只在混淆类型是 gecko 时写）。
        if (obfsT == "gecko") {
          if (geckoMin != null && geckoMin > 0) {
            obfs["min_packet_size"] = geckoMin;
          }
          if (geckoMax != null && geckoMax > 0) {
            obfs["max_packet_size"] = geckoMax;
          }
        }
        raw["obfs"] = obfs;
      }
      if (upMbps == null || upMbps <= 0) {
        raw.remove("up_mbps");
      } else {
        raw["up_mbps"] = upMbps;
      }
      if (downMbps == null || downMbps <= 0) {
        raw.remove("down_mbps");
      } else {
        raw["down_mbps"] = downMbps;
      }
      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：HY2 跳跃间隔。
      if (hopInterval.isEmpty) {
        raw.remove("hop_interval");
      } else {
        raw["hop_interval"] = hopInterval;
      }
      // kav2：第 82 点：跳跃端口范围（没有它端口跳跃开不起来；
      // 保存时已转成 sing-box 的冒号列表）。
      if (serverPorts.isEmpty) {
        raw.remove("server_ports");
      } else {
        raw["server_ports"] = serverPorts;
      }
      // kav2：第 82 点：Realm URL（sing-box 1.14 新增）。
      // realm 与 server/server_port/server_ports 互斥（实测：
      // 一起写报 "realm conflicts with server, server_port, and
      // server_ports"），所以填了 realm 就把地址端口那三个键都
      // 删掉，节点对象上的 server/serverport 也清掉（Realm 节点
      // 没有地址端口，表格里那两栏就是空的）。
      if (realmObj == null) {
        raw.remove("realm");
      } else {
        raw["realm"] = realmObj;
        raw.remove("server");
        raw.remove("server_port");
        raw.remove("server_ports");
        server.server = "";
        server.serverport = 0;
      }
    }
    if (isHy1) {
      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：HY1 之前
      // 只有密码没有带宽和跳跃间隔，补上。
      if (upMbps == null || upMbps <= 0) {
        raw.remove("up_mbps");
      } else {
        raw["up_mbps"] = upMbps;
      }
      if (downMbps == null || downMbps <= 0) {
        raw.remove("down_mbps");
      } else {
        raw["down_mbps"] = downMbps;
      }
      if (hopInterval.isEmpty) {
        raw.remove("hop_interval");
      } else {
        raw["hop_interval"] = hopInterval;
      }
    }
    if (isWireguard) {
      // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：WireGuard
      // 各字段。空值就删掉，不留空字符串。
      if (wgPrivateKey.isEmpty) {
        raw.remove("private_key");
      } else {
        raw["private_key"] = wgPrivateKey;
      }
      if (wgPeerPublicKey.isEmpty) {
        raw.remove("peer_public_key");
      } else {
        raw["peer_public_key"] = wgPeerPublicKey;
      }
      if (wgPresharedKey.isEmpty) {
        raw.remove("pre_shared_key");
      } else {
        raw["pre_shared_key"] = wgPresharedKey;
      }
      if (wgLocalAddress.isEmpty) {
        raw.remove("local_address");
      } else {
        raw["local_address"] = wgLocalAddress;
      }
      if (wgMtu == null || wgMtu <= 0) {
        raw.remove("mtu");
      } else {
        raw["mtu"] = wgMtu;
      }
      if (wgReserved.isEmpty) {
        raw.remove("reserved");
      } else {
        raw["reserved"] = wgReserved;
      }
      if (wgDns.isEmpty) {
        raw.remove("dns");
      } else {
        raw["dns"] = wgDns;
      }
    }
    if (isTuic) {
      if (congestion.isEmpty) {
        raw.remove("congestion_control");
      } else {
        raw["congestion_control"] = congestion;
      }
      if (udpRelay.isEmpty) {
        raw.remove("udp_relay_mode");
      } else {
        raw["udp_relay_mode"] = udpRelay;
      }
    }
    // kav2：第 82 点：HTTP 请求头（aa 2026-12-11：一比一补全；
    // 保存时把 JSON 文本解析成对象写进 raw["headers"]，格式不对
    // 在“确定”按钮那里已经拦住了，不会走到这里）。
    if (type == "http") {
      final headersText = headersCtl.text.trim();
      if (headersText.isEmpty) {
        raw.remove("headers");
      } else {
        try {
          final decoded = jsonDecode(headersText);
          if (decoded is Map<String, dynamic>) {
            raw["headers"] = decoded;
          } else if (decoded is Map) {
            raw["headers"] = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {
          raw.remove("headers");
        }
      }
    }
    // kav2：第 82 点：Naive（aa 2026-12-11：一比一补全；
    // 用户名/密码走上面 showUserPass 那两行，这里只存 Naive 专属
    // 的四项；拥塞控制存在 quic_congestion_control 里）。
    if (isNaive) {
      if (naiveQuic) {
        raw["quic"] = true;
      } else {
        raw.remove("quic");
      }
      if (naiveCongestion.isEmpty) {
        raw.remove("quic_congestion_control");
      } else {
        raw["quic_congestion_control"] = naiveCongestion;
      }
      if (naiveInsecureConcurrency == null ||
          naiveInsecureConcurrency <= 0) {
        raw.remove("insecure_concurrency");
      } else {
        raw["insecure_concurrency"] = naiveInsecureConcurrency;
      }
      if (naiveUot) {
        raw["udp_over_tcp"] = true;
      } else {
        raw.remove("udp_over_tcp");
      }
    }
    if (hasTransportSection) {
      if (network == "tcp") {
        // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：TCP 伪
        // 装类型。没选/选 none 就是纯 TCP，不用 transport 段，删掉
        // 它；选了 http 就留一个带 header 的 transport 段。
        if (tcpHeaderType.isEmpty || tcpHeaderType == "none") {
          raw.remove("transport");
        } else {
          final t = <String, dynamic>{
            "type": "tcp",
            "header": {"type": tcpHeaderType},
          };
          // kav2：第 82 点：TCP + http 伪装时的伪装域名与路径
          // （只存不发，sing-box 的 tcp transport 没有这两个字段，
          // buildOutbound 里剥掉）。
          if (tcpHeaderType == "http") {
            if (host.isNotEmpty) {
              t["host"] = host;
            }
            if (path.isNotEmpty) {
              t["path"] = path;
            }
          }
          raw["transport"] = t;
        }
      } else {
        final t = <String, dynamic>{"type": network};
        if (network == "ws" ||
            network == "http" ||
            network == "httpupgrade") {
          if (path.isNotEmpty) {
            t["path"] = path;
          }
          if (host.isNotEmpty) {
            t["headers"] = {
              "Host": [host],
            };
          }
        } else if (network == "grpc") {
          if (serviceName.isNotEmpty) {
            t["service_name"] = serviceName;
          }
          // kav2：第 82 点：gRPC 的模式与 Authority（只存不发，
          // sing-box 的 grpc transport 只有 service_name，
          // buildOutbound 里剥掉）。
          if (grpcMode.isNotEmpty) {
            t["mode"] = grpcMode;
          }
          if (grpcAuthority.isNotEmpty) {
            t["authority"] = grpcAuthority;
          }
        } else if (network == "kcp") {
          // kav2：KCP 伪装类型 + 种子。
          if (kcpHeaderType.isNotEmpty && kcpHeaderType != "none") {
            t["header"] = {"type": kcpHeaderType};
          }
          if (kcpSeed.isNotEmpty) {
            t["seed"] = kcpSeed;
          }
        } else if (network == "xhttp") {
          // kav2：XHTTP 模式 + 额外配置 + host/path。
          if (path.isNotEmpty) {
            t["path"] = path;
          }
          if (host.isNotEmpty) {
            t["host"] = host;
          }
          if (xhttpMode.isNotEmpty) {
            t["mode"] = xhttpMode;
          }
          if (xhttpExtra.isNotEmpty) {
            t["extra"] = xhttpExtra;
          }
        }
        raw["transport"] = t;
      }
    }
    if (hasTlsSection) {
      if (tlsMode == "none") {
        // 不启用：只把 enabled 关掉，SNI/指纹等值留在 map 里，下次再开不用重填；
        // reality/utls 子段删掉，没 TLS 时它们没有意义。
        tls["enabled"] = false;
        tls.remove("reality");
        tls.remove("utls");
        // kav2：第 82 点：ECH 与固定证书也是 TLS 的子段，
        // 不启用时一并删掉（跟 utls/reality 一个道理）。
        tls.remove("ech");
        tls.remove("certificate");
        // 原来就没有 tls 段的节点，不凭空加一个只有 enabled=false 的段。
        if (raw["tls"] is Map || tls.length > 1) {
          raw["tls"] = tls;
        }
      } else {
        tls["enabled"] = true;
        if (sni.isEmpty) {
          tls.remove("server_name");
        } else {
          tls["server_name"] = sni;
        }
        // kav2：第 82 点：Naive 的 tls 只认 server_name/证书/
        // ECH，insecure/alpn/utls/reality 写了就校验失败（已实测），
        // 所以这四项只在非 Naive 时写，Naive 时强制删掉（导入的老
        // 节点 tls 里可能带着这些键）。
        if (isNaive) {
          tls.remove("insecure");
          tls.remove("alpn");
          tls.remove("utls");
          tls.remove("reality");
        } else {
          tls["insecure"] = tlsInsecure;
          // kav2：按 v2rayN 节点编辑补全（aa 2026-12-07）：ALPN。
          if (alpn.isEmpty) {
            tls.remove("alpn");
          } else {
            tls["alpn"] = alpn;
          }
          if (fingerprint.isEmpty) {
            tls.remove("utls");
          } else {
            tls["utls"] = {"enabled": true, "fingerprint": fingerprint};
          }
        }
        // kav2：第 82 点：EchConfigList 与固定证书（aa 2026-12-11：
        // 一比一补全；只加 sing-box 认的这两项）。TLS 模式下写，
        // Reality 模式下不写（Reality 不走这套）。
        if (tlsMode == "tls") {
          if (echList.isEmpty) {
            tls.remove("ech");
          } else {
            tls["ech"] = {"enabled": true, "config": echList};
          }
          if (certText.isEmpty) {
            tls.remove("certificate");
          } else {
            tls["certificate"] = [certText];
          }
        } else {
          tls.remove("ech");
          tls.remove("certificate");
        }
        if (tlsMode == "reality") {
          final r = <String, dynamic>{"enabled": true};
          if (publicKey.isNotEmpty) {
            r["public_key"] = publicKey;
          }
          if (shortId.isNotEmpty) {
            r["short_id"] = shortId;
          }
          tls["reality"] = r;
        } else {
          tls.remove("reality");
        }
        raw["tls"] = tls;
      }
    }
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
    if (!mounted) {
      return false;
    }
    setState(() {
      _orderedServers = List.of(widget.servers);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("已保存"),
        duration: Duration(seconds: 2),
      ),
    );
    return true;
  }

  /// kav2：创建节点（aa 2026-12-07：分组菜单“创建节点”里选协议
  /// 后调）。新建一个指定协议的空节点放进分组，打开编辑框让用户填；
  /// 点确定就留下（已保存），点取消就把刚建的空节点删掉，不留垃圾节点。
  Future<void> createServer(String groupid, String type) async {
    final group = ServerManager.getByGroupId(groupid);
    if (group == null) {
      return;
    }
    final server = ProxyConfig();
    server.type = type;
    server.groupid = groupid;
    server.tag = "";
    server.server = "";
    server.serverport = 0;
    server.raw = <String, dynamic>{"type": type, "tag": ""};
    group.servers.add(server);
    server.index = group.servers.length - 1;
    final saved = await _editServer(server);
    if (!saved) {
      group.servers.remove(server);
      ServerManager.setDirty(true);
      await ServerManager.saveServerConfig();
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _orderedServers = List.of(widget.servers);
    });
  }

  /// kav2：从剪贴板导入分享链接到指定分组（aa 2026-12-07：
  /// 分组菜单“创建节点”里的剪贴板导入）。和 _pasteServers 一样，
  /// 只是目标分组由调用方指定（右键点的那个分组），不是当前显示的分组。
  Future<void> pasteServersToGroup(String groupid) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? "";
    if (text.isEmpty) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "剪贴板里没有可粘贴的节点链接");
      return;
    }
    await importTextToGroup(text, groupid);
  }

  Future<void> importTextToGroup(String text, String groupid) async {
    final group = ServerManager.getByGroupId(groupid);
    if (group == null) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "找不到分组，请先选择一个分组");
      return;
    }
    final before = group.servers.length;
    final eu = TransExceptionAndUnsupport();
    try {
      await V2RayTxtUtils.tryConvert(text, group, eu);
    } catch (err) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "解析节点链接失败：$err");
      return;
    }
    final added = group.servers.length - before;
    if (!mounted) {
      return;
    }
    if (added > 0) {
      ServerManager.setDirty(true);
      await ServerManager.saveServerConfig();
      if (!mounted) {
        return;
      }
      setState(() {
        _orderedServers = List.of(widget.servers);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("已添加 $added 个节点到「${_groupRemark(group.groupid)}」"),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    await DialogUtils.showAlertDialog(context, "没有解析出节点，请检查链接内容");
  }

  /// 粘贴节点：读剪贴板里的节点链接文本，解析后加进当前显示的分组。
  /// 复用 V2RayTxtUtils.tryConvert（导入订阅/链接用的同一套解析）。
  Future<void> _pasteServers() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? "";
    if (text.isEmpty) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "剪贴板里没有可粘贴的节点链接");
      return;
    }
    // kav2：在“所有”页粘贴时落到内置“自定义”分组（aa 2026-12-08：
    // 没建分组时也要能在当前“所有”页粘贴节点）。“所有”不是真实分组，
    // getByGroupId("__all__") 拿不到分组，以前直接弹“找不到当前分组”
    // 就退了；现在跟右键“创建节点”落“所有”时一样，默认进“自定义”。
    final group = widget.currentGroupId == ThemeDefine.kAllGroupsId
        ? ServerManager.getCustomGroup()
        : ServerManager.getByGroupId(widget.currentGroupId);
    if (group == null) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "找不到当前分组，请先选择一个分组");
      return;
    }
    final before = group.servers.length;
    final eu = TransExceptionAndUnsupport();
    try {
      await V2RayTxtUtils.tryConvert(text, group, eu);
    } catch (err) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "解析节点链接失败：$err");
      return;
    }
    final added = group.servers.length - before;
    if (!mounted) {
      return;
    }
    if (added > 0) {
      ServerManager.setDirty(true);
      await ServerManager.saveServerConfig();
      if (!mounted) {
        return;
      }
      setState(() {
        _orderedServers = List.of(widget.servers);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("已添加 $added 个节点到「${_groupRemark(group.groupid)}」"),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    final reason = eu.unsupports.isNotEmpty
        ? eu.unsupports.first.message
        : "剪贴板里没有合法的节点链接（需要 vmess://、vless://、trojan://、hy2://、socks:// 等格式）";
    await DialogUtils.showAlertDialog(context, reason);
  }

  /// 节点拖动排序后：把新顺序写回当前分组的 servers 列表并保存。
  Future<void> _saveServerOrder() async {
    final group = ServerManager.getByGroupId(widget.currentGroupId);
    if (group == null) {
      return;
    }
    if (group.servers.length != _orderedServers.length) {
      return;
    }
    final tags = _orderedServers.map((e) => e.tag).toSet();
    if (!group.servers.every((e) => tags.contains(e.tag))) {
      return;
    }
    group.servers
      ..clear()
      ..addAll(_orderedServers);
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
  }

  /// kav2：延迟排序键——数字越小越靠前；测不通（-1）、空或
  /// 非数字一律给一个很大的键，排到最后面。
  /// kav2：延迟排序键——测不通（-1/空）的两种排序都垫底；从高
  /// 到低时把延迟取负，仍按从小到大排就得到从高到低。
  static int _latencySortKey(String latency, {required bool ascending}) {
    final value = int.tryParse(latency);
    if (value == null || value < 0) {
      return 1 << 30;
    }
    return ascending ? value : -value;
  }

  /// kav2：按延迟排序（表头延迟列 + 九宫格自定义滑条旁的排序
  /// 图标共用）：列表和九宫格都用 _orderedServers，排一次两边一起变；
  /// 延迟相同按原来顺序（稳定排序）；排完把顺序写回分组保存，下次
  /// 打开还是排好的顺序。
  void _sortByLatency({required bool ascending}) {
    final indexed = _orderedServers.indexed.toList();
    indexed.sort((a, b) {
      final byLatency = _latencySortKey(
        a.$2.latency,
        ascending: ascending,
      ).compareTo(_latencySortKey(b.$2.latency, ascending: ascending));
      if (byLatency != 0) {
        return byLatency;
      }
      return a.$1.compareTo(b.$1);
    });
    setState(() {
      _orderedServers = indexed.map((e) => e.$2).toList();
    });
    _saveServerOrder();
  }

  /// kav2：延迟排序三档循环（aa 2026-12-07）：未排序 → 从低到高
  /// → 从高到低 → 恢复原样，每点一下换一档。第一次点排序时先快照
  /// 当前顺序，恢复原样就回到它。
  void _cycleLatencySort() {
    switch (_latencySortMode) {
      case _LatencySortMode.none:
        _originalOrder = List.of(_orderedServers);
        _sortByLatency(ascending: true);
        setState(() {
          _latencySortMode = _LatencySortMode.ascending;
        });
        break;
      case _LatencySortMode.ascending:
        _sortByLatency(ascending: false);
        setState(() {
          _latencySortMode = _LatencySortMode.descending;
        });
        break;
      case _LatencySortMode.descending:
        setState(() {
          _orderedServers = List.of(_originalOrder);
          _latencySortMode = _LatencySortMode.none;
        });
        _saveServerOrder();
        break;
    }
  }

  /// kav2：第 78 点：表头延迟列加测当前组延迟按钮（aa 2026-12-11：
  /// “延迟”点一下就测当前组延迟）。图标用 Icons.speed，跟顶栏“测当前
  /// 分组延迟”同一个功能、同一个图标；悬停/长按弹出说明“点击测试当前
  /// 组延迟”。测着的时候禁用，防重复点。第 78 点纠正（aa 2026-12-11
  /// 22:37）：这颗是加在排序图标后面，不是替换它——排序图标还在表头，
  /// 两颗都在。第 84 点（aa 2026-12-12）：图标改绿色；点下去测着的
  /// 时候图标本身转圈（不再在功能栏另显示一个转圈提示），测完恢复
  /// 绿色测速表。
  Widget _latencyTestButton() {
    final testing = ServerManager.isTestLatency(widget.currentGroupId);
    return IconButton(
      tooltip: "点击测试当前组延迟",
      iconSize: 22,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      onPressed: testing ? null : _testCurrentGroup,
      icon: testing
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.schedule, color: Colors.green),
    );
  }

  /// kav2：延迟排序按钮（表头延迟列 + 九宫格自定义滑条旁共用）：
  /// 图标是上下箭头（aa 2026-12-07：改为上下箭头金黄色图标），金黄色；
  /// 提示写的是下一点会做的事（三档循环：从低到高 → 从高到低 →
  /// 恢复原样）。
  Widget _latencySortButton() {
    final mode = _latencySortMode;
    final tooltip = switch (mode) {
      _LatencySortMode.ascending => "按延迟从高到低排序",
      _LatencySortMode.descending => "恢复原样排序",
      _LatencySortMode.none => "按延迟从低到高排序",
    };
    return IconButton(
      tooltip: tooltip,
      iconSize: 22,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      onPressed: _cycleLatencySort,
      icon: Icon(
        Icons.swap_vert,
        color: _glassLight
            ? const Color(0xFFB77900)
            : const Color(0xFFFFC107),
      ),
    );
  }

  /// kav2：表头单元格（网页版：13px 黑色粗体、padding 9px 10px、
  /// 右侧 10px 宽的拖动列宽手柄，最小列宽 44px）。
  Widget _headerCell(String key, String label, {bool isLast = false}) {
    final width = _effWidth(key);
    return Container(
      width: width,
      margin: _glass && !isLast ? const EdgeInsets.only(right: 3) : null,
      child: Stack(
        children: [
          Row(
        children: [
          if (key == "latency") ...[
            // kav2：第 84 点（aa 2026-12-12）：取消“延迟”二字，
            // 这个位置直接放测延迟图标（绿色测速表，点一下测当前组
            // 延迟、测着时图标本身转圈），排序图标跟在后面；两颗之
            // 间只留 2px。
            // 第 87 点（aa 2026-12-12）：排序图标与每行 ⚡ 对齐。
            // 第 88 点（aa 2026-12-12）：测当前组延迟图标与下面延迟
            // 数值左边对齐。图标是 16px 居中放在 24px 框里，图形左
            // 边缘比框左边缘多 4px；数字左边缘在 10，所以表头左内
            // 边距放 6，绿色测速表图形左边缘 = 6 + 4 = 10，与数字
            // 左边缘同一条竖线（aa 11:18 看效果图指出图形没对齐）。
            // 第 89 点（aa 2026-12-12）：两列间隔缩小，不要太宽。
            // 下面数字格 40 → 32、数字与 ⚡ 间隔 4 → 2，⚡ 框起点
            // 变为 10 + 32 + 2 = 44；表头两颗图标间隔 14，排序框
            // 起点 = 6 + 24 + 14 = 44，仍与 ⚡ 同一条竖线。两个对
            // 齐都保留。
            if (_themed && !_glass)
              Padding(
                padding: const EdgeInsets.only(left: 6, right: 2),
                child: Text("延迟",
                    style: TextStyle(
                        fontSize: ThemeDefine.scaledFontSize(13),
                        fontWeight: ThemeDefine.kFontWeightBody,
                        color: ThemeDefine.webDim(context))),
              ),
            Padding(
              padding: EdgeInsets.only(left: _glass ? 8 : 6),
              child: SizedBox(
                width: 24,
                height: 28,
                child: _latencyTestButton(),
              ),
            ),
            if (!_glass) ...[
              const SizedBox(width: 26),
              SizedBox(
                width: 24,
                height: 28,
                child: _latencySortButton(),
              ),
            ],
            const Expanded(child: SizedBox()),
          ] else if (key == "bolt")
            // aa 2026-12-31: A 测延迟栏上面加延迟排序图标，
            // 放在闪电栏表头（时钟右边），点它三档循环排序。
            SizedBox(
              width: 40,
              height: 28,
              child: _latencySortButton(),
            )
          else
            Expanded(
              child: Padding(
                // kav2：表头横向内边距 10 → 6（aa 2026-12-08：
                // “协议”栏头名称漏了）。“协议”栏只有 52px 宽，两边
                // 各 10px 只剩 32px 给“协议”二字，窄一点就被省略号
                // 挤没了；改成各 6px，留 40px 给文字，52px 也放得下。
                padding: EdgeInsets.symmetric(
                  horizontal: _glass ? 8 : (key == "index" ? 4 : 6),
                  vertical: 9,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: ThemeDefine.scaledFontSize(13),
                    fontWeight: ThemeDefine.kFontWeightBody,
                    color: _glassLight
                            ? const Color(0xFF24352E)
                            : _themed
                                ? ThemeDefine.webDim(context)
                                : ThemeDefine.bodyTextColor(context),
                  ),
                ),
              ),
            ),
          // kav2：数列栏不给拖列宽手柄（固定窄栏），只留一条 1px
          // 分隔线；其他列照旧。
          if (key == "index" && !_themed)
            Container(
              width: 1,
              height: 18,
              color: ThemeDefine.webBorder(context),
            ),
          if (key != "index" && !isLast && !_themed) ...[
            MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              // kav2：拖列宽优先于表格横向滑动（aa 2026-12-15：
              // 安卓手指放边线拖宽有时行有时不行）。窄屏表格在横向
              // 滚动区里，普通横拖识别器和横向滑动抢手势、常被抢走；
              // 这里把识别距离压到 2px，按住边线一动就先认领，横向
              // 滑动抢不走。触摸区 18→24，手指更容易按中边线。
              child: RawGestureDetector(
                gestures: <Type, GestureRecognizerFactory>{
                  HorizontalDragGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                          HorizontalDragGestureRecognizer>(
                    () => HorizontalDragGestureRecognizer(),
                    (HorizontalDragGestureRecognizer instance) {
                      instance.gestureSettings =
                          const DeviceGestureSettings(touchSlop: 2);
                      instance.onUpdate = (details) {
                        setState(() {
                          _widths[key] =
                              (_widths[key]! + details.delta.dx).clamp(
                            44.0,
                            420.0,
                          );
                        });
                      };
                      instance.onEnd = (_) => _saveWidths();
                    },
                  ),
                },
                child: Container(
                  width: 24,
                  height: 28,
                  color: Colors.transparent,
                  // kav2：分隔线贴右边缘（与数据行单元格的右边框同 x），
                  // 之前居中放比分隔线比数据行竖线左 5px，上下对不齐。
                  alignment: Alignment.centerRight,
                  child: Container(
                    width: 1,
                    height: 18,
                    color: ThemeDefine.webBorder(context),
                  ),
                ),
              ),
            ),
          ],
        ],
          ),
          if (_glass && !isLast && key != "index")
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 14,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: RawGestureDetector(
                  gestures: <Type, GestureRecognizerFactory>{
                    HorizontalDragGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                            HorizontalDragGestureRecognizer>(
                      () => HorizontalDragGestureRecognizer(),
                      (HorizontalDragGestureRecognizer instance) {
                        instance.gestureSettings =
                            const DeviceGestureSettings(touchSlop: 2);
                        instance.onUpdate = (details) {
                          setState(() {
                            // Only this column changes; the
                            // table total follows by the same
                            // amount via the drag offset, every
                            // other column keeps its width
                            // (aa 2027-01-01).
                            // Drag the visible width: alias and
                            // address carry window fill on top
                            // of their base, and they too must
                            // shrink to two characters (40px).
                            final before = _effWidth(key);
                            final after = (before + details.delta.dx)
                                .clamp(40.0, key == "alias" || key == "address" ? 900.0 : 420.0);
                            _glassDragOffset += after - before;
                            final fill = key == "alias"
                                ? _glassFillAlias
                                : key == "address"
                                    ? _glassFillAddress
                                    : 0.0;
                            if (key == "address") {
                              _glassAddressWidth = after - fill;
                            } else {
                              _glassUserWidths[key] = after - fill;
                            }
                          });
                        };
                        instance.onEnd = (_) => _saveWidths();
                      },
                    ),
                  },
                  child: Container(
                    color: Colors.transparent,
                    alignment: Alignment.centerRight,
                    child: Container(
                      width: 1,
                      height: 18,
                      color: ThemeDefine.panelColor(const Color(0x338CFFD7)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(
    String key,
    Widget child, {
    bool isLast = false,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
  }) {
    // aa 2026-12-30 (A v23): every glass cell is its own
    // gradient block with a small gap, selected row brighter.
    if (_glass) {
      final first = key == "index";
      return Container(
        width: _effWidth(key),
        margin: EdgeInsets.only(right: isLast ? 0 : 3),
        padding: key == "bolt"
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(
                horizontal: key == "index" ? 4 : 8, vertical: 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            // aa 2026-12-31: four row states in A (current
            // brightest green > clicked/multi blue > hover
            // pale blue > normal); light glass cells stay
            // near-white low-saturation so dark text reads.
            // aa 2027-01-01 scheme 1 for the enabled node
            // (replaces scheme 3): bright green solid, dark
            // #00C853 -> #00A86B, light #009E57 -> #007F46,
            // white text plus a badge in the alias cell.
            // panelColor keeps it following a custom colour.
            colors: _glassLight
                ? switch (_glassRowState) {
                    3 => [
                        ThemeDefine.panelColor(const Color(0xFF009E57)),
                        ThemeDefine.panelColor(const Color(0xFF007F46)),
                      ],
                    2 => [
                        ThemeDefine.panelColor(const Color(0xE6C4E2FB)),
                        ThemeDefine.panelColor(const Color(0xD9AED4F7)),
                        ThemeDefine.panelColor(const Color(0xC79CC8F2)),
                      ],
                    1 => [
                        ThemeDefine.panelColor(const Color(0xE6E1F0FC)),
                        ThemeDefine.panelColor(const Color(0xD9D2E6F8)),
                        ThemeDefine.panelColor(const Color(0xC7C6DCF2)),
                      ],
                    _ => [
                        ThemeDefine.panelColor(const Color(0xE6F2F8F4)),
                        ThemeDefine.panelColor(const Color(0xD9E6F1EA)),
                        ThemeDefine.panelColor(const Color(0xC7DEEAF2)),
                      ],
                  }
                : switch (_glassRowState) {
                    3 => [
                        ThemeDefine.panelColor(const Color(0xFF00C853)),
                        ThemeDefine.panelColor(const Color(0xFF00A86B)),
                      ],
                    2 => [
                        ThemeDefine.panelColor(const Color(0x9E1E88E5)),
                        ThemeDefine.panelColor(const Color(0x611565C0)),
                        ThemeDefine.panelColor(const Color(0x4D0D47A1)),
                      ],
                    1 => [
                        ThemeDefine.panelColor(const Color(0x661E88E5)),
                        ThemeDefine.panelColor(const Color(0x331565C0)),
                        ThemeDefine.panelColor(const Color(0x2E141E46)),
                      ],
                    _ => [
                        ThemeDefine.panelColor(const Color(0x6B007869)),
                        ThemeDefine.panelColor(const Color(0x33004650)),
                        ThemeDefine.panelColor(const Color(0x2E141E46)),
                      ],
                  },
            stops: _glassRowState == 3 ? const [0, 1] : const [0, 0.55, 1],
          ),
          border: Border(
            left: BorderSide(
              color: first && _glassRowState == 2
                  ? ThemeDefine.panelColor(const Color(0xFF42A5F5))
                  : ThemeDefine.panelColor(_glassLight
                      ? const Color(0x332E7D6B)
                      : const Color(0x1A78FFD7)),
              width: first && _glassRowState == 2 ? 3 : 1,
            ),
            top: BorderSide(
                color: ThemeDefine.panelColor(_glassLight
                    ? const Color(0x332E7D6B)
                    : const Color(0x1A78FFD7))),
            right: BorderSide(
                color: ThemeDefine.panelColor(_glassLight
                    ? const Color(0x332E7D6B)
                    : const Color(0x1A78FFD7))),
            bottom: BorderSide(
                color: ThemeDefine.panelColor(_glassLight
                    ? const Color(0x332E7D6B)
                    : const Color(0x1A78FFD7))),
          ),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(first ? 12 : 4),
            bottomLeft: Radius.circular(first ? 12 : 4),
            topRight: Radius.circular(isLast ? 12 : 4),
            bottomRight: Radius.circular(isLast ? 12 : 4),
          ),
        ),
        child: child,
      );
    }
    return Container(
      width: _effWidth(key),
      padding: padding,
      decoration: isLast || _themed
          ? null
          : BoxDecoration(
              border: Border(
                right: BorderSide(color: ThemeDefine.webBorder(context)),
              ),
            ),
      child: child,
    );
  }

  /// kav2：表格正文（网页版 14px；用户要求黑色粗体，
  /// 浅色纯黑、深色纯白；字号跟设置里的字体大小倍率走）。
  Widget _cellText(String text, {Color? color}) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: ThemeDefine.scaledFontSize(14),
        fontWeight: _glass
            ? (_glassRowState == 3 ? FontWeight.w600 : FontWeight.w400)
            : ThemeDefine.kFontWeightBody,
        color: color ?? ThemeDefine.bodyTextColor(context),
      ),
    );
  }

  /// kav2：地址/别名列（网页版：等宽字体 13px）。
  Widget _cellTextMono(String text, {Color? color}) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: ThemeDefine.scaledFontSize(13),
        fontWeight: _glass
            ? (_glassRowState == 3 ? FontWeight.w600 : FontWeight.w400)
            : ThemeDefine.kFontWeightBody,
        color: color ?? ThemeDefine.bodyTextColor(context),
        fontFamily: "Cascadia Mono",
        fontFamilyFallback: const ["Consolas", "SF Mono", "monospace"],
      ),
    );
  }

  /// kav2：协议类型标签（网页版 .proto-tag：11px/600、浅绿底小圆角，
  /// 选中行里也不变色）。
  Widget _protoTag(String type, {Color? color}) {
    return Container(
      padding: _glass
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ThemeDefine.appearanceLayout == "navy" || _glass
            ? Colors.transparent
            : ThemeDefine.webProtoBg(context),
        border: ThemeDefine.appearanceLayout == "navy"
            ? Border.all(color: ThemeDefine.accentColor(context))
            : null,
        borderRadius: BorderRadius.circular(
            ThemeDefine.appearanceLayout == "navy" ? 2 : 999),
      ),
      child: Text(
        type.toLowerCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: ThemeDefine.scaledFontSize(14),
          fontWeight: _glass
              ? (_glassRowState == 3 ? FontWeight.w600 : FontWeight.w400)
              : ThemeDefine.kFontWeightSecondary,
          // aa 2026-12-31: light glass type text deep green.
          color: color ??
              (_glassLight
                  ? ThemeDefine.panelColor(const Color(0xFF0B5C43))
                  : ThemeDefine.webProtoText(context)),
        ),
      ),
    );
  }

  Widget _latencyCell(ProxyConfig server, {Color? activeColor}) {
    final (text, color) = ServerTableCard.latencyStyleOf(
      server.latency,
      context,
    );
    final isTesting =
        _testingTag == "${server.groupid}|${server.tag}" || _testingTags.contains("${server.groupid}|${server.tag}");
    // kav2：延迟数字放在 32px 定宽格里左对齐（aa 2026-12-08：
    // 数字左边缘与表头测延迟图标图形同一起点；⚡ 移到格子后面、与
    // 标题排序图标同 x，刚好留出 4 位数的位置；之前 ⚡ 紧贴数字、
    // 落点参差不齐的排法作废）。第 89 点（aa 2026-12-12）：两列间
    // 隔缩小，数字格 40 → 32、与 ⚡ 间隔 4 → 2，⚡ 框起点变为
    // 10 + 32 + 2 = 44，表头排序框同步移到 44。
    if (_glass) {
      return isTesting
          ? const Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.left,
              style: TextStyle(
                fontSize: ThemeDefine.scaledFontSize(14),
                fontWeight:
                    activeColor != null ? FontWeight.w600 : FontWeight.w400,
                color: activeColor ?? color,
              ),
            );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        SizedBox(
          // kav2: 44px 放得下 4 位延迟数值（aa 2026-12-12：
          // 32px 只能显示到百位三位数）；⚡ 框起点 10+44+2=56，
          // 表头排序框间隔同步改 26，仍与 ⚡ 对齐。
          width: _glass ? 30 : 44,
          child: isTesting
              ? const Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Text(
                  text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.left,
                  style: TextStyle(
                    fontSize: ThemeDefine.scaledFontSize(14),
                    fontWeight: ThemeDefine.kFontWeightBody,
                    color: color,
                  ),
                ),
        ),
        const SizedBox(width: 2),
        SizedBox(
          width: 24,
          height: 28,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: "测延迟",
            iconSize: 16,
            icon: const Icon(Icons.bolt, color: Colors.amber),
            onPressed: isTesting ? null : () => _testOne(server),
          ),
        ),
      ],
    );
  }

  /// KA-V2：别名格——国旗 + 别名（网页版效果图：别名列前有国旗图，
  /// 认不到地区显示地球图标；别名等宽 13px）。
  /// 国旗按“关键词 → IP 归属 → 域名兜底 → 地球”识别（ServerFlag）。
  Widget _aliasCell(ProxyConfig server, Color? textColor) {
    return Row(
      children: [
        ServerFlag(
          tag: server.tag,
          server: server.server,
          outletRegion: server.outletregion,
          height: RegionFlagUtils.kListFlagHeight,
          fallbackColor:
              textColor ?? ThemeDefine.bodyTextColor(context),
        ),
        const SizedBox(width: 4),
        Expanded(child: _cellTextMono(server.tag, color: textColor)),
      ],
    );
  }

  /// KA-V2：九宫格国旗高度（网页版：默认 14、紧凑 11、宽松 17）。
  double get _gridFlagHeight {
    if (_gridCardWidth == ThemeDefine.kGridCardWidthCompact) {
      return RegionFlagUtils.kGridFlagHeightCompact;
    }
    if (_gridCardWidth == ThemeDefine.kGridCardWidthLoose) {
      return RegionFlagUtils.kGridFlagHeightLoose;
    }
    return RegionFlagUtils.kGridFlagHeight;
  }

  /// kav2：行背景（选中行实心主题色底，非选中行隔行斑马纹）。
  /// Ctrl+A 多选的行是浅色主题色底（25% 透明度），和当前节点的实心
  /// 底区分开；多选行文字仍是正文色，浅色底上对比度足够。
  Color _rowBg(ProxyConfig server, bool isAlt) {
    if (server.tag == widget.currentTag) {
      if (_themed) {
        final a = const {"glass", "forest", "neon"}
                .contains(ThemeDefine.appearanceLayout)
            ? 0.38
            : 0.18;
        return ThemeDefine.accentColor(context).withValues(alpha: a);
      }
      return ThemeDefine.accentColor(context);
    }
    // kav2：单点节点显示淡绿色（aa 2026-12-08：单点节点要能看
    // 出点了哪个）。单击只设 _selectedTag、同时清掉多选，之前这
    // 行没背景、跟没点过一样；现在单点行也给 0.25 淡绿底（跟多选
    // 同色），当前节点仍是实心绿、不冲突。
    if (_multiSelectedTags.contains(_selKey(server)) ||
        server.tag == _selectedTag) {
      return ThemeDefine.accentColor(context).withValues(alpha: 0.25);
    }
    // kav2：悬停只对未选中的行生效（aa 2026-12-09：点节点后
    // 行变黑、鼠标离开才变绿）。选中行上面已返回绿底，悬停不再盖
    // 一层深色，点完立刻就是绿、不等鼠标离开。
    if (server.tag == _hoveredTag) {
      return ThemeDefine.webRowHover(context);
    }
    if (ThemeDefine.isCardRowLayout) {
      return ThemeDefine.webPanel(context);
    }
    return isAlt ? ThemeDefine.webRowAlt(context) : Colors.transparent;
  }

  Widget _row(ProxyConfig server, bool isAlt, int index) {
    _glassRowState = server.tag == widget.currentTag
        ? 3
        : (_multiSelectedTags.contains(_selKey(server)) ||
                server.tag == _selectedTag)
            ? 2
            : server.tag == _hoveredTag
                ? 1
                : 0;
    // kav2：选中行实心主题色底（网页版效果图），文字黑色粗体
    // （浅色纯黑、深色纯白）；延迟数字保持绿/黄/红不变色。
    final selected = server.tag == widget.currentTag;
    // aa 2026-12-31: light glass node text dark ink, high
    // contrast on the pale cells (was washed-out mint).
    final Color textColor = _glass && selected
        ? Colors.white
        : _glassLight
            ? const Color(0xFF10231E)
            : selected && !_themed
            ? ThemeDefine.selectedTextColor(context)
            : ThemeDefine.bodyTextColor(context);
    // kav2：行背景改由 _rowBg（Material 色）统一算，InkWell
    // 的四层墨色全透明（aa 2026-12-09：点节点后行变黑、鼠标离开
    // 才变绿——hover/splash/highlight/focus 任一层盖在绿底上都
    // 会把绿遮黑；墨色透明后绿底直接露出来，点完立刻绿）。悬停
    // 反馈改由外层 MouseRegion 记 _hoveredTag、_rowBg 里给未选
    // 中行上悬停色，选中行不盖。
    return MouseRegion(
      onEnter: (_) {
        if (_hoveredTag != server.tag) {
          setState(() {
            _hoveredTag = server.tag;
          });
        }
      },
      onExit: (_) {
        if (_hoveredTag == server.tag) {
          setState(() {
            _hoveredTag = "";
          });
        }
      },
      child: Container(
        margin: _glass
            ? const EdgeInsets.only(bottom: 3)
            : ThemeDefine.isCardRowLayout
                ? EdgeInsets.fromLTRB(
                    8,
                    ThemeDefine.appearanceTheme()!.rowGap / 2,
                    8,
                    ThemeDefine.appearanceTheme()!.rowGap / 2)
                : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: _glass ? Colors.transparent : _rowBg(server, isAlt),
          borderRadius: BorderRadius.circular(
              ThemeDefine.isCardRowLayout ? ThemeDefine.appearanceRadius : 0),
          border: ThemeDefine.isCardRowLayout && !_glass
              ? Border.all(
                  color: ThemeDefine.appearanceLayout == "neon"
                      ? ThemeDefine.accentColor(context).withValues(alpha: 0.65)
                      : ThemeDefine.webBorderSoft(context))
              : null,
          boxShadow: const {"neon", "apple", "warm"}
                  .contains(ThemeDefine.appearanceLayout)
              ? [
                  BoxShadow(
                    color: ThemeDefine.accentColor(context)
                        .withValues(alpha: ThemeDefine.appearanceLayout == "neon" ? 0.28 : 0.10),
                    blurRadius: ThemeDefine.appearanceLayout == "neon" ? 12 : 8,
                    offset: const Offset(0, 2),
                  )
                ]
              : null,
        ),
        child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(
            ThemeDefine.isCardRowLayout ? ThemeDefine.appearanceRadius : 0),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            // kav2：已选中的节点（当前节点，实心主题色底）鼠标放上去
            // 时背景色不要消失（aa 2026-12-08）。InkWell 的 hoverColor
            // 会盖在 Material 底色上面，未选中行悬停变色是对的；但选中
            // 行再盖一层悬停色会把实心绿底冲淡、看着像背景消失了，所以
            // 选中行悬停色用透明、绿底原样保留。
            // kav2：单点行（淡绿底）悬停时也一样不盖（aa 2026-12-08
            // 第 6 点）：不然鼠标一放上去淡绿就被冲掉、看不出点了哪个。
            hoverColor: Colors.transparent,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            focusColor: Colors.transparent,
            onTap: () => _handleNodeTap(server),
            onTapDown: (details) {
              _captureModifiers();
              _secondaryTapPosition = details.globalPosition;
            },
            onDoubleTap: () => Platform.isAndroid
                ? _showRowMenu(server, forceSingle: true)
                : widget.onSelectServer(server),
            onSecondaryTapDown: (details) {
              _secondaryTapPosition = details.globalPosition;
            },
            onSecondaryTap: () => _showRowMenu(server),
            child: Container(
              height: ThemeDefine.appearanceTheme()?.rowHeight ?? 40,
              decoration: BoxDecoration(
                border: ThemeDefine.isCardRowLayout
                    ? null
                    : Border(
                        bottom:
                            BorderSide(color: ThemeDefine.webBorder(context)),
                      ),
              ),
              child: Row(
                children: [
                  // kav2：排序数字栏（aa 2026-12-08）：类型前面加一
                  // 栏显示节点序号（当前显示顺序，从 1 开始；拖动排序、
                  // 延迟排序后数字跟着新顺序走）。数字只是行号，不参与拖动。
                  _cell(
                    'index',
                    _multiSelectedTags.contains(_selKey(server))
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: _cellText((index + 1).toString(),
                                    color: textColor),
                              ),
                              Icon(Icons.check,
                                  size: 11,
                                  color: _glassLight
                                      ? const Color(0xFF1565C0)
                                      : const Color(0xFF64B5F6)),
                            ],
                          )
                        : _cellText((index + 1).toString(),
                            color: textColor),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  ),
                  // kav2：拖动排序只从类型这栏触发（aa 2026-12-08）：
                  // 类型格包 _RowDragStartListener（鼠标按住直接拖，触屏
                  // 长按拖），别的列按住拖不动、只负责点选/框选；鼠标悬
                  // 停在类型格上显示抓手光标，提示这里能拖。
                  // kav2：安卓整行长按拖（aa 2026-12-12），监听器
                  // 包在 itemBuilder 的整行上，这里类型格不再重复挂，
                  // 不然一次按下启动两次拖动。
                  if (Platform.isAndroid)
                    _cell(
                      'type',
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _protoTag(server.getShowType(),
                          color: _glass && selected ? textColor : null),
                      ),
                    )
                  else
                    _RowDragStartListener(
                      index: index,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: _cell(
                          'type',
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _protoTag(server.getShowType(),
                          color: _glass && selected ? textColor : null),
                          ),
                        ),
                      ),
                    ),
                  _cell('alias', _aliasCell(server, textColor)),
                  _cell(
                    'address',
                    _cellTextMono(server.server,
                    color: _glass && selected
                            ? textColor
                            : _glassLight
                                ? const Color(0xFF10231E)
                                : _glass
                                    ? ThemeDefine.panelColor(
                                        const Color(0xFFC7E8DD))
                                    : textColor),
                  ),
                  _cell(
                    'port',
                    _cellText(server.serverport.toString(), color: textColor),
                  ),
                  if (!_themed || _glass)
                    _cell(
                    'transport',
                    _cellText(_transportOf(server), color: textColor),
                  ),
                  if (!_themed || _glass)
                    _cell(
                    'tls',
                    _cellText(_tlsOf(server), color: textColor),
                  ),
                  if (!_themed || _glass)
                    _cell(
                    'group',
                    _cellText(_groupRemark(server.groupid), color: textColor),
                  ),
                  _cell('latency',
                      _latencyCell(server,
                          activeColor: _glass && selected ? textColor : null),
                      isLast: !_glass),
                  if (_glass)
                    _cell(
                      'bolt',
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 40, minHeight: 26),
                        tooltip: "测延迟",
                        iconSize: 16,
                        icon: Icon(Icons.bolt,
                            color: selected
                                ? Colors.white
                                : _glassLight
                                    ? const Color(0xFFB77900)
                                    : Colors.amber),
                        onPressed: (_testingTag ==
                                    "${server.groupid}|${server.tag}" ||
                                _testingTags.contains(
                                    "${server.groupid}|${server.tag}"))
                            ? null
                            : () => _testOne(server),
                      ),
                      isLast: true,
                    ),
                ],
              ),
            ),
          ),
        ),
        ),
      );
  }

  // aa 2026-12-31: marquee multi-select gets a visible
  // batch bar (was right-click only, and in A the selected
  // rows showed no colour). Reuses the existing batch
  // functions; start still starts one node via double tap.
  Widget _buildBatchBar() {
    final selected = _orderedServers
        .where((e) => _multiSelectedTags.contains(_selKey(e)))
        .toList();
    final fg = _glassLight
        ? const Color(0xFF10231E)
        : ThemeDefine.bodyTextColor(context);
    Widget btn(String label, VoidCallback onPressed) => TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: fg,
          ),
          onPressed: onPressed,
          child: Text(label, style: const TextStyle(fontSize: 13)),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ThemeDefine.accentColor(context).withValues(alpha: 0.16),
        border: Border.all(
            color: ThemeDefine.accentColor(context).withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        children: [
          Text("已选 ${selected.length} 个节点",
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
          btn("测延迟", () {
            if (selected.length == 1) {
              _testOne(selected.first);
            } else {
              _testSelected(selected);
            }
          }),
          btn("复制", () => _copySelected()),
          btn("克隆", () async {
            for (final item in selected) {
              await _cloneServer(item, silent: true);
            }
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text("已克隆 ${selected.length} 个节点"),
                  duration: const Duration(seconds: 2),
                ),
              );
            }
          }),
          btn("编辑", () async {
            for (final item in selected) {
              if (!mounted) break;
              await _editServer(item);
            }
          }),
          btn("删除", () {
            if (selected.length == 1) {
              _deleteServer(selected.first);
            } else {
              _deleteSelected(selected);
            }
          }),
          btn("全选", _selectAll),
          btn("取消选择", () {
            setState(() {
              _multiSelectedTags.clear();
            });
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // kav2：每帧对账一次（见 _syncOrderedServers），配置异步加载完
    // 首页重建时表格数据能跟上，不依赖 didUpdateWidget 的对象比较。
    _syncOrderedServers();
    // kav2：表格键盘快捷键——Ctrl+C 复制选中节点、Ctrl+V 粘贴节点、
    // Ctrl+A 全选当前页节点。CallbackShortcuts + Focus 包住表格，
    // 焦点在表格内才生效，不全局抢快捷键；编辑弹窗/设置页的输入框在
    // Overlay 里、不在这棵子树下，那里的 Ctrl+A 还是系统默认的全选文字。
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyA, control: true):
            _selectAll,
        const SingleActivator(LogicalKeyboardKey.keyC, control: true):
            _copySelected,
        const SingleActivator(LogicalKeyboardKey.keyV, control: true):
            () => _pasteServers(),
        const SingleActivator(LogicalKeyboardKey.escape):
            _clearMultiSelection,
      },
      child: Focus(
        focusNode: _tableFocusNode,
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth = constraints.maxWidth;
            if (_glass) {
              // Alias + address absorb whatever width the
              // window gives beyond the base columns, so the
              // table stays flush with both side panels at
              // any size. A saved frozen address width is
              // just its base now; no data clearing needed.
              // Fill follows window size only: recompute
              // when the available width changes, stay
              // frozen during a column drag so no other
              // column moves. Drag offset is excluded from
              // the base total, so a dragged table stays
              // longer/shorter than the window fit.
              if (_glassLastAvail != availableWidth) {
                _glassLastAvail = availableWidth;
                final gaps = 3.0 * (_visibleColumns.length - 1);
                final baseTotal = _visibleColumns.fold<double>(
                    0.0, (a, c) => a + _glassBaseWidth(c.$1));
                final extra = availableWidth -
                    _glassRightGutter -
                    gaps -
                    (baseTotal - _glassDragOffset);
                final fill = extra > 0 ? extra : 0.0;
                final aliasBase = _glassBaseWidth("alias");
                final addressBase = _glassBaseWidth("address");
                _glassFillAlias =
                    fill * aliasBase / (aliasBase + addressBase);
                _glassFillAddress = fill - _glassFillAlias;
              }
            }
            final tableWidth = (_glass ? 0.0 : 24.0) +
                _visibleColumns.fold<double>(
                    0.0, (a, c) => a + _effWidth(c.$1)) +
                // aa 2027-01-01: right one-char gap is the card
                // padding, not scroll content, so a fully shown
                // table has no horizontal scroll left in it.
                (_glass ? 3.0 * (_visibleColumns.length - 1) : 0);
            // kav2：窄屏（安卓手机）表格 8 列总宽超屏时横向可滑，不溢出。
            final narrowTable = availableWidth < tableWidth;
            // kav2：节点信息栏背景透明度（aa 2026-12-09：背景图被
            // 面板完全遮住，面板要在图片上展示、单独调透明度）。
            final tableAlpha = SettingManager.getConfig()
                .uiScreen
                .getServerTableAlpha();
            return Container(
              decoration: BoxDecoration(
                color: ThemeDefine.appearanceLayout == "topnav"
                    ? ThemeDefine.webPanel(context)
                    : _themed
                        ? Colors.transparent
                        : ThemeDefine.webPanel(context).withAlpha(tableAlpha),
                border: _themed && ThemeDefine.appearanceLayout != "topnav"
                    ? null
                    : Border.all(color: ThemeDefine.webBorder(context)),
                borderRadius: BorderRadius.circular(
                    ThemeDefine.appearanceLayout == "topnav"
                        ? 16
                        : ThemeDefine.appearanceRadius),
              ),
              // kav2：九宫格栏上下边距缩短（aa 2026-12-08）。
              // 栏上面板顶边距 8→4，只在九宫格视图下生效，表格视图
              // 的顶边距仍是 8、不动；左右和底边距也不动。
              padding: _glass
                  ? EdgeInsets.fromLTRB(
                      0, widget.isGridView ? 4 : 0, _glassRightGutter, 8)
                  : EdgeInsets.fromLTRB(
                      8,
                      widget.isGridView ? 4 : 8,
                      8,
                      8,
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // kav2：分组胶囊已移到首页顶栏（网页版布局），这里不再渲染。
                  // kav2：表头/九宫格调整栏锁死——表头和调整栏放在滚动
                  // 区外面固定不动，只有节点行/卡片在下面的 Expanded 里滚；
                  // 卡片本身在首页 Expanded 里拿满高，不再靠外层滚动。
                  if (!_marqueeActive && _multiSelectedTags.length >= 2)
                    _buildBatchBar(),
                  if (widget.isGridView) ...[
                    _buildGridBar(),
                    // kav2：九宫格栏上下边距缩短（aa 2026-12-08）。
                    // 栏上面板顶边距 8→4（上边 padding）、栏下与卡片
                    // 之间的空 8→4，两边都收紧。
                    const SizedBox(height: 4),
                    Expanded(
                      child: RawScrollbar(
                        controller: widget.scrollController,
                        thumbColor: ThemeDefine.accentColor(context)
                            .withValues(alpha: 0.55),
                        // kav2：列表窄屏时纵向滚动区埋在横向滚动区
                        // 里面，默认只认 depth 0 的通知会收不到纵向滚动，
                        // 滑动条固定拖不动（aa 2026-12-15）；改认纵向轴。
                        notificationPredicate: (notification) =>
                            notification.metrics.axis == Axis.vertical,
                        thumbVisibility: true,
                        interactive: true,
                        // kav2：右侧滑动条往右挪 5px 进面板边距里，
                        // 不盖节点信息（aa 2026-12-15）。
                        crossAxisMargin: _glass ? -13 : -5,
                        thickness: 8,
                        // aa 2026-12-31: bottom/right scrollbars
                        // same size, long square bars (no round).
                        radius: Radius.circular(
                            _glass ? 0 : ThemeDefine.appearanceRadius),
                        child: _marqueeArea(_buildGrid()),
                      ),
                    ),
                  ] else
                    Expanded(
                      child: RawScrollbar(
                        controller: widget.scrollController,
                        thumbColor: ThemeDefine.accentColor(context)
                            .withValues(alpha: 0.55),
                        // kav2：列表窄屏时纵向滚动区埋在横向滚动区
                        // 里面，默认只认 depth 0 的通知会收不到纵向滚动，
                        // 滑动条固定拖不动（aa 2026-12-15）；改认纵向轴。
                        notificationPredicate: (notification) =>
                            notification.metrics.axis == Axis.vertical,
                        thumbVisibility: true,
                        interactive: true,
                        // kav2：右侧滑动条往右挪 5px 进面板边距里，
                        // 不盖节点信息（aa 2026-12-15）。
                        crossAxisMargin: _glass ? -13 : -5,
                        thickness: 8,
                        // aa 2026-12-31: bottom/right scrollbars
                        // same size, long square bars (no round).
                        radius: Radius.circular(
                            _glass ? 0 : ThemeDefine.appearanceRadius),
                        child: _marqueeArea(
                          _buildTable(narrowTable, tableWidth),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// kav2：列表视图——表头 + 节点行（拖动排序）。窄屏时整体横向可滑。
  Widget _buildTable(bool narrowTable, double tableWidth) {
    final header = Container(
      key: _headerKey,
      margin: _glass
          ? EdgeInsets.zero
          : ThemeDefine.isCardRowLayout
              ? const EdgeInsets.fromLTRB(8, 8, 8, 2)
              : EdgeInsets.zero,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(
            ThemeDefine.isCardRowLayout ? ThemeDefine.appearanceRadius : 0),
        color: _themed
            ? Colors.transparent
            : ThemeDefine.webThead(context).withAlpha(
                SettingManager.getConfig().uiScreen.getServerTableAlpha()),
        border: ThemeDefine.isCardRowLayout
            ? null
            : Border(
                bottom: BorderSide(
                    color: ThemeDefine.appearanceLayout == "navy"
                        ? ThemeDefine.accentColor(context)
                        : ThemeDefine.webBorder(context)),
              ),
      ),
      child: Row(
        children: [
          for (int i = 0; i < _visibleColumns.length; i++)
            _headerCell(
              _visibleColumns[i].$1,
              _visibleColumns[i].$2,
              isLast: i == _visibleColumns.length - 1,
            ),
        ],
      ),
    );
    final rows = ReorderableListView.builder(
      scrollController: widget.scrollController,
      // kav2：底部留 16px 空位（aa 2026-12-08：窄屏底部那条 10px
      // 横向滚动条盖住了最后一行节点，往下移、不要盖在节点上；12px
      // 时只剩 2px 空隙、看着还是贴着，aa 21:19 说拖动条再往下移
      // 点，收到 16px、空隙 6px）。滚动条是盖在滚动区底边上的，
      // 列表底部多 16px 空位，滚动条就压在空位上，不压节点。
      padding: const EdgeInsets.only(bottom: 16),
      // kav2：框选进行中锁住滚动，不然拖框选的同时列表跟着滚。
      physics: _marqueeScrollLock
          ? const NeverScrollableScrollPhysics()
          : null,
      buildDefaultDragHandles: false,
      itemCount: _orderedServers.length,
      onReorderItem: (oldIndex, newIndex) {
        setState(() {
          final server = _orderedServers.removeAt(oldIndex);
          _orderedServers.insert(newIndex, server);
          // kav2：手动拖动后顺序就是拖出来的，不再是按延迟排的，
          // 排序图标恢复未激活、恢复原样的快照作废。
          _latencySortMode = _LatencySortMode.none;
          _originalOrder = [];
        });
        // kav2：行拖完把新顺序写回当前分组的 servers 列表并保存。
        _saveServerOrder();
      },
      itemBuilder: (context, index) {
        final server = _orderedServers[index];
        final isAlt = index.isOdd;
        // kav2：拖动排序只从类型这栏触发（aa 2026-12-08：之前整
        // 行都能拖，容易误拖）。_RowDragStartListener 改包在 _row 里的
        // 类型格上（鼠标按住直接拖，触屏长按拖），这里不再包整行；24px
        // 拖动把手也去掉（类型格就是拖动区），表头那 24px 空位同步删
        // 掉，列不错位。快速点选/双击/框选不受影响。
        // kav2：安卓整行长按拖动排序（aa 2026-12-12）：触屏走
        // Delayed 长按识别器，单击选中、双击启动、上下滑动滚动都
        // 不受影响；桌面仍只从类型格拖（防误拖），这里不包整行。
        return Container(
          key: _itemKeyFor(server.tag),
          child: Platform.isAndroid
              ? _RowDragStartListener(
                  index: index,
                  child: _row(server, isAlt, index),
                )
              : _row(server, isAlt, index),
        );
      },
    );
    // kav2：表头锁死——表头在滚动区外面固定不动，只有节点行滚动；
    // 窄屏时表头和行放进同一个横向 SingleChildScrollView，横向一起滑，
    // 列宽不错位；宽屏直接 Column[表头，Expanded(行)]。
    final table = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [header, Expanded(child: rows)],
    );
    // aa 2026-12-31: glass bottom scrollbar permanently
    // shown. RawScrollbar only paints a thumb when the
    // content can actually scroll, so A draws its own
    // track + thumb (8px square, same as the right bar);
    // with nothing to scroll the thumb fills the track.
    if (_glass) {
      return Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // aa 2027-01-01: the node panel left edge is
                // fixed dead against the left bar (the 4px
                // slit in home_screen). Dragging columns
                // longer/shorter only moves the right side;
                // a table narrower than the viewport must
                // stay left, never drift right and widen
                // the left gap.
                final viewport = constraints.maxWidth;
                final contentWidth =
                    tableWidth > viewport ? tableWidth : viewport;
                return SingleChildScrollView(
                  controller: _tableHorizontalController,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: contentWidth,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: tableWidth, child: table),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          _glassBottomScrollbar(),
        ],
      );
    }
    if (!narrowTable) {
      return table;
    }
    // kav2：窄屏时表格比窗口宽，底部加一条常显的横向滚动条
    // （aa 2026-12-07：节点下方增加拖动条，方便查看右侧被截掉的列），
    // 拖动条可以按住拖动横向滚动。
    // kav2：滚动条单独占一行（aa 2026-12-08：底部移动条往下移、
    // 不要盖在节点上、单独为一行）。之前只靠列表底部 16px 空位不够：
    // 滚到中间时，盖在底边上的滚动条照样压住当时在视口底边的那行
    // 节点。改成在 SingleChildScrollView 外包一层 12px 底部留白，
    // 滚动条画在 Scrollbar 底边、也就是这 12px 留白里，节点行在
    // 留白上面，任何滚动位置都不被盖住。
    // kav2：底部滑动条改绿色，与右侧滑动条同色（aa 2026-12-15）。
    return RawScrollbar(
      controller: _tableHorizontalController,
      thumbColor:
          ThemeDefine.accentColor(context).withValues(alpha: 0.55),
      thumbVisibility: true,
      // aa 2026-12-31: glass bottom scrollbar thinner (10 too thick).
      thickness: _glass ? 8 : 10,
      radius: Radius.circular(_glass ? 0 : 5),
      child: Padding(
        // kav2：底部横向滑动条再往下挪，留白 12→18，不盖节点信息（aa 2026-12-15）。
        padding: const EdgeInsets.only(bottom: 18),
        child: SingleChildScrollView(
          controller: _tableHorizontalController,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: table,
          ),
        ),
      ),
    );
  }

  Widget _glassBottomScrollbar() {
    return SizedBox(
      height: 18,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.maxWidth;
          return AnimatedBuilder(
            animation: _tableHorizontalController,
            builder: (context, _) {
              double thumbWidth = viewport;
              double thumbLeft = 0;
              double maxExtent = 0;
              if (_tableHorizontalController.hasClients) {
                final position = _tableHorizontalController.position;
                maxExtent = position.maxScrollExtent;
                if (maxExtent > 0) {
                  thumbWidth =
                      viewport * viewport / (viewport + maxExtent);
                  if (thumbWidth < 40) thumbWidth = 40;
                  thumbLeft = (viewport - thumbWidth) *
                      (position.pixels / maxExtent).clamp(0.0, 1.0);
                }
              }
              void jumpToFraction(double fraction) {
                if (maxExtent <= 0 ||
                    !_tableHorizontalController.hasClients) {
                  return;
                }
                _tableHorizontalController
                    .jumpTo(maxExtent * fraction.clamp(0.0, 1.0));
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  if (viewport > thumbWidth) {
                    jumpToFraction(
                        (details.localPosition.dx - thumbWidth / 2) /
                            (viewport - thumbWidth));
                  }
                },
                onHorizontalDragUpdate: (details) {
                  if (maxExtent <= 0 ||
                      viewport <= thumbWidth ||
                      !_tableHorizontalController.hasClients) {
                    return;
                  }
                  final position = _tableHorizontalController.position;
                  _tableHorizontalController.jumpTo(
                    (position.pixels +
                            details.delta.dx *
                                maxExtent /
                                (viewport - thumbWidth))
                        .clamp(0.0, maxExtent),
                  );
                },
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 5,
                      height: 8,
                      child: Container(
                        color: ThemeDefine.panelColor(
                            _glassLight
                                ? const Color(0x262E7D6B)
                                : const Color(0x3378FFD7)),
                      ),
                    ),
                    Positioned(
                      left: thumbLeft,
                      top: 5,
                      width: thumbWidth,
                      height: 8,
                      child: Container(
                        color: ThemeDefine.accentColor(context)
                            .withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// kav2：九宫格显示方式栏——紧凑 120 / 宽松 198 / 自定义（滑块 105–340）。
  Widget _buildGridBar() {
    final accent = ThemeDefine.accentColor(context);
    final barTextStyle = TextStyle(
      fontSize: ThemeDefine.scaledFontSize(12),
      fontWeight: ThemeDefine.kFontWeightBody,
      color: ThemeDefine.bodyTextColor(context),
    );
    final barActiveTextStyle = TextStyle(
      fontSize: ThemeDefine.scaledFontSize(12),
      fontWeight: ThemeDefine.kFontWeightBody,
      color: accent,
    );
    Widget sizeButton(String label, double width) {
      final active = _gridCardWidth == width;
      return SizedBox(
        height: 24,
        child: TextButton(
          style: TextButton.styleFrom(
          // kav2：按钮横向内边距 8 → 3（aa 2026-12-14：拖动条
            // 加长后排序图标被挤出手机屏，九宫格栏各项间距调小）。
            padding: const EdgeInsets.symmetric(horizontal: 3),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: active ? accent : null,
            foregroundColor: active ? Colors.white : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          onPressed: () {
            setState(() {
              _gridCardWidth = width;
            });
            _saveGridCardWidth();
          },
          child: Text(
            label,
            style: active
                ? barActiveTextStyle.copyWith(color: Colors.white)
                : barTextStyle,
          ),
        ),
      );
    }

    // Redesigned grid bar (aa 2026-12-14): one compact row, no
    // horizontal scrolling, slider shrinks so the latency test and
    // sort icons always stay visible on phones.
    return Row(
      children: [
        Container(
          height: 26,
          decoration: BoxDecoration(
            color: ThemeDefine.webPanel(context),
            border: Border.all(color: ThemeDefine.webBorder(context)),
            borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              sizeButton("紧凑", ThemeDefine.kGridCardWidthCompact),
              Container(
                width: 1,
                height: 16,
                color: ThemeDefine.webBorder(context),
              ),
              sizeButton("宽松", ThemeDefine.kGridCardWidthLoose),
            ],
          ),
        ),
        const SizedBox(width: 1),
        // kav2：拖动条最宽 112（aa 2026-12-14 加长），手机窄屏
        // 时自动缩短，保证后面时钟与排序图标始终显示出来。
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 112),
            child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: _gridCardWidth,
              min: ThemeDefine.kGridCardWidthMin,
              max: ThemeDefine.kGridCardWidthMax,
              onChanged: (value) {
                setState(() {
                  _gridCardWidth = value;
                });
              },
              onChangeEnd: (_) => _saveGridCardWidth(),
            ),
            ),
          ),
        ),
        Container(
          height: 26,
          padding: const EdgeInsets.only(left: 4, right: 0),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: ThemeDefine.webPanel(context),
            border: Border.all(color: ThemeDefine.webBorder(context)),
            borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "${_gridCardWidth.round()}",
                style: barTextStyle,
              ),
              const SizedBox(width: 1),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () {
                      setState(() {
                        _gridCardWidth = (_gridCardWidth + 1).clamp(
                          ThemeDefine.kGridCardWidthMin,
                          ThemeDefine.kGridCardWidthMax,
                        );
                      });
                      _saveGridCardWidth();
                    },
                    child: SizedBox(
                      width: 12,
                      height: 11,
                      child: Icon(
                        Icons.keyboard_arrow_up,
                        size: 11,
                        color: ThemeDefine.bodyTextColor(context),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      setState(() {
                        _gridCardWidth = (_gridCardWidth - 1).clamp(
                          ThemeDefine.kGridCardWidthMin,
                          ThemeDefine.kGridCardWidthMax,
                        );
                      });
                      _saveGridCardWidth();
                    },
                    child: SizedBox(
                      width: 12,
                      height: 11,
                      child: Icon(
                        Icons.keyboard_arrow_down,
                        size: 11,
                        color: ThemeDefine.bodyTextColor(context),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        // kav2：时钟与排序图标在九宫格栏里各收窄到 26 宽
        // （aa 2026-12-14：各项间距调小，排序图标要显示出来）；
        // 列表表头那两颗不受影响。
        // kav2：测延迟与排序图标整体往右挪 12px，与左边数值框
        // 拉开距离（aa 2026-12-15：靠太近不美观）；滑块是 Flexible
        // 会自动缩短，排序图标不会被挤出屏幕。
        const SizedBox(width: 12),
        SizedBox(width: 26, height: 30, child: _latencyTestButton()),
        SizedBox(width: 26, height: 30, child: _latencySortButton()),
      ],
    );
  }

  /// kav2：九宫格视图（网页版效果图）。调整栏锁死在上面不动，
  /// 只有卡片在滚动区里滚（以前 shrinkWrap + 不可滚，全靠外层带整卡滚）。
  Widget _buildGrid() {
    // Active-row gradient state is list-only; do not let the
    // last list row leak semibold type text into grid cards.
    _glassRowState = 0;
    return GridView.builder(
      controller: widget.scrollController,
      // kav2：框选进行中锁住滚动，不然拖框选的同时九宫格跟着滚。
      physics: _marqueeScrollLock
          ? const NeverScrollableScrollPhysics()
          : null,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: _gridCardWidth,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: _gridCardWidth / 92,
      ),
      itemCount: _orderedServers.length,
      itemBuilder: (context, index) => _gridCard(_orderedServers[index]),
    );
  }

  /// kav2：九宫格卡片——旗帜+别名 / 类型标签+IP 同行底部对齐 / 延迟+测延迟。
  /// 没有地区旗帜资源时显示地球图标（网页版同款 fallback）。
  /// Ctrl+A 多选的卡片是浅色主题色底 + 主题色边框，和当前节点的
  /// 实心主题色底区分开。
  Widget _gridCard(ProxyConfig server) {
    final selected = server.tag == widget.currentTag;
    final multiSelected = _multiSelectedTags.contains(_selKey(server));
    // kav2：单点卡片也显示淡绿色（aa 2026-12-08 第 6 点，与
    // 列表一致）。单击只设 _selectedTag、同时清掉多选，之前卡片没
    // 背景、跟没点过一样；现在单点卡片也给 0.25 淡绿底（跟多选同
    // 色），当前节点仍是实心绿、不冲突。
    final singleSelected = server.tag == _selectedTag;
    // kav2：拖动中的卡片半透明，悬停的卡片描粗边框当落点指示。
    final isDragged = _gridDragTag == server.tag;
    final isDropTarget = _gridDropIndex >= 0 &&
        _gridDropIndex < _orderedServers.length &&
        _orderedServers[_gridDropIndex].tag == server.tag &&
        !isDragged;
    final accent = ThemeDefine.accentColor(context);
    final (latencyText, latencyColor) =
        ServerTableCard.latencyStyleOf(server.latency, context);
    final isTesting =
        _testingTag == "${server.groupid}|${server.tag}" || _testingTags.contains("${server.groupid}|${server.tag}");
    final Color textColor = selected
        ? ThemeDefine.selectedTextColor(context)
        : ThemeDefine.bodyTextColor(context);
    // kav2：长按拖动排序——卡片上按住 400ms 后拖动换位；
    // 快速点选/双击/滚动不受影响；按住不动松开是长按开右键菜单。
    return Opacity(
      opacity: isDragged ? 0.4 : 1.0,
      child: RawGestureDetector(
        key: _itemKeyFor(server.tag),
        gestures: <Type, GestureRecognizerFactory>{
          _GridDragRecognizer: GestureRecognizerFactoryWithHandlers<
              _GridDragRecognizer>(
            () => _GridDragRecognizer(),
            (_GridDragRecognizer instance) {
              instance.dragServer = server;
              instance.onDragStart = _onGridDragStart;
              instance.onDragUpdate = _onGridDragUpdate;
              instance.onDragEnd = _onGridDragEnd;
              instance.onDragCancel = _onGridDragCancel;
              instance.onLongPress = (position) {
                _secondaryTapPosition = position;
                _showRowMenu(server);
              };
            },
          ),
        },
        child: Material(
      color: selected
          ? accent
          : (multiSelected || singleSelected)
              ? accent.withValues(alpha: 0.25)
              : ThemeDefine.webPanel(context).withAlpha(
                  SettingManager.getConfig().uiScreen.getServerTableAlpha(),
                ),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        // kav2：卡片墨色全透明（aa 2026-12-09：跟列表行一样，
        // 点卡片后 hover/splash 会把淡绿/实心绿盖黑；墨色透明后
        // 绿底直接露出来，点完立刻绿）。
        hoverColor: Colors.transparent,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        focusColor: Colors.transparent,
        onTap: () => _handleNodeTap(server),
        onTapDown: (details) {
          _captureModifiers();
          _secondaryTapPosition = details.globalPosition;
        },
        onDoubleTap: () => Platform.isAndroid
                ? _showRowMenu(server, forceSingle: true)
                : widget.onSelectServer(server),
        onSecondaryTapDown: (details) {
          _secondaryTapPosition = details.globalPosition;
        },
        onSecondaryTap: () => _showRowMenu(server),
        onLongPress: () => _showRowMenu(server),
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
          decoration: BoxDecoration(
            border: Border.all(
              color: isDropTarget
                  ? accent
                  : multiSelected
                      ? accent
                      : ThemeDefine.webBorderSoft(context),
              width: isDropTarget ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  // KA-V2：九宫格国旗（网页版效果图：卡片顶部国旗+节点名，
                  // 认不到地区显示地球图标；按“关键词 → IP 归属 → 域名兜底”识别）。
                  ServerFlag(
                    tag: server.tag,
                    server: server.server,
                    outletRegion: server.outletregion,
                    height: _gridFlagHeight,
                    fallbackColor: textColor,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      server.tag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: ThemeDefine.scaledFontSize(13),
                        fontWeight: ThemeDefine.kFontWeightBody,
                        color: textColor,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: ThemeDefine.webProtoBg(context),
                      borderRadius: BorderRadius.circular(ThemeDefine.appearanceRadius),
                    ),
                    child: Text(
                      server.getShowType().toLowerCase(),
                      style: TextStyle(
                        fontSize: ThemeDefine.scaledFontSize(11),
                        fontWeight: ThemeDefine.kFontWeightSecondary,
                        color: ThemeDefine.webProtoText(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      server.server,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: ThemeDefine.scaledFontSize(11),
                        fontWeight: ThemeDefine.kFontWeightSecondary,
                        color: textColor,
                        fontFamily: "Cascadia Mono",
                        fontFamilyFallback: const [
                          "Consolas",
                          "SF Mono",
                          "monospace",
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  isTesting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          latencyText,
                          style: TextStyle(
                            fontSize: ThemeDefine.scaledFontSize(14),
                            fontWeight: ThemeDefine.kFontWeightBody,
                            color: latencyColor,
                          ),
                        ),
                  const Spacer(),
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: "测延迟",
                      iconSize: 16,
                      icon: const Icon(Icons.bolt, color: Colors.amber),
                      onPressed: isTesting ? null : () => _testOne(server),
                    ),
                  ),
                ],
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

class HomeWidgets {
  static List<String> getAllWidgetIds() {
    List<String> ids = [];

    if (RunTimeInfoCard.supportedCurrentPlatfrom()) {
      ids.add(RunTimeInfoCard.id());
    }
    if (ConnectionsInfoCard.supportedCurrentPlatfrom()) {
      ids.add(ConnectionsInfoCard.id());
    }
    if (OutletIpByCurrentSelectedInfoCard.supportedCurrentPlatfrom()) {
      ids.add(OutletIpByCurrentSelectedInfoCard.id());
    }
    /*if (OutletIpByDirectInfoCard.supportedCurrentPlatfrom()) {
      ids.add(OutletIpByDirectInfoCard.id());
    }*/
    if (TrafficTotalInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficTotalInfoCard.id());
    }
    if (TrafficProxyInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficProxyInfoCard.id());
    }
    if (TrafficSpeedInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficSpeedInfoCard.id());
    }
    if (MemoryInfoCard.supportedCurrentPlatfrom()) {
      ids.add(MemoryInfoCard.id());
    }
    if (ProfileSubTrafficInfoCard.supportedCurrentPlatfrom()) {
      ids.add(ProfileSubTrafficInfoCard.id());
    }
    if (OutboundModeCard.supportedCurrentPlatfrom()) {
      ids.add(OutboundModeCard.id());
    }
    if (TunCard.supportedCurrentPlatfrom()) {
      ids.add(TunCard.id());
    }
    if (TunRouteExclusionCard.supportedCurrentPlatfrom()) {
      ids.add(TunRouteExclusionCard.id());
    }
    if (SystemProxyCard.supportedCurrentPlatfrom()) {
      ids.add(SystemProxyCard.id());
    }
    if (SystemProxyBypassCard.supportedCurrentPlatfrom()) {
      ids.add(SystemProxyBypassCard.id());
    }
    if (MyProfilesCard.supportedCurrentPlatfrom()) {
      ids.add(MyProfilesCard.id());
    }
    if (AddProfileCard.supportedCurrentPlatfrom()) {
      ids.add(AddProfileCard.id());
    }
    if (PerAppCard.supportedCurrentPlatfrom()) {
      ids.add(PerAppCard.id());
    }
    if (DNSCard.supportedCurrentPlatfrom()) {
      ids.add(DNSCard.id());
    }
    if (DiversionCard.supportedCurrentPlatfrom()) {
      ids.add(DiversionCard.id());
    }
    if (DiversionRulesCard.supportedCurrentPlatfrom()) {
      ids.add(DiversionRulesCard.id());
    }
    if (NetcheckCard.supportedCurrentPlatfrom()) {
      ids.add(NetcheckCard.id());
    }
    if (SpeedTestCard.supportedCurrentPlatfrom()) {
      ids.add(SpeedTestCard.id());
    }
    if (MyLinkCard.supportedCurrentPlatfrom()) {
      ids.add(MyLinkCard.id());
    }
    if (AppleTVCard.supportedCurrentPlatfrom()) {
      ids.add(AppleTVCard.id());
    }
    if (HtmlBoardCard.supportedCurrentPlatfrom()) {
      ids.add(HtmlBoardCard.id());
    }
    if (NetShareCard.supportedCurrentPlatfrom()) {
      ids.add(NetShareCard.id());
    }
    if (StatisticsAndAnalysisCard.supportedCurrentPlatfrom()) {
      ids.add(StatisticsAndAnalysisCard.id());
    }
    if (BackupAndSyncCard.supportedCurrentPlatfrom()) {
      ids.add(BackupAndSyncCard.id());
    }

    return ids;
  }

  static IconData? getWidgetIconById(BuildContext context, String id) {
    if (RunTimeInfoCard.id() == id) {
      return Icons.access_time_outlined;
    }
    if (ConnectionsInfoCard.id() == id) {
      return Icons.monitor_outlined;
    }
    if (OutletIpByCurrentSelectedInfoCard.id() == id) {
      return Icons.location_pin;
    }
    /*if (OutletIpByDirectInfoCard.id() == id) {
      return Icons.location_pin;
    }*/

    if (TrafficTotalInfoCard.id() == id) {
      return Icons.data_saver_off;
    }
    if (TrafficProxyInfoCard.id() == id) {
      return Icons.data_saver_off;
    }
    if (TrafficSpeedInfoCard.id() == id) {
      return Icons.speed;
    }
    if (MemoryInfoCard.id() == id) {
      return Icons.memory;
    }
    if (ProfileSubTrafficInfoCard.id() == id) {
      return Icons.list_alt_outlined;
    }
    if (OutboundModeCard.id() == id) {
      return null;
    }
    if (TunCard.id() == id) {
      return Icons.stacked_line_chart;
    }
    if (TunRouteExclusionCard.id() == id) {
      return Icons.stacked_line_chart;
    }
    if (SystemProxyCard.id() == id) {
      return Icons.shuffle;
    }
    if (SystemProxyBypassCard.id() == id) {
      return Icons.shuffle;
    }
    if (MyProfilesCard.id() == id) {
      return Icons.list_alt_outlined;
    }
    if (AddProfileCard.id() == id) {
      return Icons.add_outlined;
    }
    if (PerAppCard.id() == id) {
      return Icons.merge_type_outlined;
    }
    if (DNSCard.id() == id) {
      return Icons.dns_outlined;
    }
    if (DiversionCard.id() == id) {
      return Icons.alt_route_outlined;
    }
    if (DiversionRulesCard.id() == id) {
      return Icons.alt_route_outlined;
    }
    if (NetcheckCard.id() == id) {
      return Icons.network_check_outlined;
    }
    if (SpeedTestCard.id() == id) {
      return Icons.speed_outlined;
    }
    if (MyLinkCard.id() == id) {
      return Icons.link_outlined;
    }
    if (AppleTVCard.id() == id) {
      return Icons.live_tv_outlined;
    }
    if (HtmlBoardCard.id() == id) {
      return Icons.dashboard_outlined;
    }
    if (NetShareCard.id() == id) {
      return Icons.cast_connected_outlined;
    }
    if (StatisticsAndAnalysisCard.id() == id) {
      return Icons.show_chart_outlined;
    }
    if (BackupAndSyncCard.id() == id) {
      return Icons.cloud_sync_outlined;
    }

    return null;
  }

  static String getWidgetNameById(BuildContext context, String id) {
    if (RunTimeInfoCard.id() == id) {
      return t.meta.runDuration;
    }
    if (ConnectionsInfoCard.id() == id) {
      return t.meta.connect;
    }
    if (OutletIpByCurrentSelectedInfoCard.id() == id) {
      return t.meta.outletIpByCurrentSelected;
    }
    /*if (OutletIpByDirectInfoCard.id() == id) {
      return t.meta.outletIpByDirect;
    }*/

    if (TrafficTotalInfoCard.id() == id) {
      return t.meta.trafficTotal;
    }
    if (TrafficProxyInfoCard.id() == id) {
      return t.meta.trafficProxy;
    }
    if (TrafficSpeedInfoCard.id() == id) {
      return t.meta.netSpeed;
    }
    if (MemoryInfoCard.id() == id) {
      return t.meta.memory;
    }
    if (ProfileSubTrafficInfoCard.id() == id) {
      return t.meta.currentProfile;
    }
    if (OutboundModeCard.id() == id) {
      return t.meta.outboundMode;
    }
    if (TunCard.id() == id) {
      return "TUN";
    }
    if (TunRouteExclusionCard.id() == id) {
      return "TUN-${t.SettingsScreen.tunRouteExclude}";
    }
    if (SystemProxyCard.id() == id) {
      return t.meta.systemProxy;
    }
    if (SystemProxyBypassCard.id() == id) {
      return PlatformUtils.isPC()
          ? t.SettingsScreen.bypassSystemProxy
          : t.SettingsScreen.tunAllowBypassHttpProxy;
    }
    if (MyProfilesCard.id() == id) {
      return t.meta.myProfiles;
    }
    if (AddProfileCard.id() == id) {
      return t.meta.addProfile;
    }
    if (PerAppCard.id() == id) {
      return t.PerAppAndroidScreen.title;
    }
    if (DNSCard.id() == id) {
      return t.meta.dns;
    }
    if (DiversionCard.id() == id) {
      return t.meta.diversion;
    }
    if (DiversionRulesCard.id() == id) {
      return t.meta.diversionRules;
    }
    if (NetcheckCard.id() == id) {
      return t.NetCheckScreen.title;
    }
    if (SpeedTestCard.id() == id) {
      return t.SettingsScreen.speedTest;
    }
    if (MyLinkCard.id() == id) {
      return t.SettingsScreen.myLink;
    }
    if (AppleTVCard.id() == id) {
      return t.meta.appleTV;
    }
    if (HtmlBoardCard.id() == id) {
      return t.SettingsScreen.htmlBoard;
    }
    if (NetShareCard.id() == id) {
      return t.SettingsScreen.networkShare;
    }
    if (StatisticsAndAnalysisCard.id() == id) {
      return t.meta.statisticsAndAnalysis;
    }
    if (BackupAndSyncCard.id() == id) {
      return t.meta.backupAndSync;
    }

    return "";
  }

  static List<String> getDefaultWidgetIds() {
    List<String> ids = [];

    if (RunTimeInfoCard.supportedCurrentPlatfrom()) {
      ids.add(RunTimeInfoCard.id());
    }
    if (ConnectionsInfoCard.supportedCurrentPlatfrom()) {
      ids.add(ConnectionsInfoCard.id());
    }
    if (TrafficTotalInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficTotalInfoCard.id());
    }
    if (TrafficSpeedInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficSpeedInfoCard.id());
    }
    if (ProfileSubTrafficInfoCard.supportedCurrentPlatfrom()) {
      ids.add(ProfileSubTrafficInfoCard.id());
    }
    if (OutboundModeCard.supportedCurrentPlatfrom()) {
      ids.add(OutboundModeCard.id());
    }
    /*if (TunCard.supportedCurrentPlatfrom()) {
    ids.add(TunCard.id());
  }*/
    if (SystemProxyCard.supportedCurrentPlatfrom()) {
      ids.add(SystemProxyCard.id());
    }
    if (MyProfilesCard.supportedCurrentPlatfrom()) {
      ids.add(MyProfilesCard.id());
    }
    if (AddProfileCard.supportedCurrentPlatfrom()) {
      ids.add(AddProfileCard.id());
    }
    if (PerAppCard.supportedCurrentPlatfrom()) {
      ids.add(PerAppCard.id());
    }
    if (DNSCard.supportedCurrentPlatfrom()) {
      ids.add(DNSCard.id());
    }
    if (DiversionCard.supportedCurrentPlatfrom()) {
      ids.add(DiversionCard.id());
    }
    if (DiversionRulesCard.supportedCurrentPlatfrom()) {
      ids.add(DiversionRulesCard.id());
    }
    if (NetcheckCard.supportedCurrentPlatfrom()) {
      ids.add(NetcheckCard.id());
    }
    if (SpeedTestCard.supportedCurrentPlatfrom()) {
      ids.add(SpeedTestCard.id());
    }
    /*if (MyLinkCard.supportedCurrentPlatfrom()) {
      ids.add(MyLinkCard.id());
    }*/
    if (AppleTVCard.supportedCurrentPlatfrom()) {
      ids.add(AppleTVCard.id());
    }
    if (StatisticsAndAnalysisCard.supportedCurrentPlatfrom()) {
      ids.add(StatisticsAndAnalysisCard.id());
    }
    if (BackupAndSyncCard.supportedCurrentPlatfrom()) {
      ids.add(BackupAndSyncCard.id());
    }

    return ids;
  }

  static List<String> getDefaultAppleTVWidgetIds() {
    List<String> ids = [];

    if (RunTimeInfoCard.supportedCurrentPlatfrom()) {
      ids.add(RunTimeInfoCard.id());
    }
    if (ConnectionsInfoCard.supportedCurrentPlatfrom()) {
      ids.add(ConnectionsInfoCard.id());
    }
    if (TrafficTotalInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficTotalInfoCard.id());
    }
    if (TrafficProxyInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficProxyInfoCard.id());
    }
    if (TrafficSpeedInfoCard.supportedCurrentPlatfrom()) {
      ids.add(TrafficSpeedInfoCard.id());
    }
    if (MemoryInfoCard.supportedCurrentPlatfrom()) {
      ids.add(MemoryInfoCard.id());
    }

    return ids;
  }

  static GridItem? createWidget(String id, HomeWidgetOptions options) {
    if (RunTimeInfoCard.id() == id &&
        options.runtimeInfo != null &&
        RunTimeInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: RunTimeInfoCard.crossAxisCellCount(),
        id: id,
        child: RunTimeInfoCard(
          key: options.runtimeInfo!.key,
          notifier: options.runtimeInfo!.notifier,
          onPressed: options.runtimeInfo!.onPressed,
          onLongPress: options.runtimeInfo!.onLongPress,
          focusNode: options.runtimeInfo!.focusNode,
        ),
      );
    }
    if (MemoryInfoCard.id() == id &&
        options.memoryInfo != null &&
        MemoryInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: MemoryInfoCard.crossAxisCellCount(),
        id: id,
        child: MemoryInfoCard(
          key: options.memoryInfo!.key,
          notifier: options.memoryInfo!.notifier,
          onPressed: options.memoryInfo!.onPressed,
          onLongPress: options.memoryInfo!.onLongPress,
          focusNode: options.memoryInfo!.focusNode,
        ),
      );
    }
    if (ConnectionsInfoCard.id() == id &&
        options.connectionsInfo != null &&
        ConnectionsInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: ConnectionsInfoCard.crossAxisCellCount(),
        id: id,
        child: ConnectionsInfoCard(
          key: options.connectionsInfo!.key,
          notifier: options.connectionsInfo!.notifier,
          onPressed: options.connectionsInfo!.onPressed,
          onLongPress: options.connectionsInfo!.onLongPress,
          focusNode: options.connectionsInfo!.focusNode,
        ),
      );
    }

    if (OutletIpByCurrentSelectedInfoCard.id() == id &&
        options.outletIpByCurrentSelectedInfo != null &&
        OutletIpByCurrentSelectedInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount:
            OutletIpByCurrentSelectedInfoCard.crossAxisCellCount(),
        id: id,
        child: OutletIpByCurrentSelectedInfoCard(
          key: options.outletIpByCurrentSelectedInfo!.key,
          notifier: options.outletIpByCurrentSelectedInfo!.notifier,
          onPressed: options.outletIpByCurrentSelectedInfo!.onPressed,
          onLongPress: options.outletIpByCurrentSelectedInfo!.onLongPress,
          focusNode: options.outletIpByCurrentSelectedInfo!.focusNode,
        ),
      );
    }

    /* if (OutletIpByDirectInfoCard.id() == id &&
        options.outletIpByDirectInfo != null &&
        OutletIpByDirectInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
          crossAxisCellCount: OutletIpByDirectInfoCard.crossAxisCellCount(),
          id: id,
          child: OutletIpByDirectInfoCard(
            key: options.outletIpByDirectInfo!.key,
            notifier: options.outletIpByDirectInfo!.notifier,
            onPressed: options.outletIpByDirectInfo!.onPressed,
            onLongPress: options.outletIpByDirectInfo!.onLongPress,
            focusNode: options.outletIpByDirectInfo!.focusNode,
          ));
    }*/

    if (TrafficTotalInfoCard.id() == id &&
        options.trafficTotalInfo != null &&
        TrafficTotalInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: TrafficTotalInfoCard.crossAxisCellCount(),
        id: id,
        child: TrafficTotalInfoCard(
          key: options.trafficTotalInfo!.key,
          notifier: options.trafficTotalInfo!.notifier,
          notifier2: options.trafficTotalInfo!.notifier2,
          onPressed: options.trafficTotalInfo!.onPressed,
          onLongPress: options.trafficTotalInfo!.onLongPress,
          focusNode: options.trafficTotalInfo!.focusNode,
        ),
      );
    }
    if (TrafficProxyInfoCard.id() == id &&
        options.trafficProxyInfo != null &&
        TrafficProxyInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: TrafficProxyInfoCard.crossAxisCellCount(),
        id: id,
        child: TrafficProxyInfoCard(
          key: options.trafficProxyInfo!.key,
          notifier: options.trafficProxyInfo!.notifier,
          notifier2: options.trafficProxyInfo!.notifier2,
          onPressed: options.trafficProxyInfo!.onPressed,
          onLongPress: options.trafficProxyInfo!.onLongPress,
          focusNode: options.trafficProxyInfo!.focusNode,
        ),
      );
    }
    if (TrafficSpeedInfoCard.id() == id &&
        options.trafficSpeedInfo != null &&
        TrafficSpeedInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: TrafficSpeedInfoCard.crossAxisCellCount(),
        id: id,
        child: TrafficSpeedInfoCard(
          key: options.trafficSpeedInfo!.key,
          notifier: options.trafficSpeedInfo!.notifier,
          notifier2: options.trafficSpeedInfo!.notifier2,
          onPressed: options.trafficSpeedInfo!.onPressed,
          onLongPress: options.trafficSpeedInfo!.onLongPress,
          focusNode: options.trafficSpeedInfo!.focusNode,
        ),
      );
    }
    if (ProfileSubTrafficInfoCard.id() == id &&
        options.profileSubTraffic != null &&
        ProfileSubTrafficInfoCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: ProfileSubTrafficInfoCard.crossAxisCellCount(),
        id: id,
        child: ProfileSubTrafficInfoCard(
          key: options.profileSubTraffic!.key,
          groupidNotifier: options.profileSubTraffic!.notifier,
          focusNode: options.profileSubTraffic!.focusNode,
        ),
      );
    }
    if (OutboundModeCard.id() == id &&
        options.outboundMode != null &&
        OutboundModeCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: OutboundModeCard.crossAxisCellCount(),
        id: id,
        child: OutboundModeCard(
          key: options.outboundMode!.key,
          onChanged: options.outboundMode!.onChanged,
          focusNode: options.outboundMode!.focusNode,
        ),
      );
    }

    if (TunCard.id() == id &&
        options.tun != null &&
        TunCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: TunCard.crossAxisCellCount(),
        id: id,
        child: TunCard(
          key: options.tun!.key,
          onAfterPressed: options.tun!.onAfterPressed,
          onValueChanged: options.tun!.onChanged,
          focusNode: options.tun!.focusNode,
        ),
      );
    }
    if (TunRouteExclusionCard.id() == id &&
        options.tunRouteExclusion != null &&
        TunRouteExclusionCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: TunRouteExclusionCard.crossAxisCellCount(),
        id: id,
        child: TunRouteExclusionCard(
          key: options.tunRouteExclusion!.key,
          onAfterPressed: options.tunRouteExclusion!.onAfterPressed,
          onValueChanged: options.tunRouteExclusion!.onChanged,
          focusNode: options.tunRouteExclusion!.focusNode,
        ),
      );
    }
    if (SystemProxyCard.id() == id &&
        options.systemProxy != null &&
        SystemProxyCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: SystemProxyCard.crossAxisCellCount(),
        id: id,
        child: SystemProxyCard(
          key: options.systemProxy!.key,
          onAfterPressed: options.systemProxy!.onAfterPressed,
          onValueChanged: options.systemProxy!.onChanged,
          focusNode: options.systemProxy!.focusNode,
        ),
      );
    }
    if (SystemProxyBypassCard.id() == id &&
        options.systemProxyBypass != null &&
        SystemProxyBypassCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: SystemProxyBypassCard.crossAxisCellCount(),
        id: id,
        child: SystemProxyBypassCard(
          key: options.systemProxyBypass!.key,
          onAfterPressed: options.systemProxyBypass!.onAfterPressed,
          onValueChanged: options.systemProxyBypass!.onChanged,
          focusNode: options.systemProxyBypass!.focusNode,
        ),
      );
    }
    if (MyProfilesCard.id() == id &&
        options.myProfiles != null &&
        MyProfilesCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: MyProfilesCard.crossAxisCellCount(),
        id: id,
        child: MyProfilesCard(
          key: options.myProfiles!.key,
          onPressed: options.myProfiles!.onPressed,
          onLongPress: options.myProfiles!.onLongPress,
          focusNode: options.myProfiles!.focusNode,
        ),
      );
    }
    if (AddProfileCard.id() == id &&
        options.addProfile != null &&
        AddProfileCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: AddProfileCard.crossAxisCellCount(),
        id: id,
        child: AddProfileCard(
          key: options.addProfile!.key,
          onPressed: options.addProfile!.onPressed,
          onLongPress: options.addProfile!.onLongPress,
          focusNode: options.addProfile!.focusNode,
        ),
      );
    }
    if (PerAppCard.id() == id &&
        options.perapp != null &&
        PerAppCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: PerAppCard.crossAxisCellCount(),
        id: id,
        child: PerAppCard(
          key: options.perapp!.key,
          onPressed: options.perapp!.onPressed,
          onLongPress: options.perapp!.onLongPress,
          focusNode: options.perapp!.focusNode,
        ),
      );
    }
    if (DNSCard.id() == id &&
        options.dns != null &&
        DNSCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: DNSCard.crossAxisCellCount(),
        id: id,
        child: DNSCard(
          key: options.dns!.key,
          onPressed: options.dns!.onPressed,
          onLongPress: options.dns!.onLongPress,
          focusNode: options.dns!.focusNode,
        ),
      );
    }
    if (DiversionCard.id() == id &&
        options.diversion != null &&
        DiversionCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: DiversionCard.crossAxisCellCount(),
        id: id,
        child: DiversionCard(
          key: options.diversion!.key,
          onPressed: options.diversion!.onPressed,
          onLongPress: options.diversion!.onLongPress,
          focusNode: options.diversion!.focusNode,
        ),
      );
    }
    if (DiversionRulesCard.id() == id &&
        options.diversionRules != null &&
        DiversionRulesCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: DiversionRulesCard.crossAxisCellCount(),
        id: id,
        child: DiversionRulesCard(
          key: options.diversionRules!.key,
          onPressed: options.diversionRules!.onPressed,
          onLongPress: options.diversionRules!.onLongPress,
          focusNode: options.diversionRules!.focusNode,
        ),
      );
    }
    if (NetcheckCard.id() == id &&
        options.netCheck != null &&
        NetcheckCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: NetcheckCard.crossAxisCellCount(),
        id: id,
        child: NetcheckCard(
          key: options.netCheck!.key,
          onPressed: options.netCheck!.onPressed,
          onLongPress: options.netCheck!.onLongPress,
          focusNode: options.netCheck!.focusNode,
        ),
      );
    }
    if (SpeedTestCard.id() == id &&
        options.speedtest != null &&
        SpeedTestCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: SpeedTestCard.crossAxisCellCount(),
        id: id,
        child: SpeedTestCard(
          key: options.speedtest!.key,
          onPressed: options.speedtest!.onPressed,
          onLongPress: options.speedtest!.onLongPress,
          focusNode: options.speedtest!.focusNode,
        ),
      );
    }
    if (MyLinkCard.id() == id &&
        options.myLink != null &&
        MyLinkCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: MyLinkCard.crossAxisCellCount(),
        id: id,
        child: MyLinkCard(
          key: options.myLink!.key,
          onPressed: options.myLink!.onPressed,
          onLongPress: options.myLink!.onLongPress,
          focusNode: options.myLink!.focusNode,
        ),
      );
    }
    if (AppleTVCard.id() == id &&
        options.appleTv != null &&
        AppleTVCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: AppleTVCard.crossAxisCellCount(),
        id: id,
        child: AppleTVCard(
          key: options.appleTv!.key,
          onPressed: options.appleTv!.onPressed,
          onLongPress: options.appleTv!.onLongPress,
          focusNode: options.appleTv!.focusNode,
        ),
      );
    }
    if (HtmlBoardCard.id() == id &&
        options.htmlBoard != null &&
        HtmlBoardCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: HtmlBoardCard.crossAxisCellCount(),
        id: id,
        child: HtmlBoardCard(
          key: options.htmlBoard!.key,
          onPressed: options.htmlBoard!.onPressed,
          onLongPress: options.htmlBoard!.onLongPress,
          focusNode: options.htmlBoard!.focusNode,
        ),
      );
    }
    if (NetShareCard.id() == id &&
        options.netshare != null &&
        NetShareCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: NetShareCard.crossAxisCellCount(),
        id: id,
        child: NetShareCard(
          key: options.netshare!.key,
          onPressed: options.netshare!.onPressed,
          onLongPress: options.netshare!.onLongPress,
          focusNode: options.netshare!.focusNode,
        ),
      );
    }
    if (StatisticsAndAnalysisCard.id() == id &&
        options.statistics != null &&
        StatisticsAndAnalysisCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: StatisticsAndAnalysisCard.crossAxisCellCount(),
        id: id,
        child: StatisticsAndAnalysisCard(
          key: options.statistics!.key,
          onPressed: options.statistics!.onPressed,
          onLongPress: options.statistics!.onLongPress,
          focusNode: options.statistics!.focusNode,
        ),
      );
    }
    if (BackupAndSyncCard.id() == id &&
        options.backupAndSync != null &&
        BackupAndSyncCard.supportedCurrentPlatfrom()) {
      return GridItem(
        crossAxisCellCount: BackupAndSyncCard.crossAxisCellCount(),
        id: id,
        child: BackupAndSyncCard(
          key: options.backupAndSync!.key,
          onPressed: options.backupAndSync!.onPressed,
          onLongPress: options.backupAndSync!.onLongPress,
          focusNode: options.backupAndSync!.focusNode,
        ),
      );
    }

    return null;
  }

  static List<GridItem> getWidgets(HomeWidgetOptions options) {
    final widgets = SettingManager.getConfig().uiScreen.widgets;
    final widgetIds = widgets.isEmpty ? getDefaultWidgetIds() : widgets;
    List<GridItem> items = [];
    for (var id in widgetIds) {
      final item = createWidget(id, options);
      if (item != null) {
        items.add(item);
      }
    }

    return items;
  }

  static List<GridItem> getAppleTVWidgets(HomeWidgetOptions options) {
    final widgetIds = getDefaultAppleTVWidgetIds();
    List<GridItem> items = [];
    for (var id in widgetIds) {
      final item = createWidget(id, options);
      if (item != null) {
        items.add(item);
      }
    }

    return items;
  }
}
