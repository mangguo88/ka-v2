import 'package:flutter/material.dart';

import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/utils/policy_group_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/server_select_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/square_switch.dart';
import 'package:tuple/tuple.dart';

// karing-v2：第 58 点：策略组编辑页（v2rayN 策略组配置页一比一搬运，
// sing-box 版）。配置项：别名、Core 类型（只 sing_box）、策略组类型
//（最低延迟/故障转移/最稳定）；子配置项一从订阅分组中自动添加（订阅分组
// + 别名正则过滤 + 自动添加），子配置项二从自建中选择添加，子配置项预览。
class PolicyGroupEditScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "PolicyGroupEditScreen");
  }

  final PolicyGroup group;
  // karing-v2：负载均衡单独设置项（aa 2026-12-19），复用本编辑页：
  // Core 固定 xray、类型固定负载均衡，选节点/分组方式不变。
  final bool loadBalance;

  const PolicyGroupEditScreen(
      {super.key, required this.group, this.loadBalance = false});

  @override
  State<PolicyGroupEditScreen> createState() => _PolicyGroupEditScreenState();
}

class _PolicyGroupEditScreenState
    extends LasyRenderingState<PolicyGroupEditScreen> {
  late PolicyGroup _working;
  final _remarkController = TextEditingController();
  final _regexController = TextEditingController();

  // v2rayN 截图里的常用别名正则过滤（过滤掉过期/到期/重置的节点等）。
  static const List<String> _regexPresets = [
    "^(?!.*(?:过期|到期|重置|Remaining|Expire|Reset).*)",
    "^(?!.*(?:过期|到期|重置|Remaining|Expire|Reset).*)(?:专线|PLC|EPL|中转).*",
    "^(?!.*(?:过期|到期|重置|Remaining|Expire|Reset).*)(?:日本|JP|jp|Japan).*",
    "^(?!.*(?:过期|到期|重置|Remaining|Expire|Reset).*)(?:美国|US|us|USA).*",
  ];

  @override
  void initState() {
    super.initState();
    _working = PolicyGroup();
    _working.fromJson(widget.group.toJson());
    if (widget.loadBalance) {
      _working.coreType = PolicyGroups.kCoreXray;
      _working.strategyType = PolicyGroups.kStrategyLoadBalance;
    }
    _remarkController.text = _working.remark;
    _regexController.text = _working.aliasRegex;
  }

  @override
  void dispose() {
    _remarkController.dispose();
    _regexController.dispose();
    super.dispose();
  }

  bool _isRealNode(ProxyConfig pc) {
    if (pc.tag.isEmpty) {
      return false;
    }
    if (pc.groupid == ServerManager.getUrltestGroupId() ||
        pc.groupid == ServerManager.getDirectGroupId() ||
        pc.groupid == ServerManager.getBlockGroupId() ||
        pc.groupid == ServerManager.getCurrentSelectedGroupId() ||
        pc.groupid == ServerManager.getPolicyGroupId()) {
      return false;
    }
    return true;
  }

  // 订阅分组（能往策略组里自动加节点的分组）：排除自定义、自动选择、
  // 直连、拦截、当前选择这些特殊分组。
  List<ServerConfigGroupItem> _subscriptionGroups() {
    List<ServerConfigGroupItem> ret = [];
    for (var group in ServerManager.getConfig().items) {
      if (group.groupid == ServerManager.getCustomGroupId() ||
          group.groupid == ServerManager.getUrltestGroupId() ||
          group.groupid == ServerManager.getDirectGroupId() ||
          group.groupid == ServerManager.getBlockGroupId() ||
          group.groupid == ServerManager.getCurrentSelectedGroupId()) {
        continue;
      }
      if (group.servers.isEmpty) {
        continue;
      }
      ret.add(group);
    }
    return ret;
  }

  // 全部出站 tag（算预览用）。
  Set<String> _allOutboundTags() {
    Set<String> ret = {};
    for (var group in ServerManager.getConfig().items) {
      for (var server in group.servers) {
        if (server.tag.isNotEmpty) {
          ret.add(server.tag);
        }
      }
    }
    return ret;
  }

  List<String> get _effectiveTags =>
      PolicyGroups.effectiveTags(_working, _allOutboundTags());

  Future<void> _save() async {
    _working.remark = _remarkController.text.trim();
    _working.aliasRegex = _regexController.text.trim();
    if (_working.remark.isEmpty) {
      await DialogUtils.showAlertDialog(context, "别名不能为空");
      return;
    }
    // 新建时别名不能跟已有的重复（编辑时自己不算）。
    PolicyGroups data = await PolicyGroups.load();
    if (!mounted) {
      return;
    }
    for (var g in data.groups) {
      if (g.remark == _working.remark &&
          g.remark != widget.group.remark) {
        await DialogUtils.showAlertDialog(context, "别名已存在");
        return;
      }
    }
    if (widget.loadBalance && _effectiveTags.length < 2) {
      await DialogUtils.showAlertDialog(
          context, "负载均衡至少选 2 个节点（可勾单个节点或整个分组）");
      return;
    }
    if (_working.nodeTags.isEmpty &&
        !(_working.autoAdd && _working.subscriptionGroupIds.isNotEmpty)) {
      await DialogUtils.showAlertDialog(
          context, "至少选一个节点，或在子配置项一里打开自动添加并选订阅分组");
      return;
    }
    if (!mounted) {
      return;
    }
    Navigator.pop(context, _working);
  }

  Future<void> _pickNodes() async {
    List<ProxyConfig> selectedServers = [];
    for (var tag in _working.nodeTags) {
      ProxyConfig? pc = ServerManager.getConfig().getByTag(tag);
      if (pc != null && _isRealNode(pc)) {
        selectedServers.add(pc);
      }
    }
    var result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: ServerSelectScreen.routeSettings(),
        builder: (context) => ServerSelectScreen(
          title: "从自建中选择添加",
          singleSelect: null,
          multiSelect: ServerSelectScreenMultiSelectedOption(
            selectedServers: selectedServers,
            showSearchKeywords: false,
          ),
        ),
      ),
    );
    if (result == null) {
      return;
    }
    List<ProxyConfig> picked = [];
    if (result is Tuple2<List<String>, List<ProxyConfig>>) {
      picked = result.item2;
    } else if (result is List<ProxyConfig>) {
      picked = result;
    }
    List<String> tags = [];
    for (var pc in picked) {
      if (!_isRealNode(pc)) {
        continue;
      }
      if (tags.contains(pc.tag)) {
        continue;
      }
      tags.add(pc.tag);
    }
    setState(() {
      _working.nodeTags = tags;
    });
  }

  Future<void> _pickSubscriptionGroups() async {
    List<ServerConfigGroupItem> groups = _subscriptionGroups();
    if (groups.isEmpty) {
      await DialogUtils.showAlertDialog(context, "没有可用的订阅分组");
      return;
    }
    Set<String> selected = _working.subscriptionGroupIds.toSet();
    List<Widget> widgets = [];
    for (var group in groups) {
      widgets.add(
        StatefulBuilder(
          builder: (context, setStateSheet) {
            return CheckboxListTile(
              title: Text(group.remark.isNotEmpty
                  ? group.remark
                  : group.groupid),
              subtitle: Text("${group.servers.length} 个节点"),
              value: selected.contains(group.groupid),
              onChanged: (bool? value) {
                setStateSheet(() {
                  if (value == true) {
                    selected.add(group.groupid);
                  } else {
                    selected.remove(group.groupid);
                  }
                });
              },
            );
          },
        ),
      );
    }
    await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("订阅分组"),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: widgets,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("取消"),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _working.subscriptionGroupIds = selected.toList();
                });
                Navigator.pop(context);
              },
              child: const Text("确定"),
            ),
          ],
        );
      },
    );
  }

  Widget _field(
      String label, String hint, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
      child: TextField(
        controller: controller,
        maxLines: null,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: label,
          hintText: hint,
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          title,
          style: const TextStyle(
            fontSize: ThemeConfig.kFontSizeTitle,
            fontWeight: ThemeConfig.kFontWeightTitle,
          ),
        ),
      ),
    );
  }

  Widget _dropdownRow(String label, String value, List<String> options,
      List<String> labels, ValueChanged<String> onChanged) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: ThemeConfig.kFontSizeListItem,
              ),
            ),
          ),
          Expanded(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              items: [
                for (int i = 0; i < options.length; i++)
                  DropdownMenuItem<String>(
                    value: options[i],
                    child: Text(labels[i]),
                  ),
              ],
              onChanged: (String? v) {
                if (v != null) {
                  onChanged(v);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubConfig1() {
    List<String> groupNames = [];
    for (var groupid in _working.subscriptionGroupIds) {
      var group = ServerManager.getByGroupId(groupid);
      if (group != null) {
        groupNames.add(
            group.remark.isNotEmpty ? group.remark : group.groupid);
      }
    }
    return Column(
      children: [
        _sectionTitle("子配置项一，从订阅分组中自动添加"),
        InkWell(
          onTap: () async {
            await _pickSubscriptionGroups();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                const SizedBox(
                  width: 110,
                  child: Text(
                    "订阅分组",
                    style: TextStyle(
                      fontSize: ThemeConfig.kFontSizeListItem,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    groupNames.isEmpty
                        ? "未选择"
                        : groupNames.join("、"),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: ThemeConfig.kFontSizeListItem,
                    ),
                  ),
                ),
                const Icon(Icons.arrow_forward_ios_rounded, size: 16),
              ],
            ),
          ),
        ),
        _field("别名正则过滤", "如 ^(?!.*(?:过期|到期|重置).*)", _regexController),
        _dropdownRow(
          "常用正则",
          "",
          ["", ..._regexPresets],
          ["不填", "过滤过期/到期/重置", "专线/中转", "日本", "美国"],
          (v) {
            setState(() {
              _regexController.text = v;
            });
          },
        ),
        Row(
          children: [
            const Expanded(
              child: Text(
                "自动从订阅分组添加过滤后",
                style: TextStyle(
                  fontSize: ThemeConfig.kFontSizeListItem,
                ),
              ),
            ),
            SquareSwitch(
              value: _working.autoAdd,
              onChanged: (bool v) {
                setState(() {
                  _working.autoAdd = v;
                });
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSubConfig2() {
    List<Widget> rows = [];
    for (int i = 0; i < _working.nodeTags.length; ++i) {
      String tag = _working.nodeTags[i];
      rows.add(
        SizedBox(
          height: ThemeConfig.kGroupItemHeight,
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  "${i + 1}",
                  style: const TextStyle(
                    fontSize: ThemeConfig.kFontSizeListSubItem,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  tag,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: ThemeConfig.kFontSizeListItem,
                    fontWeight: ThemeConfig.kFontWeightListItem,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_upward_outlined, size: 20),
                onPressed: i == 0
                    ? null
                    : () {
                        setState(() {
                          String t = _working.nodeTags[i - 1];
                          _working.nodeTags[i - 1] = tag;
                          _working.nodeTags[i] = t;
                        });
                      },
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward_outlined, size: 20),
                onPressed: i == _working.nodeTags.length - 1
                    ? null
                    : () {
                        setState(() {
                          String t = _working.nodeTags[i + 1];
                          _working.nodeTags[i + 1] = tag;
                          _working.nodeTags[i] = t;
                        });
                      },
              ),
              IconButton(
                icon: const Icon(Icons.close_outlined, size: 20),
                onPressed: () {
                  setState(() {
                    _working.nodeTags.removeAt(i);
                  });
                },
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        _sectionTitle("子配置项二，从自建中选择添加"),
        InkWell(
          onTap: () async {
            await _pickNodes();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: const Row(
              children: [
                Expanded(
                  child: Text(
                    "添加节点",
                    style: TextStyle(
                      fontSize: ThemeConfig.kFontSizeListItem,
                      color: Colors.green,
                    ),
                  ),
                ),
                Icon(Icons.arrow_forward_ios_rounded, size: 16),
              ],
            ),
          ),
        ),
        ...rows,
      ],
    );
  }

  Widget _buildPreview() {
    List<String> tags = _effectiveTags;
    List<Widget> rows = [];
    for (int i = 0; i < tags.length; ++i) {
      rows.add(
        SizedBox(
          height: ThemeConfig.kGroupItemHeight,
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  "${i + 1}",
                  style: const TextStyle(
                    fontSize: ThemeConfig.kFontSizeListSubItem,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  tags[i],
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: ThemeConfig.kFontSizeListItem,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        _sectionTitle("子配置项预览（${tags.length} 个节点）"),
        if (tags.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                "还没有节点：去子配置项二选节点，或在子配置项一打开自动添加并选订阅分组。",
                style: TextStyle(
                  fontSize: ThemeConfig.kFontSizeListItem,
                  color: Colors.grey,
                ),
              ),
            ),
          ),
        ...rows,
      ],
    );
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
              Row(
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
                      widget.loadBalance ? "负载均衡" : "策略组",
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: ThemeConfig.kFontWeightTitle,
                        fontSize: ThemeConfig.kFontSizeTitle,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () async {
                      await _save();
                    },
                    child: const SizedBox(
                      width: 50,
                      height: 30,
                      child: Icon(Icons.done_outlined, size: 26),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Scrollbar(
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      child: Column(
                        children: [
                          _field("别名 (remarks)", "如 美国优选",
                              _remarkController),
                          if (widget.loadBalance) ...[
                            _dropdownRow(
                              "Core 类型",
                              PolicyGroups.kCoreXray,
                              [PolicyGroups.kCoreXray],
                              ["xray"],
                              (v) {},
                            ),
                            _dropdownRow(
                              "类型",
                              PolicyGroups.kStrategyLoadBalance,
                              [PolicyGroups.kStrategyLoadBalance],
                              ["负载均衡"],
                              (v) {},
                            ),
                          ] else ...[
                            _dropdownRow(
                              "Core 类型",
                              PolicyGroups.kCoreSingBox,
                              [PolicyGroups.kCoreSingBox],
                              ["sing_box"],
                              (v) {},
                            ),
                            _dropdownRow(
                              "策略组类型",
                              _working.strategyType,
                              PolicyGroups.kStrategyTypes,
                              PolicyGroups.kStrategyTypes
                                  .map((e) =>
                                      PolicyGroups.strategyLabel(e))
                                  .toList(),
                              (v) {
                                setState(() {
                                  _working.strategyType = v;
                                });
                              },
                            ),
                          ],
                          _buildSubConfig1(),
                          _buildSubConfig2(),
                          _buildPreview(),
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
}
