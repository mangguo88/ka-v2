import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kav2/app/utils/http_utils.dart';
import 'package:kav2/app/utils/routing_scheme_utils.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/routing_rule_edit_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/theme_define.dart';
import 'package:kav2/screens/widgets/framework.dart';

// karing-v2：第 41 点 v2rayN 规则集设置页，一比一照抄 v2rayN：
// 顶部表单（别名/排序/域名解析策略/可选地址/自定义图标/自定义 sing-box
// rule-set）+ 工具栏（添加规则/从文件导入规则/从剪贴板导入规则/
// 从订阅 Url 导入规则）+ 规则表（打勾/别名/规则类型/outboundTag/
// port/protocol/inboundTag/network/domain/ip/process）。
class RoutingSchemeSettingsScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "RoutingSchemeSettingsScreen");
  }

  final V2rayRoutingScheme scheme;

  const RoutingSchemeSettingsScreen({super.key, required this.scheme});

  @override
  State<RoutingSchemeSettingsScreen> createState() =>
      _RoutingSchemeSettingsScreenState();
}

class _RoutingSchemeSettingsScreenState
    extends LasyRenderingState<RoutingSchemeSettingsScreen> {
  V2rayRoutingSchemes? _schemes;
  bool _loading = true;
  late String _originalName;
  late int _originalSort;
  final _nameController = TextEditingController();
  final _sortController = TextEditingController();
  final _urlController = TextEditingController();
  final _iconController = TextEditingController();
  final _customRuleSetController = TextEditingController();
  String _dnsStrategy = "";
  String _singboxDnsStrategy = "";

  // 规则表各列宽（窄屏下整表横向滚动）。
  static const double _wCheck = 40;
  static const double _wName = 140;
  static const double _wType = 70;
  static const double _wOutbound = 110;
  static const double _wPort = 80;
  static const double _wProtocol = 90;
  static const double _wInbound = 90;
  static const double _wNetwork = 70;
  static const double _wMatch = 240;
  static const double _wOps = 110;
  static const double _tableWidth = _wCheck +
      _wName +
      _wType +
      _wOutbound +
      _wPort +
      _wProtocol +
      _wInbound +
      _wNetwork +
      _wMatch +
      _wOps;

  @override
  void initState() {
    super.initState();
    _originalName = widget.scheme.name;
    _originalSort = widget.scheme.sort;
    _nameController.text = widget.scheme.name;
    _sortController.text = widget.scheme.sort.toString();
    _urlController.text = widget.scheme.url;
    _iconController.text = widget.scheme.icon;
    _customRuleSetController.text = widget.scheme.customRuleSet;
    _dnsStrategy = widget.scheme.dnsStrategy;
    _singboxDnsStrategy = widget.scheme.singboxDnsStrategy;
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
    String name = _nameController.text.trim();
    widget.scheme.name = name.isEmpty ? _originalName : name;
    int? sort = int.tryParse(_sortController.text.trim());
    widget.scheme.sort = sort ?? _originalSort;
    widget.scheme.url = _urlController.text.trim();
    widget.scheme.icon = _iconController.text.trim();
    widget.scheme.customRuleSet = _customRuleSetController.text.trim();
    widget.scheme.dnsStrategy = _dnsStrategy;
    widget.scheme.singboxDnsStrategy = _singboxDnsStrategy;
    _schemes?.sortSchemes();
    _save();
    _nameController.dispose();
    _sortController.dispose();
    _urlController.dispose();
    _iconController.dispose();
    _customRuleSetController.dispose();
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
                        "规则集设置",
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
                                _buildFormCard(),
                                const SizedBox(height: 10),
                                const Text(
                                  "排序越小越靠前。域名解析策略只保存，不改变实际解析行为。自定义 sing-box rule-set 填 http(s) 的 .srs/.json 地址才会编进配置，填本地路径只保存；可选地址只保存，导入规则时要另外填地址。",
                                  style: TextStyle(
                                    fontSize:
                                        ThemeConfig.kFontSizeListSubItem,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildToolbar(),
                                const SizedBox(height: 10),
                                const Text(
                                  "规则列表",
                                  style: TextStyle(
                                    fontSize: ThemeConfig.kFontSizeListItem,
                                    fontWeight:
                                        ThemeConfig.kFontWeightListItem,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _buildRuleTable(),
                                const SizedBox(height: 10),
                                const Text(
                                  "规则按顺序从上到下匹配，先匹配先赢；点一行进规则编辑，行尾 ↑ ↓ 改顺序，× 删除；改完下次重连生效。outboundTag 是这条规则走哪里：direct=直连、block=拦截、proxy=代理、节点名=指定节点、故障转移（N个）=多节点故障转移。",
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

  Widget _formField(
      String label, TextEditingController controller, TextInputType? type) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: ThemeConfig.kFontSizeListItem,
                fontWeight: ThemeConfig.kFontWeightListItem,
              ),
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: type,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.fromLTRB(8, 8, 8, 8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _formDropdown(String label, String value, List<String> options,
      void Function(String) onChanged) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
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
              onChanged: (String? v) {
                if (v == null) {
                  return;
                }
                onChanged(v);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _formFileField(
      String label, TextEditingController controller, FileType fileType) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: ThemeConfig.kFontSizeListItem,
                fontWeight: ThemeConfig.kFontWeightListItem,
              ),
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.fromLTRB(8, 8, 8, 8),
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton(
            onPressed: () async {
              FilePickerResult? result = await FilePicker.pickFiles(
                type: fileType,
              );
              if (result == null || result.files.isEmpty) {
                return;
              }
              String? filePath = result.files.single.path;
              if (filePath == null || filePath.isEmpty) {
                return;
              }
              setState(() {
                controller.text = filePath;
              });
            },
            child: const Text("浏览"),
          ),
        ],
      ),
    );
  }

  Widget _buildFormCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(
          children: [
            _formField("别名", _nameController, null),
            _formField("排序", _sortController, TextInputType.number),
            _formDropdown(
              "域名解析策略",
              _dnsStrategy,
              V2rayRoutingSchemes.kDnsStrategyOptions,
              (v) {
                setState(() {
                  _dnsStrategy = v;
                });
              },
            ),
            _formDropdown(
              "sing-box 域名解析策略",
              _singboxDnsStrategy,
              V2rayRoutingSchemes.kSingboxDnsStrategyOptions,
              (v) {
                setState(() {
                  _singboxDnsStrategy = v;
                });
              },
            ),
            _formField("可选地址（Url)", _urlController, null),
            _formFileField("自定义图标", _iconController, FileType.image),
            _formFileField("自定义 sing-box rule-set",
                _customRuleSetController, FileType.any),
          ],
        ),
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
            await _addRule();
          },
          icon: const Icon(Icons.add_outlined, size: 20),
          label: const Text("添加规则"),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            await _importFromFile();
          },
          icon: const Icon(Icons.file_upload_outlined, size: 20),
          label: const Text("从文件导入规则"),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            await _importFromClipboard();
          },
          icon: const Icon(Icons.content_paste_outlined, size: 20),
          label: const Text("从剪贴板导入规则"),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            await _importFromUrl();
          },
          icon: const Icon(Icons.cloud_download_outlined, size: 20),
          label: const Text("从订阅 Url 导入规则"),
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

  Widget _buildRuleTable() {
    var scheme = widget.scheme;
    List<Widget> rows = [];
    rows.add(
      Container(
        height: 36,
        color: ThemeDefine.webThead(context),
        child: Row(
          children: [
            SizedBox(width: _wCheck),
            _headerCell("别名", _wName),
            _headerCell("规则类型", _wType),
            _headerCell("outboundTag", _wOutbound),
            _headerCell("port", _wPort),
            _headerCell("protocol", _wProtocol),
            _headerCell("inboundTag", _wInbound),
            _headerCell("network", _wNetwork),
            _headerCell("domain / ip / process", _wMatch),
            _headerCell("操作", _wOps),
          ],
        ),
      ),
    );
    for (int i = 0; i < scheme.rules.length; ++i) {
      var rule = scheme.rules[i];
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
              await _editRule(i);
            },
            child: Row(
              children: [
                SizedBox(
                  width: _wCheck,
                  child: Checkbox(
                    value: rule.enable,
                    materialTapTargetSize:
                        MaterialTapTargetSize.shrinkWrap,
                    onChanged: (bool? value) async {
                      rule.enable = value ?? true;
                      await _save();
                      setState(() {});
                    },
                  ),
                ),
                _bodyCell(rule.name, _wName,
                    color: rule.enable ? null : Colors.grey),
                _bodyCell(rule.type, _wType),
                _bodyCell(
                    V2rayRoutingSchemes.outboundTagDisplay(rule), _wOutbound),
                _bodyCell(rule.portDisplay, _wPort),
                _bodyCell(rule.protocol.join(", "), _wProtocol),
                _bodyCell(rule.inboundTag, _wInbound),
                _bodyCell(rule.network, _wNetwork),
                _bodyCell(rule.domainIpProcessDisplay, _wMatch),
                SizedBox(
                  width: _wOps,
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_upward_outlined,
                            size: 18),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: i == 0
                            ? null
                            : () async {
                                scheme.rules.removeAt(i);
                                scheme.rules.insert(i - 1, rule);
                                await _save();
                                setState(() {});
                              },
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_downward_outlined,
                            size: 18),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: i == scheme.rules.length - 1
                            ? null
                            : () async {
                                scheme.rules.removeAt(i);
                                scheme.rules.insert(i + 1, rule);
                                await _save();
                                setState(() {});
                              },
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.remove_circle_outlined,
                          size: 18,
                          color: Colors.red,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () async {
                          await _deleteRule(i);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      rows.add(Divider(
          height: 1, thickness: 0.3, color: ThemeDefine.webBorder(context)));
    }
    if (scheme.rules.isEmpty) {
      rows.add(
        const SizedBox(
          height: 44,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: EdgeInsets.fromLTRB(6, 0, 6, 0),
              child: Text(
                "当前方案还没有规则，点上面添加规则。",
                style: TextStyle(
                  fontSize: ThemeConfig.kFontSizeListSubItem,
                ),
              ),
            ),
          ),
        ),
      );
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

  Future<void> _addRule() async {
    V2rayRoutingRule rule = V2rayRoutingRule();
    rule.outbound = V2rayRoutingSchemes.kCurrentSelected;
    var result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: RoutingRuleEditScreen.routeSettings(),
        builder: (context) => RoutingRuleEditScreen(rule: rule),
      ),
    );
    if (result == null || result is! V2rayRoutingRule) {
      return;
    }
    widget.scheme.rules.add(result);
    await _save();
    setState(() {});
  }

  Future<void> _editRule(int index) async {
    var rule = widget.scheme.rules[index];
    var result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: RoutingRuleEditScreen.routeSettings(),
        builder: (context) => RoutingRuleEditScreen(rule: rule),
      ),
    );
    if (result == null || result is! V2rayRoutingRule) {
      return;
    }
    widget.scheme.rules[index] = result;
    await _save();
    setState(() {});
  }

  Future<void> _deleteRule(int index) async {
    var rule = widget.scheme.rules[index];
    bool? ok = await DialogUtils.showConfirmDialog(
      context,
      "确定删除规则「${rule.name}」吗？",
    );
    if (ok != true) {
      return;
    }
    widget.scheme.rules.removeAt(index);
    await _save();
    setState(() {});
  }

  Future<void> _applyImportResult(V2rayRuleImportResult result) async {
    if (result.error != null) {
      await DialogUtils.showAlertDialog(context, result.error!);
      return;
    }
    int schemeAdded = 0;
    if (result.schemes.isNotEmpty && _schemes != null) {
      for (var scheme in result.schemes) {
        scheme.sort = _schemes!.nextSort();
        _schemes!.schemes.add(scheme);
        schemeAdded++;
      }
      _schemes!.sortSchemes();
    }
    int ruleAdded = 0;
    if (result.rules.isNotEmpty) {
      for (var rule in result.rules) {
        bool exists = false;
        for (var r in widget.scheme.rules) {
          if (r.name == rule.name) {
            exists = true;
            break;
          }
        }
        if (exists) {
          result.skipped++;
          continue;
        }
        widget.scheme.rules.add(rule);
        ruleAdded++;
      }
    }
    await _save();
    setState(() {});
    if (!mounted) {
      return;
    }
    String msg = "导入完成：规则 $ruleAdded 条";
    if (schemeAdded > 0) {
      msg += "，方案 $schemeAdded 个";
    }
    if (result.skipped > 0) {
      msg += "，跳过 ${result.skipped} 条（重名或无法解析）";
    }
    await DialogUtils.showAlertDialog(context, msg);
  }

  Future<void> _importFromFile() async {
    FilePickerResult? result = await FilePicker.pickFiles(
      type: FileType.any,
    );
    if (result == null || result.files.isEmpty) {
      return;
    }
    String? filePath = result.files.single.path;
    if (filePath == null || filePath.isEmpty) {
      return;
    }
    try {
      String content = await File(filePath).readAsString();
      var parsed = V2rayRoutingSchemes.parseRulesText(content);
      await _applyImportResult(parsed);
    } catch (err) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "读取文件失败：$err");
    }
  }

  Future<void> _importFromClipboard() async {
    ClipboardData? data;
    try {
      data = await Clipboard.getData("text/plain");
    } catch (err) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "读取剪贴板失败：$err");
      return;
    }
    if (data == null || data.text == null || data.text!.trim().isEmpty) {
      if (!mounted) {
        return;
      }
      await DialogUtils.showAlertDialog(context, "剪贴板是空的");
      return;
    }
    var parsed = V2rayRoutingSchemes.parseRulesText(data.text!);
    await _applyImportResult(parsed);
  }

  Future<void> _importFromUrl() async {
    String? url = await DialogUtils.showTextInputDialog(
      context,
      "从订阅 Url 导入规则",
      "",
      "https://",
      TextInputType.url,
      null,
      (text) {
        text = text.trim();
        if (text.isEmpty) {
          DialogUtils.showAlertDialog(context, "地址不能为空");
          return false;
        }
        if (!text.startsWith("http://") && !text.startsWith("https://")) {
          DialogUtils.showAlertDialog(context, "地址要以 http:// 或 https:// 开头");
          return false;
        }
        return true;
      },
    );
    if (url == null) {
      return;
    }
    url = url.trim();
    var result = await HttpUtils.httpGetRequest(
      url,
      null,
      null,
      const Duration(seconds: 30),
      null,
      null,
    );
    if (!mounted) {
      return;
    }
    if (result.error != null) {
      await DialogUtils.showAlertDialog(
          context, "拉取失败：${result.error!.message}");
      return;
    }
    if (result.data == null || result.data!.trim().isEmpty) {
      await DialogUtils.showAlertDialog(context, "拉到的内容是空的");
      return;
    }
    var parsed = V2rayRoutingSchemes.parseRulesText(result.data!);
    await _applyImportResult(parsed);
  }
}
