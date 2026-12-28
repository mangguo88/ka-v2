// ignore_for_file: unused_catch_stack, empty_catches

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/widgets.dart';
import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/board_provider_manager.dart';

//import 'package:class_to_string/class_to_string.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_lifecycle_state_notify.dart';
import 'package:kav2/app/utils/auto_conf_utils.dart';
import 'package:kav2/app/utils/backup_and_sync_utils.dart';
import 'package:kav2/app/utils/clash_api.dart';
import 'package:kav2/app/utils/cloudflare_warp_utils.dart';
import 'package:kav2/app/utils/convert_utils.dart';

import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/http_utils.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/ruleset_codes_utils.dart';
import 'package:kav2/app/utils/singbox_config_builder.dart';
import 'package:kav2/app/utils/singbox_dns.dart';
import 'package:kav2/app/utils/singbox_outbound.dart';
import 'package:kav2/app/utils/tag_gen.dart';
import 'package:kav2/app/utils/tsubasa_core_manager.dart';
import 'package:kav2/app/utils/zip_utils.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:path/path.dart' as path;
import 'package:tuple/tuple.dart';
import 'package:uuid/uuid.dart';
import 'package:vpn_service/state.dart';

const int kRemarkMaxLength = 32;

class ServerConfig {
  List<ServerConfigGroupItem> items = [];

  void clear() {
    items = [];
  }

  ServerConfig clone(bool includeDisable, bool includeServers) {
    ServerConfig config = ServerConfig();
    for (var i in items) {
      if (!includeDisable) {
        if (!i.enable) {
          continue;
        }
      }

      config.items.add(i.clone());
    }
    return config;
  }

  Map<String, dynamic> toJson() => {'items': items};

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    // karing-v2：先清空再加——loadServerConfig 每次都调 fromJson，
    // 不清空会把同一批分組重复追加（表格/胶囊出现重复分组）。
    items.clear();
    var tempItems = map["items"] ?? [];

    bool hasCustom = false;
    int index = 1;
    for (var item in tempItems) {
      ServerConfigGroupItem server = ServerConfigGroupItem();
      server.fromJson(item);
      server.index = index++;

      items.add(server);
      if (server.groupid == ServerManager.getCustomGroupId()) {
        hasCustom = true;
      }
    }
    if (!hasCustom) {
      ServerConfigGroupItem item = ServerConfigGroupItem();
      item.index = 0;
      item.groupid = ServerManager.getCustomGroupId();
      item.type = SubscriptionLinkType.singbox;
      item.editAble = false;
      items.insert(0, item);
    }
  }

  bool removeGroup(String groupid, Set<String> removeTags) {
    if (groupid.isEmpty) {
      return false;
    }
    if (groupid == ServerManager.getCustomGroupId()) {
      return false;
    }
    for (var item in items) {
      if (item.groupid == groupid) {
        removeTags.addAll(item.servers.map((e) => e.tag));
        items.remove(item);
        return true;
      }
    }

    return false;
  }

  bool isEnable(String groupid) {
    if (groupid.isEmpty) {
      return false;
    }
    for (var item in items) {
      if (item.groupid == groupid) {
        return item.enable;
      }
    }

    return false;
  }

  void updateGroupTranffic(String groupid, SubscriptionTraffic? traffic) {
    if (groupid.isEmpty) {
      return;
    }
    if (groupid == ServerManager.getCustomGroupId()) {
      return;
    }
    for (var item in items) {
      if (item.groupid == groupid) {
        item.traffic = traffic;
        return;
      }
    }
  }

  int getServersCount(bool includeDisabled) {
    int count = 0;
    for (var item in items) {
      if (!includeDisabled) {
        if (!item.enable) {
          continue;
        }
      }
      count = count + item.servers.length;
    }
    return count;
  }

  int getCount(bool includeDisabled, bool includeCustom) {
    int count = 0;
    for (var item in items) {
      if (!includeCustom) {
        if (item.groupid == ServerManager.getCustomGroupId()) {
          continue;
        }
      }

      if (!includeDisabled) {
        if (!item.enable) {
          continue;
        }
      }
      count = count + 1;
    }
    return count;
  }

  ProxyConfig? getByTag(String tag) {
    for (var item in items) {
      if (!item.enable) {
        continue;
      }
      ProxyConfig? config = item.getByTag(tag);
      if (config != null) {
        return config;
      }
    }
    return null;
  }

  ProxyConfig? getByGroupIdAndTag(String groupid, String tag) {
    for (var item in items) {
      if (!item.enable) {
        continue;
      }
      if (item.groupid != groupid) {
        continue;
      }
      ProxyConfig? config = item.getByTag(tag);
      if (config != null) {
        return config;
      }
    }
    return null;
  }
}

class DiversionGroupConfig {
  List<ServerDiversionGroupItem> items = [];
  List<ServerDiversionGroupRuleSetItem> ruleSetItems = [];

  void clear() {
    items = [];
    ruleSetItems = [];
  }

  DiversionGroupConfig clone() {
    DiversionGroupConfig config = DiversionGroupConfig();
    for (var i in items) {
      config.items.add(i.clone());
    }
    return config;
  }

  Map<String, dynamic> toJson() => {
    'items': items,
    'rule_set_items': ruleSetItems,
  };

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    bool hasCustom = false;
    var temp = map["items"] ?? [];
    var tempRuleSetItems = map["rule_set_items"] ?? [];
    for (var i in temp) {
      ServerDiversionGroupItem item = ServerDiversionGroupItem();
      item.fromJson(i, true, ServerManager.getCustomGroupId());
      items.add(item);
      if (item.groupid == ServerManager.getCustomGroupId()) {
        hasCustom = true;
        item.editAble = false;
      }
    }
    if (!hasCustom) {
      ServerDiversionGroupItem item = ServerDiversionGroupItem();
      item.groupid = ServerManager.getCustomGroupId();
      item.editAble = false;
      items.insert(0, item);
    }
    Set<String> exists = {};
    for (var item in tempRuleSetItems) {
      ServerDiversionGroupRuleSetItem ruleset =
          ServerDiversionGroupRuleSetItem();
      ruleset.fromJson(item);
      String key = ruleset.type + ruleset.tag + ruleset.format + ruleset.url!;
      if (exists.contains(key)) {
        continue;
      }
      exists.add(key);

      ruleSetItems.add(ruleset);
    }
  }

  bool removeGroup(String groupid) {
    if (groupid.isEmpty) {
      return false;
    }
    for (var item in items) {
      if (item.groupid == groupid) {
        items.remove(item);
        return true;
      }
    }
    return false;
  }

  int getGroupsCount() {
    int count = 0;
    for (var item in items) {
      count = count + item.groups.length;
    }
    return count;
  }
}

class DiversionGroupSetting {
  int groupIndex = 0;
  int serverIndex = 0;
  String diversionGroupId = "";
  String diversionName = "";
  String serverGroupId = "";
  String serverName = "";
  List<String> dnsServers = [];

  Map<String, dynamic> toJson() => {
    'diversion_groupid': diversionGroupId,
    'diversion_name': diversionName,
    'server_groupid': serverGroupId,
    'server_name': serverName,
    'dns_servers': dnsServers,
  };

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    diversionGroupId = map["diversion_groupid"] ?? map["routing_groupid"] ?? "";
    diversionName = map["diversion_name"] ?? map["routing_name"] ?? "";
    serverGroupId = map["server_groupid"] ?? "";
    serverName = map["server_name"] ?? "";
    dnsServers = List.from(map["dns_servers"] ?? []);
  }
}

class ServerUse {
  List<String> disable = [];
  String selectDefault = "";
  List<ProxyConfig> recent = [];
  List<ProxyConfig> fav = [];
  List<String> rulesetDirectDownload = [];
  List<DiversionGroupSetting> diversionGroup = [];
  List<String> serverSelectSearchSelect = [];
  List<String> addProfileSelect = [];

  void clear() {
    disable = [];
    selectDefault = "";
    recent = [];
    fav = [];
    rulesetDirectDownload = [];
    diversionGroup = [];
    serverSelectSearchSelect = [];
    addProfileSelect = [];
  }

  Map<String, dynamic> toJson() => {
    'disable': disable,
    'select_default': selectDefault,
    'recent': recent,
    'fav': fav,
    'ruleset_direct_download': rulesetDirectDownload,
    'diversion_group': diversionGroup,
    'server_select_search_select': serverSelectSearchSelect,
    'add_profile_select': addProfileSelect,
  };

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    disable = ConvertUtils.getListStringFromDynamic(map["disable"], true, [])!;

    selectDefault = map["select_default"] ?? "";
    var r = map["recent"] ?? [];
    for (var i in r) {
      ProxyConfig config = ProxyConfig();
      config.fromJson(i);
      if (config.type == kOutboundTypeSelector) {
        config.type = kOutboundTypeUrltest;
        config.groupid = ServerManager.getUrltestGroupId();
        config.tag = kOutboundTagUrltest;
      }
      recent.add(config);
    }
    var f = map["fav"] ?? [];
    for (var i in f) {
      ProxyConfig config = ProxyConfig();
      config.fromJson(i);
      fav.add(config);
    }
    rulesetDirectDownload = ConvertUtils.getListStringFromDynamic(
      map["ruleset_direct_download"],
      true,
      [],
    )!;

    var t = map["diversion_group"] ?? map["routing_group"] ?? [];
    for (var i in t) {
      DiversionGroupSetting config = DiversionGroupSetting();
      config.fromJson(i);
      if (config.serverGroupId == kOutboundTypeSelector) {
        config.serverGroupId = kOutboundTypeUrltest;
        config.serverName = kOutboundTagUrltest;
      }
      diversionGroup.add(config);
    }
    serverSelectSearchSelect = ConvertUtils.getListStringFromDynamic(
      map["server_select_search_select"],
      true,
      [],
    )!;
  }

  static String getDisableKey(ProxyConfig proxy) {
    return "${proxy.type};${proxy.server};${proxy.serverport}";
  }
}

class TestOutboundPair {
  String groupid = "";
  String tag = "";
  bool running = false;
}

class ServerManager {
  static final ServerConfigGroupItem _byCurrentGroup = ServerConfigGroupItem();
  static final ServerConfigGroupItem _urltestrGroup = ServerConfigGroupItem();
  static final ServerConfigGroupItem _directGroup = ServerConfigGroupItem();
  static final ServerConfigGroupItem _blockGroup = ServerConfigGroupItem();

  static final ProxyConfig _bycurrent = ProxyConfig();
  static final ProxyConfig _direct = ProxyConfig();
  static final ProxyConfig _block = ProxyConfig();
  static final ProxyConfig _none = ProxyConfig();
  static final Map<int, void Function(ServerConfigGroupItem)>
  _onEventAddConfigs = {};
  static final Map<int, Future<void> Function(List<ServerConfigGroupItem>)>
  _onEventUpdateConfigs = {};
  static final Map<int, void Function(Set<ServerConfigGroupItem>)>
  _onEventLatencyUpdate = {};

  static final Map<int, void Function(String, bool, bool)>
  _onEventRemoveConfigs = {};
  static final Map<int, Future<void> Function(String, bool)>
  _onEventEnableConfigs = {};
  static final Map<int, void Function(String)>
  _onEventRemoteTrafficReloadStart = {};
  static final Map<int, void Function(String)> _onEventRemoteTrafficReloadEnd =
      {};
  static final Map<int, Future<void> Function()> _onEventReloadFromZip = {};

  static final Map<int, void Function(String, String, bool, bool)>
  _onEventTestOutboundLatency = {};

  static final Map<int, void Function()> _onEventLatencyHistoryUpdated = {};

  static final Set<String> _remoteReloading = {};
  static final Set<String> _remoteTrafficReloading = {};

  static final List<ServerConfigGroupItem> _updatedConfigs = [];
  static final Set<ServerConfigGroupItem> _latencyUpdatedConfigs = {};
  static final Map<String, TestOutboundPair> _testingOutboundServerLatency = {};
  // karing-v2：手动测延迟的时间戳（tag → 测完时间）。选节点页每 3 秒
  // 用 /group/delayhistory 的旧历史回填延迟，会把刚手动测出的新值盖
  // 回去；60 秒内手动测过的节点不参与历史回填。
  static final Map<String, DateTime> _manualLatencyAt = {};
  static final ServerConfig _serverConfig = ServerConfig();
  static final DiversionGroupConfig _diversionGroupConfig =
      DiversionGroupConfig();
  static final ServerUse _use = ServerUse();

  static final FileSaver _fileSaverUse = FileSaver();
  static final FileSaver _fileSaverServerConfig = FileSaver();
  static final FileSaver _fileSaverDiversionGroupConfig = FileSaver();
  static bool _updatingSubscription = false;
  static bool _updateLatencyByHistory = false;
  static bool _dirty = false;
  static bool _updatedDirty = false;
  static Timer? _timerChecker;

  static Future<void> init() async {
    _fileSaverUse.setSavePath(await PathUtils.subscribeUseFilePath());
    _fileSaverServerConfig.setSavePath(await PathUtils.subscribeFilePath());
    _fileSaverDiversionGroupConfig.setSavePath(
      await PathUtils.diversionGroupFilePath(),
    );
    await loadServerConfig();
    await loadDiversionGroupConfig();
    await loadUse();

    VPNService.onEventStateChanged.add((
      FlutterVpnServiceState state,
      Map<String, String> params,
    ) async {
      if (state == FlutterVpnServiceState.connected) {
        Future.delayed(const Duration(seconds: 3), () async {
          updateSubscription();
        });
      }
    });
    AppLifecycleStateNofity.onStateResumed(null, () {
      Future.delayed(const Duration(seconds: 3), () async {
        updateSubscription();
      });
    });
    Future.delayed(const Duration(seconds: 30), () async {
      updateSubscription();
    });
    if (PlatformUtils.isPC()) {
      _timerChecker = Timer.periodic(const Duration(minutes: 30), (timer) {
        updateSubscription();
      });
    }
  }

  static Future<void> uninit() async {
    _timerChecker?.cancel();
    _timerChecker = null;
  }

  static void onEventAddConfig(
    int hashcode,
    void Function(ServerConfigGroupItem) callback,
  ) {
    _onEventAddConfigs[hashcode] = callback;
  }

  static void onEventUpdateConfig(
    int hashcode,
    Future<void> Function(List<ServerConfigGroupItem>) callback,
  ) {
    _onEventUpdateConfigs[hashcode] = callback;
  }

  static void onEventLatencyUpdate(
    int hashcode,
    void Function(Set<ServerConfigGroupItem>) callback,
  ) {
    _onEventLatencyUpdate[hashcode] = callback;
  }

  static void onEventRemoveConfig(
    int hashcode,
    void Function(String, bool, bool) callback,
  ) {
    _onEventRemoveConfigs[hashcode] = callback;
  }

  static void onEventEnableConfig(
    int hashcode,
    Future<void> Function(String, bool) callback,
  ) {
    _onEventEnableConfigs[hashcode] = callback;
  }

  static void onEventRemoteTrafficReload(
    int hashcode,
    void Function(String) start,
    void Function(String) end,
  ) {
    _onEventRemoteTrafficReloadStart[hashcode] = start;
    _onEventRemoteTrafficReloadEnd[hashcode] = end;
  }

  static void onEventReloadFromZip(
    int hashcode,
    Future<void> Function() callback,
  ) {
    _onEventReloadFromZip[hashcode] = callback;
  }

  static void onEventTestLatency(
    int hashcode,
    void Function(String, String, bool, bool) callback,
  ) {
    _onEventTestOutboundLatency[hashcode] = callback;
  }

  static void onLatencyHistoryUpdated(int hashcode, void Function() callback) {
    _onEventLatencyHistoryUpdated[hashcode] = callback;
  }

  static void removeListener(int hashcode) {
    _onEventAddConfigs.remove(hashcode);
    _onEventUpdateConfigs.remove(hashcode);
    _onEventRemoveConfigs.remove(hashcode);
    _onEventEnableConfigs.remove(hashcode);
    _onEventRemoteTrafficReloadStart.remove(hashcode);
    _onEventRemoteTrafficReloadEnd.remove(hashcode);
    _onEventReloadFromZip.remove(hashcode);
    _onEventLatencyUpdate.remove(hashcode);
    _onEventTestOutboundLatency.remove(hashcode);
    _onEventLatencyHistoryUpdated.remove(hashcode);
  }

  static Future<void> updateSubscription() async {
    if (_updatingSubscription) {
      return;
    }
    _updatingSubscription = true;
    Set<String> testOutboundLatencyGroups = {};
    DateTime now = DateTime.now();

    var config = _serverConfig.clone(true, false);
    for (var item in config.items) {
      if (!item.enable) {
        continue;
      }
      if (item.isRemote() && item.updateDuration != null) {
        DateTime? updateTime = DateTime.tryParse(item.updateTime);
        if (updateTime == null ||
            now.difference(updateTime).inSeconds >=
                item.updateDuration!.inSeconds) {
          if (isReloading(item.groupid)) {
            continue;
          }
          _remoteReloading.add(item.groupid);
          ReturnResult<ServerConfigGroupItem>? result;
          try {
            result = await addRemoteConfig(
              item.groupid,
              item.remark,
              item.urlOrPath,
              item.type,
              item.userAgentAppend,
              item.userAgentCompatibles,
              item.xhwid,
              item.proxyFilter,
              item.proxyFilterRemove,
              item.keepDiversionRules,
              item.enableDiversionRules,
              item.reloadAfterProfileUpdate,
              item.testLatencyAfterProfileUpdate,
              item.testLatencyAutoRemove,
              item.proxyStrategy,
              null,
              null,
              website: item.site,
              ispId: item.isp?.id,
              ispUser: item.isp?.user,
              decryptPasswordAES: item.decryptPasswordAES,
              decryptPasswordAGE: item.decryptPasswordAGE,
              outboundDns: item.outboundDns,
              preferOutboundDns: item.preferOutboundDns,
              removeRealityX25519MLKEM768: item.removeRealityX25519MLKEM768,
              preSocksPort: item.preSocksPort,
            );
          } catch (err, _) {
            Log.w(
              "ServerManager.updateSubscription exception ${err.toString()}",
            );
          } finally {
            _remoteReloading.remove(item.groupid);
          }
          if (result?.error != null) {
            Log.w(
              "ServerManager.updateSubscription err ${item.urlOrPath} ${result!.error!.message}",
            );
          } else {
            _updatedConfigs.removeWhere(
              (element) => element.groupid == item.groupid,
            );
            _updatedConfigs.add(item);
            if (item.reloadAfterProfileUpdate &&
                item.testLatencyAfterProfileUpdate) {
              testOutboundLatencyGroups.add(item.groupid);
            }
          }
        }
      }
    }

    if (_updatedConfigs.isNotEmpty &&
        _remoteReloading.isEmpty &&
        _remoteTrafficReloading.isEmpty &&
        _testingOutboundServerLatency.isEmpty) {
      var list = _onEventUpdateConfigs.values.toList();
      for (var callback in list) {
        try {
          await callback(_updatedConfigs);
        } catch (err, _) {
          Log.w(
            "ServerManager.updateSubscription onEventUpdateConfigs exception ${err.toString()}",
          );
        }
      }
      _updatedConfigs.clear();
    }
    _updatingSubscription = false;
    Future.delayed(const Duration(milliseconds: 500), () {
      for (var groupid in testOutboundLatencyGroups) {
        testOutboundLatencyForGroup(groupid);
      }
    });
  }

  static List<String> getRemoteDomains() {
    List<String> domains = [];
    for (var item in _serverConfig.items) {
      if (item.isRemote()) {
        Uri? uri = Uri.tryParse(item.urlOrPath);
        if (uri != null) {
          if (uri.isScheme('http') || uri.isScheme('https')) {
            domains.add(Uri.decodeComponent(uri.host));
          }
        }
      }
      if (item.site.isNotEmpty) {
        Uri? uri = Uri.tryParse(item.site);
        if (uri != null) {
          if (uri.isScheme('http') || uri.isScheme('https')) {
            domains.add(Uri.decodeComponent(uri.host));
          }
        }
      }
    }
    return domains;
  }

  static ServerConfig getConfig() {
    return _serverConfig;
  }

  static DiversionGroupConfig getDiversionGroupConfig() {
    return _diversionGroupConfig;
  }

  static ServerUse getUse() {
    return _use;
  }

  static ReturnResult<List<DiversionGroupSetting>> diversionGroupSorted() {
    List<DiversionGroupSetting> newGroups = [];
    List<DiversionGroupSetting> customGroups = [];
    List<DiversionGroupSetting> finalGroups = [];
    ServerConfigGroupItem? custom = getOrCreateCustomGroup();

    for (var group in _use.diversionGroup) {
      if (group.serverGroupId == ServerManager.getUrltestGroupId()) {
        bool notEmpty = true;
        for (var ul in custom.urltests) {
          if (ul.remark == group.serverName) {
            notEmpty = ul.tags.isNotEmpty || ul.regexs.isNotEmpty;
            break;
          }
        }
        if (!notEmpty) {
          return ReturnResult(
            error: ReturnResultError(
              "${group.diversionName}: ${t.meta.urlTestCustomGroup} [${group.serverName}] is invalid or empty",
              report: false,
            ),
          );
        }
      }
      if (group.diversionGroupId == ServerManager.getFinalGroupId()) {
        finalGroups.add(group);
      } else if (group.diversionGroupId == ServerManager.getCustomGroupId()) {
        customGroups.add(group);
      } else {
        newGroups.add(group);
      }
    }

    ServerDiversionGroupItem? customDiversion = getDiversionCustomGroup();
    for (var group in customDiversion.groups) {
      for (var cg in customGroups) {
        if (cg.diversionName == group.name) {
          cg.groupIndex = group.index;
          cg.serverIndex = group.index;
          break;
        }
      }
    }

    customGroups.sort(sortCompare);

    List<DiversionGroupSetting> newGroups2 = [];
    for (var group in newGroups) {
      var idgroup = getByGroupId(group.diversionGroupId);
      if (idgroup == null) {
        continue;
      }
      if (group.serverGroupId == getUrltestGroupId()) {
        newGroups2.add(group);
      } else {
        var isgroup = getByGroupId(group.serverGroupId);
        if (isgroup == null) {
          continue;
        }
        for (var dgroup in _diversionGroupConfig.items) {
          if (group.diversionGroupId == dgroup.groupid) {
            for (var rule in dgroup.groups) {
              if (group.diversionName == rule.name) {
                group.groupIndex = idgroup.index;
                group.serverIndex = rule.index;
                newGroups2.add(group);
                break;
              }
            }
            break;
          }
        }
      }
    }
    newGroups2.sort(sortCompare);

    List<DiversionGroupSetting> geositeGroups2 = [];
    List<DiversionGroupSetting> geositeGroups3 = [];
    List<DiversionGroupSetting> geositeGroups4 = [];

    List<DiversionGroupSetting> groups = [];

    groups.addAll(customGroups);
    groups.addAll(newGroups2);
    groups.addAll(geositeGroups2);
    groups.addAll(geositeGroups3);
    groups.addAll(geositeGroups4);
    groups.addAll(finalGroups);
    return ReturnResult(data: groups);
  }

  static int sortCompare(DiversionGroupSetting a, DiversionGroupSetting b) {
    if (a.groupIndex != b.groupIndex) {
      return (a.groupIndex - b.groupIndex);
    }
    return (a.serverIndex - b.serverIndex);
  }

  static ReturnResult<
    List<Tuple3<DiversionRulesGroup, ProxyConfig, List<String>>>
  >
  getDiversionGroups() {
    List<Tuple3<DiversionRulesGroup, ProxyConfig, List<String>>>
    diversionGroups = [];
    ServerConfigGroupItem? custom = getOrCreateCustomGroup();
    //ServerDiversionGroupItem? customDiversion = getDiversionCustomGroup();
    Set<String> exists = {};
    var diversionGroupResult = diversionGroupSorted();
    if (diversionGroupResult.error != null) {
      return ReturnResult(error: diversionGroupResult.error);
    }
    var diversionGroup = diversionGroupResult.data!;
    for (var use in diversionGroup) {
      if (use.diversionGroupId != getFinalGroupId() &&
          use.diversionGroupId != getUrltestGroupId()) {
        ServerConfigGroupItem? srg = getByGroupId(use.diversionGroupId);
        if (srg == null || !srg.enable) {
          continue;
        }
      }
      String key = use.diversionGroupId + use.diversionName;
      if (exists.contains(key)) {
        continue;
      }
      exists.add(key);

      ServerDiversionGroupItem? src = getDiversionGroupByGroupId(
        use.diversionGroupId,
      );
      if (src == null) {
        continue;
      }

      DiversionRulesGroup? rg;
      if (use.diversionGroupId == getFinalGroupId()) {
        rg = DiversionRulesGroup();
        rg.groupid = use.diversionGroupId;
        rg.name = use.diversionName;
      } else {
        rg = src.getByName(use.diversionName);
        if (rg == null) {
          continue;
        }
      }
      if (use.serverGroupId == getUrltestGroupId()) {
        if (kOutboundTagUrltest == use.serverName) {
          ProxyConfig pc = getUrltest();
          diversionGroups.add(Tuple3(rg, pc, use.dnsServers));
        } else {
          for (var urltest in custom.urltests) {
            if (urltest.remark == use.serverName) {
              ProxyConfig pc = getUrltest(tag: urltest.remark);
              diversionGroups.add(Tuple3(rg, pc, use.dnsServers));
              break;
            }
          }
        }
      } else {
        ServerConfigGroupItem? scg = getByGroupId(use.serverGroupId);
        if (scg == null) {
          continue;
        }
        ProxyConfig? pc = scg.getByTag(use.serverName);
        if (pc == null) {
          continue;
        }
        diversionGroups.add(Tuple3(rg, pc, use.dnsServers));
      }
    }
    return ReturnResult(data: diversionGroups);
  }

  static Future<void> loadServerConfig() async {
    String filePath = await PathUtils.subscribeFilePath();
    bool exists = await File(filePath).exists();
    if (!exists) {
      ServerConfigGroupItem item = ServerConfigGroupItem();
      item.index = 0;
      item.groupid = ServerManager.getCustomGroupId();
      item.type = SubscriptionLinkType.singbox;
      item.keepDiversionRules = false;
      item.enableDiversionRules = true;
      _serverConfig.items.insert(0, item);
      return;
    }
    // karing-v2 防丢：主文件损坏/为空时回退 .bak，绝不以空数据
    // 启动后再保存覆盖原文件（aa 2026-12-21 节点被清空）。
    for (String path in [filePath, "$filePath.bak"]) {
      try {
        String content = await File(path).readAsString();
        if (content.isEmpty) {
          continue;
        }
        // karing-v2：大节点文件 JSON 解析挪后台 isolate，不卡 UI 线程
        // （aa 2026-12-20 启动优化）。
        var config = content.length > 65536
            ? await compute(jsonDecode, content)
            : jsonDecode(content);
        _serverConfig.fromJson(config);
        int index = 0;
        for (var item in _serverConfig.items) {
          item.index = index++;
        }
        return;
      } catch (err, stacktrace) {
        Log.w(
          "ServerManager.loadServerConfig exception $path ${err.toString()}",
        );
      }
    }
  }

  static Future<void> saveServerConfig() async {
    await _fileSaverServerConfig.saveAsJson(_serverConfig);
  }

  static Future<void> loadDiversionGroupConfig() async {
    String filePath = await PathUtils.diversionGroupFilePath();
    bool exists = await File(filePath).exists();
    if (!exists) {
      ServerDiversionGroupItem item = ServerDiversionGroupItem();
      item.groupid = ServerManager.getCustomGroupId();
      item.editAble = false;
      _diversionGroupConfig.items.insert(0, item);
      return;
    }
    String content = "";
    try {
      content = await File(filePath).readAsString();
      if (content.isNotEmpty) {
        var config = content.length > 65536
            ? await compute(jsonDecode, content)
            : jsonDecode(content);
        _diversionGroupConfig.fromJson(config);
        var sitecodesHashCode = await RulesetCodesUtils.siteCodesHashCode();
        for (var item in _diversionGroupConfig.items) {
          // fix geosite rule with old geosite-ads format
          for (var group in item.groups) {
            for (var i = 0; i < group.ruleSetBuildIn.length; ++i) {
              List<String> parts = group.ruleSetBuildIn[i].split(":");
              if (parts.length == 2 && parts[0].trim() == "geosite") {
                String value = parts[1].trim();
                if ((value.endsWith("-ads")) &&
                    !sitecodesHashCode.contains(value.hashCode)) {
                  final renamed = value.replaceAll("-ads", "@ads");
                  if (sitecodesHashCode.contains(renamed.hashCode)) {
                    group.ruleSetBuildIn[i] = "geosite:$renamed";
                  }
                }
              }
            }
          }
        }
      }
    } catch (err, stacktrace) {
      Log.w(
        "ServerManager.loadDiversionGroupConfig exception $filePath ${err.toString()}",
      );
    }
    for (var i = 0; i < _diversionGroupConfig.items.length; ++i) {
      bool find = false;
      for (var item in _serverConfig.items) {
        if (item.groupid == _diversionGroupConfig.items[i].groupid) {
          find = true;
        }
      }
      if (!find) {
        _diversionGroupConfig.items.removeAt(i);
        --i;
      }
    }
  }

  static Future<void> saveDiversionGroupConfig() async {
    await _fileSaverDiversionGroupConfig.saveAsJson(_diversionGroupConfig);
  }

  static Future<void> reorderGroup(List<String> groupid) async {
    int index = 1; //skip custom
    for (var gid in groupid) {
      for (var item in _serverConfig.items) {
        if (gid == item.groupid) {
          item.index = index++;
          break;
        }
      }
    }
    _serverConfig.items.sort((a, b) {
      return (a.index - b.index);
    });

    await saveServerConfig();
    await reorderDiversionGroup(groupid);
  }

  static Future<void> reorderDiversionGroup(List<String> groupid) async {
    List<ServerDiversionGroupItem> items = [];
    for (var gid in groupid) {
      for (var item in _diversionGroupConfig.items) {
        if (gid == item.groupid) {
          items.add(item);
          break;
        }
      }
    }
    if (items.length == _diversionGroupConfig.items.length) {
      _diversionGroupConfig.items = items;
      await saveDiversionGroupConfig();
    }
  }

  static Future<bool> removeGroup(String groupid, bool save) async {
    List<DiversionGroupSetting> rts = [];
    for (var rt in _use.diversionGroup) {
      if (rt.diversionGroupId != groupid && rt.serverGroupId != groupid) {
        rts.add(rt);
      }
    }
    _use.diversionGroup = rts;
    bool hasDiversionGroup = false;
    if (_diversionGroupConfig.removeGroup(groupid)) {
      hasDiversionGroup = true;
      if (save) {
        await saveDiversionGroupConfig();
      }
    }
    bool enable = _serverConfig.isEnable(groupid);
    Set<String> removeGroupIds = {};
    if (_serverConfig.removeGroup(groupid, removeGroupIds)) {
      _updatedConfigs.removeWhere((element) => element.groupid == groupid);
      _remoteReloading.removeWhere((element) => element == groupid);
      _remoteTrafficReloading.removeWhere((element) => element == groupid);
      _testingOutboundServerLatency.removeWhere(
        (key, value) => removeGroupIds.contains(value.groupid),
      );
      for (var i = 0; i < _use.fav.length; ++i) {
        if (_use.fav[i].groupid == groupid) {
          _use.fav.removeAt(i);
          --i;
        }
      }
      for (var i = 0; i < _use.recent.length; ++i) {
        if (_use.recent[i].groupid == groupid) {
          _use.recent.removeAt(i);
          --i;
        }
      }
      for (var i = 0; i < _use.diversionGroup.length; ++i) {
        if (_use.diversionGroup[i].diversionGroupId == groupid ||
            _use.diversionGroup[i].serverGroupId == groupid) {
          _use.diversionGroup.removeAt(i);
          --i;
        }
      }
      if (_serverConfig.items.isEmpty) {
        _use.fav = [];
        _use.recent = [];
        _use.diversionGroup = [];
      }

      if (save) {
        await saveServerConfig();
        await saveUse();
      }
      Future.delayed(const Duration(milliseconds: 10), () {
        final list = _onEventRemoveConfigs.values.toList();
        for (var callback in list) {
          try {
            callback(groupid, enable, hasDiversionGroup);
          } catch (err, _) {
            Log.w(
              "ServerManager.removeGroup onEventRemoveConfigs exception ${err.toString()}",
            );
          }
        }
      });

      return true;
    }
    return false;
  }

  static Future<bool> mergeGroup(List<String> sources, String target) async {
    bool hasEnable = false;
    List<ServerConfigGroupItem> sourceGroups = [];
    ServerConfigGroupItem? targetGroup = getByGroupId(target);
    if (targetGroup == null) {
      return hasEnable;
    }
    if (targetGroup.enable) {
      hasEnable = true;
    }
    for (var groupid in sources) {
      ServerConfigGroupItem? group = getByGroupId(groupid);
      if (group == null || group.isRemote()) {
        continue;
      }
      if (group.groupid == target) {
        continue;
      }
      sourceGroups.add(group);
    }

    Map<String, int> tagSets = {};
    for (var server in targetGroup.servers) {
      tagSets[server.tag] = 1;
    }
    var tagGen = TagGen(tags: tagSets);
    for (var group in sourceGroups) {
      if (group.enable) {
        hasEnable = true;
      }
      for (var server in group.servers) {
        server.tag = tagGen.gen(server.tag);
        server.groupid = targetGroup.groupid;
        server.index = targetGroup.servers.length;
        targetGroup.servers.add(server);
      }
    }
    for (var group in sourceGroups) {
      removeGroup(group.groupid, false);
    }
    for (int i = 0; i < _use.fav.length; ++i) {
      if (sources.contains(_use.fav[i].groupid)) {
        _use.fav[i].groupid = target;
      }
    }
    await saveServerConfig();
    await saveUse();
    await saveDiversionGroupConfig();

    return hasEnable;
  }

  static Future<ReturnResult<int>> testDNSConnectLatency(
    List<String> dnsUrl,
    String detour,
    String? testDomain,
  ) async {
    bool started = await VPNService.getStarted();
    if (!started) {
      return ReturnResult(error: ReturnResultError("service is not running"));
    }
    var settingConfig = SettingManager.getConfig();
    String regionCode = settingConfig.regionCode.toLowerCase();
    bool tunMode = await VPNService.getTunMode();
    List<String> resolver = settingConfig.dns.getResolverDns(
      regionCode,
      tunMode,
    );

    Set<String> allUrls = {};
    allUrls.addAll(resolver);
    allUrls.addAll(dnsUrl);
    String tag = "dns_latency_test_tag";
    String tagResolver = "dns_latency_test_resolver_tag";
    final servers = singboxDnsTryParseList(
      allUrls.toList(),
      null,
      SingboxDNSDomainResolver(
        server: tagResolver,
        strategy: settingConfig.ipStrategy.name,
      ),
    );
    if (servers.error != null) {
      return ReturnResult(error: servers.error);
    }

    DNSQueryRequest req = DNSQueryRequest();
    req.servers = servers.data!;
    if (detour != kOutboundTagDirect) {
      final serversDetour = singboxDnsTryParseList(
        dnsUrl,
        detour,
        SingboxDNSDomainResolver(
          server: tagResolver,
          strategy: settingConfig.ipStrategy.name,
        ),
      );
      if (serversDetour.error != null) {
        return ReturnResult(error: serversDetour.error);
      }
      req.servers.addAll(serversDetour.data!);
      List<String> detourTags = [];
      for (var server in serversDetour.data!) {
        detourTags.add(server.tag);
      }
      req.servers.add(SingboxDNSServerBatchOptions(tag, servers: detourTags));
    } else {
      req.servers.add(SingboxDNSServerBatchOptions(tag, servers: dnsUrl));
    }

    req.servers.add(
      SingboxDNSServerBatchOptions(tagResolver, servers: resolver),
    );

    req.tag = tag;
    req.domain = testDomain ?? settingConfig.dns.testDomain;
    req.strategy = settingConfig.ipStrategy.name;

    final data = await ClashApi.dnsQuery(
      SettingManager.getConfig().proxy.controlPort,
      req,
    );
    started = await VPNService.getStarted();
    if (!started) {
      return ReturnResult(error: ReturnResultError("service stoped"));
    }
    if (data.error != null) {
      return ReturnResult(error: ReturnResultError(data.error!.message));
    }
    try {
      // 2026-12-03 修：ClashApi.dnsQuery 经 httpPostRequest 返回
      // ReturnResult<String>，data.data 就是响应体字符串，没有 .item2。
      var config = jsonDecode(data.data!);
      DNSQueryResponse response = DNSQueryResponse();
      response.fromJson(config);
      if (response.err == null) {
        return ReturnResult(data: response.latency);
      } else {
        return ReturnResult(error: ReturnResultError(response.err!));
      }
    } catch (err, stacktrace) {
      return ReturnResult(error: ReturnResultError(data.data!));
    }
  }

  static Future<ReturnResultError?> testOutboundLatencyForGroup(
    String groupid,
  ) async {
    bool started = await VPNService.getStarted();
    if (!started) {
      return ReturnResultError("service is not running");
    }

    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null) {
      return ReturnResultError("invalid group");
    }
    if (!item.enable) {
      return ReturnResultError("disable");
    }
    if (item.servers.isEmpty) {
      return ReturnResultError("no server to test");
    }
    if (item.testLatency.isNotEmpty) {
      if (_testingOutboundServerLatency.isEmpty) {
        item.testLatency.clear();
        item.testLatencyIndepends.clear();
      } else {
        return ReturnResultError("already testing");
      }
    }
    for (var server in item.servers) {
      if (item.testLatency.contains(server.tag)) {
        continue;
      }
      item.testLatency.add(server.tag);
    }
    _onEventTestOutboundLatency.forEach((key, valueCallback) {
      valueCallback("", "", true, false);
    });
    Future.delayed(const Duration(milliseconds: 50), () {
      schedulerTestLatency();
    });

    return null;
  }

  static Future<ReturnResultError?> testOutboundLatencyForServer(
    String tag,
    String groupid,
  ) async {
    bool started = await VPNService.getStarted();
    if (!started) {
      return ReturnResultError("service is not running");
    }

    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null) {
      return ReturnResultError("invalid group");
    }
    if (!item.enable) {
      return ReturnResultError("group disabled");
    }
    if (item.servers.isEmpty) {
      return ReturnResultError("no server to test");
    }
    if (item.testLatencyIndepends.contains(tag)) {
      if (!_testingOutboundServerLatency.containsKey("$groupid|$tag")) {
        item.testLatencyIndepends.remove(tag);
      } else {
        return ReturnResultError("already testing");
      }
    }

    // Check if this specific subscription is updating
    if (_remoteReloading.contains(groupid)) {
      return ReturnResultError("subscription update in progress");
    }

    for (var server in item.servers) {
      if (server.tag != tag) {
        continue;
      }
      item.testLatencyIndepends.add(server.tag);
    }
    _onEventTestOutboundLatency.forEach((key, valueCallback) {
      valueCallback("", "", true, false);
    });
    Future.delayed(const Duration(milliseconds: 50), () {
      schedulerTestLatency();
    });

    return null;
  }

  static Future<void> schedulerTestLatency() async {
    bool started = await VPNService.getStarted();
    if (!started) {
      _testingOutboundServerLatency.clear();
      for (var item in _serverConfig.items) {
        item.testLatency.clear();
        item.testLatencyIndepends.clear();
      }

      return;
    }
    int maxTestLatency = SettingManager.getConfig().latencyCheckConcurrency;
    if (_testingOutboundServerLatency.length < maxTestLatency) {
      for (var item in _serverConfig.items) {
        if (!item.enable) {
          item.testLatency.clear();
          item.testLatencyIndepends.clear();
          continue;
        }
        if (item.testLatency.isEmpty && item.testLatencyIndepends.isEmpty) {
          continue;
        }
        // Check if this specific subscription is updating before starting new test
        if (_remoteReloading.contains(item.groupid)) {
          continue;
        }
        for (int i = 0; i < item.testLatency.length; ++i) {
          TestOutboundPair pair = TestOutboundPair();
          pair.groupid = item.groupid;
          pair.tag = item.testLatency[i];
          pair.running = false;
          _testingOutboundServerLatency["${item.groupid}|${pair.tag}"] = pair;
          item.testLatency.removeAt(i);
          --i;
          if (_testingOutboundServerLatency.length >= maxTestLatency) {
            break;
          }
        }

        for (int i = 0; i < item.testLatencyIndepends.length; ++i) {
          // Check if this specific subscription is updating before starting dependent test
          if (_remoteReloading.contains(item.groupid)) {
            continue;
          }
          TestOutboundPair pair = TestOutboundPair();
          pair.groupid = item.groupid;
          pair.tag = item.testLatencyIndepends[i];
          pair.running = false;
          _testingOutboundServerLatency["${item.groupid}|${pair.tag}"] = pair;
          item.testLatencyIndepends.removeAt(i);
          --i;
          if (_testingOutboundServerLatency.length >= maxTestLatency) {
            break;
          }
        }

        if (_testingOutboundServerLatency.length >= maxTestLatency) {
          break;
        }
      }
    }
    if (_testingOutboundServerLatency.isEmpty) {
      for (var item in _serverConfig.items) {
        if (item.testLatencyAutoRemove) {
          bool change = item.removeLatencyError();
          if (change) {
            _latencyUpdatedConfigs.removeWhere(
              (element) => element.groupid == item.groupid,
            );
            _latencyUpdatedConfigs.add(item);
          }
        }
      }
      if (_latencyUpdatedConfigs.isNotEmpty &&
          _remoteReloading.isEmpty &&
          _remoteTrafficReloading.isEmpty) {
        Future.delayed(const Duration(milliseconds: 10), () {
          var list = _onEventLatencyUpdate.values.toList();
          for (var callback in list) {
            try {
              callback(_latencyUpdatedConfigs);
            } catch (err, _) {
              Log.w(
                "ServerManager.schedulerTestLatency onEventLatencyUpdate exception ${err.toString()}",
              );
            }
          }
          _latencyUpdatedConfigs.clear();
        });
      }

      _onEventTestOutboundLatency.forEach((key, valueCallback) {
        valueCallback("", "", false, true);
      });
      saveServerConfig();
    }
    var testOutboundServerLatencying = {};
    testOutboundServerLatencying.addAll(_testingOutboundServerLatency);

    testOutboundServerLatencying.forEach((key, value) {
      if (value.running) {
        return;
      }
      value.running = true;
      _testOutboundLatencyForServer(value.tag, value.groupid);
    });
  }

  static bool hasTestOutboundServer() {
    return _testingOutboundServerLatency.isNotEmpty;
  }

  static bool isTestOutboundServerLatencying(String groupid, String tag) {
    final pair = _testingOutboundServerLatency["$groupid|$tag"];
    if (pair == null) {
      return false;
    }
    return pair.groupid == groupid && pair.running;
  }

  static int getTestOutboundServerLatencyTestingCount(String groupid) {
    int count = 0;
    for (var value in _testingOutboundServerLatency.values) {
      if (value.groupid == groupid) {
        count++;
      }
    }
    return count;
  }

  static Future<ReturnResultError?> _testOutboundLatencyForServer(
    String tag,
    String groupid,
  ) async {
    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null) {
      _testingOutboundServerLatency.remove("$groupid|$tag");
      _onEventTestOutboundLatency.forEach((key, valueCallback) {
        valueCallback(groupid, tag, false, false);
      });
      schedulerTestLatency();
      return ReturnResultError("invalid group");
    }
    ProxyConfig? config = item.getByTag(tag);
    if (config == null) {
      _testingOutboundServerLatency.remove("$groupid|$tag");
      _onEventTestOutboundLatency.forEach((key, valueCallback) {
        valueCallback(groupid, tag, false, false);
      });
      schedulerTestLatency();
      return ReturnResultError("invalid tag");
    }

    String disableKey = ServerUse.getDisableKey(config);
    if (_use.disable.contains(disableKey)) {
      _testingOutboundServerLatency.remove("$groupid|$tag");
      _onEventTestOutboundLatency.forEach((key, valueCallback) {
        valueCallback(groupid, tag, false, false);
      });
      schedulerTestLatency();
      return ReturnResultError("disabled");
    }
    var settings = SettingManager.getConfig();
    late ReturnResult<String> result;
    int tryTimes = item.testLatencyAutoRemove ? 3 : 1;
    for (int times = 0; times < tryTimes; ++times) {
      if (config.type == "tsubasa") {
        final ms = await TsubasaCoreManager.testLatency(
                config, settings.urlTest, settings.urlTestTimeout)
            .timeout(const Duration(seconds: 20), onTimeout: () => null);
        result = ms == null
            ? ReturnResult(error: ReturnResultError("tsubasa 测延迟失败"))
            : ReturnResult(data: ms.toString());
      } else {
        result = await ClashApi.getDelay(
          settings.proxy.controlPort,
          tag,
          settings.urlTestTimeout,
          url: settings.urlTest,
        );
      }
      if (result.error == null) {
        // karing-v2：冷测预热（aa 2026-12-20），第一次含 DNS+握手+TLS
        // 偏高，成功后再测一次取较小值，更接近 v2rayN 的数值。
        var second = config.type == "tsubasa"
            ? result
            : await ClashApi.getDelay(
          settings.proxy.controlPort,
          tag,
          settings.urlTestTimeout,
          url: settings.urlTest,
        );
        if (second.error == null) {
          int? firstDelay = int.tryParse(result.data ?? "");
          int? secondDelay = int.tryParse(second.data ?? "");
          if (firstDelay != null &&
              secondDelay != null &&
              secondDelay < firstDelay) {
            result = second;
          }
        }
        if (settings.latencyCheckResoveIP && config.type != "tsubasa") {
          ReturnResult<HttpRequestResponse> httpresult =
              await ClashApi.getHttpRequestByProxy(
                settings.proxy.controlPort,
                tag,
                "https://checkip.amazonaws.com",
              );
          if (httpresult.error == null) {
            config.outletip = httpresult.data!.body.trim();
          }
        }

        break;
      }
    }

    // karing-v2：记下这次手动测试完成的时间（成功失败都记），供
    // updateLatencyByHistory 跳过 60 秒内刚测过的节点。
    _manualLatencyAt["$groupid|$tag"] = DateTime.now();

    if (result.error != null) {
      updateByDelayResult({"err": result.error!.message}, config);
      _testingOutboundServerLatency.remove("$groupid|$tag");
      _onEventTestOutboundLatency.forEach((key, valueCallback) {
        valueCallback(groupid, tag, false, false);
      });

      schedulerTestLatency();
      Log.w(
        "_testOutboundLatencyForServer error $groupid $tag ${config.server} ${result.error!.message}",
      );
      return ReturnResultError(result.error!.message);
    }
    try {
      updateByDelay(result.data!, config);
    } catch (err) {
      Log.w(
        "_testOutboundLatencyForServer exception $groupid $tag ${config.server} ${err.toString()} ",
      );
    }
    _testingOutboundServerLatency.remove("$groupid|$tag");
    _onEventTestOutboundLatency.forEach((key, valueCallback) {
      valueCallback(groupid, tag, false, false);
    });

    schedulerTestLatency();
    return null;
  }

  static void updateByDelay(String delay, ProxyConfig config) {
    config.latency = delay;
    config.latencyTime = DateTime.now().millisecondsSinceEpoch;
    if (config.raw != null) {
      config.raw["groupid"] = config.groupid;
      config.raw["latency"] = config.latency;
      config.raw["latency_time"] = config.latencyTime;
      config.raw["attach"] = config.attach;
      config.raw["outlet_ip"] = config.outletip;
      config.raw["outlet_region"] = config.outletregion;
    }
  }

  static void updateByDelayResult(dynamic value, ProxyConfig config) {
    if ((value['delay'] != null) && (value['delay'] != 0)) {
      config.latency = value['delay'].toString();
    } else {
      // karing-v2：失败时入库固定 "-1"（测不通），不要存错误字符串。
      // 之前存的是 "连接超时" 这类错误文本：一是数据层与显示层不一致
      //（显示层把非数字映射成 -1，数据层却不是 -1）；二是
      // removeLatencyError() 按 int.tryParse == null 删节点，一次超时
      // 就把节点从分组里永久删除。现在失败只存 -1，错误文本只进日志。
      config.latency = "-1";
    }
    config.latencyTime = DateTime.now().millisecondsSinceEpoch;

    if (config.raw != null) {
      config.raw["groupid"] = config.groupid;
      config.raw["latency"] = config.latency;
      config.raw["latency_time"] = config.latencyTime;
      config.raw["attach"] = config.attach;
      config.raw["outlet_ip"] = config.outletip;
      config.raw["outlet_region"] = config.outletregion;
    }
  }

  static bool hasGroupByRemark(String remark) {
    for (var item in _serverConfig.items) {
      if (item.remark == remark) {
        return true;
      }
    }

    return false;
  }

  static bool hasGroupByUrlOrPath(String urlOrPath) {
    if (urlOrPath.isNotEmpty) {
      for (var item in _serverConfig.items) {
        if (item.urlOrPath.isNotEmpty && item.urlOrPath == urlOrPath) {
          return true;
        }
      }
    }

    return false;
  }

  static ServerConfigGroupItem? getGroupByUrlOrPath(String urlOrPath) {
    if (urlOrPath.isNotEmpty) {
      for (var item in _serverConfig.items) {
        if (item.urlOrPath.isNotEmpty && item.urlOrPath == urlOrPath) {
          return item;
        }
      }
    }

    return null;
  }

  static Future<ReturnResult<ServerConfigGroupItem>> loadFrom(
    SubscriptionLinkType type,
    String groupid,
    String remark,
    String urlOrPath,
    bool local,
    bool userAgentAppend,
    List<String> userAgentCompatibles,
    bool xhwid,
    ProxyFilter filter,
    List<String> proxyFilterRemove,
    bool keepDiversionRules,
    bool enableDiversionRules,
    bool reloadAfterProfileUpdate,
    bool testLatencyAfterProfileUpdate,
    bool testLatencyAutoRemove,
    ProxyStrategy proxyStrategy,
    RemoteContent? remoteContent,
    Duration? duration, {
    String? website,
    String? ispId,
    String? ispUser,
    String decryptPasswordAES = "",
    String decryptPasswordAGE = "",
    List<String> outboundDns = const [],
    bool preferOutboundDns = false,
    bool removeRealityX25519MLKEM768 = true,
    String convertTarget = "",
    String prevProfile = "",
    String nextProfile = "",
    int preSocksPort = 0,
    bool enableUpdate = true,
  }) async {
    ServerConfigGroupItem item = ServerConfigGroupItem();
    ServerDiversionGroupItem diversionGroupItem = ServerDiversionGroupItem();
    item.index = getNewMaxIndex();
    item.groupid = groupid.isEmpty ? const Uuid().v4() : groupid;
    item.remark = remark;
    item.type = type;
    item.updateTime = DateTime.now().toString();
    item.proxyFilter = filter;
    item.proxyFilterRemove = proxyFilterRemove;
    item.userAgentAppend = userAgentAppend;
    item.userAgentCompatibles = userAgentCompatibles.toList();
    item.xhwid = xhwid;
    item.site = website ?? "";
    item.editAble = true;
    item.keepDiversionRules = keepDiversionRules;
    item.enableDiversionRules = enableDiversionRules;
    item.reloadAfterProfileUpdate = reloadAfterProfileUpdate;
    item.testLatencyAfterProfileUpdate = testLatencyAfterProfileUpdate;
    item.testLatencyAutoRemove = testLatencyAutoRemove;
    item.proxyStrategy = proxyStrategy;
    if (ispId != null && ispId.isNotEmpty) {
      item.isp = SubscriptionISP();
      item.isp!.user = ispUser ?? "";
      item.isp!.id = ispId;
    }
    item.decryptPasswordAES = decryptPasswordAES;
    item.decryptPasswordAGE = decryptPasswordAGE;
    //item.outboundDns = outboundDns.toList();
    item.preferOutboundDns = preferOutboundDns;
    item.removeRealityX25519MLKEM768 = removeRealityX25519MLKEM768;
    item.convertTarget = convertTarget;
    item.prevProfile = prevProfile;
    item.nextProfile = nextProfile;
    item.preSocksPort = preSocksPort;
    item.enableUpdate = enableUpdate;
    item.updateDuration = duration;

    diversionGroupItem.groupid = item.groupid;
    // karing-v2 (aa 2026-12-28 全面排查)：单链接建组也要保存
    // 原链接，不然编辑分组链接框为空、查重永不命中可重复建组。
    // http(s) 时 AutoConfUtils 会覆盖成规范化地址，不冲突。
    item.urlOrPath = urlOrPath;
    ReturnResultError? error = await AutoConfUtils.tryConvert(
      urlOrPath,
      local,
      groupid.isNotEmpty,
      item,
      _diversionGroupConfig.ruleSetItems,
      keepDiversionRules ? diversionGroupItem : null,
      remoteContent,
    );
    if (error != null) {
      if (groupid.isNotEmpty) {
        //update error
        ServerConfigGroupItem? exist = getByGroupId(groupid);
        if (exist != null) {
          exist.updateTime = item.updateTime;
        }
      }

      return ReturnResult(error: error);
    }
    if (item.servers.isEmpty) {
      return ReturnResult(
        error: ReturnResultError(t.meta.profileAddNoServerAvaliable),
      );
    }
    diversionGroupItem.urlOrPath = item.urlOrPath;
    diversionGroupItem.remark = item.remark;

    //copy old data to the new one
    bool replaceServerConfig = false;
    Map<String, ProxyConfig> latencys = {};
    for (var exist in _serverConfig.items) {
      if (exist.urlOrPath == urlOrPath || exist.groupid == item.groupid) {
        replaceServerConfig = true;
        for (var server in exist.servers) {
          latencys[server.tag] = server;
        }
        for (var server in item.servers) {
          ProxyConfig? value = latencys[server.tag];
          if (value != null) {
            server.latency = value.latency;
          }
        }
        item.enable = exist.enable;

        exist.groupid = item.groupid;
        exist.type = item.type;
        exist.site = item.site;
        exist.remark = item.remark;
        exist.urlOrPath = item.urlOrPath;
        exist.userAgentCompatibles = item.userAgentCompatibles.toList();
        exist.xhwid = item.xhwid;
        exist.keepDiversionRules = item.keepDiversionRules;
        exist.enableDiversionRules = item.enableDiversionRules;
        exist.proxyStrategy = item.proxyStrategy;
        exist.updateTime = item.updateTime;
        exist.isp = item.isp;
        exist.decryptPasswordAES = item.decryptPasswordAES;
        exist.decryptPasswordAGE = item.decryptPasswordAGE;
        exist.preferOutboundDns = item.preferOutboundDns;
        exist.outboundDns = item.outboundDns.isNotEmpty
            ? item.outboundDns.toList()
            : outboundDns.toList();
        exist.removeRealityX25519MLKEM768 = item.removeRealityX25519MLKEM768;
        exist.convertTarget = item.convertTarget;
        exist.prevProfile = item.prevProfile;
        exist.nextProfile = item.nextProfile;
        exist.preSocksPort = item.preSocksPort;
        exist.enableUpdate = item.enableUpdate;
        exist.reloadAfterProfileUpdate = item.reloadAfterProfileUpdate;
        exist.testLatencyAfterProfileUpdate =
            item.testLatencyAfterProfileUpdate;
        exist.testLatencyAutoRemove = item.testLatencyAutoRemove;
        exist.proxyFilter = item.proxyFilter;
        if (duration != null) {
          exist.updateDuration = duration;
        }
        exist.traffic = item.traffic;
        exist.announce = item.announce;
        exist.servers = item.servers;
        exist.updateTestLatencyList();
        break;
      }
    }
    if (!replaceServerConfig) {
      _serverConfig.items.add(item);
    }
    if (keepDiversionRules) {
      for (var exist in diversionGroupItem.groups) {
        DiversionGroupSetting diversionSetting = DiversionGroupSetting();
        diversionSetting.diversionGroupId = exist.groupid;
        diversionSetting.diversionName = exist.name;

        if (exist.proxies.isEmpty) {
          diversionSetting.serverGroupId = getByCurrentSelected().groupid;
          diversionSetting.serverName = getByCurrentSelected().tag;
        } else {
          if (exist.proxies[0] == kProxyDirect) {
            diversionSetting.serverGroupId = getDirect().groupid;
            diversionSetting.serverName = getDirect().tag;
          } else if (exist.proxies[0] == kProxyBlock) {
            diversionSetting.serverGroupId = getBlock().groupid;
            diversionSetting.serverName = getBlock().tag;
          } else {
            diversionSetting.serverGroupId = getByCurrentSelected().groupid;
            diversionSetting.serverName = getByCurrentSelected().tag;
          }
        }
        bool hasDiversionGroup = false;
        for (var uexit in _use.diversionGroup) {
          if ((uexit.diversionGroupId == diversionSetting.diversionGroupId) &&
              (uexit.diversionName == diversionSetting.diversionName)) {
            hasDiversionGroup = true;
            break;
          }
        }
        if (!hasDiversionGroup) {
          _use.diversionGroup.add(diversionSetting);
        }
      }
    }
    if (keepDiversionRules) {
      bool replaceDiversionGroupConfig = false;
      for (var exist in _diversionGroupConfig.items) {
        if (exist.urlOrPath == urlOrPath ||
            exist.groupid == diversionGroupItem.groupid) {
          replaceDiversionGroupConfig = true;
          exist.groups = diversionGroupItem.groups;
          break;
        }
      }
      if (!replaceDiversionGroupConfig) {
        _diversionGroupConfig.items.add(diversionGroupItem);
      }
    } else {
      for (int i = 0; i < _diversionGroupConfig.items.length; ++i) {
        if (_diversionGroupConfig.items[i].urlOrPath == urlOrPath ||
            _diversionGroupConfig.items[i].groupid ==
                diversionGroupItem.groupid) {
          _diversionGroupConfig.items.removeAt(i);
          break;
        }
      }
    }

    await saveServerConfig();
    await saveDiversionGroupConfig();
    await saveUse();

    Future.delayed(const Duration(milliseconds: 10), () {
      if (groupid.isEmpty) {
        var list = _onEventAddConfigs.values.toList();
        for (var callback in list) {
          try {
            callback(item);
          } catch (err, _) {
            Log.w(
              "ServerManager.loadFrom onEventAddConfigs exception ${err.toString()}",
            );
          }
        }
      }
    });

    return ReturnResult(data: item);
  }

  static bool addLocalCustomConfig(String remark) {
    if (ServerManager.hasGroupByRemark(remark)) {
      return false;
    }
    ServerConfigGroupItem item = ServerConfigGroupItem();
    item.index = getNewMaxIndex();
    item.groupid = const Uuid().v4();
    item.remark = remark;
    item.type = SubscriptionLinkType.singbox;
    item.keepDiversionRules = false;
    item.enableDiversionRules = false;
    item.enable = true;
    item.editAble = true;

    _serverConfig.items.add(item);
    return true;
  }

  static Future<ReturnResultError?> addLocalConfig(
    String remark,
    String filePath,
    SubscriptionLinkType type,
    ProxyFilter filter,
    bool preferOutboundDns,
    bool removeRealityX25519MLKEM768,
    bool keepDiversionRules,
    bool testLatencyAutoRemove,
  ) async {
    if (filePath.isEmpty) {
      return ReturnResultError(t.meta.filePathCannotEmpty);
    }
    bool exists = await File(filePath).exists();
    if (!exists) {
      return ReturnResultError(t.meta.fileNotExist(p: filePath));
    }

    ReturnResult<ServerConfigGroupItem> result = await loadFrom(
      type,
      "",
      remark,
      filePath,
      true,
      false,
      [],
      false,
      filter,
      [],
      keepDiversionRules,
      false,
      false,
      false,
      testLatencyAutoRemove,
      ProxyStrategy.preferProxy,
      null,
      null,
      preferOutboundDns: preferOutboundDns,
      removeRealityX25519MLKEM768: removeRealityX25519MLKEM768,
    );

    return result.error;
  }

  static Future<ReturnResult<ServerConfigGroupItem>> addRemoteConfig(
    String groupid,
    String remark,
    String url,
    SubscriptionLinkType type,
    bool userAgentAppend,
    List<String> userAgentCompatibles,
    bool xhwid,
    ProxyFilter filter,
    List<String> proxyFilterRemove,
    bool keepDiversionRules,
    bool enableDiversionRules,
    bool reloadAfterProfileUpdate,
    bool testLatencyAfterProfileUpdate,
    bool testLatencyAutoRemove,
    ProxyStrategy proxyStrategy,
    RemoteContent? remoteContent,
    Duration? duration, {
    String? website,
    String? ispId,
    String? ispUser,
    String decryptPasswordAES = "",
    String decryptPasswordAGE = "",
    List<String> outboundDns = const [],
    bool preferOutboundDns = false,
    bool removeRealityX25519MLKEM768 = true,
    String convertTarget = "",
    String prevProfile = "",
    String nextProfile = "",
    int preSocksPort = 0,
    bool enableUpdate = true,
  }) async {
    ReturnResult<ServerConfigGroupItem> result = await loadFrom(
      type,
      groupid,
      remark,
      url,
      false,
      userAgentAppend,
      userAgentCompatibles,
      xhwid,
      filter,
      proxyFilterRemove,
      keepDiversionRules,
      enableDiversionRules,
      reloadAfterProfileUpdate,
      testLatencyAfterProfileUpdate,
      testLatencyAutoRemove,
      proxyStrategy,
      remoteContent,
      duration,
      website: website,
      ispId: ispId,
      ispUser: ispUser,
      decryptPasswordAES: decryptPasswordAES,
      decryptPasswordAGE: decryptPasswordAGE,
      outboundDns: outboundDns,
      preferOutboundDns: preferOutboundDns,
      removeRealityX25519MLKEM768: removeRealityX25519MLKEM768,
      convertTarget: convertTarget,
      prevProfile: prevProfile,
      nextProfile: nextProfile,
      preSocksPort: preSocksPort,
      enableUpdate: enableUpdate,
    );

    return result;
  }

  static Future<void> loadUse() async {
    String filePath = await PathUtils.subscribeUseFilePath();
    var file = File(filePath);
    bool exists = await file.exists();
    if (!exists) {
      return;
    }

    bool hasFinal = false;
    ServerConfigGroupItem? custom = getOrCreateCustomGroup();
    ServerDiversionGroupItem? customDiversion = getDiversionCustomGroup();
    String content = "";
    try {
      content = await file.readAsString();
      if (content.isNotEmpty) {
        var config = jsonDecode(content);
        _use.fromJson(config);
      }
      for (var item in _use.recent) {
        if (item.groupid.isEmpty) {
          item.groupid = getUrltest().groupid;
          item.tag = getUrltest().tag;
        }
      }

      List<DiversionGroupSetting> diversionGroup = [];
      Set<String> exists = {};
      for (var item in _use.diversionGroup) {
        String key =
            item.diversionGroupId +
            item.diversionName +
            item.serverGroupId +
            item.serverName;
        if (exists.contains(key)) {
          continue;
        }
        exists.add(key);
        if (item.diversionGroupId == ServerManager.getFinalGroupId()) {
          hasFinal = true;
        } else if (item.diversionGroupId == ServerManager.getCustomGroupId()) {
          bool find = false;
          for (var group in customDiversion.groups) {
            if (group.name == item.diversionName) {
              find = true;
              break;
            }
          }
          if (!find) {
            continue;
          }
        } else {
          ServerConfigGroupItem? scg = ServerManager.getByGroupId(
            item.diversionGroupId,
          );
          if (scg == null) {
            continue;
          }
          ServerConfigGroupItem? scg2 = ServerManager.getByGroupId(
            item.serverGroupId,
          );
          if (scg2 == null) {
            continue;
          }
          ProxyConfig? pc = scg2.getByTag(item.serverName);
          if (pc == null) {
            continue;
          }
        }

        if (item.diversionGroupId != getFinalGroupId()) {
          ServerDiversionGroupItem rt = _diversionGroupConfig.items.firstWhere(
            (e) => e.groupid == item.diversionGroupId,
            orElse: () => ServerDiversionGroupItem(),
          );
          if (rt.groupid.isEmpty) {
            continue;
          }
        }

        if (item.serverGroupId == getDirectGroupId() ||
            item.serverGroupId == getBlockGroupId() ||
            item.serverGroupId == getUrltestGroupId() ||
            item.serverGroupId == getCurrentSelectedGroupId()) {
          diversionGroup.add(item);
        } else if (item.serverGroupId == getUrltestGroupId()) {
          for (var urltest in custom.urltests) {
            if (urltest.remark == item.serverName) {
              diversionGroup.add(item);
            }
          }
        } else {
          ServerConfigGroupItem sc = _serverConfig.items.firstWhere(
            (e) => e.groupid == item.serverGroupId,
            orElse: () => ServerConfigGroupItem(),
          );
          if (sc.groupid.isNotEmpty) {
            diversionGroup.add(item);
          }
        }
      }
      if (!hasFinal) {
        DiversionGroupSetting config = DiversionGroupSetting();
        config.diversionGroupId = ServerManager.getFinalGroupId();
        config.serverGroupId = ServerManager.getCurrentSelectedGroupId();
        diversionGroup.add(config);
      }
      _use.diversionGroup = diversionGroup;
    } catch (err, stacktrace) {
      Log.w("ServerManager.loadUse exception $filePath ${err.toString()}");
    }
  }

  static Future<void> saveUse() async {
    await _fileSaverUse.saveAsJson(_use);
  }

  static void addRecent(ProxyConfig config) {
    for (var i in _use.recent) {
      if (i.isSame(config)) {
        _use.recent.remove(i);
        break;
      }
    }

    _use.recent.insert(0, config);

    if (_use.recent.length > 5) {
      _use.recent.removeRange(5, _use.recent.length);
    }
  }

  static void clearRecent() {
    _use.recent.clear();
  }

  // Probe all latency-test addresses through the current node in
  // parallel and keep the fastest (aa 2026-12-14 auto-pick switch).
  // Once per node per app session only: re-probing before every
  // latency test would wait on the slowest address each time and
  // slow the test down, which aa asked to avoid (2026-12-14).
  static String? _autoPickedTag;
  static bool _autoPicking = false;
  static Future<void> autoPickUrlTest() async {
    final settings = SettingManager.getConfig();
    if (!settings.urlTestAutoPick) return;
    final current = getMostRecent();
    if (current == null) return;
    if (_autoPickedTag == current.tag || _autoPicking) return;
    _autoPicking = true;
    final urls = <String>{
      ...settings.urlTestList,
      ...SettingConfig.kUrlTestList,
    }.toList();
    final results = await Future.wait(urls.map(
      (url) => ClashApi.getDelay(settings.proxy.controlPort, current.tag, 5,
          url: url),
    ));
    String? bestUrl;
    int? bestDelay;
    for (var i = 0; i < urls.length; i++) {
      final delay = int.tryParse(results[i].data ?? "");
      if (delay != null &&
          delay > 0 &&
          (bestDelay == null || delay < bestDelay)) {
        bestDelay = delay;
        bestUrl = urls[i];
      }
    }
    _autoPicking = false;
    if (bestUrl != null) {
      _autoPickedTag = current.tag;
      if (bestUrl != settings.urlTest) {
        settings.urlTest = bestUrl;
        SettingManager.setDirty(true);
        SettingManager.save();
      }
    }
  }

  static ProxyConfig? getMostRecent() {
    if (_use.recent.isEmpty) {
      return null;
    }
    return _use.recent.first;
  }

  static void toggleFav(ProxyConfig config) {
    bool remove = false;
    for (int i = 0; i < _use.fav.length; ++i) {
      if ((_use.fav[i].groupid == config.groupid) &&
          (_use.fav[i].tag == config.tag)) {
        _use.fav.removeAt(i);
        --i;
        remove = true;
      }
    }
    if (remove) {
      return;
    }
    _use.fav.insert(0, config);
    if (_use.fav.length > 10) {
      _use.fav.removeRange(10, _use.fav.length);
    }
  }

  static int getNewMaxIndex() {
    int index = 0;
    for (var item in _serverConfig.items) {
      if (item.index >= index) {
        index = item.index + 1;
      }
    }
    return index;
  }

  static ServerConfigGroupItem? getByProviderId(String providerId) {
    for (var item in _serverConfig.items) {
      SubscriptionISP? isp = item.getISP();
      if (isp != null && isp.id == providerId) {
        return item;
      }
    }
    return null;
  }

  static ServerConfigGroupItem? getByGroupId(String groupId) {
    if (getCurrentSelectedGroupId() == groupId) {
      return getByCurrentGroup();
    }
    if (getUrltestGroupId() == groupId) {
      return getUrltestGroup();
    }
    if (getDirectGroupId() == groupId) {
      return getDirectGroup();
    }
    if (getBlockGroupId() == groupId) {
      return getBlockGroup();
    }

    for (var item in _serverConfig.items) {
      if (item.groupid == groupId) {
        return item;
      }
    }
    return null;
  }

  static ServerConfigGroupItem getOrCreateCustomGroup() {
    for (var item in _serverConfig.items) {
      if (item.groupid == getCustomGroupId()) {
        return item;
      }
    }
    ServerConfigGroupItem item = ServerConfigGroupItem();
    item.index = 0;
    item.groupid = ServerManager.getCustomGroupId();
    item.type = SubscriptionLinkType.singbox;
    item.keepDiversionRules = false;
    item.enableDiversionRules = true;
    item.editAble = false;
    _serverConfig.items.insert(0, item);
    return _serverConfig.items[0];
  }

  static String getCustomTailscaleServerTag() {
    return "my-tailscale";
  }

  static ServerConfigGroupItem? getCustomTailscaleGroup() {
    for (var item in _serverConfig.items) {
      if (item.groupid == getCustomTailscaleGroupId()) {
        if (item.servers.isNotEmpty) {
          return item;
        }
      }
    }
    return null;
  }

  static ProxyConfig? getCustomTailscaleServer() {
    var group = getCustomTailscaleGroup();
    if (group == null) {
      return null;
    }
    for (var server in group.servers) {
      if (server.tag == getCustomTailscaleServerTag()) {
        return server;
      }
    }
    return null;
  }

  // karing-v2：Tailscale 主机名：设置里填了就用设置的，否则用自动生成的
  // tailscaleDevice-<系统>。
  static String resolveCustomTailscaleHostname() {
    var hostname = SettingManager.getConfig().tailscale.hostname.trim();
    if (hostname.isNotEmpty) {
      return hostname;
    }
    return "tailscaleDevice-${Platform.operatingSystem}";
  }

  // karing-v2：把设置里的 authKey/hostname/exitNode 同步写进已存在的 my-tailscale
  // 节点：设置里有值就以设置为准（节点 authKey 原来为空的补上，设置页改了
  // 新 key 的也跟着换；hostname 有值就用设置的），设置里为空则不动节点
  // 现有值；改动了就写回 raw 并标脏。没有节点时返回 false。
  // 注意：exitNode 为空表示不指定出口节点——同步时只在设置有值时写进 raw，
  // 设置为空时把 raw 里的 exit_node 清掉（关开关即清空），与开关语义一致。
  static bool syncCustomTailscaleServerFromSettings() {
    var server = getCustomTailscaleServer();
    if (server == null) {
      return false;
    }
    var setting = SettingManager.getConfig().tailscale;
    var options =
        SingboxOutboundTailscaleOptions.fromJsonStatic(server.raw) ??
        SingboxOutboundTailscaleOptions();
    bool changed = false;
    if (setting.authKey.isNotEmpty && options.authKey != setting.authKey) {
      options.authKey = setting.authKey;
      changed = true;
    }
    var hostname = setting.hostname.trim();
    if (hostname.isNotEmpty && options.hostname != hostname) {
      options.hostname = hostname;
      changed = true;
    }
    var exitNode = setting.exitNode.trim();
    if (options.exitNode != exitNode) {
      options.exitNode = exitNode.isEmpty ? null : exitNode;
      changed = true;
    }
    if (changed) {
      server.raw = options.toJson();
      server.raw["type"] = server.type;
      server.raw["tag"] = server.tag;
      setDirty(true);
    }
    return changed;
  }

  static ServerConfigGroupItem createCustomTailscaleGroup() {
    final existItem = getCustomTailscaleGroup();
    if (existItem != null) {
      // 已有节点：把设置里的 authKey/hostname 同步进去（修 authKey 硬编码
      // 为空的 bug：以前建节点时 authKey 写死 ""，之后在设置页填了 key 也
      // 不会写进节点）。
      syncCustomTailscaleServerFromSettings();
      return existItem;
    }
    getOrCreateCustomGroup();

    // karing-v2：修 bug：authKey 不再写死 ""，读设置里的值（没有就空）；
    // hostname 同样读设置，设置为空时用自动生成的 tailscaleDevice-<系统>；
    // exitNode 读设置（空表示不指定出口节点）。
    var settingConfig = SettingManager.getConfig();
    final options = SingboxOutboundTailscaleOptions(
      authKey: settingConfig.tailscale.authKey,
      hostname: resolveCustomTailscaleHostname(),
      stateDirectory: "tailscale",
      acceptRoutes: false,
      systemInterface: false,
      exitNode: settingConfig.tailscale.exitNode.trim().isEmpty
          ? null
          : settingConfig.tailscale.exitNode.trim(),
    );
    var server = ProxyConfig();
    server.groupid = ServerManager.getCustomTailscaleGroupId();
    server.index = 0;
    server.type = "tailscale";
    server.tag = getCustomTailscaleServerTag();
    server.raw = options.toJson();
    server.raw["type"] = server.type;
    server.raw["tag"] = server.tag;

    ServerConfigGroupItem item = ServerConfigGroupItem();
    item.index = 1;
    item.remark = getCustomTailscaleServerTag();
    item.groupid = ServerManager.getCustomTailscaleGroupId();
    item.type = SubscriptionLinkType.singbox;
    item.editAble = false;
    item.keepDiversionRules = false;
    item.enableDiversionRules = true;
    item.servers.add(server);
    _serverConfig.items.insert(1, item);
    return _serverConfig.items[1];
  }

  // karing-v2：Tailscale 节点是否已建好且所在分组处于启用状态（可进 sing-box 配置）。
  static bool isCustomTailscaleAvailable() {
    var group = getCustomTailscaleGroup();
    if (group == null || !group.enable) {
      return false;
    }
    return getCustomTailscaleServer() != null;
  }

  // karing-v2：启用 Tailscale：确保节点存在（没有就建，有就复用并把设置里的
  // authKey/hostname 同步进去），再打开分组。不把 tailscale 节点设为当前节点。
  static Future<void> enableCustomTailscaleServer() async {
    var group = getCustomTailscaleGroup();
    if (group == null) {
      group = createCustomTailscaleGroup();
      setDirty(true);
    } else {
      syncCustomTailscaleServerFromSettings();
    }
    if (!group.enable) {
      await enableGroup(group.groupid, true);
      setDirty(true);
    }
  }

  // karing-v2：停用 Tailscale：正在用的 tailscale 节点切到直连（当前节点、
  // 最近使用都改掉），再把 Tailscale 分组关掉，之后生成的 sing-box 配置里
  // 不再包含该出站。正在运行的代理要下次连接/重连后才真正切走（同 WARP）。
  static Future<void> disableCustomTailscaleServer() async {
    var group = getCustomTailscaleGroup();
    var current = VPNService.getCurrent();
    if (current.groupid == getCustomTailscaleGroupId() &&
        current.tag == getCustomTailscaleServerTag()) {
      var direct = getDirect();
      VPNService.setCurrent(direct);
      addRecent(direct);
      await saveUse();
    }
    if (group != null) {
      await enableGroup(group.groupid, false);
    }
  }

  // karing-v2：WARP 出站节点（复用 warp:// 链接同一套 WireGuard 生成逻辑，
  // 只是不经过订阅导入，而是由设置页的 WARP 开关直接建一个专用分组节点）。
  static String getCustomWarpGroupId() {
    return "custom-warp";
  }

  static String getCustomWarpServerTag() {
    return "my-warp";
  }

  static ServerConfigGroupItem? getCustomWarpGroup() {
    for (var item in _serverConfig.items) {
      if (item.groupid == getCustomWarpGroupId()) {
        if (item.servers.isNotEmpty) {
          return item;
        }
      }
    }
    return null;
  }

  static ProxyConfig? getCustomWarpServer() {
    var group = getCustomWarpGroup();
    if (group == null) {
      return null;
    }
    for (var server in group.servers) {
      if (server.tag == getCustomWarpServerTag()) {
        return server;
      }
    }
    return null;
  }

  // karing-v2：WARP 节点是否已建好且所在分组处于启用状态（可进 sing-box 配置）。
  static bool isCustomWarpAvailable() {
    var group = getCustomWarpGroup();
    if (group == null || !group.enable) {
      return false;
    }
    return getCustomWarpServer() != null;
  }

  // karing-v2：按 WireGuardConfig 建 WARP 节点（字段映射与
  // v2ray_txt_utils._parseWarp 保持一致：local_address 加 /32、/128 后缀，
  // reserved 由 clientId base64 解码而来）。
  static ServerConfigGroupItem createCustomWarpServer(WireGuardConfig wg) {
    final existServer = getCustomWarpServer();
    if (existServer != null) {
      return getCustomWarpGroup()!;
    }
    getOrCreateCustomGroup();

    var settingConfig = SettingManager.getConfig();
    List<String> localAddress = [];
    if (wg.ipv4.isNotEmpty) {
      localAddress.add(
        wg.ipv4.contains("/") ? wg.ipv4 : "${wg.ipv4}/32",
      );
    }
    if (wg.ipv6.isNotEmpty) {
      localAddress.add(
        wg.ipv6.contains("/") ? wg.ipv6 : "${wg.ipv6}/128",
      );
    }
    List<int>? reserved;
    if (wg.reserved.isNotEmpty) {
      try {
        reserved = base64.decode(wg.reserved);
      } catch (_) {
        reserved = null;
      }
    }

    final options = SingboxOutboundWireGuardOptions();
    options.server = wg.server;
    options.server_port = wg.serverPort;
    // 与 _parseWarp 一致：设置里已存的 warp 账号私钥优先，否则用本次注册生成的。
    options.private_key =
        settingConfig.warp.account.privateKey.isNotEmpty
            ? settingConfig.warp.account.privateKey
            : wg.privateKey;
    options.peer_public_key = wg.peerPublicKey;
    options.local_address = localAddress;
    options.mtu = wg.mtu;
    options.reserved = reserved;

    var server = ProxyConfig();
    server.groupid = ServerManager.getCustomWarpGroupId();
    server.index = 0;
    server.type = "wireguard";
    server.tag = getCustomWarpServerTag();
    server.server = wg.server;
    server.serverport = wg.serverPort;
    server.raw = options.toJson();
    server.raw["type"] = server.type;
    server.raw["tag"] = server.tag;

    ServerConfigGroupItem? item;
    for (var it in _serverConfig.items) {
      if (it.groupid == getCustomWarpGroupId()) {
        item = it;
        break;
      }
    }
    if (item == null) {
      item = ServerConfigGroupItem();
      item.index = 1;
      item.remark = getCustomWarpServerTag();
      item.groupid = ServerManager.getCustomWarpGroupId();
      item.type = SubscriptionLinkType.singbox;
      item.editAble = false;
      item.keepDiversionRules = false;
      item.enableDiversionRules = true;
      _serverConfig.items.insert(1, item);
      item = _serverConfig.items[1];
    }
    item.servers.add(server);
    return item;
  }

  // karing-v2：确保有一个 WARP 出站节点可用：已有就直接复用（分组被关掉就重新打开），
  // 没有就注册一个新账号生成（有 license 就用 license 绑，无 license 就免费生成，
  // genFreeWarpConfig 内部会在 license 长度不对时回落到设置里的 license）。
  static Future<ReturnResult<ProxyConfig>> ensureCustomWarpServer() async {
    var exist = getCustomWarpServer();
    if (exist != null) {
      var group = getCustomWarpGroup();
      if (group != null && !group.enable) {
        await enableGroup(group.groupid, true);
      }
      return ReturnResult(data: exist);
    }
    var settingConfig = SettingManager.getConfig();
    var result = await CloudflareWarpUtils.genFreeWarpConfig(
      settingConfig.warp.license,
    );
    if (result.error != null) {
      return ReturnResult(error: result.error);
    }
    createCustomWarpServer(result.data!.item1);
    setDirty(true);
    return ReturnResult(data: getCustomWarpServer());
  }

  // karing-v2：停用 WARP：正在用的 WARP 节点切到直连（当前节点、最近使用都改掉），
  // 再把 WARP 分组关掉，之后生成的 sing-box 配置里不再包含该出站。
  // 注意：设置页没有重建 sing-box 配置的公开入口（setServerAndReload 是首页私有方法），
  // 正在运行的代理要下次连接/重连后才真正切走。
  static Future<void> disableCustomWarpServer() async {
    var group = getCustomWarpGroup();
    var current = VPNService.getCurrent();
    if (current.groupid == getCustomWarpGroupId() &&
        current.tag == getCustomWarpServerTag()) {
      var direct = getDirect();
      VPNService.setCurrent(direct);
      addRecent(direct);
      await saveUse();
    }
    if (group != null) {
      await enableGroup(group.groupid, false);
    }
  }

  static Future<bool> enableGroup(String groupId, bool enable) async {
    ServerConfigGroupItem? item = getByGroupId(groupId);
    if (item == null) {
      return false;
    }
    item.enable = enable;
    if (!item.enable) {
      item.testLatency.clear();
      item.testLatencyIndepends.clear();
    }
    var list = _onEventEnableConfigs.values.toList();
    for (var callback in list) {
      try {
        await callback(groupId, enable);
      } catch (err, _) {
        Log.w(
          "ServerManager.enableGroup onEventEnableConfigs exception ${err.toString()}",
        );
      }
    }

    return true;
  }

  static ServerDiversionGroupItem? getDiversionGroupByGroupId(String groupId) {
    if (getFinalGroupId() == groupId) {
      return getFinalGroup();
    }

    for (var i in ServerManager.getDiversionGroupConfig().items) {
      if (i.groupid == groupId) {
        return i;
      }
    }
    return null;
  }

  static ServerDiversionGroupItem getDiversionCustomGroup() {
    var items = ServerManager.getDiversionGroupConfig().items;
    for (var item in items) {
      if (item.groupid == getCustomGroupId()) {
        item.groups.sort((a, b) => a.index.compareTo(b.index));
        for (int i = 0; i < item.groups.length; ++i) {
          item.groups[i].index = i;
        }
        return item;
      }
    }
    ServerDiversionGroupItem item = ServerDiversionGroupItem();
    item.groupid = ServerManager.getCustomGroupId();
    item.editAble = false;
    _diversionGroupConfig.items.insert(0, item);
    return _diversionGroupConfig.items[0];
  }

  static bool isReloading(String groupid) {
    return _remoteReloading.contains(groupid);
  }

  static bool isReloadingTraffic(String groupid) {
    return _remoteTrafficReloading.contains(groupid);
  }

  static bool isTestLatency(String groupid) {
    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null) {
      return false;
    }
    if (item.testLatency.isNotEmpty || item.testLatencyIndepends.isNotEmpty) {
      return true;
    }
    for (var value in _testingOutboundServerLatency.values) {
      if (value.groupid == groupid) {
        return true;
      }
    }
    return false;
  }

  static Future<ReturnResultError?> reload(String groupid) async {
    if (isReloading(groupid)) {
      return ReturnResultError("reloading");
    }
    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null || !item.isRemote()) {
      return ReturnResultError(t.meta.urlInvalid);
    }

    _remoteReloading.add(groupid);
    final result = await addRemoteConfig(
      groupid,
      item.remark,
      item.urlOrPath,
      item.type,
      item.userAgentAppend,
      item.userAgentCompatibles,
      item.xhwid,
      item.proxyFilter,
      item.proxyFilterRemove,
      item.keepDiversionRules,
      item.enableDiversionRules,
      item.reloadAfterProfileUpdate,
      item.testLatencyAfterProfileUpdate,
      item.testLatencyAutoRemove,
      item.proxyStrategy,
      null,
      null,
      website: item.site,
      ispId: item.isp?.id,
      ispUser: item.isp?.user,
      decryptPasswordAES: item.decryptPasswordAES,
      decryptPasswordAGE: item.decryptPasswordAGE,
      outboundDns: item.outboundDns,
      preferOutboundDns: item.preferOutboundDns,
      removeRealityX25519MLKEM768: item.removeRealityX25519MLKEM768,
      preSocksPort: item.preSocksPort,
    );
    _remoteReloading.remove(groupid);
    if (result.error != null) {
      Log.w(
        "ServerManager.reload err ${item.urlOrPath} ${result.error!.message}",
      );
    } else {
      if (item.enable) {
        setUpdateDirty(true);
        if (item.reloadAfterProfileUpdate) {
          setDirty(true);
        }
      }
      _updatedConfigs.removeWhere((element) => element.groupid == item.groupid);
      _updatedConfigs.add(item);
    }

    if (_updatedConfigs.isNotEmpty &&
        _remoteReloading.isEmpty &&
        _remoteTrafficReloading.isEmpty &&
        _testingOutboundServerLatency.isEmpty) {
      var list = _onEventUpdateConfigs.values.toList();
      for (var callback in list) {
        try {
          await callback(_updatedConfigs);
        } catch (err, _) {
          Log.w(
            "ServerManager.reload onEventUpdateConfigs exception ${err.toString()}",
          );
        }
      }
      _updatedConfigs.clear();
    }

    return result.error;
  }

  static Future<void> reloadAll() async {
    for (var item in _serverConfig.items) {
      if (!item.isRemote()) {
        continue;
      }
      if (isReloading(item.groupid)) {
        continue;
      }
      _remoteReloading.add(item.groupid);
    }

    for (;;) {
      if (_remoteReloading.isEmpty) {
        break;
      }
      var groupid = _remoteReloading.first;
      ServerConfigGroupItem? item = getByGroupId(groupid);
      if (item == null || !item.isRemote()) {
        _remoteReloading.remove(groupid);
        continue;
      }

      final result = await addRemoteConfig(
        groupid,
        item.remark,
        item.urlOrPath,
        item.type,
        item.userAgentAppend,
        item.userAgentCompatibles,
        item.xhwid,
        item.proxyFilter,
        item.proxyFilterRemove,
        item.keepDiversionRules,
        item.enableDiversionRules,
        item.reloadAfterProfileUpdate,
        item.testLatencyAfterProfileUpdate,
        item.testLatencyAutoRemove,
        item.proxyStrategy,
        null,
        null,
        website: item.site,
        ispId: item.isp?.id,
        ispUser: item.isp?.user,
        decryptPasswordAES: item.decryptPasswordAES,
        decryptPasswordAGE: item.decryptPasswordAGE,
        outboundDns: item.outboundDns,
        preferOutboundDns: item.preferOutboundDns,
        removeRealityX25519MLKEM768: item.removeRealityX25519MLKEM768,
        preSocksPort: item.preSocksPort,
      );
      _remoteReloading.remove(groupid);
      if (result.error != null) {
        Log.w(
          "ServerManager.reloadAll err ${item.urlOrPath} ${result.error!.message}",
        );
      } else {
        if (item.enable) {
          setUpdateDirty(true);
          if (item.reloadAfterProfileUpdate) {
            setDirty(true);
          }
        }

        _updatedConfigs.removeWhere(
          (element) => element.groupid == item.groupid,
        );
        _updatedConfigs.add(item);
      }
    }
    if (_updatedConfigs.isNotEmpty &&
        _remoteReloading.isEmpty &&
        _remoteTrafficReloading.isEmpty &&
        _testingOutboundServerLatency.isEmpty) {
      var list = _onEventUpdateConfigs.values.toList();
      for (var callback in list) {
        try {
          await callback(_updatedConfigs);
        } catch (err, _) {
          Log.w(
            "ServerManager.reloadAll onEventUpdateConfigs exception ${err.toString()}",
          );
        }
      }
      _updatedConfigs.clear();
    }
  }

  static Future<ReturnResult<SubscriptionTraffic>> reloadTraffic(
    String groupid,
  ) async {
    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null || !item.isRemote()) {
      return ReturnResult(error: ReturnResultError(t.meta.urlInvalid));
    }
    _remoteTrafficReloading.add(groupid);
    Future.delayed(const Duration(milliseconds: 10), () {
      var list = _onEventRemoteTrafficReloadStart.values.toList();
      for (var callback in list) {
        try {
          callback(groupid);
        } catch (err, _) {
          Log.w(
            "ServerManager.reloadTraffic onEventRemoteTrafficReloadStart exception ${err.toString()}",
          );
        }
      }
    });
    late ReturnResult<Tuple2<int, HttpHeaders>> result;
    List<int?> ports = await VPNService.getPortsBySetting(item.proxyStrategy);
    for (var port in ports) {
      result = await HttpUtils.httpHeadRequest(
        Uri.parse(item.urlOrPath),
        port,
        const Duration(seconds: 5),
      );
      if (result.error == null) {
        break;
      }
    }
    _remoteTrafficReloading.remove(groupid);
    if (result.error != null) {
      Future.delayed(const Duration(milliseconds: 10), () {
        var list = _onEventRemoteTrafficReloadEnd.values.toList();
        for (var callback in list) {
          try {
            callback(groupid);
          } catch (err, _) {
            Log.w(
              "ServerManager.reloadTraffic onEventRemoteTrafficReloadEnd exception ${err.toString()}",
            );
          }
        }
      });
      return ReturnResult(error: result.error);
    }
    if (result.data!.item1 != 200) {
      Future.delayed(const Duration(milliseconds: 10), () {
        var list = _onEventRemoteTrafficReloadEnd.values.toList();
        for (var callback in list) {
          try {
            callback(groupid);
          } catch (err, _) {
            Log.w(
              "ServerManager.reloadTraffic onEventRemoteTrafficReloadEnd exception ${err.toString()}",
            );
          }
        }
      });
      return ReturnResult(
        error: ReturnResultError("http statusCode:${result.data!.item1}"),
      );
    }
    SubscriptionTraffic? traffic = ProxyConfUtils.getTraffic(
      result.data!.item2,
    );

    if (traffic == null) {
      Future.delayed(const Duration(milliseconds: 10), () {
        var list = _onEventRemoteTrafficReloadEnd.values.toList();
        for (var callback in list) {
          try {
            callback(groupid);
          } catch (err, _) {
            Log.w(
              "ServerManager.reloadTraffic onEventRemoteTrafficReloadEnd exception ${err.toString()}",
            );
          }
        }
      });
      return ReturnResult(
        error: ReturnResultError(t.meta.profileAddParseFailed),
      );
    }

    item.traffic = traffic;
    Future.delayed(const Duration(milliseconds: 10), () {
      var list = _onEventRemoteTrafficReloadEnd.values.toList();
      for (var callback in list) {
        try {
          callback(groupid);
        } catch (err, _) {
          Log.w(
            "ServerManager.reloadTraffic onEventRemoteTrafficReloadEnd exception ${err.toString()}",
          );
        }
      }
    });
    saveServerConfig();
    return ReturnResult(data: item.traffic);
  }

  static Future<void> updateLatencyByHistory() async {
    bool started = await VPNService.getStarted();
    if (!started) {
      return;
    }
    if (_updateLatencyByHistory) {
      return;
    }
    _updateLatencyByHistory = true;
    // 2026-12-03 修：ClashApi.getGroupDelayHistory 从未定义过（全仓库
    // 只有这一处调用）；同文件 clash_api.dart 里现成的 getDelayHistory(port)
    // 调的正是 /group/delayhistory，返回 ReturnResult<String>，体就是
    // 含 history 的 JSON 字符串，改调它并直接用 result.data!。
    final result = await ClashApi.getDelayHistory(
      SettingManager.getConfig().proxy.controlPort,
    );
    if (result.data != null) {
      var decodedResponse =
          jsonDecode(result.data!) as Map<String, dynamic>;
      var history = decodedResponse["history"] as Map<String, dynamic>;
      if (history.isNotEmpty) {
        for (var item in _serverConfig.items) {
          if (!item.enable) {
            continue;
          }
          for (var config in item.servers) {
            var value = history[config.tag];
            if (value != null) {
              // karing-v2：60 秒内刚手动测过的节点不参与历史回填，
              // 否则 urltest 的旧历史会把刚测出的新延迟盖回去。
              final markedAt = _manualLatencyAt["${item.groupid}|${config.tag}"];
              if (markedAt != null &&
                  DateTime.now().difference(markedAt).inSeconds < 60) {
                continue;
              }
              updateByDelayResult(value, config);
            }
          }
        }

        _onEventLatencyHistoryUpdated.forEach((key, valueCallback) {
          valueCallback();
        });
      }
    }
    _updateLatencyByHistory = false;
  }

  static Future<void> deleteUseConfigFile() async {
    String filePath = await PathUtils.subscribeUseFilePath();
    await FileUtils.deletePath(filePath);
  }

  static ServerDiversionGroupItem getFinalGroup() {
    ServerDiversionGroupItem item = ServerDiversionGroupItem();
    item.groupid = getFinalGroupId();
    return item;
  }

  static ServerConfigGroupItem getByCurrentGroup() {
    _byCurrentGroup.groupid = getCurrentSelectedGroupId();
    _byCurrentGroup.remark = t.outboundRuleMode.currentSelected;
    _byCurrentGroup.servers.clear();
    _byCurrentGroup.servers.add(getByCurrentSelected());
    return _byCurrentGroup;
  }

  static ServerConfigGroupItem getUrltestGroup() {
    _urltestrGroup.groupid = getUrltestGroupId();
    _urltestrGroup.remark = t.outboundRuleMode.urltest;
    _urltestrGroup.servers.clear();
    _urltestrGroup.servers.add(getUrltest(tag: kOutboundTagUrltest));
    return _urltestrGroup;
  }

  static ServerConfigGroupItem getDirectGroup() {
    _directGroup.groupid = getDirectGroupId();
    _directGroup.remark = t.outboundRuleMode.direct;
    _directGroup.servers.clear();
    _directGroup.servers.add(getDirect());
    return _directGroup;
  }

  static ServerConfigGroupItem getBlockGroup() {
    _blockGroup.groupid = getBlockGroupId();
    _blockGroup.remark = t.outboundRuleMode.block;
    _blockGroup.servers.clear();
    _blockGroup.servers.add(getBlock());
    return _blockGroup;
  }

  static ProxyConfig getByCurrentSelected() {
    _bycurrent.type = getCurrentSelectedGroupId();
    _bycurrent.groupid = getCurrentSelectedGroupId();
    return _bycurrent;
  }

  static ProxyConfig getUrltest({String? tag}) {
    ProxyConfig pc = ProxyConfig();
    pc.type = getUrltestGroupId();
    pc.groupid = getUrltestGroupId();
    pc.tag = tag ?? kOutboundTagUrltest;
    return pc;
  }

  // karing-v2：第 58 点：策略组当当前出站时的占位节点（tag 为策略组别名）。
  static ProxyConfig getPolicyGroup({String? tag}) {
    ProxyConfig pc = ProxyConfig();
    pc.type = getPolicyGroupId();
    pc.groupid = getPolicyGroupId();
    pc.tag = tag ?? "";
    return pc;
  }

  static ProxyConfig getDirect() {
    _direct.type = getDirectGroupId();
    _direct.groupid = getDirectGroupId();
    _direct.tag = kOutboundTagDirect;
    return _direct;
  }

  static ProxyConfig getBlock() {
    _block.type = getBlockGroupId();
    _block.groupid = getBlockGroupId();
    _block.tag = kOutboundTagBlock;
    return _block;
  }

  static ProxyConfig getNone() {
    return _none;
  }

  static String getFinalGroupId() {
    return "final";
  }

  static String getCurrentSelectedGroupId() {
    return "currentSelected";
  }

  static String getUrltestGroupId() {
    return kOutboundTypeUrltest;
  }

  // karing-v2：第 58 点：策略组分组 id（跟自定义自动选择的 urltest 分开）。
  static String getPolicyGroupId() {
    return "policy_group";
  }

  static String getCustomGroupId() {
    return "custom";
  }

  static ServerConfigGroupItem getCustomGroup() {
    return getOrCreateCustomGroup();
  }

  static String getGeoSiteGroupId() {
    return "";
  }

  static String getGeoIpGroupId() {
    return "";
  }

  static String getAclGroupId() {
    return "";
  }

  static String getCustomTailscaleGroupId() {
    return "custom-tailscale";
  }

  static String getDirectGroupId() {
    return kOutboundTypeDirect;
  }

  static String getBlockGroupId() {
    return kOutboundTypeBlock;
  }

  static bool isUrltestTagForCustom(String tag) {
    String prefix = "$kOutboundTagUrltest-";
    return tag.startsWith(prefix);
  }

  static String getUrltestTagForCustom(String tag) {
    if (tag == kOutboundTagUrltest) {
      return tag;
    }
    String prefix = "$kOutboundTagUrltest-";
    return "$prefix$tag";
  }

  static String removeUrltestTagPrefixForCustom(String tag) {
    String prefix = "$kOutboundTagUrltest-";
    if (tag.startsWith(prefix)) {
      return tag.substring(prefix.length);
    }
    return tag;
  }

  static void setDirty(bool dirty) {
    _dirty = dirty;
  }

  static bool getDirty() {
    return _dirty;
  }

  static void setUpdateDirty(bool dirty) {
    _updatedDirty = dirty;
  }

  static bool getUpdateDirty() {
    return _updatedDirty;
  }

  static void modifyRemark(String groupid, String remark) {
    ServerConfigGroupItem? item = getByGroupId(groupid);
    ServerDiversionGroupItem? itemDiversion = getDiversionGroupByGroupId(
      groupid,
    );
    if (item != null) {
      item.remark = remark;
    }
    if (itemDiversion != null) {
      itemDiversion.remark = remark;
    }
  }

  static void modifyUrl(String groupid, String url) {
    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null) {
      return;
    }
    item.urlOrPath = url;
  }

  static List<String> searchTagsIn(Set<String> tags, String text) {
    if (text.isEmpty) {
      return [];
    }
    RegExp? reg;
    try {
      if (text.isNotEmpty) {
        reg = RegExp(text, caseSensitive: false);
      }
    } catch (err, stacktrace) {
      reg = null;
    }

    List<String> searchTags = [];
    try {
      for (var tag in tags) {
        if (tag.toLowerCase().contains(text) ||
            (reg != null && reg.hasMatch(tag))) {
          searchTags.add(tag);
        }
      }
    } catch (err, stacktrace) {}

    return searchTags;
  }

  static List<ProxyConfig> searchIn(
    List<ProxyConfig> servers,
    String text,
    bool includeType,
  ) {
    RegExp? reg;
    try {
      if (text.isNotEmpty) {
        reg = RegExp(text, caseSensitive: false);
      }
    } catch (err, stacktrace) {}

    List<ProxyConfig> searchServers = [];
    try {
      for (int i = 0; i < servers.length; ++i) {
        if (((includeType && servers[i].type.toLowerCase().contains(text)) ||
            servers[i].tag.toLowerCase().contains(text) ||
            (reg != null && reg.hasMatch(servers[i].tag)))) {
          searchServers.add(servers[i]);
        }
      }
    } catch (err, stacktrace) {}
    return searchServers;
  }

  static List<ProxyConfig> searchInGroup(
    String groupid,
    String text,
    bool includeType,
  ) {
    ServerConfigGroupItem? item = getByGroupId(groupid);
    if (item == null) {
      return [];
    }
    if (text.isEmpty) {
      return item.servers;
    }
    return searchIn(item.servers, text, includeType);
  }

  static Future<ReturnResultError?> backupToZip(
    BuildContext context,
    String zipPath,
  ) async {
    var dir = await PathUtils.profileDir();
    var fileList = BackupAndSyncUtils.getZipFileNameList();
    List<String> zipFileList = [];
    try {
      for (var file in fileList) {
        var filePath = path.join(dir, file.item1);
        if (file.item2) {
          var f = File(filePath);
          bool exist = await f.exists();
          if (!exist) {
            if (!context.mounted) {
              return ReturnResultError("$filePath not exist");
            }
            final tcontext = Translations.of(context);
            return ReturnResultError(tcontext.meta.fileNotExist(p: filePath));
          }
          zipFileList.add(filePath);
        }
      }
      var error = await ZipUtils.zip(zipFileList, zipPath);
      return error;
    } catch (err) {
      return ReturnResultError(err.toString());
    }
  }

  /// karing-v2：导入到指定分组（aa 2026-12-22）：只把备份包里
  /// 我的配置的节点合并进指定分组（重名加后缀），不覆盖其他分组。
  static Future<ReturnResultError?> importServersToGroup(
    String zipPath,
    String targetGroupId,
  ) async {
    var valid = await BackupAndSyncUtils.validZip(zipPath);
    if (valid != null) {
      return valid;
    }
    ServerConfigGroupItem? target;
    for (var item in _serverConfig.items) {
      if (item.groupid == targetGroupId) {
        target = item;
        break;
      }
    }
    if (target == null) {
      return ReturnResultError("找不到指定分组");
    }
    String dir = await PathUtils.cacheDir();
    String tmpDir = path.join(
      dir,
      "import_group_${DateTime.now().millisecondsSinceEpoch}",
    );
    await Directory(tmpDir).create(recursive: true);
    try {
      var error = await ZipUtils.unzip(
        zipPath,
        tmpDir,
        whiteList: {PathUtils.subscribeFileName()},
      );
      if (error != null) {
        return error;
      }
      File file = File(path.join(tmpDir, PathUtils.subscribeFileName()));
      if (!await file.exists()) {
        return ReturnResultError("备份包里没有我的配置");
      }
      String content = await file.readAsString();
      if (content.isEmpty) {
        return ReturnResultError("备份包里我的配置为空");
      }
      ServerConfig imported = ServerConfig();
      imported.fromJson(jsonDecode(content));
      final existing = target.servers.map((e) => e.tag).toSet();
      int added = 0;
      for (var group in imported.items) {
        for (var server in group.servers) {
          var cloned = server.clone();
          if (cloned.raw != null) {
            cloned.raw = jsonDecode(jsonEncode(cloned.raw));
          }
          var tag = cloned.tag;
          var n = 2;
          while (existing.contains(tag)) {
            tag = "${cloned.tag} $n";
            n++;
          }
          cloned.tag = tag;
          if (cloned.raw is Map) {
            (cloned.raw as Map)["tag"] = tag;
          }
          cloned.groupid = targetGroupId;
          cloned.index = target.servers.length;
          target.servers.add(cloned);
          existing.add(tag);
          added++;
        }
      }
      if (added == 0) {
        return ReturnResultError("备份包里没有可导入的节点");
      }
      setDirty(true);
      await saveServerConfig();
      var list = _onEventReloadFromZip.values.toList();
      for (var callback in list) {
        try {
          await callback();
        } catch (err, _) {
          Log.w("importServersToGroup callback exception ${err.toString()}");
        }
      }
      return null;
    } catch (err, _) {
      return ReturnResultError(err.toString());
    } finally {
      try {
        await Directory(tmpDir).delete(recursive: true);
      } catch (_) {}
    }
  }

  static Future<ReturnResultError?> reloadFromZip(
    String zipPath, {
    Set<String> whiteList = const {},
    bool? tun,
    bool mergePerapp = false,
  }) async {
    var result = await BackupAndSyncUtils.validZip(zipPath);
    if (result != null) {
      return result;
    }
    var dir = await PathUtils.profileDir();
    var error = await ZipUtils.unzip(zipPath, dir, whiteList: whiteList);
    if (error != null) {
      return error;
    }
    _serverConfig.clear();
    _diversionGroupConfig.clear();
    _use.clear();
    Set<String> perAppList = SettingManager.getConfig().perapp.list.toSet();
    await loadServerConfig();
    await loadDiversionGroupConfig();
    await loadUse();
    await SettingManager.init(fromBackupRestore: true);
    await BoardProviderManager.init();

    if (tun != null || mergePerapp) {
      if (tun != null) {
        SettingManager.getConfig().tun.enable = tun;
      }
      if (mergePerapp) {
        Set<String> perAppListNew = SettingManager.getConfig().perapp.list
            .toSet();
        perAppListNew.addAll(perAppList);
        SettingManager.getConfig().perapp.list = perAppListNew.toList();
      }
      SettingManager.save();
    }

    var list = _onEventReloadFromZip.values.toList();
    for (var callback in list) {
      try {
        await callback();
      } catch (err, _) {
        Log.w(
          "ServerManager.reloadFromZip onEventReloadFromZip exception ${err.toString()}",
        );
      }
    }
    SettingManager.setDirty(true);
    setDirty(true);
    return null;
  }
}
