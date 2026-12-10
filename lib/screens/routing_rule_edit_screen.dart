import 'package:flutter/material.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/routing_scheme_utils.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/server_select_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:tuple/tuple.dart';

// karing-v2：第 40 点 v2rayN 路由规则编辑页。
// 匹配字段仿照 DiversionGroupCustomEditScreen：域名后缀 / 域名 / 关键字 /
// 正则 / IP CIDR / 端口 / 协议；动作选择复用 ServerSelectScreen。
// 第 41 点：加 network / inboundTag / 规则集（geosite:/geoip:) 字段，
// 端口支持范围（0-65535），出站支持多节点故障转移（最多 5 个）。
class RoutingRuleEditScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "RoutingRuleEditScreen");
  }

  final V2rayRoutingRule rule;

  const RoutingRuleEditScreen({super.key, required this.rule});

  @override
  State<RoutingRuleEditScreen> createState() => _RoutingRuleEditScreenState();
}

class _RoutingRuleEditScreenState
    extends LasyRenderingState<RoutingRuleEditScreen> {
  late V2rayRoutingRule _working;
  final _nameController = TextEditingController();
  final _domainSuffixController = TextEditingController();
  final _domainController = TextEditingController();
  final _domainKeywordController = TextEditingController();
  final _domainRegexController = TextEditingController();
  final _ipCidrController = TextEditingController();
  final _portController = TextEditingController();
  final _protocolController = TextEditingController();
  final _inboundTagController = TextEditingController();
  final _ruleSetController = TextEditingController();
  String _network = "";

  @override
  void initState() {
    super.initState();
    _working = V2rayRoutingRule();
    _working.fromJson(widget.rule.toJson());
    _nameController.text = _working.name;
    _domainSuffixController.text = _working.domainSuffix.join("\n");
    _domainController.text = _working.domain.join("\n");
    _domainKeywordController.text = _working.domainKeyword.join("\n");
    _domainRegexController.text = _working.domainRegex.join("\n");
    _ipCidrController.text = _working.ipCidr.join("\n");
    _portController.text = [
      ..._working.port.map((e) => e.toString()),
      ..._working.portRanges,
    ].join("\n");
    _protocolController.text = _working.protocol.join("\n");
    _inboundTagController.text = _working.inboundTag;
    _ruleSetController.text = _working.ruleSet.join("\n");
    _network = _working.network;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _domainSuffixController.dispose();
    _domainController.dispose();
    _domainKeywordController.dispose();
    _domainRegexController.dispose();
    _ipCidrController.dispose();
    _portController.dispose();
    _protocolController.dispose();
    _inboundTagController.dispose();
    _ruleSetController.dispose();
    super.dispose();
  }

  List<String> _splitLines(TextEditingController controller) {
    return controller.text
        .split("\n")
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _pickAction() async {
    ProxyConfig? result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: ServerSelectScreen.routeSettings(),
        builder: (context) => ServerSelectScreen(
          title: "动作",
          singleSelect: ServerSelectScreenSingleSelectedOption(
            selectedServer: V2rayRoutingSchemes.actionProxyConfig(_working),
            showNone: true,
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
    if (result == null) {
      return;
    }
    setState(() {
      _working.outbound = result.groupid;
      _working.serverName = result.tag;
      // 选了单个动作，故障转移列表清空（两者互斥）。
      _working.failoverTags.clear();
    });
  }

  bool _isRealNode(ProxyConfig pc) {
    if (pc.tag.isEmpty) {
      return false;
    }
    if (pc.groupid == ServerManager.getUrltestGroupId() ||
        pc.groupid == ServerManager.getDirectGroupId() ||
        pc.groupid == ServerManager.getBlockGroupId() ||
        pc.groupid == ServerManager.getCurrentSelectedGroupId()) {
      return false;
    }
    return true;
  }

  // 多节点故障转移：多选节点，最多 5 个，按选中的顺序排；
  // 选完出站就变成故障转移（单个动作清空）。
  Future<void> _pickFailoverNodes() async {
    List<ProxyConfig> selectedServers = [];
    for (var tag in _working.failoverTags) {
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
          title: "多节点故障转移",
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
    bool truncated = false;
    if (tags.length > 5) {
      tags = tags.sublist(0, 5);
      truncated = true;
    }
    setState(() {
      _working.failoverTags = tags;
      if (tags.isNotEmpty) {
        _working.outbound = V2rayRoutingSchemes.kFailover;
        _working.serverName = "";
      } else if (_working.outbound == V2rayRoutingSchemes.kFailover) {
        _working.outbound = V2rayRoutingSchemes.kCurrentSelected;
      }
    });
    if (truncated && mounted) {
      await DialogUtils.showAlertDialog(context, "最多 5 个节点，已取前 5 个");
    }
  }

  Future<void> _save() async {
    _working.name = _nameController.text.trim();
    _working.domainSuffix = _splitLines(_domainSuffixController);
    _working.domain = _splitLines(_domainController);
    _working.domainKeyword = _splitLines(_domainKeywordController);
    _working.domainRegex = _splitLines(_domainRegexController);
    _working.ipCidr = _splitLines(_ipCidrController);
    List<int> ports = [];
    List<String> portRanges = [];
    for (var text in _splitLines(_portController)) {
      if (text.contains("-")) {
        var parts = text.split("-");
        int? start =
            parts.isNotEmpty ? int.tryParse(parts[0].trim()) : null;
        int? end = parts.length >= 2 ? int.tryParse(parts[1].trim()) : null;
        if (parts.length == 2 &&
            start != null &&
            end != null &&
            start >= 0 &&
            end <= 65535 &&
            start <= end) {
          portRanges.add("$start-$end");
          continue;
        }
        await DialogUtils.showAlertDialog(
            context, "端口范围格式不对：$text，应为 起始-结束，如 0-65535");
        return;
      }
      int? value = int.tryParse(text);
      if (value != null && value >= 0 && value <= 65535) {
        ports.add(value);
      } else {
        await DialogUtils.showAlertDialog(context, "端口格式不对：$text");
        return;
      }
    }
    _working.port = ports;
    _working.portRanges = portRanges;
    _working.protocol = _splitLines(_protocolController);
    _working.inboundTag = _inboundTagController.text.trim();
    _working.ruleSet = _splitLines(_ruleSetController);
    _working.network = _network;
    if (_working.name.isEmpty) {
      await DialogUtils.showAlertDialog(context, "名称不能为空");
      return;
    }
    if (!_working.hasMatch) {
      await DialogUtils.showAlertDialog(context, "至少填一个匹配条件");
      return;
    }
    if (_working.outbound.isEmpty ||
        (_working.outbound == V2rayRoutingSchemes.kFailover &&
            _working.failoverTags.isEmpty)) {
      await DialogUtils.showAlertDialog(context, "请选择动作");
      return;
    }
    if (!mounted) {
      return;
    }
    Navigator.pop(context, _working);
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

  Widget _buildFailoverSection() {
    List<Widget> rows = [];
    for (int i = 0; i < _working.failoverTags.length; ++i) {
      String tag = _working.failoverTags[i];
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
                          _working.failoverTags.removeAt(i);
                          _working.failoverTags.insert(i - 1, tag);
                        });
                      },
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward_outlined, size: 20),
                onPressed: i == _working.failoverTags.length - 1
                    ? null
                    : () {
                        setState(() {
                          _working.failoverTags.removeAt(i);
                          _working.failoverTags.insert(i + 1, tag);
                        });
                      },
              ),
              IconButton(
                icon: const Icon(
                  Icons.remove_circle_outlined,
                  size: 20,
                  color: Colors.red,
                ),
                onPressed: () {
                  setState(() {
                    _working.failoverTags.removeAt(i);
                    if (_working.failoverTags.isEmpty &&
                        _working.outbound ==
                            V2rayRoutingSchemes.kFailover) {
                      _working.outbound =
                          V2rayRoutingSchemes.kCurrentSelected;
                    }
                  });
                },
              ),
            ],
          ),
        ),
      );
      if (i != _working.failoverTags.length - 1) {
        rows.add(const Divider(height: 1, thickness: 0.3));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: ThemeConfig.kGroupItemHeight,
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  "多节点故障转移",
                  style: TextStyle(
                    fontSize: ThemeConfig.kFontSizeListItem,
                    fontWeight: ThemeConfig.kFontWeightListItem,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  await _pickFailoverNodes();
                },
                icon: const Icon(Icons.add_outlined, size: 20),
                label: Text(
                  _working.failoverTags.isEmpty ? "添加节点" : "改选节点",
                  style: const TextStyle(
                    fontSize: ThemeConfig.kFontSizeListSubItem,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_working.failoverTags.isEmpty)
          const Text(
            "最多 5 个节点，按顺序排；编进自动选择组，某个节点失效自动切到其他节点；都健康时按延迟挑最快的。",
            style: TextStyle(
              fontSize: ThemeConfig.kFontSizeListSubItem,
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
                        "编辑规则",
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
                          _field("名称", "如 Google", _nameController),
                          InkWell(
                            onTap: () async {
                              await _pickAction();
                            },
                            child: SizedBox(
                              height: ThemeConfig.kGroupItemHeight,
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      "动作",
                                      style: TextStyle(
                                        fontSize:
                                            ThemeConfig.kFontSizeListItem,
                                        fontWeight:
                                            ThemeConfig.kFontWeightListItem,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    V2rayRoutingSchemes.actionLabel(_working),
                                    style: const TextStyle(
                                      fontSize:
                                          ThemeConfig.kFontSizeListSubItem,
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_outlined,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          _buildFailoverSection(),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  "满足任一条件",
                                  style: TextStyle(
                                    fontSize: ThemeConfig.kFontSizeListItem,
                                    fontWeight:
                                        ThemeConfig.kFontWeightListItem,
                                  ),
                                ),
                              ),
                              Switch(
                                value: _working.or,
                                onChanged: (bool value) {
                                  setState(() {
                                    _working.or = value;
                                  });
                                },
                              ),
                            ],
                          ),
                          const Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              "打开=或（任一条件命中即匹配），关闭=与（全部条件都要命中）。",
                              style: TextStyle(
                                fontSize: ThemeConfig.kFontSizeListSubItem,
                              ),
                            ),
                          ),
                          _field(
                            "域名后缀",
                            "每行一个，如 google.com",
                            _domainSuffixController,
                          ),
                          _field(
                            "域名",
                            "每行一个，如 www.google.com 或 domain:360.cn",
                            _domainController,
                          ),
                          _field(
                            "域名关键字",
                            "每行一个，如 google",
                            _domainKeywordController,
                          ),
                          _field(
                            "域名正则",
                            "每行一个",
                            _domainRegexController,
                          ),
                          _field(
                            "IP CIDR",
                            "每行一个，如 1.2.3.0/24",
                            _ipCidrController,
                          ),
                          _field(
                            "规则集",
                            "每行一个，如 geosite:cn、geoip:cn",
                            _ruleSetController,
                          ),
                          _field(
                            "端口",
                            "每行一个，如 443；范围写 起始-结束，如 0-65535",
                            _portController,
                          ),
                          _field(
                            "协议",
                            "每行一个，如 http、bittorrent",
                            _protocolController,
                          ),
                          SizedBox(
                            height: ThemeConfig.kGroupItemHeight,
                            child: Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    "network",
                                    style: TextStyle(
                                      fontSize: ThemeConfig.kFontSizeListItem,
                                      fontWeight:
                                          ThemeConfig.kFontWeightListItem,
                                    ),
                                  ),
                                ),
                                DropdownButton<String>(
                                  value: _network,
                                  items: const [
                                    DropdownMenuItem(
                                      value: "",
                                      child: Text("全部（默认）"),
                                    ),
                                    DropdownMenuItem(
                                      value: "tcp",
                                      child: Text("tcp"),
                                    ),
                                    DropdownMenuItem(
                                      value: "udp",
                                      child: Text("udp"),
                                    ),
                                  ],
                                  onChanged: (String? value) {
                                    if (value == null) {
                                      return;
                                    }
                                    setState(() {
                                      _network = value;
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                          _field(
                            "inboundTag",
                            "入站标签，留空=全部",
                            _inboundTagController,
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
}
