// ignore_for_file: empty_catches

import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/convert_utils.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:path/path.dart' as path;

// karing-v2：第 40 点 v2rayN 风格路由方案。
// 写法仿照 DiversionCustomRule/DiversionCustomRules（diversion_custom_utils.dart）。
// 第 41 点：规则表一比一照抄 v2rayN（别名/规则类型/outboundTag/port/
// protocol/inboundTag/network/domain/ip/process），预设方案 4 个，
// 出站支持多节点故障转移列表（最多 5 个，编成 urltest 组）。
class V2rayRoutingRule {
  String name = "";
  bool enable = true;
  bool or = true;
  // 动作：direct / block / urltest / currentSelected / nodeByTag /
  // failover，或指定节点所在分组 id。
  String outbound = "";
  // 指定节点时为节点 tag；urltest 时为自动选择组备注（空 = 默认自动选择）。
  String serverName = "";
  // v2rayN 规则类型列（截图里都为空；导入时原样保留）。
  String type = "";
  // v2rayN network 列：空 / tcp / udp。
  String network = "";
  // v2rayN inboundTag 列。
  String inboundTag = "";
  List<String> domainSuffix = [];
  List<String> domain = [];
  List<String> domainKeyword = [];
  List<String> domainRegex = [];
  List<String> ipCidr = [];
  List<int> port = [];
  // 端口范围，如 "0-65535"（v2rayN 的 port 栏经常是范围）。
  List<String> portRanges = [];
  List<String> protocol = [];
  // 规则集：geosite:xxx / geoip:xxx；其它原样字符串当自定义 rule_set tag。
  List<String> ruleSet = [];
  // 多节点故障转移：节点 tag 列表，按顺序排，最多 5 个。
  // outbound == kFailover 时生效；只有 1 个时直接用该节点，不建 urltest 组。
  List<String> failoverTags = [];

  bool get hasFailover =>
      outbound == V2rayRoutingSchemes.kFailover && failoverTags.isNotEmpty;

  bool get isFailoverMulti => hasFailover && failoverTags.length >= 2;

  bool get hasMatch {
    return domainSuffix.isNotEmpty ||
        domain.isNotEmpty ||
        domainKeyword.isNotEmpty ||
        domainRegex.isNotEmpty ||
        ipCidr.isNotEmpty ||
        port.isNotEmpty ||
        portRanges.isNotEmpty ||
        protocol.isNotEmpty ||
        ruleSet.isNotEmpty ||
        network.isNotEmpty ||
        inboundTag.isNotEmpty;
  }

  // 规则表 domain / ip / process 列的显示：domain + ipCidr + ruleSet。
  String get domainIpProcessDisplay {
    List<String> parts = [];
    parts.addAll(domain);
    parts.addAll(ipCidr);
    parts.addAll(ruleSet);
    return parts.join(", ");
  }

  // 端口列的显示：单个端口 + 端口范围。
  String get portDisplay {
    List<String> parts = [];
    for (var p in port) {
      parts.add(p.toString());
    }
    parts.addAll(portRanges);
    return parts.join(", ");
  }

  // 把 domain / ip / process 栏的混合值拆进 domain / ipCidr / ruleSet：
  // "geosite:xxx"/"geoip:xxx" 进 ruleSet；IP 或 CIDR 进 ipCidr；
  // "domain:xxx" 与裸域名进 domain（保留原样，编译时再去掉 "domain:" 前缀）。
  static void parseMatchValues(List<String> values, V2rayRoutingRule rule) {
    for (var raw in values) {
      String v = raw.trim();
      if (v.isEmpty) {
        continue;
      }
      if (v.startsWith("geosite:") || v.startsWith("geoip:")) {
        if (!rule.ruleSet.contains(v)) {
          rule.ruleSet.add(v);
        }
      } else if (_isIpOrCidr(v)) {
        if (!rule.ipCidr.contains(v)) {
          rule.ipCidr.add(v);
        }
      } else {
        if (!rule.domain.contains(v)) {
          rule.domain.add(v);
        }
      }
    }
  }

  static bool _isIpOrCidr(String v) {
    if (v.contains("/")) {
      return true;
    }
    if (!RegExp(r'^[0-9a-fA-F:.]+$').hasMatch(v)) {
      return false;
    }
    return v.contains(".") || v.contains(":");
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    name = map["name"] ?? "";
    enable = map["switch"] ?? true;
    or = map["or"] ?? true;
    outbound = map["outbound"] ?? "";
    serverName = map["server_name"] ?? "";
    type = map["type"] ?? "";
    network = map["network"] ?? "";
    inboundTag = map["inbound_tag"] ?? "";
    domainSuffix =
        ConvertUtils.getListStringFromDynamic(map["domain_suffix"], false, [])!;
    domain = ConvertUtils.getListStringFromDynamic(map["domain"], false, [])!;
    domainKeyword = ConvertUtils.getListStringFromDynamic(
        map["domain_keyword"], false, [])!;
    domainRegex =
        ConvertUtils.getListStringFromDynamic(map["domain_regex"], false, [])!;
    ipCidr = ConvertUtils.getListStringFromDynamic(map["ip_cidr"], false, [])!;
    port = ConvertUtils.getListIntFromDynamic(map["port"], false, [])!;
    portRanges =
        ConvertUtils.getListStringFromDynamic(map["port_ranges"], false, [])!;
    protocol =
        ConvertUtils.getListStringFromDynamic(map["protocol"], false, [])!;
    ruleSet =
        ConvertUtils.getListStringFromDynamic(map["rule_set"], false, [])!;
    failoverTags = ConvertUtils.getListStringFromDynamic(
        map["failover_tags"], false, [])!;
  }

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};

    ret['outbound'] = outbound;
    ret['server_name'] = serverName;
    ret['name'] = name;
    ret['switch'] = enable;
    ret['or'] = or;

    if (type.isNotEmpty) {
      ret['type'] = type;
    }
    if (network.isNotEmpty) {
      ret['network'] = network;
    }
    if (inboundTag.isNotEmpty) {
      ret['inbound_tag'] = inboundTag;
    }
    if (domainSuffix.isNotEmpty) {
      ret['domain_suffix'] = domainSuffix;
    }
    if (domain.isNotEmpty) {
      ret['domain'] = domain;
    }
    if (domainKeyword.isNotEmpty) {
      ret['domain_keyword'] = domainKeyword;
    }
    if (domainRegex.isNotEmpty) {
      ret['domain_regex'] = domainRegex;
    }
    if (ipCidr.isNotEmpty) {
      ret['ip_cidr'] = ipCidr;
    }
    if (port.isNotEmpty) {
      ret['port'] = port;
    }
    if (portRanges.isNotEmpty) {
      ret['port_ranges'] = portRanges;
    }
    if (protocol.isNotEmpty) {
      ret['protocol'] = protocol;
    }
    if (ruleSet.isNotEmpty) {
      ret['rule_set'] = ruleSet;
    }
    if (failoverTags.isNotEmpty) {
      ret['failover_tags'] = failoverTags;
    }
    return ret;
  }
}

class V2rayRoutingScheme {
  String id = "";
  String name = "";
  // v2rayN 方案排序（0-3 预设，自定义往后排）。
  int sort = 0;
  // v2rayN 方案表单字段：只存值，不改行为（DNS 仍走 Karing 现有设置）。
  String dnsStrategy = "";
  String singboxDnsStrategy = "";
  // 可选地址（Url)。
  String url = "";
  // 自定义图标（文件路径）。
  String icon = "";
  // 自定义 sing-box rule-set（文件路径或 http(s) 地址）。
  String customRuleSet = "";
  List<V2rayRoutingRule> rules = [];

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    id = map["id"] ?? "";
    name = map["name"] ?? "";
    sort = map["sort"] is num
        ? (map["sort"] as num).toInt()
        : int.tryParse("${map["sort"] ?? ""}") ?? 0;
    dnsStrategy = map["dns_strategy"] ?? "";
    singboxDnsStrategy = map["singbox_dns_strategy"] ?? "";
    url = map["url"] ?? "";
    icon = map["icon"] ?? "";
    customRuleSet = map["custom_rule_set"] ?? "";
    var list = map["rules"] ?? [];
    if (list is List) {
      for (var e in list) {
        V2rayRoutingRule rule = V2rayRoutingRule();
        rule.fromJson(e);
        if (rule.name.isEmpty) {
          continue;
        }
        rules.add(rule);
      }
    }
  }

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    ret['id'] = id;
    ret['name'] = name;
    ret['sort'] = sort;
    if (dnsStrategy.isNotEmpty) {
      ret['dns_strategy'] = dnsStrategy;
    }
    if (singboxDnsStrategy.isNotEmpty) {
      ret['singbox_dns_strategy'] = singboxDnsStrategy;
    }
    if (url.isNotEmpty) {
      ret['url'] = url;
    }
    if (icon.isNotEmpty) {
      ret['icon'] = icon;
    }
    if (customRuleSet.isNotEmpty) {
      ret['custom_rule_set'] = customRuleSet;
    }
    ret['rules'] = rules;
    return ret;
  }
}

// 导入解析结果：rules 进当前方案，schemes 作为新方案加入列表。
class V2rayRuleImportResult {
  List<V2rayRoutingRule> rules = [];
  List<V2rayRoutingScheme> schemes = [];
  int skipped = 0;
  String? error;
}

class V2rayRoutingSchemes {
  static const String kNone = "";
  static const String kDirect = "direct";
  static const String kBlock = "block";
  static const String kUrltest = "urltest";
  static const String kCurrentSelected = "currentSelected";
  // 预设规则里指定节点用的出站：按节点 tag 全局找（不依赖分组 id，
  // 预设种下时节点可能还没导入）。
  static const String kNodeByTag = "nodeByTag";
  // 多节点故障转移：出站为 failoverTags 列表（最多 5 个），编成 urltest 组。
  static const String kFailover = "failover";
  static const String kDefaultSchemeName = "默认";
  static const String kFileName = "kav2_v2_routing.json";
  // 自定义 sing-box rule-set 在生成配置里的固定 tag。
  static const String kCustomRuleSetTag = "v2-custom-ruleset";

  // 域名解析策略下拉的选项（只存值，不改行为）。
  static const List<String> kDnsStrategyOptions = [
    "",
    "AsIs",
    "IPIfNonMatch",
    "IPOnDemand",
  ];
  static const List<String> kSingboxDnsStrategyOptions = [
    "",
    "prefer_ipv4",
    "prefer_ipv6",
    "ipv4_only",
    "ipv6_only",
  ];

  static String dnsStrategyLabel(String value) {
    return value.isEmpty ? "默认" : value;
  }

  // 4 个预设方案的固定 id（种下与一键导入都按 id 认，不重名）。
  static const String kPresetPerfectId = "preset-perfect";
  static const String kPresetBypassCnId = "preset-bypass-cn";
  static const String kPresetBlacklistId = "preset-blacklist";
  static const String kPresetGlobalId = "preset-global";

  List<V2rayRoutingScheme> schemes = [];
  String currentSchemeId = "";
  // 路由设置页顶部的两个域名解析策略（全局，只存值，不改行为）。
  String dnsStrategy = "";
  String singboxDnsStrategy = "";

  V2rayRoutingScheme get currentScheme {
    ensureDefault();
    for (var scheme in schemes) {
      if (scheme.id == currentSchemeId) {
        return scheme;
      }
    }
    return schemes.first;
  }

  static String newId() {
    return DateTime.now().microsecondsSinceEpoch.toString();
  }

  // 故障转移 urltest 出站的 tag：按规则在当前方案里的序号定，
  // 生成出站（outbounds）与编规则（route）两边用同一个序号算同一个 tag。
  static String failoverTag(int ruleIndex) {
    return "v2-failover-$ruleIndex";
  }

  void ensureDefault() {
    if (schemes.isEmpty) {
      schemes.addAll(buildPresetSchemes());
    }
    // karing-v2：规则名后面的英文不显示（aa 2026-12-23），已存的
    // 预设方案名一并去掉英文括号，只动三个预设、用户自建的不动。
    const presetNames = {
      kPresetBypassCnId: "V4-绕过大陆",
      kPresetBlacklistId: "V4-黑名单",
      kPresetGlobalId: "V4-全局",
    };
    for (var scheme in schemes) {
      final name = presetNames[scheme.id];
      if (name != null && scheme.name.startsWith(name)) {
        scheme.name = name;
      }
    }
    bool found = false;
    for (var scheme in schemes) {
      if (scheme.id == currentSchemeId) {
        found = true;
        break;
      }
    }
    if (!found) {
      currentSchemeId = schemes.first.id;
    }
  }

  // 第 48 点：把已存的完美分流里谷歌邮箱规则还指着“黑五鸡”的，
  // 改成当前选择（黑五鸡是 aa 的 v2ray 节点，不默认放进 KAV2）。
  // 只改这一条，别的规则、别的方案不动。返回是否改过。
  bool removePresetBlackChicken() {
    bool changed = false;
    for (var scheme in schemes) {
      if (scheme.id != kPresetPerfectId) continue;
      for (var rule in scheme.rules) {
        if (rule.name == "谷歌邮箱" &&
            rule.outbound == kNodeByTag &&
            rule.serverName == "黑五鸡") {
          rule.outbound = kCurrentSelected;
          rule.serverName = "";
          changed = true;
        }
      }
    }
    return changed;
  }

  // 一键导入规则集：把被删的预设方案补回来（已存在的预设不动，
  // 用户改过的预设也不重置）。返回补回的数量。
  int restorePresets() {
    var presets = buildPresetSchemes();
    int added = 0;
    for (var preset in presets) {
      bool exists = false;
      for (var scheme in schemes) {
        if (scheme.id == preset.id) {
          exists = true;
          break;
        }
      }
      if (!exists) {
        schemes.add(preset);
        added++;
      }
    }
    if (added > 0) {
      schemes.sort((a, b) => a.sort.compareTo(b.sort));
      if (currentSchemeId.isEmpty) {
        currentSchemeId = schemes.first.id;
      }
    }
    return added;
  }

  void sortSchemes() {
    schemes.sort((a, b) => a.sort.compareTo(b.sort));
  }

  int nextSort() {
    int maxSort = -1;
    for (var scheme in schemes) {
      if (scheme.sort > maxSort) {
        maxSort = scheme.sort;
      }
    }
    return maxSort + 1;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    currentSchemeId = map["current_scheme_id"] ?? "";
    dnsStrategy = map["dns_strategy"] ?? "";
    singboxDnsStrategy = map["singbox_dns_strategy"] ?? "";
    var list = map["schemes"] ?? [];
    if (list is List) {
      for (var e in list) {
        V2rayRoutingScheme scheme = V2rayRoutingScheme();
        scheme.fromJson(e);
        if (scheme.id.isEmpty || scheme.name.isEmpty) {
          continue;
        }
        schemes.add(scheme);
      }
    }
    sortSchemes();
  }

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    ret['current_scheme_id'] = currentSchemeId;
    if (dnsStrategy.isNotEmpty) {
      ret['dns_strategy'] = dnsStrategy;
    }
    if (singboxDnsStrategy.isNotEmpty) {
      ret['singbox_dns_strategy'] = singboxDnsStrategy;
    }
    ret['schemes'] = schemes;
    return ret;
  }

  // ---- 4 个预设方案（aa 2026-12-10 发的 v2rayN 截图一比一抄） ----
  static V2rayRoutingRule _presetRule({
    required String name,
    required String outbound,
    String serverName = "",
    List<String> match = const [],
    List<int> port = const [],
    List<String> portRanges = const [],
    List<String> protocol = const [],
    String network = "",
  }) {
    var rule = V2rayRoutingRule();
    rule.or = false;
    rule.name = name;
    rule.outbound = outbound;
    rule.serverName = serverName;
    rule.port = List.of(port);
    rule.portRanges = List.of(portRanges);
    rule.protocol = List.of(protocol);
    rule.network = network;
    V2rayRoutingRule.parseMatchValues(match, rule);
    return rule;
  }

  static List<V2rayRoutingScheme> buildPresetSchemes() {
    List<V2rayRoutingScheme> ret = [];

    // 完美分流（aa 自己建的），排序 0，默认当前方案。
    {
      var scheme = V2rayRoutingScheme();
      scheme.id = kPresetPerfectId;
      scheme.name = "完美分流";
      scheme.sort = 0;
      scheme.rules = [
        // 官网全名是“绕过中国公共DNS域名”
        // （2dust/v2rayNG custom_routing_white）；
        // aa 2026-12-10 21:03 曾说全名是“绕过大陆”，与官网不符，
        // 先按官网的写，如 aa 自己的完美分流里这条确实叫“绕过大陆”再改回。
        _presetRule(
          name: "绕过中国公共DNS域名",
          outbound: kDirect,
          match: [
            "domain:360.cn",
            "domain:alidns.com",
            "domain:doh.pub",
            "domain:dot.pub",
            "domain:onedns.net",
          ],
        ),
        _presetRule(
          name: "UDP443阻断",
          outbound: kBlock,
          port: [443],
          network: "udp",
        ),
        _presetRule(
          name: "局域网专用规则",
          outbound: kDirect,
          match: ["geosite:private", "geoip:private"],
        ),
        _presetRule(
          name: "广告拦截",
          outbound: kBlock,
          match: ["geosite:category-ads-all"],
        ),
        // 第 48 点：不默认指定“黑五鸡”（那是 aa 的 v2ray 节点），
        // 走当前选择；想用指定节点在规则编辑页里自己加。
        _presetRule(
          name: "谷歌邮箱",
          outbound: kCurrentSelected,
          match: ["mail.google.com"],
        ),
        _presetRule(
          name: "AI专用规则",
          outbound: kCurrentSelected,
          match: ["geosite:category-ai-1cn"],
        ),
        _presetRule(
          name: "油管专用规则",
          outbound: kCurrentSelected,
          match: ["geosite:youtube"],
        ),
        _presetRule(
          name: "国内直连",
          outbound: kDirect,
          match: ["geosite:cn", "geoip:cn"],
        ),
        _presetRule(
          name: "国外代理",
          outbound: kCurrentSelected,
          portRanges: ["0-65535"],
        ),
      ];
      ret.add(scheme);
    }

    // V4-绕过大陆（Whitelist)，排序 1。
    {
      var scheme = V2rayRoutingScheme();
      scheme.id = kPresetBypassCnId;
      scheme.name = "V4-绕过大陆";
      scheme.sort = 1;
      scheme.rules = [
        _presetRule(
          name: "谷歌邮箱",
          outbound: kNodeByTag,
          serverName: "56云达拉斯",
          match: ["mail.google.com"],
        ),
        _presetRule(
          name: "阻断udp443",
          outbound: kBlock,
          port: [443],
          network: "udp",
        ),
        _presetRule(
          name: "代理Google",
          outbound: kCurrentSelected,
          match: ["geosite:google"],
        ),
        _presetRule(
          name: "绕过局域网IP",
          outbound: kDirect,
          match: ["geoip:private"],
        ),
        _presetRule(
          name: "绕过局域网域名",
          outbound: kDirect,
          match: ["geosite:private"],
        ),
        // 中国公共 DNS 的 IP 列表，取自 v2ray 官网预设
        // （2dust/v2rayNG custom_routing_white），共 35 个。
        _presetRule(
          name: "绕过中国公共DNSIP",
          outbound: kDirect,
          match: [
            "223.5.5.5",
            "223.6.6.6",
            "2400:3200::1",
            "2400:3200:baba::1",
            "119.29.29.29",
            "1.12.12.12",
            "120.53.53.53",
            "2402:4e00::",
            "2402:4e00:1::",
            "180.76.76.76",
            "2400:da00::6666",
            "114.114.114.114",
            "114.114.115.115",
            "114.114.114.119",
            "114.114.115.119",
            "114.114.114.110",
            "114.114.115.110",
            "180.184.1.1",
            "180.184.2.2",
            "101.226.4.6",
            "218.30.118.6",
            "123.125.81.6",
            "140.207.198.6",
            "1.2.4.8",
            "210.2.4.8",
            "52.80.66.66",
            "117.50.22.22",
            "2400:7fc0:849e:200::4",
            "2404:c2c0:85d8:901::4",
            "117.50.10.10",
            "52.80.52.52",
            "2400:7fc0:849e:200::8",
            "2404:c2c0:85d8:901::8",
            "117.50.60.30",
            "52.80.60.30",
          ],
        ),
        _presetRule(
          name: "绕过中国公共DNS域名",
          outbound: kDirect,
          match: [
            "domain:alidns.com",
            "domain:doh.pub",
            "domain:dot.pub",
            "domain:360.cn",
            "domain:onedns.net",
          ],
        ),
        _presetRule(
          name: "绕过中国IP",
          outbound: kDirect,
          match: ["geoip:cn"],
        ),
        _presetRule(
          name: "绕过中国域名",
          outbound: kDirect,
          match: ["geosite:cn"],
        ),
      ];
      ret.add(scheme);
    }

    // V4-黑名单（Blacklist)，排序 2。
    {
      var scheme = V2rayRoutingScheme();
      scheme.id = kPresetBlacklistId;
      scheme.name = "V4-黑名单";
      scheme.sort = 2;
      scheme.rules = [
        _presetRule(
          name: "绕过bittorrent",
          outbound: kDirect,
          protocol: ["bittorrent"],
        ),
        _presetRule(
          name: "api.ip.sb",
          outbound: kCurrentSelected,
          match: ["api.ip.sb"],
        ),
        _presetRule(
          name: "阻断udp443",
          outbound: kBlock,
          port: [443],
          network: "udp",
        ),
        _presetRule(
          name: "代理Google",
          outbound: kCurrentSelected,
          match: ["geosite:google"],
        ),
        _presetRule(
          name: "绕过局域网IP",
          outbound: kDirect,
          match: ["geoip:private"],
        ),
        _presetRule(
          name: "绕过局域网域名",
          outbound: kDirect,
          match: ["geosite:private"],
        ),
        // 海外公共 DNS 的 IP 列表，取自 v2ray 官网预设
        // （2dust/v2rayCustomRoutingList custom_routing_rules_blacklist），共 60 个。
        _presetRule(
          name: "代理海外公共DNSIP",
          outbound: kCurrentSelected,
          match: [
            "1.1.1.1",
            "1.0.0.1",
            "2606:4700:4700::1111",
            "2606:4700:4700::1001",
            "1.1.1.2",
            "1.0.0.2",
            "2606:4700:4700::1112",
            "2606:4700:4700::1002",
            "1.1.1.3",
            "1.0.0.3",
            "2606:4700:4700::1113",
            "2606:4700:4700::1003",
            "8.8.8.8",
            "8.8.4.4",
            "2001:4860:4860::8888",
            "2001:4860:4860::8844",
            "94.140.14.14",
            "94.140.15.15",
            "2a10:50c0::ad1:ff",
            "2a10:50c0::ad2:ff",
            "94.140.14.15",
            "94.140.15.16",
            "2a10:50c0::bad1:ff",
            "2a10:50c0::bad2:ff",
            "94.140.14.140",
            "94.140.14.141",
            "2a10:50c0::1:ff",
            "2a10:50c0::2:ff",
            "208.67.222.222",
            "208.67.220.220",
            "2620:119:35::35",
            "2620:119:53::53",
            "208.67.222.123",
            "208.67.220.123",
            "2620:119:35::123",
            "2620:119:53::123",
            "9.9.9.9",
            "149.112.112.112",
            "2620:fe::9",
            "2620:fe::fe",
            "9.9.9.11",
            "149.112.112.11",
            "2620:fe::11",
            "2620:fe::fe:11",
            "9.9.9.10",
            "149.112.112.10",
            "2620:fe::10",
            "2620:fe::fe:10",
            "77.88.8.8",
            "77.88.8.1",
            "2a02:6b8::feed:0ff",
            "2a02:6b8:0:1::feed:0ff",
            "77.88.8.88",
            "77.88.8.2",
            "2a02:6b8::feed:bad",
            "2a02:6b8:0:1::feed:bad",
            "77.88.8.7",
            "77.88.8.3",
            "2a02:6b8::feed:a11",
            "2a02:6b8:0:1::feed:a11",
          ],
        ),
        // 海外公共 DNS 的域名列表，取自 v2ray 官网预设
        // （2dust/v2rayCustomRoutingList custom_routing_rules_blacklist），共 8 个。
        _presetRule(
          name: "代理海外公共DNS域名",
          outbound: kCurrentSelected,
          match: [
            "domain:cloudflare-dns.com",
            "domain:one.one.one.one",
            "domain:dns.google",
            "domain:adguard-dns.com",
            "domain:opendns.com",
            "domain:umbrella.com",
            "domain:quad9.net",
            "domain:yandex.net",
          ],
        ),
        _presetRule(
          name: "代理IP",
          outbound: kCurrentSelected,
          match: [
            "geoip:facebook",
            "geoip:fastly",
            "geoip:google",
            "geoip:netflix",
            "geoip:telegram",
            "geoip:twitter",
          ],
        ),
        _presetRule(
          name: "代理GFW",
          outbound: kCurrentSelected,
          match: ["geosite:gfw", "geosite:greatfire"],
        ),
        _presetRule(
          name: "最终直连",
          outbound: kDirect,
          portRanges: ["0-65535"],
        ),
      ];
      ret.add(scheme);
    }

    // V4-全局（Global)，排序 3。
    {
      var scheme = V2rayRoutingScheme();
      scheme.id = kPresetGlobalId;
      scheme.name = "V4-全局";
      scheme.sort = 3;
      scheme.rules = [
        _presetRule(
          name: "阻断udp443",
          outbound: kBlock,
          port: [443],
          network: "udp",
        ),
        _presetRule(
          name: "绕过局域网IP",
          outbound: kDirect,
          match: ["geoip:private"],
        ),
        _presetRule(
          name: "绕过局域网域名",
          outbound: kDirect,
          match: ["geosite:private"],
        ),
        _presetRule(
          name: "最终代理",
          outbound: kCurrentSelected,
          portRanges: ["0-65535"],
        ),
      ];
      ret.add(scheme);
    }

    return ret;
  }

  // ---- 导入解析：v2rayN 规则 JSON / 本应用导出的 JSON ----
  // 接受：规则对象数组、{"rules": [...]}、{"schemes": [...]}、
  // 单个规则对象。规则键兼容 v2rayN（remarks/outboundTag/domain/
  // ip/port/protocol/network/inboundTag）与本应用自有格式。
  static V2rayRuleImportResult parseRulesText(String text) {
    var result = V2rayRuleImportResult();
    dynamic decoded;
    try {
      decoded = jsonDecode(text.trim());
    } catch (e) {
      result.error = "不是有效的 JSON";
      return result;
    }
    List<dynamic> ruleMaps = [];
    if (decoded is List) {
      ruleMaps = decoded;
    } else if (decoded is Map) {
      if (decoded["schemes"] is List) {
        for (var s in decoded["schemes"]) {
          if (s is Map) {
            var smap = Map<String, dynamic>.from(s);
            var scheme = V2rayRoutingScheme();
            scheme.name = (smap["name"] ??
                    smap["remarks"] ??
                    smap["alias"] ??
                    "")
                .toString()
                .trim();
            scheme.sort = smap["sort"] is num
                ? (smap["sort"] as num).toInt()
                : int.tryParse("${smap["sort"] ?? ""}") ?? 0;
            scheme.dnsStrategy = (smap["dns_strategy"] ?? "").toString();
            scheme.singboxDnsStrategy =
                (smap["singbox_dns_strategy"] ?? "").toString();
            scheme.url = (smap["url"] ?? "").toString();
            scheme.icon = (smap["icon"] ?? "").toString();
            scheme.customRuleSet = (smap["custom_rule_set"] ?? "").toString();
            var rlist = smap["rules"];
            if (rlist is List) {
              for (var e in rlist) {
                if (e is! Map) {
                  result.skipped++;
                  continue;
                }
                var rule =
                    _ruleFromImportedJson(Map<String, dynamic>.from(e));
                if (rule == null || rule.name.isEmpty) {
                  result.skipped++;
                  continue;
                }
                scheme.rules.add(rule);
              }
            }
            scheme.id = newId();
            if (scheme.name.isNotEmpty && scheme.rules.isNotEmpty) {
              result.schemes.add(scheme);
            } else {
              result.skipped++;
            }
          } else {
            result.skipped++;
          }
        }
      }
      if (decoded["rules"] is List) {
        ruleMaps = decoded["rules"];
      } else if (result.schemes.isEmpty) {
        ruleMaps = [decoded];
      }
    } else {
      result.error = "不是有效的规则 JSON";
      return result;
    }
    for (var e in ruleMaps) {
      if (e is! Map) {
        result.skipped++;
        continue;
      }
      var rule = _ruleFromImportedJson(Map<String, dynamic>.from(e));
      if (rule == null || rule.name.isEmpty) {
        result.skipped++;
        continue;
      }
      result.rules.add(rule);
    }
    return result;
  }

  static List<String> _importStringList(dynamic v) {
    if (v == null) {
      return [];
    }
    if (v is String) {
      List<String> ret = [];
      for (var part in v.split(RegExp(r'[\n,]'))) {
        String s = part.trim();
        if (s.isNotEmpty) {
          ret.add(s);
        }
      }
      return ret;
    }
    if (v is List) {
      List<String> ret = [];
      for (var e in v) {
        String s = e.toString().trim();
        if (s.isNotEmpty) {
          ret.add(s);
        }
      }
      return ret;
    }
    return [];
  }

  static V2rayRoutingRule? _ruleFromImportedJson(Map<String, dynamic> map) {
    var rule = V2rayRoutingRule();
    rule.name =
        (map["name"] ?? map["remarks"] ?? map["alias"] ?? "").toString().trim();
    if (rule.name.isEmpty) {
      return null;
    }
    var enable = map["switch"] ?? map["enable"];
    rule.enable = enable is bool ? enable : true;
    var or = map["or"];
    rule.or = or is bool ? or : true;
    rule.type = (map["type"] ?? "").toString().trim();

    String outbound =
        (map["outbound"] ?? map["outboundTag"] ?? "").toString().trim();
    String serverName =
        (map["server_name"] ?? map["serverName"] ?? "").toString().trim();
    if (outbound == kDirect ||
        outbound == kBlock ||
        outbound == kCurrentSelected ||
        outbound == kUrltest ||
        outbound == kFailover ||
        outbound == kNodeByTag) {
      rule.outbound = outbound;
      rule.serverName = serverName;
    } else if (outbound == "proxy") {
      rule.outbound = kCurrentSelected;
    } else if (outbound.isEmpty) {
      rule.outbound = kCurrentSelected;
    } else if (outbound.startsWith("urltest")) {
      rule.outbound = kUrltest;
      rule.serverName =
          outbound == ServerManager.getUrltest().tag || outbound == "urltest"
              ? ""
              : ServerManager.removeUrltestTagPrefixForCustom(outbound);
    } else if (ServerManager.getByGroupId(outbound) != null) {
      // 本应用自有格式：outbound 是分组 id。
      rule.outbound = outbound;
      rule.serverName = serverName;
    } else {
      // 其它字符串按节点 tag 处理（v2rayN 的 outboundTag 是节点别名时）。
      rule.outbound = kNodeByTag;
      rule.serverName = outbound;
    }

    var failover = map["failover_tags"] ?? map["failover"];
    if (failover is List) {
      rule.failoverTags = _importStringList(failover).take(5).toList();
      if (rule.failoverTags.isNotEmpty) {
        rule.outbound = kFailover;
      }
    }

    rule.domainSuffix = _importStringList(map["domain_suffix"]);
    rule.domainKeyword = _importStringList(map["domain_keyword"]);
    rule.domainRegex = _importStringList(map["domain_regex"]);
    rule.ruleSet = _importStringList(map["rule_set"] ?? map["ruleSet"]);
    // domain / ip 栏可能混着域名、IP、geosite:/geoip:，统一拆。
    List<String> mixed = [];
    mixed.addAll(_importStringList(map["domain"]));
    mixed.addAll(_importStringList(map["ip"]));
    mixed.addAll(_importStringList(map["ip_cidr"]));
    V2rayRoutingRule.parseMatchValues(mixed, rule);

    var portValue = map["port"];
    if (portValue != null) {
      if (portValue is num) {
        rule.port.add(portValue.toInt());
      } else {
        for (var s in _importStringList(portValue)) {
          if (s.contains("-")) {
            if (!rule.portRanges.contains(s)) {
              rule.portRanges.add(s);
            }
          } else {
            int? p = int.tryParse(s);
            if (p != null && !rule.port.contains(p)) {
              rule.port.add(p);
            }
          }
        }
      }
    }
    rule.protocol = _importStringList(map["protocol"]);
    rule.network = (map["network"] ?? "").toString().trim();
    rule.inboundTag =
        (map["inboundTag"] ?? map["inbound_tag"] ?? "").toString().trim();
    return rule;
  }

  // ---- 持久化：单独 JSON 文件放配置目录，跟分流规则组
  //（karing_routing_group.json）同一套存取方式：FileSaver + 内存缓存。
  static V2rayRoutingSchemes? _cache;
  // KAV2 第一批全修：上次保存的内容快照，save() 时比对，
  // 内容变了才标 dirty（dispose 无改动保存不触发重载）。
  static String? _lastSavedJson;
  static String _savePath = "";
  static final FileSaver _fileSaver = FileSaver();

  static Future<String> _filePath() async {
    if (_savePath.isNotEmpty) {
      return _savePath;
    }
    String dir = await PathUtils.profileDir();
    _savePath = path.join(dir, kFileName);
    _fileSaver.setSavePath(_savePath);
    return _savePath;
  }

  static Future<V2rayRoutingSchemes> load() async {
    if (_cache != null) {
      return _cache!;
    }
    V2rayRoutingSchemes ret = V2rayRoutingSchemes();
    try {
      String filePath = await _filePath();
      File file = File(filePath);
      if (await file.exists()) {
        String content = await file.readAsString();
        if (content.isNotEmpty) {
          ret.fromJson(jsonDecode(content));
        }
      }
    } catch (err) {}
    ret.ensureDefault();
    // 第 48 点：已存的完美分流里谷歌邮箱若还指着“黑五鸡”，
    // 改成当前选择并写回文件。
    bool fixedBlackChicken = ret.removePresetBlackChicken();
    _cache = ret;
    if (fixedBlackChicken) {
      await save();
    }
    _lastSavedJson = jsonEncode(ret.toJson());
    return ret;
  }

  // 配置生成是同步的：缓存命中直接返回；未命中时在 Windows 便携目录下
  // 同步读一次文件（本应用 Windows 下默认就是便携目录）；读不到返回默认空方案。
  static V2rayRoutingSchemes loadSync() {
    if (_cache != null) {
      return _cache!;
    }
    V2rayRoutingSchemes ret = V2rayRoutingSchemes();
    try {
      String filePath = "";
      if (_savePath.isNotEmpty) {
        filePath = _savePath;
      } else if (Platform.isWindows) {
        filePath =
            path.join(PathUtils.profileDirForPortableMode(), kFileName);
      }
      if (filePath.isNotEmpty) {
        File file = File(filePath);
        if (file.existsSync()) {
          String content = file.readAsStringSync();
          if (content.isNotEmpty) {
            ret.fromJson(jsonDecode(content));
          }
        }
      }
    } catch (err) {}
    ret.ensureDefault();
    // 第 48 点：内存里同样去掉“黑五鸡”（写回文件由 load() 负责）。
    ret.removePresetBlackChicken();
    _cache = ret;
    _lastSavedJson = jsonEncode(ret.toJson());
    return ret;
  }

  static Future<void> save() async {
    if (_cache == null) {
      return;
    }
    try {
      await _filePath();
      await _fileSaver.saveAsJson(_cache);
      // KAV2 第一批全修（aa 2026-12-19 批准）：v2 规则编辑保存
      // 标 dirty，已连接时回主页会重载生效，不再改了不生效。
      String currentJson = jsonEncode(_cache!.toJson());
      if (currentJson != _lastSavedJson) {
        _lastSavedJson = currentJson;
        SettingManager.setDirty(true);
      }
    } catch (err) {}
  }

  static void setCache(V2rayRoutingSchemes data) {
    _cache = data;
  }

  // 出站解析：与分流规则同一套口径（DiversionGroupSetting 的
  // serverGroupId + serverName）。返回 sing-box 出站 tag；解析不到
  // 返回 null，调用方跳过本条规则。
  // ruleIndex：故障转移 urltest tag 按规则在当前方案里的序号定，
  // 生成出站与编规则两边传同一个序号；不传（预览页）时故障转移
  // 规则按不存在处理。
  static String? resolveOutboundTag(
    V2rayRoutingRule rule,
    String tagCurrent, {
    int ruleIndex = -1,
  }) {
    switch (rule.outbound) {
      case kDirect:
        return ServerManager.getDirect().tag;
      case kBlock:
        return ServerManager.getBlock().tag;
      case kUrltest:
        if (rule.serverName.isEmpty ||
            rule.serverName == ServerManager.getUrltest().tag) {
          return ServerManager.getUrltest().tag;
        }
        return ServerManager.getUrltestTagForCustom(rule.serverName);
      case kCurrentSelected:
        return tagCurrent;
      case kNodeByTag:
        ProxyConfig? pc =
            ServerManager.getConfig().getByTag(rule.serverName);
        return pc?.tag;
      case kFailover:
        if (rule.failoverTags.isEmpty) {
          return null;
        }
        if (rule.failoverTags.length == 1) {
          ProxyConfig? pc =
              ServerManager.getConfig().getByTag(rule.failoverTags.first);
          return pc?.tag;
        }
        if (ruleIndex < 0) {
          return null;
        }
        return failoverTag(ruleIndex);
      case kNone:
        return null;
      default:
        ServerConfigGroupItem? group =
            ServerManager.getByGroupId(rule.outbound);
        if (group == null || !group.enable) {
          return null;
        }
        ProxyConfig? pc = group.getByTag(rule.serverName);
        if (pc == null) {
          return null;
        }
        return pc.tag;
    }
  }

  // 动作显示名：直连 / 拦截 / 自动选择 / 当前选择 / 指定节点 tag /
  // 故障转移（N 个节点）。
  static String actionLabel(V2rayRoutingRule rule) {
    switch (rule.outbound) {
      case kDirect:
        return "直连";
      case kBlock:
        return "拦截";
      case kUrltest:
        if (rule.serverName.isEmpty ||
            rule.serverName == ServerManager.getUrltest().tag) {
          return "自动选择";
        }
        return rule.serverName;
      case kCurrentSelected:
        return "当前选择";
      case kFailover:
        return "故障转移（${rule.failoverTags.length}个节点）";
      case kNone:
        return "未设置";
      default:
        return rule.serverName.isEmpty ? "未设置" : rule.serverName;
    }
  }

  // 规则表 outboundTag 列的显示：照抄 v2rayN 的写法
  //（direct / block / proxy / 节点别名）。
  static String outboundTagDisplay(V2rayRoutingRule rule) {
    switch (rule.outbound) {
      case kDirect:
        return "direct";
      case kBlock:
        return "block";
      case kCurrentSelected:
        return "proxy";
      case kUrltest:
        if (rule.serverName.isEmpty ||
            rule.serverName == ServerManager.getUrltest().tag) {
          return "proxy";
        }
        return rule.serverName;
      case kFailover:
        return "故障转移（${rule.failoverTags.length}个）";
      case kNodeByTag:
        return rule.serverName;
      case kNone:
        return "";
      default:
        return rule.serverName;
    }
  }

  // 动作对应的 ProxyConfig（供 ServerSelectScreen 回显用）。
  static ProxyConfig actionProxyConfig(V2rayRoutingRule rule) {
    switch (rule.outbound) {
      case kDirect:
        return ServerManager.getDirect();
      case kBlock:
        return ServerManager.getBlock();
      case kUrltest:
        return ServerManager.getUrltest(
          tag: rule.serverName.isEmpty ? null : rule.serverName,
        );
      case kCurrentSelected:
        return ServerManager.getByCurrentSelected();
      case kFailover:
        return ServerManager.getNone();
      case kNodeByTag:
        return ServerManager.getConfig().getByTag(rule.serverName) ??
            ServerManager.getNone();
      case kNone:
        return ServerManager.getNone();
      default:
        ServerConfigGroupItem? group =
            ServerManager.getByGroupId(rule.outbound);
        ProxyConfig? pc = group?.getByTag(rule.serverName);
        return pc ?? ServerManager.getNone();
    }
  }
}
