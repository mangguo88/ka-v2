import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/routing_scheme_utils.dart';
import 'package:kav2/app/utils/singbox_config_builder.dart';
import 'package:kav2/app/utils/tsubasa_routing_utils.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/diversion_group_custom_screen.dart';
import 'package:kav2/screens/dns_settings_screen.dart';
import 'package:kav2/screens/group_item_creator.dart';
import 'package:kav2/screens/group_item_options.dart';
import 'package:kav2/screens/file_view_screen.dart';
import 'package:kav2/screens/routing_preview_screen.dart';
import 'package:kav2/screens/routing_scheme_screen.dart';
import 'package:kav2/screens/server_select_screen.dart';
import 'package:kav2/screens/tsubasa_routing_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/sheet.dart';
import 'package:tuple/tuple.dart';

class DiversionRulesScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "DiversionRulesScreen");
  }

  const DiversionRulesScreen({super.key});

  @override
  State<DiversionRulesScreen> createState() => DiversionRulesScreenState();
}

class DiversionRulesScreenState
    extends LasyRenderingState<DiversionRulesScreen> {
  final Set<String> _allOutboundsTags = {};
  // kav2：第 51 点：ka规则的设置（私有网络直连、禁用VPN服务商、
  // 自定义分流组、GeoSite、GeoIP、final）收进“规则配置”里，默认折叠。
  bool _kaRuleConfigExpanded = false;
  @override
  void initState() {
    super.initState();
    ServerConfigGroupItem item = ServerManager.getOrCreateCustomGroup();
    item.remark = t.meta.custom;

    ServerDiversionGroupItem itemDiversion =
        ServerManager.getDiversionCustomGroup();

    itemDiversion.remark = t.meta.custom;
    VPNService.getOutboundsWithoutUrltest(
      _allOutboundsTags,
      null,
      null,
    );
    // kav2：第 40 点：预热 v2rayN 路由方案缓存（开关、方案名、预览都用它）。
    V2rayRoutingSchemes.load();
    TsubasaRouting.load();
  }

  @override
  void dispose() {
    super.dispose();
    SettingManager.save();
    ServerManager.saveServerConfig();
    ServerManager.saveDiversionGroupConfig();
    ServerManager.saveUse();
  }

  @override
  Widget build(BuildContext context) {
    final tcontext = Translations.of(context);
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
                      child: Text(
                        tcontext.meta.diversionRules,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: ThemeConfig.kFontWeightTitle,
                          fontSize: ThemeConfig.kFontSizeTitle,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () async {
                        onTapEdit();
                      },
                      child: const SizedBox(
                        width: 50,
                        height: 30,
                        child: Icon(Icons.edit_outlined, size: 26),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
                child: Text(
                  tcontext.DiversionRulesScreen.diversionRulesMatchTips,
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
                    child: FutureBuilder(
                      future: getGroupOptions(),
                      builder:
                          (
                            BuildContext context,
                            AsyncSnapshot<List<GroupItem>> snapshot,
                          ) {
                            List<GroupItem> data = snapshot.hasData
                                ? snapshot.data!
                                : [];
                            return Column(
                              children: GroupItemCreator.createGroups(
                                context,
                                data,
                              ),
                            );
                          },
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

  String getDiversionShortName(String name) {
    if (name.startsWith("http://") || name.startsWith("https://")) {
      Uri? uri = Uri.tryParse(name);
      if (uri != null) {
        String? tag = ServerDiversionGroupRuleSetItem.getTagFromUrl(uri);
        if (tag != null) {
          return tag;
        }
      }
    }
    return name;
  }

  Future<List<GroupItem>> getGroupOptions() async {
    var settingConfig = SettingManager.getConfig();
    var regionCode = settingConfig.regionCode.toLowerCase();

    DiversionGroupConfig diversionGroupConfig =
        ServerManager.getDiversionGroupConfig();

    final tcontext = Translations.of(context);
    List<GroupItem> groupOptions = [];
    // kav2：第 45 点 v2规则与 ka规则分开两个分组，v2 在前；两种规则
    // 不同时开，打开一个就关掉另一个（打开谁就用谁的规则）。
    // 开关改完下次重连生效（跟其他规则改动一样）。
    {
      // kav2：第 49 点 生效规则预览是 v2规则 + 内置 + ka规则 +
      // final 的总预览（按生成顺序排），单独成组放页面第一行，
      // 不再塞进 v2分组里。
      List<GroupItemOptions> options = [
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: "生效规则预览",
            onPush: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  settings: RoutingPreviewScreen.routeSettings(),
                  builder: (context) => const RoutingPreviewScreen(),
                ),
              );
            },
          ),
        ),
      ];
      groupOptions.add(GroupItem(options: options));
    }
    {
      // v2规则分组：开关 + 路由方案。
      List<GroupItemOptions> options = [
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: "v2规则",
            tips: "另一套路由方案（完美分流、V4-绕过大陆、V4-黑名单、V4-全局），在“v2路由方案”里选当前用哪一套。默认开。三个开关全部打开都能用，不变灰。",
            switchValue: settingConfig.ruleSets.enableV2rayRouting,
            onSwitch: (bool value) async {
              if (value) {
                settingConfig.ruleSets.applyNonTsubasaRouting(true);
              } else {
                settingConfig.ruleSets.enableV2rayRouting = false;
              }
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: "v2路由方案",
            text: V2rayRoutingSchemes.loadSync().currentScheme.name,
            textWidthPercent: 0.4,
            onPush: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  settings: RoutingSchemeScreen.routeSettings(),
                  builder: (context) => const RoutingSchemeScreen(),
                ),
              );
              setState(() {});
            },
          ),
        ),
      ];
      groupOptions.add(GroupItem(options: options));
    }
    {
      // ka规则分组：开关；下面的分组（私有网络直连、自定义分流组、GeoSite、
      // GeoIP、final）都是 ka规则的设置。
      List<GroupItemOptions> options = [
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: "ka规则",
            tips: "ka 分流规则：预设网站分组（苹果服务、Google、哔哩哔哩、国内直连、国外穿墙等），按分组走直连、拦截或指定节点。默认开。三个开关全部打开都能用，不变灰。",
            switchValue: settingConfig.ruleSets.enableKaDiversion,
            onSwitch: (bool value) async {
              if (value) {
                settingConfig.ruleSets.applyNonTsubasaRouting(false);
              } else {
                settingConfig.ruleSets.enableKaDiversion = false;
              }
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
        // kav2：规则配置属于 ka规则设置，与 ka规则同一栏（aa 2026-12-26）。
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: "ka规则配置",
            text: _kaRuleConfigExpanded ? "收起" : "展开",
            onPush: () async {
              setState(() {
                _kaRuleConfigExpanded = !_kaRuleConfigExpanded;
              });
            },
          ),
        ),
      ];
      groupOptions.add(GroupItem(options: options));
    }
    {
      // kav2: tsubasa规则（aa 2026-12-25 定、2026-12-26 改定
      // 三开关全开都能用；2026-12-27 改 SOCKS 通道架构）：
      // 隧道经本地 SOCKS 通道接入，分流按当前 ka/v2 规则走；
      // 2026-12-28 加 tsubasa 专属规则文件，排在 ka/v2 之前。
      List<GroupItemOptions> options = [
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: "tsubasa规则",
            tips: "tsubasa 隧道节点专用：隧道经本地 SOCKS 通道接入，分流按当前 ka/v2 规则走（国内直连、国外进隧道）；下面的 tsubasa规则配置是专属规则文件，优先级高于 ka/v2。默认开，三个开关全部打开都能用，不变灰。Windows 和安卓都能用，需选 tsubasa 节点启动。",
            switchValue: settingConfig.ruleSets.enableTsubasaRouting,
            onSwitch: (bool value) async {
              settingConfig.ruleSets.enableTsubasaRouting = value;
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: "tsubasa规则配置",
            text: TsubasaRouting.loadSync().isEmpty
                ? "未设置"
                : "${TsubasaRouting.loadSync().entryCount} 条",
            textWidthPercent: 0.4,
            onPush: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  settings: TsubasaRoutingScreen.routeSettings(),
                  builder: (context) => const TsubasaRoutingScreen(),
                ),
              );
              setState(() {});
            },
          ),
        ),
      ];
      groupOptions.add(GroupItem(options: options));
    }
    // kav2：第 51 点：ka规则的设置先收进这个临时列表，
    // 展开时再一次性加进 groupOptions（顺序不变）。
    List<GroupItem> kaRuleConfigGroups = [];

    for (var group in diversionGroupConfig.items) {
      ServerConfigGroupItem? srg = ServerManager.getByGroupId(group.groupid);
      if (srg == null || !srg.enable) {
        continue;
      }
      if (group.groupid != ServerManager.getCustomGroupId()) {
        if (settingConfig.ruleSets.disableISPDiversionGroup) {
          continue;
        }
      }

      List<GroupItemOptions> options = [];
      if (srg.enableDiversionRules) {
        for (var item in group.groups) {
          var selected = getSelected(item);
          // kav2：第 50 点“隐藏未启用的分流规则”已取消，
          // 没选动作的分组也列出来（默认全部显示）。
          String text = "";
          bool invalid = false;
          if (selected.item2.isNotEmpty) {
            text = selected.item2;
            if (group.groupid == ServerManager.getCustomGroupId() &&
                selected.item1.tag != ServerManager.getUrltest().tag &&
                selected.item1.groupid == ServerManager.getUrltestGroupId()) {
              bool exists = false;
              ServerConfigGroupItem item =
                  ServerManager.getOrCreateCustomGroup();
              for (var i in item.urltests) {
                if (i.remark == selected.item2) {
                  exists = true;
                  break;
                }
              }
              invalid = !exists;
            }
          } else {
            text = selected.item1.tag;
            if (!_allOutboundsTags.contains(selected.item1.tag)) {
              invalid = true;
            }
          }

          options.add(
            GroupItemOptions(
              pushOptions: GroupItemPushOptions(
                name: getDiversionShortName(item.name),
                icon: selected.item3.isNotEmpty
                    ? Icons.dns_outlined
                    : null,
                text: text,
                textColor: invalid ? Colors.red : null,
                textWidthPercent: 0.4,
                onPush: () async {
                  onTapItem(
                    item,
                    selected.item1,
                    selected.item3,
                    invalid: invalid,
                  );
                },
                onLongPress: () async {
                  onTapItemName(item);
                },
              ),
            ),
          );
        }
      }

      options.insert(
        0,
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: srg.remark == tcontext.meta.custom
                ? tcontext.meta.diversionCustomGroup
                : srg.remark,
            switchValue: srg.enableDiversionRules,
            onSwitch: (value) async {
              srg.enableDiversionRules = value;
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
      );
      kaRuleConfigGroups.add(GroupItem(options: options));
    }
    //geosite
    if (settingConfig.ruleSets.enableGeoSite) {
      List<GroupItemOptions> options = [];
      if (regionCode.isNotEmpty &&
          settingConfig.ruleSets.autoAppendRegionGeoSite) {
        if (SettingConfigItemRuleSets.hasGeoSiteData(regionCode)) {
          options.add(
            GroupItemOptions(
              pushOptions: GroupItemPushOptions(
                name: regionCode,
                text: tcontext.outboundRuleMode.direct,
                textWidthPercent: 0.4,
              ),
            ),
          );
        }
      }
      kaRuleConfigGroups.add(
        GroupItem(name: tcontext.meta.rulesetGeoSite, options: options),
      );
    }
    //geoip
    if (settingConfig.ruleSets.enableGeoIp) {
      List<GroupItemOptions> options = [];
      if (regionCode.isNotEmpty &&
          settingConfig.ruleSets.autoAppendRegionGeoIp) {
        options.add(
          GroupItemOptions(
            pushOptions: GroupItemPushOptions(
              name: regionCode,
              text: tcontext.outboundRuleMode.direct,
              textWidthPercent: 0.4,
            ),
          ),
        );
      }
      kaRuleConfigGroups.add(
        GroupItem(name: tcontext.meta.rulesetGeoIp, options: options),
      );
    }
    //final
    {
      List<GroupItemOptions> options = [];

      DiversionRulesGroup group = DiversionRulesGroup();
      group.name = tcontext.routeFinal;
      group.groupid = ServerManager.getFinalGroupId();
      var selected = getSelected(group);
      options.add(
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: group.name,
            text: selected.item2.isNotEmpty
                ? selected.item2
                : selected.item1.tag,
            textWidthPercent: 0.4,
            onPush: () async {
              onTapItem(group, selected.item1, selected.item3);
            },
          ),
        ),
      );

      kaRuleConfigGroups.add(GroupItem(name: tcontext.routeFinal, options: options));
    }

    // kav2：第 51 点：“规则配置”展开时才把 ka规则的设置列出来；
    // 默认折叠，不展示。
    if (_kaRuleConfigExpanded) {
      groupOptions.addAll(kaRuleConfigGroups);
    }
    {
      // kav2：第 52 点 / 第 54 点：私有网络直连、禁用VPN服务商分流规则
      // 单独一项，常驻显示，放在整个“规则配置”折叠块下面
      //（不在折叠里面，展开/收起都不影响它）。
      // 私有网络直连跟 v2/ka 开关无关，两种模式下都生效；
      // 禁用VPN服务商是机场规则的总开关（第 53 点已改成独立）。
      List<GroupItemOptions> options1 = [
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.SettingsScreen.privateDirect,
            tips: "${tcontext.meta.rule}/${tcontext.meta.global}",
            switchValue: settingConfig.privateDirect,
            onSwitch: (bool value) async {
              settingConfig.privateDirect = value;
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.SettingsScreen.disableISPDiversionGroup,
            switchValue: settingConfig.ruleSets.disableISPDiversionGroup,
            onSwitch: (bool value) async {
              settingConfig.ruleSets.disableISPDiversionGroup = value;
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
      ];
      groupOptions.add(GroupItem(options: options1));
    }

    return groupOptions;
  }

  void onTapEdit() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: DiversionGroupCustomScreen.routeSettings(),
        builder: (context) => const DiversionGroupCustomScreen(),
      ),
    );
    setState(() {});
  }

  Future<void> onTapItemName(DiversionRulesGroup group) async {
    const JsonEncoder encoder = JsonEncoder.withIndent('  ');
    String? content = encoder.convert(group.toJson(noGroupId: true));

    Navigator.push(
      context,
      MaterialPageRoute(
        settings: FileViewScreen.routeSettings(),
        builder: (context) =>
            FileViewScreen(title: group.name, content: content),
      ),
    );
  }

  Future<void> onTapItem(
    DiversionRulesGroup group,
    ProxyConfig selected,
    List<String> dnsServers, {
    bool deleteIfSelectNone = false,
    bool invalid = false,
  }) async {
    if (selected.groupid.isNotEmpty &&
        selected.groupid != ServerManager.getBlock().groupid &&
        group.groupid != ServerManager.getFinalGroupId()) {
      final tcontext = Translations.of(context);
      var widgets = [
        ListTile(
          title: Text(tcontext.meta.rule),
          onTap: () async {
            Navigator.of(context).pop();
            showItemRuleSelect(
              group,
              selected,
              deleteIfSelectNone: deleteIfSelectNone,
              invalid: invalid,
            );
          },
        ),
        ListTile(
          title: Text(tcontext.meta.dns),
          onTap: () async {
            Navigator.of(context).pop();
            final tunMode = await VPNService.getTunMode();
            if (!mounted) {
              return;
            }
            bool dirty = false;
            Set<String> dnsServer = dnsServers.toSet();
            await Navigator.push(
              context,
              MaterialPageRoute(
                settings: DnsSettingsScreen.routeSettings(),
                builder: (context) => DnsSettingsScreen(
                  title: getDiversionShortName(group.name),
                  servers: dnsServer,
                  disabled: {},
                  tunMode: tunMode,
                  maxServers: 1,
                  onChanged: (server, selected) {
                    dirty = true;
                    if (selected) {
                      dnsServer.add(server);
                    } else {
                      dnsServer.remove(server);
                    }
                  },
                ),
              ),
            );
            if (dirty) {
              setDnsSelected(group, selected, dnsServer.toList());
            }
          },
        ),
      ];
      showSheet(
        context: context,
        body: SizedBox(
          height: 400,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: Scrollbar(
              child: ListView.separated(
                itemBuilder: (BuildContext context, int index) {
                  return widgets[index];
                },
                separatorBuilder: (BuildContext context, int index) {
                  return const Divider(height: 1, thickness: 0.3);
                },
                itemCount: widgets.length,
              ),
            ),
          ),
        ),
      );
      return;
    }
    showItemRuleSelect(
      group,
      selected,
      deleteIfSelectNone: deleteIfSelectNone,
      invalid: invalid,
    );
  }

  Future<void> showItemRuleSelect(
    DiversionRulesGroup group,
    ProxyConfig selected, {
    bool deleteIfSelectNone = false,
    bool invalid = false,
  }) async {
    ProxyConfig? result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: ServerSelectScreen.routeSettings(),
        builder: (context) => ServerSelectScreen(
          title: getDiversionShortName(group.name),
          singleSelect: ServerSelectScreenSingleSelectedOption(
            selectedServer: selected,
            selectedServerInvalid: invalid,
            showNone: group.groupid != ServerManager.getFinalGroupId(),
            showCurrentSelect: true,
            showAutoSelect: true,
            showDirect: true,
            showBlock: true,
            showUrltestGroup: true,
            showFav: false,
            showRecommend: false,
            showRecent: false,
            showTranffic: false,
            showUpdate: false,
          ),
          multiSelect: null,
        ),
      ),
    );
    if (result != null && !selected.isSame(result)) {
      setRuleSelected(group, result, deleteIfSelectNone: deleteIfSelectNone);
    }
  }

  void setRuleSelected(
    DiversionRulesGroup group,
    ProxyConfig server, {
    bool deleteIfSelectNone = false,
  }) {
    if (group.groupid.isNotEmpty) {
      bool setted = false;
      var diversionGroup = ServerManager.getUse().diversionGroup;
      for (var rts in diversionGroup) {
        if (rts.diversionGroupId == group.groupid &&
            (rts.diversionGroupId == ServerManager.getFinalGroupId() ||
                rts.diversionName == group.name)) {
          if (rts.serverGroupId != server.groupid ||
              rts.serverName != server.tag) {
            if (server.groupid.isEmpty && deleteIfSelectNone) {
              diversionGroup.remove(rts);
            } else {
              rts.serverGroupId = server.groupid;
              rts.serverName = server.tag;
            }
          } else {
            diversionGroup.remove(rts);
          }

          setted = true;
          break;
        }
      }
      if (!setted) {
        DiversionGroupSetting setting = DiversionGroupSetting();
        setting.diversionGroupId = group.groupid;
        setting.diversionName = group.name;
        setting.serverGroupId = server.groupid;
        setting.serverName = server.tag;
        diversionGroup.add(setting);
      }

      ServerManager.setDirty(true);
      setState(() {});
    }
  }

  void setDnsSelected(
    DiversionRulesGroup group,
    ProxyConfig server,
    List<String> dnsServers,
  ) {
    if (group.groupid.isNotEmpty) {
      var diversionGroup = ServerManager.getUse().diversionGroup;
      for (var rts in diversionGroup) {
        if (rts.diversionGroupId == group.groupid &&
            rts.diversionName == group.name) {
          rts.dnsServers = dnsServers.toList();
          ServerManager.setDirty(true);
          setState(() {});
          return;
        }
      }
    }
  }

  Tuple3<ProxyConfig, String, List<String>> getSelected(
    DiversionRulesGroup group,
  ) {
    final tcontext = Translations.of(context);
    var diversionGroup = ServerManager.getUse().diversionGroup;
    for (var rts in diversionGroup) {
      if (rts.diversionGroupId == group.groupid &&
          (rts.diversionGroupId == ServerManager.getFinalGroupId() ||
              rts.diversionName == group.name)) {
        if (rts.serverGroupId == ServerManager.getByCurrentSelected().groupid) {
          return Tuple3(
            ServerManager.getByCurrentSelected(),
            tcontext.outboundRuleMode.currentSelected,
            rts.dnsServers,
          );
        } else if (rts.serverGroupId == ServerManager.getUrltest().groupid) {
          return Tuple3(
            ServerManager.getUrltest(tag: rts.serverName),
            rts.serverName == kOutboundTagUrltest
                ? tcontext.outboundRuleMode.urltest
                : rts.serverName,
            rts.dnsServers,
          );
        } else if (rts.serverGroupId == ServerManager.getDirect().groupid) {
          return Tuple3(
            ServerManager.getDirect(),
            tcontext.outboundRuleMode.direct,
            rts.dnsServers,
          );
        } else if (rts.serverGroupId == ServerManager.getBlock().groupid) {
          return Tuple3(
            ServerManager.getBlock(),
            tcontext.outboundRuleMode.block,
            [],
          );
        } else if (rts.serverGroupId == ServerManager.getUrltestGroupId()) {
          ServerConfigGroupItem item = ServerManager.getOrCreateCustomGroup();
          for (var urltest in item.urltests) {
            if (urltest.remark == rts.serverName) {
              return Tuple3(
                ServerManager.getUrltest(tag: urltest.remark),
                urltest.remark,
                rts.dnsServers,
              );
            }
          }
        } else {
          for (var item in ServerManager.getConfig().items) {
            if (!item.enable) {
              continue;
            }
            if (item.groupid == rts.serverGroupId) {
              for (var server in item.servers) {
                if (rts.serverName == server.tag) {
                  return Tuple3(server, "", rts.dnsServers);
                }
              }
              break;
            }
          }
        }

        break;
      }
    }
    if (group.groupid == ServerManager.getFinalGroupId()) {
      return Tuple3(
        ServerManager.getByCurrentSelected(),
        tcontext.outboundRuleMode.currentSelected,
        [],
      );
    }
    return Tuple3(ServerManager.getNone(), "", []);
  }
}
