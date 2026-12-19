// ignore_for_file: empty_catches

import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/utils/convert_utils.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:path/path.dart' as path;

// karing-v2：第 58 点 sing-box 版策略组（v2rayN 策略组一比一搬运，
// 不要 Xray core）。策略组就是一组节点 + 一个挑选策略，流量走到这个组时
// 按策略自动挑节点用。sing-box 能跑的策略都编成 urltest 出站。
// 策略组类型：lowestLatency（最低延迟）/ failover（故障转移）/
// mostStable（最稳定），三者 sing-box 里都是 urltest；random（随机）、
// loadBalance（负载均衡）sing-box 没有出站类型，暂时不做。
class PolicyGroup {
  // 别名（remarks）。
  String remark = "";
  // Core 类型：只 sing_box（KAV2 没有 Xray core）。
  String coreType = PolicyGroups.kCoreSingBox;
  // 策略组类型：lowestLatency / failover / mostStable。
  String strategyType = PolicyGroups.kStrategyLowestLatency;
  // 子配置项一：从哪些订阅分组里自动添加（分组 id 列表）。
  List<String> subscriptionGroupIds = [];
  // 子配置项一：别名正则过滤（空 = 不过滤）。
  String aliasRegex = "";
  // 子配置项一：自动从订阅分组添加过滤后的节点。
  bool autoAdd = false;
  // 子配置项二：手动选的节点 tag 列表。
  List<String> nodeTags = [];

  Map<String, dynamic> toJson() => {
        'remark': remark,
        'core_type': coreType,
        'strategy_type': strategyType,
        'subscription_group_ids': subscriptionGroupIds,
        'alias_regex': aliasRegex,
        'auto_add': autoAdd,
        'node_tags': nodeTags,
      };

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    remark = map["remark"] ?? "";
    coreType = map["core_type"] ?? PolicyGroups.kCoreSingBox;
    strategyType = map["strategy_type"] ?? PolicyGroups.kStrategyLowestLatency;
    subscriptionGroupIds = ConvertUtils.getListStringFromDynamic(
            map["subscription_group_ids"], false, []) ??
        [];
    aliasRegex = map["alias_regex"] ?? "";
    autoAdd = map["auto_add"] ?? false;
    nodeTags =
        ConvertUtils.getListStringFromDynamic(map["node_tags"], false, []) ??
            [];
  }

  PolicyGroup clone() {
    PolicyGroup item = PolicyGroup();
    item.remark = remark;
    item.coreType = coreType;
    item.strategyType = strategyType;
    item.subscriptionGroupIds = subscriptionGroupIds.toList();
    item.aliasRegex = aliasRegex;
    item.autoAdd = autoAdd;
    item.nodeTags = nodeTags.toList();
    return item;
  }
}

class PolicyGroups {
  static const String kFileName = "kav2_policy_groups.json";
  static const String kCoreSingBox = "sing_box";
  // karing-v2：负载均衡走 Xray balancer（aa 2026-12-19 单独设置项）。
  static const String kCoreXray = "xray";
  static const String kStrategyLowestLatency = "lowestLatency";
  static const String kStrategyFailover = "failover";
  static const String kStrategyMostStable = "mostStable";
  static const String kStrategyLoadBalance = "loadBalance";

  // 策略组出站 tag 前缀（避免跟自定义自动选择 urltest_out- 撞名）。
  static const String kTagPrefix = "policy-";

  // 节点面板里策略组分组的分组 id 前缀（分组 id 为 policy_<别名>）。
  static const String kServerGroupIdPrefix = "policy_";

  static String tagFor(String remark) => "$kTagPrefix$remark";

  static String serverGroupIdFor(String remark) =>
      "$kServerGroupIdPrefix$remark";

  // 策略组类型下拉选项（显示名，sing-box 版只留这三个）。
  static const List<String> kStrategyTypes = [
    kStrategyLowestLatency,
    kStrategyFailover,
    kStrategyMostStable,
  ];

  static String strategyLabel(String type) {
    switch (type) {
      case kStrategyFailover:
        return "故障转移";
      case kStrategyMostStable:
        return "最稳定";
      case kStrategyLoadBalance:
        return "负载均衡";
      case kStrategyLowestLatency:
      default:
        return "最低延迟";
    }
  }

  static bool isLoadBalance(PolicyGroup group) =>
      group.strategyType == kStrategyLoadBalance;

  List<PolicyGroup> groups = [];

  Map<String, dynamic> toJson() => {
        'groups': groups.map((e) => e.toJson()).toList(),
      };

  void fromJson(Map<String, dynamic>? map) {
    groups = [];
    if (map == null) {
      return;
    }
    var list = map["groups"];
    if (list is List) {
      for (var item in list) {
        if (item is Map<String, dynamic>) {
          PolicyGroup g = PolicyGroup();
          g.fromJson(item);
          if (g.remark.isNotEmpty) {
            groups.add(g);
          }
        } else if (item is Map) {
          PolicyGroup g = PolicyGroup();
          g.fromJson(Map<String, dynamic>.from(item));
          if (g.remark.isNotEmpty) {
            groups.add(g);
          }
        }
      }
    }
  }

  PolicyGroup? getByRemark(String remark) {
    for (var g in groups) {
      if (g.remark == remark) {
        return g;
      }
    }
    return null;
  }

  // 生效节点 tag 列表：手动选的 + 子配置项一自动加的（去重，只留已存在的）。
  // allOutboundsTags 是当前全部出站 tag（含各分组节点）。
  static List<String> effectiveTags(
      PolicyGroup group, Set<String> allOutboundsTags) {
    List<String> ret = [];
    for (var tag in group.nodeTags) {
      if (allOutboundsTags.contains(tag) && !ret.contains(tag)) {
        ret.add(tag);
      }
    }
    if (group.autoAdd && group.subscriptionGroupIds.isNotEmpty) {
      RegExp? reg;
      if (group.aliasRegex.isNotEmpty) {
        try {
          reg = RegExp(group.aliasRegex, caseSensitive: false);
        } catch (err) {
          reg = null;
        }
      }
      for (var groupid in group.subscriptionGroupIds) {
        var scg = ServerManager.getByGroupId(groupid);
        if (scg == null) {
          continue;
        }
        for (var server in scg.servers) {
          String tag = server.tag;
          if (tag.isEmpty || !allOutboundsTags.contains(tag)) {
            continue;
          }
          if (ret.contains(tag)) {
            continue;
          }
          if (reg != null && !reg.hasMatch(tag)) {
            continue;
          }
          ret.add(tag);
        }
      }
    }
    return ret;
  }

  // ---- 持久化：单独 JSON 文件放配置目录，跟 v2 路由方案
  //（kav2_v2_routing.json）同一套存取方式：FileSaver + 内存缓存。
  static PolicyGroups? _cache;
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

  static Future<PolicyGroups> load() async {
    if (_cache != null) {
      return _cache!;
    }
    PolicyGroups ret = PolicyGroups();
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
    _cache = ret;
    return ret;
  }

  // 配置生成是同步的：缓存命中直接返回；未命中时在 Windows 便携目录下
  // 同步读一次文件（本应用 Windows 下默认就是便携目录）；读不到返回空。
  static PolicyGroups loadSync() {
    if (_cache != null) {
      return _cache!;
    }
    PolicyGroups ret = PolicyGroups();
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
    _cache = ret;
    return ret;
  }

  static Future<void> save() async {
    if (_cache == null) {
      return;
    }
    try {
      await _filePath();
      await _fileSaver.saveAsJson(_cache);
    } catch (err) {}
  }

  static void setCache(PolicyGroups data) {
    _cache = data;
  }

  // karing-v2：第 60 点：策略组同步到节点面板。每个策略组在节点面板里
  // 对应一个真实分组（分组 id 为 policy_<别名>），里面放策略组生效节
  // 点的快照（clone，groupid 改成该分组 id）。节点面板的胶囊栏和表格
  // 直接用这个分组显示，无需改表。快照只在策略组保存时刷新；订阅更新
  // 后新加的节点要重新保存一次策略组才会出现在这里；在这个分组里改节
  // 点只改快照，不改原节点，改节点请去策略组编辑页。
  static Future<void> syncToServerGroups() async {
    PolicyGroups data = await load();
    // 全部出站 tag（算生效节点用）。
    Set<String> allTags = {};
    for (var item in ServerManager.getConfig().items) {
      for (var server in item.servers) {
        if (server.tag.isNotEmpty) {
          allTags.add(server.tag);
        }
      }
    }
    // 想要的策略组分组 id。
    Set<String> wantIds = {};
    for (var group in data.groups) {
      wantIds.add(serverGroupIdFor(group.remark));
    }
    // 删掉已不存在的策略组对应的分组。
    int before = ServerManager.getConfig().items.length;
    ServerManager.getConfig().items.removeWhere((item) =>
        item.groupid.startsWith(kServerGroupIdPrefix) &&
        !wantIds.contains(item.groupid));
    bool changed =
        ServerManager.getConfig().items.length != before;
    for (var group in data.groups) {
      String groupid = serverGroupIdFor(group.remark);
      List<String> tags = effectiveTags(group, allTags);
      // 找或建分组。
      ServerConfigGroupItem? scg = ServerManager.getByGroupId(groupid);
      if (scg == null) {
        scg = ServerConfigGroupItem();
        scg.groupid = groupid;
        ServerManager.getConfig().items.add(scg);
        changed = true;
      }
      if (scg.remark != group.remark) {
        scg.remark = group.remark;
        changed = true;
      }
      // 快照：生效节点的 clone，groupid 改成该分组 id。
      List<ProxyConfig> servers = [];
      for (var tag in tags) {
        ProxyConfig? pc = ServerManager.getConfig().getByTag(tag);
        if (pc == null) {
          continue;
        }
        ProxyConfig clone = pc.clone();
        clone.groupid = groupid;
        servers.add(clone);
      }
      Set<String> oldTags = scg.servers.map((e) => e.tag).toSet();
      Set<String> newTags = servers.map((e) => e.tag).toSet();
      if (oldTags.length != newTags.length ||
          !oldTags.containsAll(newTags)) {
        scg.servers = servers;
        changed = true;
      }
    }
    if (changed) {
      ServerManager.setDirty(true);
      await ServerManager.saveServerConfig();
    }
  }
}
