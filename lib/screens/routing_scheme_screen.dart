import 'package:flutter/material.dart';
import 'package:kav2/app/utils/routing_scheme_utils.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/routing_scheme_settings_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/theme_define.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/sheet.dart';

// karing-v2：第 40 点 v2rayN 路由方案页。
// 第 41 点：改成 v2rayN 路由设置页，一比一照抄 v2rayN：顶部两个域名
// 解析策略下拉 + 工具栏（添加规则集/一键导入规则集）+ 预设规则集
// 表格（别名/数量/排序/可选地址/自定义图标）。点一行进规则集设置页。
class RoutingSchemeScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "RoutingSchemeScreen");
  }

  const RoutingSchemeScreen({super.key});

  @override
  State<RoutingSchemeScreen> createState() => _RoutingSchemeScreenState();
}

class _RoutingSchemeScreenState
    extends LasyRenderingState<RoutingSchemeScreen> {
  V2rayRoutingSchemes? _schemes;
  bool _loading = true;

  // 方案表各列宽（窄屏下整表横向滚动）。
  static const double _wName = 180;
  static const double _wCount = 60;
  static const double _wSort = 60;
  static const double _wUrl = 180;
  static const double _wIcon = 140;
  static const double _tableWidth =
      _wName + _wCount + _wSort + _wUrl + _wIcon;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var schemes = await V2rayRoutingSchemes.load();
    if (!mounted) {
      return;
    }
    setState(() {
      _schemes = schemes;
      _loading = false;
    });
  }

  Future<void> _save() async {
    await V2rayRoutingSchemes.save();
  }

  @override
  void dispose() {
    _save();
    super.dispose();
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
                        "路由设置",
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
              Expanded(
                child: Scrollbar(
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 20),
                      child: _loading || _schemes == null
                          ? const SizedBox.shrink()
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildDnsCard(),
                                const SizedBox(height: 10),
                                _buildToolbar(),
                                const SizedBox(height: 10),
                                const Text(
                                  "规则集",
                                  style: TextStyle(
                                    fontSize: ThemeConfig.kFontSizeListItem,
                                    fontWeight:
                                        ThemeConfig.kFontWeightListItem,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _buildSchemeTable(),
                                const SizedBox(height: 10),
                                const Text(
                                  "点一行进规则集设置，并设为当前方案；长按方案可以改名或删除；改完下次重连生效。",
                                  style: TextStyle(
                                    fontSize:
                                        ThemeConfig.kFontSizeListSubItem,
                                  ),
                                ),
                              ],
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

  Widget _buildDnsCard() {
    var schemes = _schemes!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(
          children: [
            _dnsRow(
              "域名解析策略",
              schemes.dnsStrategy,
              V2rayRoutingSchemes.kDnsStrategyOptions,
              (v) async {
                schemes.dnsStrategy = v;
                await _save();
                setState(() {});
              },
            ),
            _dnsRow(
              "sing-box 域名解析策略",
              schemes.singboxDnsStrategy,
              V2rayRoutingSchemes.kSingboxDnsStrategyOptions,
              (v) async {
                schemes.singboxDnsStrategy = v;
                await _save();
                setState(() {});
              },
            ),
            const Text(
              "这两个策略只保存，不改变实际解析行为；DNS 仍按设置里的 DNS 选项走。",
              style: TextStyle(
                fontSize: ThemeConfig.kFontSizeListSubItem,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dnsRow(String label, String value, List<String> options,
      Future<void> Function(String) onChanged) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
      child: Row(
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: ThemeConfig.kFontSizeListItem,
                fontWeight: ThemeConfig.kFontWeightListItem,
              ),
            ),
          ),
          Expanded(
            child: DropdownButton<String>(
              value: options.contains(value) ? value : "",
              isExpanded: true,
              items: options.map((e) {
                return DropdownMenuItem(
                  value: e,
                  child: Text(
                    V2rayRoutingSchemes.dnsStrategyLabel(e),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: ThemeConfig.kFontSizeListItem,
                    ),
                  ),
                );
              }).toList(),
              onChanged: (String? v) async {
                if (v == null) {
                  return;
                }
                await onChanged(v);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ElevatedButton.icon(
          onPressed: () async {
            await _addScheme();
          },
          icon: const Icon(Icons.add_outlined, size: 20),
          label: const Text("添加规则集"),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            int added = _schemes!.restorePresets();
            await _save();
            setState(() {});
            if (!mounted) {
              return;
            }
            await DialogUtils.showAlertDialog(
              context,
              added > 0 ? "已恢复 $added 个预设规则集" : "预设规则集都已在列表里",
            );
          },
          icon: const Icon(Icons.download_outlined, size: 20),
          label: const Text("一键导入规则集"),
        ),
      ],
    );
  }

  Widget _headerCell(String text, double width) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: ThemeConfig.kFontSizeListSubItem,
            fontWeight: ThemeConfig.kFontWeightListItem,
          ),
        ),
      ),
    );
  }

  Widget _bodyCell(String text, double width, {Color? color}) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: ThemeConfig.kFontSizeListSubItem,
            color: color,
          ),
        ),
      ),
    );
  }

  Widget _buildSchemeTable() {
    var schemes = _schemes!;
    List<Widget> rows = [];
    rows.add(
      Container(
        height: 36,
        color: ThemeDefine.webThead(context),
        child: Row(
          children: [
            _headerCell("别名", _wName),
            _headerCell("规则数", _wCount),
            _headerCell("排序", _wSort),
            _headerCell("可选地址", _wUrl),
            _headerCell("自定义图标", _wIcon),
          ],
        ),
      ),
    );
    for (int i = 0; i < schemes.schemes.length; ++i) {
      var scheme = schemes.schemes[i];
      bool isCurrent = scheme.id == schemes.currentSchemeId;
      Color? rowBg;
      if (i % 2 == 1) {
        rowBg = ThemeDefine.webRowAlt(context);
      }
      rows.add(
        Container(
          height: 44,
          color: rowBg,
          child: InkWell(
            onTap: () async {
              schemes.currentSchemeId = scheme.id;
              await _save();
              setState(() {});
              if (!mounted) {
                return;
              }
              await Navigator.push(
                context,
                MaterialPageRoute(
                  settings: RoutingSchemeSettingsScreen.routeSettings(),
                  builder: (context) =>
                      RoutingSchemeSettingsScreen(scheme: scheme),
                ),
              );
              await _load();
            },
            onLongPress: () async {
              await _showSchemeMenu(scheme);
            },
            child: Row(
              children: [
                _bodyCell(
                  isCurrent ? "${scheme.name}（当前）" : scheme.name,
                  _wName,
                  color: isCurrent
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                _bodyCell(scheme.rules.length.toString(), _wCount),
                _bodyCell(scheme.sort.toString(), _wSort),
                _bodyCell(scheme.url, _wUrl),
                _bodyCell(scheme.icon, _wIcon),
              ],
            ),
          ),
        ),
      );
      rows.add(Divider(
          height: 1, thickness: 0.3, color: ThemeDefine.webBorder(context)));
    }
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: ThemeDefine.webBorder(context)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: _tableWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rows,
          ),
        ),
      ),
    );
  }

  Future<void> _showSchemeMenu(V2rayRoutingScheme scheme) async {
    var widgets = [
      ListTile(
        title: const Text("改名"),
        onTap: () async {
          Navigator.of(context).pop();
          await _renameScheme(scheme);
        },
      ),
      ListTile(
        title: const Text("删除"),
        onTap: () async {
          Navigator.of(context).pop();
          await _deleteScheme(scheme);
        },
      ),
    ];
    showSheet(
      context: context,
      body: SizedBox(
        height: 140,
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
  }

  Future<void> _addScheme() async {
    String? text = await DialogUtils.showTextInputDialog(
      context,
      "添加规则集",
      "",
      null,
      null,
      null,
      (text) {
        text = text.trim();
        if (text.isEmpty) {
          DialogUtils.showAlertDialog(context, "名称不能为空");
          return false;
        }
        for (var scheme in _schemes!.schemes) {
          if (scheme.name == text) {
            DialogUtils.showAlertDialog(context, "名称已存在");
            return false;
          }
        }
        return true;
      },
    );
    if (text == null) {
      return;
    }
    V2rayRoutingScheme scheme = V2rayRoutingScheme();
    scheme.id = V2rayRoutingSchemes.newId();
    scheme.name = text.trim();
    scheme.sort = _schemes!.nextSort();
    _schemes!.schemes.add(scheme);
    _schemes!.sortSchemes();
    _schemes!.currentSchemeId = scheme.id;
    await _save();
    setState(() {});
    if (!mounted) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: RoutingSchemeSettingsScreen.routeSettings(),
        builder: (context) => RoutingSchemeSettingsScreen(scheme: scheme),
      ),
    );
    await _load();
  }

  Future<void> _renameScheme(V2rayRoutingScheme scheme) async {
    String? text = await DialogUtils.showTextInputDialog(
      context,
      "改名",
      scheme.name,
      null,
      null,
      null,
      (text) {
        text = text.trim();
        if (text.isEmpty) {
          DialogUtils.showAlertDialog(context, "名称不能为空");
          return false;
        }
        for (var item in _schemes!.schemes) {
          if (item.id != scheme.id && item.name == text) {
            DialogUtils.showAlertDialog(context, "名称已存在");
            return false;
          }
        }
        return true;
      },
    );
    if (text == null) {
      return;
    }
    scheme.name = text.trim();
    await _save();
    setState(() {});
  }

  Future<void> _deleteScheme(V2rayRoutingScheme scheme) async {
    if (_schemes!.schemes.length <= 1) {
      await DialogUtils.showAlertDialog(context, "至少保留一个方案");
      return;
    }
    bool? ok = await DialogUtils.showConfirmDialog(
      context,
      "确定删除方案「${scheme.name}」吗？里面的规则会一起删除。",
    );
    if (ok != true) {
      return;
    }
    _schemes!.schemes.remove(scheme);
    _schemes!.ensureDefault();
    await _save();
    setState(() {});
  }
}
