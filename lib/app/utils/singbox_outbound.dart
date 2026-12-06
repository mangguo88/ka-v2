// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 本文件复用 lib/app/utils/singbox_json.dart 里已有的 SingboxJson* 类
// （协议字段、toJson/fromJson、getRequired、编辑界面均从那里继承），
// 只补调用方用到的 SingboxOutbound* 包装类/容器类。
// 注意：lib/app/utils/singbox_config_builder.dart:536 另有一个同名极简
// SingboxOutboundOptions（只有 type/tag），与本文件的容器类重名；
// my_profiles_screen.dart 同时 import 两者，已在该文件用
// hide SingboxOutboundOptions 隐藏 builder 版，使名字指向本文件的容器类。
// server_manager.dart / setting_manager.dart 也同时 import 两者，
// 但不使用该名字，不受影响。

import 'package:flutter/material.dart';
import 'package:karing/app/utils/singbox_json.dart';
import 'package:karing/screens/group_item_creator.dart';
import 'package:karing/screens/group_item_options.dart';

enum SingboxOutboundType {
  shadowsocks(name: "shadowsocks"),
  shadowsocksr(name: "shadowsocksr"),
  shadowtls(name: "shadowtls"),
  vmess(name: "vmess"),
  vless(name: "vless"),
  trojan(name: "trojan"),
  socks(name: "socks"),
  http(name: "http"),
  hysteria(name: "hysteria"),
  hysteria2(name: "hysteria2"),
  wireguard(name: "wireguard"),
  tuic(name: "tuic"),
  tor(name: "tor"),
  ssh(name: "ssh"),
  anytls(name: "anytls"),
  naive(name: "naive"),
  snell(name: "snell"),
  tailscale(name: "tailscale"),
  openvpn(name: "openvpn-client"),
  mieru(name: "mieru"),
  sudoku(name: "sudoku"),
  trusttunnel(name: "trusttunnel"),
  masque(name: "masque");

  const SingboxOutboundType({required this.name});
  final String name;

  /// 调用方：lib/screens/my_profiles_screen.dart（新建节点时的类型选择器）。
  static List<String> getNames() {
    return values.map((e) => e.name).toList();
  }
}

// 以下 14 个协议在 singbox_json.dart 里已有对应的 SingboxJsonOutbound* 类，
// 这里只做一层改名包装，字段/序列化/编辑界面全部继承。
class SingboxOutboundShadowsocksOptions
    extends SingboxJsonOutboundShadowsocksOptions {}

class SingboxOutboundShadowsocksROptions
    extends SingboxJsonOutboundShadowsocksROptions {}

class SingboxOutboundShadowTLSOptions
    extends SingboxJsonOutboundShadowTLSOptions {}

class SingboxOutboundVMessOptions extends SingboxJsonOutboundVMessOptions {}

class SingboxOutboundVLESSOptions extends SingboxJsonOutboundVLESSOptions {}

class SingboxOutboundTrojanOptions extends SingboxJsonOutboundTrojanOptions {}

class SingboxOutboundSocksOptions extends SingboxJsonOutboundSocksOptions {}

class SingboxOutboundHTTPOptions extends SingboxJsonOutboundHTTPOptions {}

class SingboxOutboundHysteriaOptions
    extends SingboxJsonOutboundHysteriaOptions {}

class SingboxOutboundHysteria2Options
    extends SingboxJsonOutboundHysteria2Options {}

class SingboxOutboundWireGuardOptions
    extends SingboxJsonOutboundWireGuardOptions {}

class SingboxOutboundTUICOptions extends SingboxJsonOutboundTUICOptions {}

class SingboxOutboundTorOptions extends SingboxJsonOutboundTorOptions {}

class SingboxOutboundSSHOptions extends SingboxJsonOutboundSSHOptions {}

// 以下 9 个协议在 singbox_json.dart 里没有对应类，只按调用方用到的接口
// （server/server_port/getRequired/toJson/fromJson/编辑界面）做最小实现。
class SingboxOutboundAnyTlsOptions extends SingboxJsonServerOptions {
  static SingboxOutboundAnyTlsOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundAnyTlsOptions options = SingboxOutboundAnyTlsOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundNaiveOptions extends SingboxJsonServerOptions {
  static SingboxOutboundNaiveOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundNaiveOptions options = SingboxOutboundNaiveOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundSnellOptions extends SingboxJsonServerOptions {
  static SingboxOutboundSnellOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundSnellOptions options = SingboxOutboundSnellOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundTailscaleOptions extends SingboxJsonServerOptions {
  String? authKey;
  String? hostname;
  String? stateDirectory;
  bool? acceptRoutes;
  bool? systemInterface;
  // karing-v2：出口节点（sing-box 1.12+ Endpoint 形态的 exit_node，
  // string，填出口节点名/IP；空表示不指定）。注意与 advertise_exit_node
  // 语义相反（那是把自己通告为出口节点），这里不要混用。
  String? exitNode;

  SingboxOutboundTailscaleOptions({
    super.server,
    super.server_port, // ignore: non_constant_identifier_names
    this.authKey,
    this.hostname,
    this.stateDirectory,
    this.acceptRoutes,
    this.systemInterface,
    this.exitNode,
  });

  @override
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    ret.addAll(super.toJson());
    if (authKey != null && authKey!.isNotEmpty) {
      ret['auth_key'] = authKey;
    }
    if (hostname != null && hostname!.isNotEmpty) {
      ret['hostname'] = hostname;
    }
    if (stateDirectory != null && stateDirectory!.isNotEmpty) {
      ret['state_directory'] = stateDirectory;
    }
    if (acceptRoutes != null) {
      ret['accept_routes'] = acceptRoutes;
    }
    if (systemInterface != null) {
      ret['system_interface'] = systemInterface;
    }
    if (exitNode != null && exitNode!.isNotEmpty) {
      ret['exit_node'] = exitNode;
    }
    return ret;
  }

  @override
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    super.fromJson(map);
    authKey = map["auth_key"];
    hostname = map["hostname"];
    stateDirectory = map["state_directory"];
    acceptRoutes = map["accept_routes"];
    systemInterface = map["system_interface"];
    exitNode = map["exit_node"];
  }

  static SingboxOutboundTailscaleOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundTailscaleOptions options = SingboxOutboundTailscaleOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundOpenvpnOptions extends SingboxJsonServerOptions {
  static SingboxOutboundOpenvpnOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundOpenvpnOptions options = SingboxOutboundOpenvpnOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundMieruOptions extends SingboxJsonServerOptions {
  static SingboxOutboundMieruOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundMieruOptions options = SingboxOutboundMieruOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundSudokuOptions extends SingboxJsonServerOptions {
  static SingboxOutboundSudokuOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundSudokuOptions options = SingboxOutboundSudokuOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundTrustTunnelOptions extends SingboxJsonServerOptions {
  static SingboxOutboundTrustTunnelOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundTrustTunnelOptions options =
        SingboxOutboundTrustTunnelOptions();
    options.fromJson(map);
    return options;
  }
}

class SingboxOutboundMasqueOptions extends SingboxJsonServerOptions {
  static SingboxOutboundMasqueOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundMasqueOptions options = SingboxOutboundMasqueOptions();
    options.fromJson(map);
    return options;
  }
}

/// 节点出站配置容器。调用方：
/// - lib/screens/my_profiles_screen.dart（新建/编辑节点：type/tag/server/
///   server_port/dialer/各协议字段、fromJson/toJson/isValid/getWidgetOptions）
/// - lib/app/utils/proxy_conf_utils.dart 的 ProxyConfig 继承的是
///   singbox_config_builder.dart 里的同名极简类，不是本类。
class SingboxOutboundOptions extends SingboxJsonOptions {
  SingboxOutboundAnyTlsOptions? anytls;
  SingboxOutboundNaiveOptions? naive;
  SingboxOutboundSnellOptions? snell;
  SingboxOutboundTailscaleOptions? tailscale;
  SingboxOutboundOpenvpnOptions? openvpn;
  SingboxOutboundMieruOptions? mieru;
  SingboxOutboundSudokuOptions? sudoku;
  SingboxOutboundTrustTunnelOptions? trusttunnel;
  SingboxOutboundMasqueOptions? masque;

  SingboxOutboundOptions({
    super.tag = "",
    super.type = "",
    super.server = "",
    super.server_port = 0, // ignore: non_constant_identifier_names
  });

  @override
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = super.toJson();
    if (anytls != null) {
      ret.addAll(anytls!.toJson());
    }
    if (naive != null) {
      ret.addAll(naive!.toJson());
    }
    if (snell != null) {
      ret.addAll(snell!.toJson());
    }
    if (tailscale != null) {
      ret.addAll(tailscale!.toJson());
    }
    if (openvpn != null) {
      ret.addAll(openvpn!.toJson());
    }
    if (mieru != null) {
      ret.addAll(mieru!.toJson());
    }
    if (sudoku != null) {
      ret.addAll(sudoku!.toJson());
    }
    if (trusttunnel != null) {
      ret.addAll(trusttunnel!.toJson());
    }
    if (masque != null) {
      ret.addAll(masque!.toJson());
    }
    return ret;
  }

  @override
  void fromJson(Map<String, dynamic>? map) {
    super.fromJson(map);
    if (map == null) {
      return;
    }
    switch (type) {
      case "anytls":
        anytls = SingboxOutboundAnyTlsOptions.fromJsonStatic(map);
        break;
      case "naive":
        naive = SingboxOutboundNaiveOptions.fromJsonStatic(map);
        break;
      case "snell":
        snell = SingboxOutboundSnellOptions.fromJsonStatic(map);
        break;
      case "tailscale":
        tailscale = SingboxOutboundTailscaleOptions.fromJsonStatic(map);
        break;
      case "openvpn-client":
        openvpn = SingboxOutboundOpenvpnOptions.fromJsonStatic(map);
        break;
      case "mieru":
        mieru = SingboxOutboundMieruOptions.fromJsonStatic(map);
        break;
      case "sudoku":
        sudoku = SingboxOutboundSudokuOptions.fromJsonStatic(map);
        break;
      case "trusttunnel":
        trusttunnel = SingboxOutboundTrustTunnelOptions.fromJsonStatic(map);
        break;
      case "masque":
        masque = SingboxOutboundMasqueOptions.fromJsonStatic(map);
        break;
    }
  }

  @override
  bool isValid() {
    if (super.isValid()) {
      return true;
    }
    switch (type) {
      case "anytls":
      case "naive":
      case "snell":
      case "tailscale":
      case "openvpn-client":
      case "mieru":
      case "sudoku":
      case "trusttunnel":
      case "masque":
        return true;
    }
    return false;
  }

  @override
  Future<List<GroupItem>> getWidgetOptions(
      BuildContext context, SetStateCallback? setstate) async {
    if (anytls != null) {
      return anytls!.getWidgetOptions(context, setstate);
    }
    if (naive != null) {
      return naive!.getWidgetOptions(context, setstate);
    }
    if (snell != null) {
      return snell!.getWidgetOptions(context, setstate);
    }
    if (tailscale != null) {
      return tailscale!.getWidgetOptions(context, setstate);
    }
    if (openvpn != null) {
      return openvpn!.getWidgetOptions(context, setstate);
    }
    if (mieru != null) {
      return mieru!.getWidgetOptions(context, setstate);
    }
    if (sudoku != null) {
      return sudoku!.getWidgetOptions(context, setstate);
    }
    if (trusttunnel != null) {
      return trusttunnel!.getWidgetOptions(context, setstate);
    }
    if (masque != null) {
      return masque!.getWidgetOptions(context, setstate);
    }
    return super.getWidgetOptions(context, setstate);
  }
}

/// sing-box multiplex.brutal 配置。调用方：
/// - lib/app/modules/setting_manager.dart（SettingConfigItemMux.brutal、
///   fromJsonStatic/toJson）
/// - lib/screens/settings_screen.dart（getWidgetOptions 编辑界面）
/// sing-box 的 brutal 字段为 enabled/up/down（上下行带宽，如 "10 Mbps"），
/// 原文件未公开，这里只实现调用方用到的这三个字段。
class SingboxOutboundMultiplexBrutalOptions {
  bool? enabled;
  String? up;
  String? down;

  SingboxOutboundMultiplexBrutalOptions({this.enabled, this.up, this.down});

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    if (enabled != null) {
      ret['enabled'] = enabled;
    }
    if (up != null && up!.isNotEmpty) {
      ret['up'] = up;
    }
    if (down != null && down!.isNotEmpty) {
      ret['down'] = down;
    }
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    enabled = map["enabled"];
    up = map["up"];
    down = map["down"];
  }

  static SingboxOutboundMultiplexBrutalOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxOutboundMultiplexBrutalOptions options =
        SingboxOutboundMultiplexBrutalOptions();
    options.fromJson(map);
    return options;
  }

  Future<List<GroupItem>> getWidgetOptions(
      BuildContext context, SetStateCallback? setstate) async {
    List<GroupItemOptions> options = [];
    options.addAll([
      GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
              name: "enabled",
              switchValue: enabled,
              onSwitch: (bool value) async {
                enabled = value;
              })),
      GroupItemOptions(
          textFormFieldOptions: GroupItemTextFieldOptions(
              name: "up",
              text: up,
              textWidthPercent: 0.6,
              enabled: enabled,
              onChanged: (String value) {
                up = value;
              })),
      GroupItemOptions(
          textFormFieldOptions: GroupItemTextFieldOptions(
              name: "down",
              text: down,
              textWidthPercent: 0.6,
              enabled: enabled,
              onChanged: (String value) {
                down = value;
              })),
    ]);
    return [GroupItem(options: options)];
  }
}
