import 'package:flutter/material.dart';

import 'package:kav2/app/utils/policy_group_utils.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/policy_group_edit_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';

// karing-v2：第 58 点：策略组列表页（v2rayN 策略组一比一搬运，sing-box 版）。
// 入口在设置页“策略组配置”（第 86 点从链式代理配置页移出）。
// 点一行进编辑页，右上角 + 新建，长按删。
class PolicyGroupScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "PolicyGroupScreen");
  }

  // karing-v2：负载均衡单独设置项（aa 2026-12-19），复用本列表页，
  // 只显示负载均衡组；策略组页只显示非负载均衡组。
  final bool loadBalance;

  // karing-v2：aa 2026-12-19 点名，设置页点「策略组配置/负载均衡
  // 配置」直接进创建页面，不用再点右上角 +；创建页返回后落到本
  // 列表页，已有项照样能看/编辑/删除，不丢功能。
  final bool directCreate;

  const PolicyGroupScreen(
      {super.key, this.loadBalance = false, this.directCreate = false});

  @override
  State<PolicyGroupScreen> createState() => _PolicyGroupScreenState();
}

class _PolicyGroupScreenState
    extends LasyRenderingState<PolicyGroupScreen> {
  List<PolicyGroup> _groups = [];

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.directCreate && mounted) {
        _onTapAdd();
      }
    });
  }

  Future<void> _load() async {
    PolicyGroups data = await PolicyGroups.load();
    _groups = data.groups
        .where((e) => PolicyGroups.isLoadBalance(e) == widget.loadBalance)
        .map((e) => e.clone())
        .toList();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _save() async {
    PolicyGroups data = await PolicyGroups.load();
    // 只替换本类（策略组/负载均衡），另一类原样保留。
    data.groups = [
      ...data.groups
          .where((e) => PolicyGroups.isLoadBalance(e) != widget.loadBalance),
      ..._groups.map((e) => e.clone()),
    ];
    PolicyGroups.setCache(data);
    await PolicyGroups.save();
    // karing-v2：第 60 点：策略组同步到节点面板（建/改/删都同步）。
    await PolicyGroups.syncToServerGroups();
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
                      await _onTapAdd();
                    },
                    child: const SizedBox(
                      width: 50,
                      height: 30,
                      child: Icon(Icons.add_outlined, size: 26),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(child: _loadListView()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loadListView() {
    return Scrollbar(
      thumbVisibility: true,
      child: ListView.separated(
        itemCount: _groups.length,
        itemBuilder: (BuildContext context, int index) {
          var group = _groups[index];
          return _createRow(group);
        },
        separatorBuilder: (BuildContext context, int index) {
          return const Divider(height: 1, thickness: 0.3);
        },
      ),
    );
  }

  Widget _createRow(PolicyGroup group) {
    int nodeCount = group.nodeTags.length;
    if (group.autoAdd) {
      nodeCount += group.subscriptionGroupIds.length;
    }
    return InkWell(
      onTap: () async {
        await _onTapEdit(group);
      },
      onLongPress: () async {
        await _onTapDelete(group);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.remark,
                    style: TextStyle(
                      fontSize: ThemeConfig.kFontSizeGroupItem,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "${PolicyGroups.strategyLabel(group.strategyType)}"
                    " · ${group.coreType}"
                    " · $nodeCount 个节点",
                    style: TextStyle(
                      fontSize: ThemeConfig.kFontSizeGroupItem,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios_rounded, size: 16),
          ],
        ),
      ),
    );
  }

  Future<void> _onTapAdd() async {
    PolicyGroup group = PolicyGroup();
    var result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: PolicyGroupEditScreen.routeSettings(),
        builder: (context) => PolicyGroupEditScreen(
            group: group, loadBalance: widget.loadBalance),
      ),
    );
    if (result is PolicyGroup) {
      _groups.add(result);
      await _save();
      setState(() {});
    }
  }

  Future<void> _onTapEdit(PolicyGroup group) async {
    var result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: PolicyGroupEditScreen.routeSettings(),
        builder: (context) => PolicyGroupEditScreen(
            group: group.clone(), loadBalance: widget.loadBalance),
      ),
    );
    if (result is PolicyGroup) {
      int index = _groups.indexWhere((e) => e.remark == group.remark);
      if (index >= 0) {
        _groups[index] = result;
        await _save();
        setState(() {});
      }
    }
  }

  Future<void> _onTapDelete(PolicyGroup group) async {
    bool? ok = await DialogUtils.showConfirmDialog(
      context,
      widget.loadBalance
          ? "确定删除负载均衡「${group.remark}」吗？"
          : "确定删除策略组「${group.remark}」吗？",
    );
    if (ok != true) {
      return;
    }
    _groups.removeWhere((e) => e.remark == group.remark);
    await _save();
    setState(() {});
  }
}
