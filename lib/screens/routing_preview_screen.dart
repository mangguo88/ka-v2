import 'package:flutter/material.dart';
import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/remote_config_manager.dart';
import 'package:kav2/app/modules/remote_isp_config_manager.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/routing_scheme_utils.dart';
import 'package:kav2/app/utils/ruleset_codes_utils.dart';
import 'package:kav2/app/utils/tsubasa_routing_utils.dart';
import 'package:kav2/screens/group_item_creator.dart';
import 'package:kav2/screens/group_item_options.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:tuple/tuple.dart';

// kav2：第 40 点生效规则预览：只读，按生成配置同一份顺序排列，
// 标明来源（v2规则 / ka规则 / 内置）与出站；不启动服务。
// 注意：这里的顺序与 SingboxConfigBuilder.route() 里的顺序保持一致，
// 改动那边时同步改这里。
class RoutingPreviewScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "RoutingPreviewScreen");
  }

  const RoutingPreviewScreen({super.key});

  @override
  State<RoutingPreviewScreen> createState() => _RoutingPreviewScreenState();
}

class _PreviewRow {
  String name = "";
  String outbound = "";
}

class _PreviewSection {
  String title = "";
  List<_PreviewRow> rows = [];
}

class _RoutingPreviewScreenState
    extends LasyRenderingState<RoutingPreviewScreen> {
  List<_PreviewSection> _sections = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _tagCurrentDisplay() {
    String tag = VPNService.getCurrent().tag;
    return tag.isEmpty ? "当前选择" : tag;
  }

  Future<void> _load() async {
    var setting = SettingManager.getConfig();
    String proxyMode = setting.proxyMode;
    String tagCurrent = _tagCurrentDisplay();
    List<_PreviewSection> sections = [];

    if (proxyMode == SettingConfig.proxyModeGlobal) {
      var section = _PreviewSection();
      section.title = "当前模式：全局代理";
      var row = _PreviewRow();
      row.name = "全部流量";
      row.outbound = tagCurrent;
      section.rows.add(row);
      var tip = _PreviewRow();
      tip.name = "分流规则不生效";
      tip.outbound = "";
      section.rows.add(tip);
      sections.add(section);
    } else if (proxyMode == SettingConfig.proxyModeDirect) {
      var section = _PreviewSection();
      section.title = "当前模式：直连";
      var row = _PreviewRow();
      row.name = "全部流量";
      row.outbound = "直连";
      section.rows.add(row);
      var tip = _PreviewRow();
      tip.name = "分流规则不生效";
      tip.outbound = "";
      section.rows.add(tip);
      sections.add(section);
    } else {
      var sitecodesHashCode = await RulesetCodesUtils.siteCodesHashCode();
      var ipcodesHashCode = await RulesetCodesUtils.ipCodesHashCode();
      var schemes = await V2rayRoutingSchemes.load();
      Set<String> allOutboundsTags = {};
      VPNService.getOutboundsWithoutUrltest(allOutboundsTags, null, null);
      var remoteConfig = RemoteConfigManager.getConfig();
      var remoteISPConfig = RemoteISPConfigManager.getConfig();
      String regionCode = setting.regionCode.toLowerCase();
      if (!ipcodesHashCode.contains(regionCode.hashCode)) {
        regionCode = "";
      }

      // 0. tsubasa 专属规则（aa 2026-12-28）：仅当前节点是
      // tsubasa 且开关开着时编入，排在所有分流规则之前。
      {
        var tsubasaRouting = await TsubasaRouting.load();
        if (!tsubasaRouting.isEmpty) {
          var section = _PreviewSection();
          section.title = "tsubasa规则";
          bool currentIsTsubasa = VPNService.getCurrent().type == "tsubasa";
          if (setting.ruleSets.selectedRule != "tsubasa") {
            var row = _PreviewRow();
            row.name = "当前选的是 ka/v2 规则，专属不叠加";
            section.rows.add(row);
          } else if (!setting.ruleSets.enableTsubasaRouting ||
              !tsubasaRouting.enable) {
            var row = _PreviewRow();
            row.name = "开关已关，不生效";
            section.rows.add(row);
          } else if (!currentIsTsubasa) {
            var row = _PreviewRow();
            row.name = "当前不是 tsubasa 节点，不生效";
            section.rows.add(row);
          } else {
            void addRows(List<String> entries, String outbound) {
              for (var e in entries) {
                var row = _PreviewRow();
                row.name = e;
                row.outbound = outbound;
                section.rows.add(row);
              }
            }

            addRows(tsubasaRouting.direct, "直连");
            addRows(tsubasaRouting.proxy, tagCurrent);
            addRows(tsubasaRouting.block, "拦截");
          }
          sections.add(section);
        }
      }

      // 1. 绕过大陆 cn 直连规则（只在绕过大陆模式，排最前）。
      if (proxyMode == SettingConfig.proxyModeBypass) {
        var section = _PreviewSection();
        section.title = "内置";
        if (sitecodesHashCode.contains("cn".hashCode)) {
          var row = _PreviewRow();
          row.name = "cn[geosite]";
          row.outbound = "直连";
          section.rows.add(row);
        }
        if (ipcodesHashCode.contains("cn".hashCode)) {
          var row = _PreviewRow();
          row.name = "cn[geoip]";
          row.outbound = "直连";
          section.rows.add(row);
        }
        if (section.rows.isNotEmpty) {
          sections.add(section);
        }
      }

      // 2. v2rayN 规则（B 开着才编入，按方案里的顺序，只编入启用的规则）。
      {
        var section = _PreviewSection();
        section.title = "v2规则";
        if (!setting.ruleSets.enableV2rayRouting) {
          var row = _PreviewRow();
          row.name = "开关已关，不生效";
          row.outbound = "";
          section.rows.add(row);
        } else {
          int skipped = 0;
          var scheme = schemes.currentScheme;
          for (var rule in scheme.rules) {
            if (!rule.enable || !rule.hasMatch) {
              skipped++;
              continue;
            }
            String? ruleTag = V2rayRoutingSchemes.resolveOutboundTag(
              rule,
              tagCurrent,
            );
            if (ruleTag == null ||
                ruleTag.isEmpty ||
                !allOutboundsTags.contains(ruleTag)) {
              skipped++;
              continue;
            }
            var row = _PreviewRow();
            row.name = rule.name;
            row.outbound = ruleTag;
            section.rows.add(row);
          }
          if (section.rows.isEmpty) {
            var row = _PreviewRow();
            row.name = "当前方案没有生效的规则";
            row.outbound = "";
            section.rows.add(row);
          }
          if (skipped > 0) {
            var row = _PreviewRow();
            row.name = "已跳过 $skipped 条（未启用或出站不存在）";
            row.outbound = "";
            section.rows.add(row);
          }
        }
        sections.add(section);
      }

      // 3. 内置固定规则。
      {
        var section = _PreviewSection();
        section.title = "内置";
        bool forword = remoteConfig.forwards.contains("*") ||
            remoteConfig.forwards.contains(regionCode);
        if (!forword && remoteConfig.sentry.isNotEmpty) {
          var row = _PreviewRow();
          row.name = "direct[ka规则]";
          row.outbound = "直连";
          section.rows.add(row);
        }
        Uri? uri = Uri.tryParse(setting.speedTest);
        if ((uri != null) && uri.host.isNotEmpty) {
          var row = _PreviewRow();
          row.name = "current[ka规则]";
          row.outbound = tagCurrent;
          section.rows.add(row);
        }
        if (remoteISPConfig.id.isNotEmpty &&
            remoteISPConfig.proxyDomains.isNotEmpty) {
          var row = _PreviewRow();
          row.name = "current[isp]";
          row.outbound = tagCurrent;
          section.rows.add(row);
        }
        var hostRow = _PreviewRow();
        hostRow.name = forword ? "current[ka规则]" : "direct[ka规则]";
        hostRow.outbound = forword ? tagCurrent : "直连";
        section.rows.add(hostRow);
        if (section.rows.isNotEmpty) {
          sections.add(section);
        }
      }

      // 4. Karing 分流组（A 开着才编入；机场组只看禁用开关，跟 A 无关）。
      {
        var section = _PreviewSection();
        section.title = "ka规则";
        var diversionResult = ServerManager.getDiversionGroups();
        List<Tuple3<DiversionRulesGroup, ProxyConfig, List<String>>>
            diversionGroups = [];
        if (diversionResult.error == null &&
            diversionResult.data is List) {
          diversionGroups = diversionResult.data ?? [];
        }
        // kav2：第 53 点：跟生成配置同一套过滤——机场组只看
        // 禁用开关（跟 ka 开关无关），其他组只在 ka 开着时编入。
        bool kaOff = !setting.ruleSets.enableKaDiversion;
        for (var item in diversionGroups) {
          var rg = item.item1;
          var pc = item.item2;
          if (rg.groupid == ServerManager.getFinalGroupId()) {
            continue;
          }
          ServerConfigGroupItem? group =
              ServerManager.getByGroupId(rg.groupid);
          if (group == null || !group.enable) {
            continue;
          }
          bool isIspGroup = group.groupid !=
                  ServerManager.getCustomGroupId() &&
              rg.groupid != ServerManager.getGeoSiteGroupId() &&
              rg.groupid != ServerManager.getGeoIpGroupId() &&
              rg.groupid != ServerManager.getAclGroupId();
          if (isIspGroup) {
            if (setting.ruleSets.disableISPDiversionGroup ||
                !group.enableDiversionRules) {
              continue;
            }
          } else {
            if (kaOff || !group.enableDiversionRules) {
              continue;
            }
          }
          String ruleTag =
              pc.groupid == ServerManager.getCurrentSelectedGroupId()
                  ? tagCurrent
                  : pc.tag;
          if (pc.groupid == ServerManager.getUrltestGroupId()) {
            ruleTag = ServerManager.getUrltestTagForCustom(pc.tag);
          }
          var row = _PreviewRow();
          row.name = "${rg.name}[${group.remark}]";
          row.outbound = ruleTag;
          section.rows.add(row);
        }
        if (section.rows.isEmpty) {
          var row = _PreviewRow();
          row.name = kaOff ? "开关已关，不生效" : "没有生效的分流组";
          row.outbound = "";
          section.rows.add(row);
        }
        sections.add(section);
      }

      // 5. 地区规则集（内置，按地区自动追加）。
      if (regionCode.isNotEmpty) {
        var section = _PreviewSection();
        section.title = "内置";
        if (setting.ruleSets.autoAppendRegionGeoSite &&
            setting.ruleSets.enableGeoSite &&
            SettingConfigItemRuleSets.hasGeoSiteData(regionCode)) {
          var row = _PreviewRow();
          row.name = "$regionCode[geosite]";
          row.outbound = "直连";
          section.rows.add(row);
        }
        if (setting.ruleSets.autoAppendRegionGeoIp &&
            setting.ruleSets.enableGeoIp) {
          var row = _PreviewRow();
          row.name = "$regionCode[geoip]";
          row.outbound = "直连";
          section.rows.add(row);
        }
        if (section.rows.isNotEmpty) {
          sections.add(section);
        }
      }

      // 6. final。
      {
        var section = _PreviewSection();
        section.title = "final";
        var row = _PreviewRow();
        row.name = "未匹配的流量";
        row.outbound = tagCurrent;
        section.rows.add(row);
        sections.add(section);
      }
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _sections = sections;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    Size windowSize = MediaQuery.of(context).size;
    return Scaffold(
      appBar: PreferredSize(preferredSize: Size.zero, child: AppBar()),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 20, 0, 0),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: () => Navigator.pop(context),
                      child: const SizedBox(
                        width: 50,
                        height: 30,
                        child: Icon(Icons.arrow_back_ios_outlined, size: 26),
                      ),
                    ),
                    SizedBox(
                      width: windowSize.width - 50 * 2,
                      child: const Text(
                        "生效规则预览",
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: ThemeConfig.kFontWeightTitle,
                          fontSize: ThemeConfig.kFontSizeTitle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 50, height: 30),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
                child: Text(
                  "只读预览，按实际生成顺序排列，先匹配先赢；开关与规则改完下次重连生效。",
                  style: const TextStyle(
                    fontSize: ThemeConfig.kFontSizeListSubItem,
                    fontWeight: ThemeConfig.kFontWeightListSubItem,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Scrollbar(
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    child: _loading
                        ? const SizedBox.shrink()
                        : Column(
                            children: GroupItemCreator.createGroups(
                              context,
                              _sections.map((section) {
                                return GroupItem(
                                  name: section.title,
                                  options: section.rows.map((row) {
                                    return GroupItemOptions(
                                      textOptions: GroupItemTextOptions(
                                        name: row.name,
                                        text: row.outbound,
                                        textWidthPercent: 0.4,
                                      ),
                                    );
                                  }).toList(),
                                );
                              }).toList(),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
