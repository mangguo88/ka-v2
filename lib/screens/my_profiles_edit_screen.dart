import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:karing/app/modules/board_provider_manager.dart';
import 'package:karing/app/modules/server_manager.dart';
import 'package:karing/app/utils/http_utils.dart';
import 'package:karing/app/utils/proxy_conf_utils.dart';
import 'package:karing/i18n/strings.g.dart';
import 'package:karing/screens/dialog_utils.dart';
import 'package:karing/screens/group_helper.dart';
import 'package:karing/screens/group_item_creator.dart';
import 'package:karing/screens/group_item_options.dart';
import 'package:karing/screens/server_select_screen.dart';
import 'package:karing/screens/theme_config.dart';
import 'package:karing/screens/widgets/framework.dart';
import 'package:karing/screens/widgets/text_field.dart';
import 'package:tuple/tuple.dart';

class MyProfilesEditScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "MyProfilesEditScreen");
  }

  final String groupid;
  final BoardProviderConfig? provider;
  const MyProfilesEditScreen({
    super.key,
    required this.groupid,
    required this.provider,
  });

  @override
  State<MyProfilesEditScreen> createState() => _MyProfilesEditScreenState();
}

class _MyProfilesEditScreenState
    extends LasyRenderingState<MyProfilesEditScreen> {
  final _textControllerRemark = TextEditingController();
  final _textControllerLink = TextEditingController();
  ProxyStrategy _proxyStrategy = ProxyStrategy.preferProxy;
  Duration? _updateTimeInterval = const Duration(hours: 12);
  bool _append = true;
  List<String> _compatible = [];
  bool _xhwid = false;
  String _website = "";
  String _decryptPasswordAES = "";
  String _decryptPasswordAGE = "";
  ProxyFilter _proxyFilter = ProxyFilter();
  bool _keepDiversionRules = false;
  bool _reloadAfterProfileUpdate = false;
  bool _testLatencyAfterProfileUpdate = false;
  bool _testLatencyAutoRemove = false;
  bool _preferOutboundDns = true;
  bool _removeRealityX25519MLKEM768 = true;
  // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）。
  String _convertTarget = "";
  String _prevProfile = "";
  String _nextProfile = "";
  int _preSocksPort = 0;
  bool _enableUpdate = true;
  int _sort = 0;
  final _textControllerConvertTarget = TextEditingController();
  final _textControllerPreSocksPort = TextEditingController();
  final _textControllerSort = TextEditingController();

  @override
  void initState() {
    super.initState();
    ServerConfigGroupItem? item = ServerManager.getByGroupId(widget.groupid);
    if (item != null) {
      _textControllerRemark.value = _textControllerRemark.value.copyWith(
        text: item.remark,
      );
      _textControllerLink.value = _textControllerLink.value.copyWith(
        text: item.urlOrPath,
      );
      _website = item.site;
      _proxyStrategy = item.proxyStrategy;
      _updateTimeInterval = item.updateDuration;
      _append = item.userAgentAppend;
      _compatible = item.userAgentCompatibles.toList();
      _xhwid = item.xhwid;
      _proxyFilter = item.proxyFilter;
      _keepDiversionRules = item.keepDiversionRules;
      _reloadAfterProfileUpdate = item.reloadAfterProfileUpdate;
      _testLatencyAfterProfileUpdate = item.testLatencyAfterProfileUpdate;
      _testLatencyAutoRemove = item.testLatencyAutoRemove;
      _decryptPasswordAES = item.decryptPasswordAES;
      _decryptPasswordAGE = item.decryptPasswordAGE;
      _preferOutboundDns = item.preferOutboundDns;
      _removeRealityX25519MLKEM768 = item.removeRealityX25519MLKEM768;
      // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）。
      _convertTarget = item.convertTarget;
      _prevProfile = item.prevProfile;
      _nextProfile = item.nextProfile;
      _preSocksPort = item.preSocksPort;
      _enableUpdate = item.enableUpdate;
      _sort = item.index;
      _textControllerConvertTarget.value = _textControllerConvertTarget.value
          .copyWith(text: _convertTarget);
      _textControllerPreSocksPort.value = _textControllerPreSocksPort.value
          .copyWith(
            text: _preSocksPort > 0 ? _preSocksPort.toString() : "",
          );
      _textControllerSort.value = _textControllerSort.value.copyWith(
        text: _sort.toString(),
      );
    }
  }

  @override
  void dispose() {
    _textControllerRemark.dispose();
    _textControllerLink.dispose();
    _textControllerConvertTarget.dispose();
    _textControllerPreSocksPort.dispose();
    _textControllerSort.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tcontext = Translations.of(context);
    Size windowSize = MediaQuery.of(context).size;
    ServerConfigGroupItem? item = ServerManager.getByGroupId(widget.groupid);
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
                      tcontext.meta.profileEdit,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: ThemeConfig.kFontWeightTitle,
                        fontSize: ThemeConfig.kFontSizeTitle,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      onTapSave();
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
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        const SizedBox(height: 10),
                        if (item != null &&
                            item.isRemote() &&
                            (widget.provider?.hideSubscriptionLink !=
                                true)) ...[
                          TextFieldEx(
                            textInputAction: TextInputAction.next,
                            maxLines: 5,
                            controller: _textControllerLink,
                            decoration: InputDecoration(
                              labelText: tcontext.meta.url,
                              hintText: tcontext.meta.url,
                            ),
                            onSubmitted: (String? text) {
                              FocusScope.of(context).nextFocus();
                            },
                          ),
                          const SizedBox(height: 20),
                        ],
                        TextFieldEx(
                          textInputAction: TextInputAction.done,
                          controller: _textControllerRemark,
                          decoration: InputDecoration(
                            labelText: tcontext.meta.remark,
                            hintText: tcontext.meta.remark,
                            prefixIcon: const Icon(Icons.edit_note_outlined),
                          ),
                        ),
                        const SizedBox(height: 20),
                        FutureBuilder(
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
                      ],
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

  void onTapSave() {
    ServerConfigGroupItem? item = ServerManager.getByGroupId(widget.groupid);
    if (item == null) {
      Navigator.pop(context);
      return;
    }

    String remarkText = _textControllerRemark.text.trim();
    String urlText = _textControllerLink.text.trim();
    // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：读文本框里
    // 的值；Socks 端口、排序只认数字，不合法就当 0（不启用/不改）。
    String convertTargetText = _textControllerConvertTarget.text.trim();
    int preSocksPortValue =
        int.tryParse(_textControllerPreSocksPort.text.trim()) ?? 0;
    if (preSocksPortValue < 0 || preSocksPortValue > 65535) {
      preSocksPortValue = 0;
    }
    int sortValue = int.tryParse(_textControllerSort.text.trim()) ?? _sort;
    if (item.remark == remarkText &&
        item.urlOrPath == urlText &&
        item.site == _website &&
        item.proxyStrategy == _proxyStrategy &&
        item.updateDuration == _updateTimeInterval &&
        item.userAgentAppend == _append &&
        listEquals(item.userAgentCompatibles, _compatible) &&
        item.xhwid == _xhwid &&
        item.proxyFilter.method == _proxyFilter.method &&
        item.proxyFilter.keywordOrRegx == _proxyFilter.keywordOrRegx &&
        item.proxyFilter.matchAttribute == _proxyFilter.matchAttribute &&
        item.keepDiversionRules == _keepDiversionRules &&
        item.reloadAfterProfileUpdate == _reloadAfterProfileUpdate &&
        item.testLatencyAfterProfileUpdate == _testLatencyAfterProfileUpdate &&
        item.testLatencyAutoRemove == _testLatencyAutoRemove &&
        item.decryptPasswordAES == _decryptPasswordAES &&
        item.decryptPasswordAGE == _decryptPasswordAGE &&
        item.preferOutboundDns == _preferOutboundDns &&
        item.convertTarget == convertTargetText &&
        item.prevProfile == _prevProfile &&
        item.nextProfile == _nextProfile &&
        item.preSocksPort == preSocksPortValue &&
        item.enableUpdate == _enableUpdate &&
        item.index == sortValue &&
        item.removeRealityX25519MLKEM768 == _removeRealityX25519MLKEM768) {
      Navigator.pop(context);
      return;
    }
    String? err = checkRemark(item.remark, remarkText);
    if (err != null) {
      DialogUtils.showAlertDialog(context, err);
      return;
    }

    err = checkUrl(item.urlOrPath, urlText);
    if (err != null) {
      DialogUtils.showAlertDialog(context, err);
      return;
    }
    bool dirty = item.remark != remarkText;
    item.site = _website;
    item.proxyStrategy = _proxyStrategy;
    // karing-v2：启用更新关了就不自动更新（updateDuration 置空）；
    // 开着且没设间隔就默认 12 小时。只对订阅分组（有链接的）生效，
    // 本地分组不碰 updateDuration（本来就没有自动更新）。
    if (item.isRemote()) {
      item.updateDuration = _enableUpdate
          ? (_updateTimeInterval ?? const Duration(hours: 12))
          : null;
    }
    item.userAgentAppend = _append;
    item.userAgentCompatibles = _compatible.toList();
    item.xhwid = _xhwid;
    item.proxyFilter = _proxyFilter;
    item.keepDiversionRules = _keepDiversionRules;
    item.reloadAfterProfileUpdate = _reloadAfterProfileUpdate;
    item.testLatencyAfterProfileUpdate = _testLatencyAfterProfileUpdate;
    item.testLatencyAutoRemove = _testLatencyAutoRemove;
    item.decryptPasswordAES = _decryptPasswordAES;
    item.decryptPasswordAGE = _decryptPasswordAGE;
    item.preferOutboundDns = _preferOutboundDns;
    item.removeRealityX25519MLKEM768 = _removeRealityX25519MLKEM768;
    // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）。
    item.convertTarget = convertTargetText;
    item.prevProfile = _prevProfile;
    item.nextProfile = _nextProfile;
    item.preSocksPort = preSocksPortValue;
    item.enableUpdate = _enableUpdate;
    item.index = sortValue;
    ServerManager.modifyRemark(item.groupid, remarkText);
    ServerManager.modifyUrl(item.groupid, urlText);

    if (dirty) {
      ServerManager.setDirty(true);
    }

    Navigator.pop(context, true);
  }

  String? checkRemark(String oldRemark, String remark) {
    final tcontext = Translations.of(context);
    remark = remark.trim();
    if (oldRemark == remark) {
      return null;
    }
    if (remark.isEmpty) {
      return tcontext.meta.remarkCannotEmpty;
    }
    if (remark.length > kRemarkMaxLength) {
      return tcontext.meta.remarkTooLong;
    }
    if (ServerManager.hasGroupByRemark(remark)) {
      return tcontext.meta.remarkExist;
    }
    return null;
  }

  String? checkUrl(String oldUrl, String url) {
    final tcontext = Translations.of(context);
    if (oldUrl == url) {
      return null;
    }
    Uri? uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return tcontext.meta.urlInvalid;
    }
    if (ServerManager.hasGroupByUrlOrPath(url)) {
      return tcontext.meta.profileEditUrlExist;
    }
    return null;
  }

  Future<List<GroupItem>> getGroupOptions() async {
    ServerConfigGroupItem? item = ServerManager.getByGroupId(widget.groupid);
    if (item == null) {
      return [];
    }
    final tcontext = Translations.of(context);
    String userAgent = _append
        ? await HttpUtils.getUserAgent(
            compatible: HttpUtils.getUserAgentsByUaString(_compatible),
          )
        : _compatible.join(";");
    List<Tuple2<String, String>> tupleStrings = [
      Tuple2(
        ProxyStrategy.preferProxy.name,
        tcontext.proxyStrategy.perferProxy,
      ),
      Tuple2(
        ProxyStrategy.preferDirect.name,
        tcontext.proxyStrategy.perferDirect,
      ),
      Tuple2(ProxyStrategy.onlyProxy.name, tcontext.proxyStrategy.onlyProxy),
      Tuple2(ProxyStrategy.onlyDirect.name, tcontext.proxyStrategy.onlyDirect),
    ];
    List<GroupItem> groupOptions = [];
    List<GroupItemOptions> options = [
      if (item.isRemote()) ...[
        GroupItemOptions(
          textFormFieldOptions: GroupItemTextFieldOptions(
            name: tcontext.meta.website,
            text: _website,
            textWidthPercent: 0.6,
            onChanged: (String value) {
              if (Uri.tryParse(value) != null) {
                _website = value;
              }
            },
          ),
        ),
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: tcontext.meta.userAgent,
            text: HttpUtils.getUserAgentsByUaStringShort(_compatible),
            textWidthPercent: 0.5,
            tips: "${tcontext.ispUserAgentTips}\n$userAgent",
            onPush: () async {
              onTapUserAgent();
            },
          ),
        ),
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: "X-HWID",
            switchValue: _xhwid,
            onSwitch: (bool value) async {
              _xhwid = value;
              setState(() {});
            },
          ),
        ),
        GroupItemOptions(
          textFormFieldOptions: GroupItemTextFieldOptions(
            name: tcontext.meta.decryptPasswordAES,
            text: _decryptPasswordAES,
            textWidthPercent: 0.5,
            onChanged: (String value) {
              _decryptPasswordAES = value;
            },
          ),
        ),
        GroupItemOptions(
          textFormFieldOptions: GroupItemTextFieldOptions(
            name: tcontext.meta.decryptPasswordAGE,
            text: _decryptPasswordAGE,
            textWidthPercent: 0.5,
            onChanged: (String value) {
              _decryptPasswordAGE = value;
            },
          ),
        ),
        // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：订阅转换
        // 目标类型（取订阅时拼到链接的 target 参数，空=不转换）。
        GroupItemOptions(
          textFormFieldOptions: GroupItemTextFieldOptions(
            name: "订阅转换目标类型",
            text: _convertTarget,
            textWidthPercent: 0.5,
            onChanged: (String value) {
              _convertTarget = value;
            },
          ),
        ),
        // karing-v2：启用更新开关（关了就不自动更新）。
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: "启用更新",
            switchValue: _enableUpdate,
            onSwitch: (bool value) async {
              _enableUpdate = value;
              setState(() {});
            },
          ),
        ),
      ],
      // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：前置代理 /
      // 落地代理（链式代理：前置节点 → 本分组节点 → 落地节点；点开选
      // 一个节点，留空=不用；选中的节点别名存在分组里）。
      GroupItemOptions(
        pushOptions: GroupItemPushOptions(
          name: "前置代理别名",
          text: _prevProfile.isEmpty ? "请留空" : _prevProfile,
          textWidthPercent: 0.5,
          onPush: () async {
            await onTapSelectChainProfile(true);
          },
        ),
      ),
      GroupItemOptions(
        pushOptions: GroupItemPushOptions(
          name: "落地代理别名",
          text: _nextProfile.isEmpty ? "请留空" : _nextProfile,
          textWidthPercent: 0.5,
          onPush: () async {
            await onTapSelectChainProfile(false);
          },
        ),
      ),
      // karing-v2：自定义 Socks 端口（分组级；选中本组节点时本地
      // Socks 入站用这个端口；留空或 0=用全局端口）。
      GroupItemOptions(
        textFormFieldOptions: GroupItemTextFieldOptions(
          name: "自定义 Socks 端口",
          text: _preSocksPort > 0 ? _preSocksPort.toString() : "",
          textWidthPercent: 0.5,
          onChanged: (String value) {
            _preSocksPort = int.tryParse(value.trim()) ?? 0;
          },
        ),
      ),
      // karing-v2：排序（数字，分组按这个值排；拖动排序也会改它）。
      GroupItemOptions(
        textFormFieldOptions: GroupItemTextFieldOptions(
          name: "排序",
          text: _sort.toString(),
          textWidthPercent: 0.5,
          onChanged: (String value) {
            _sort = int.tryParse(value.trim()) ?? _sort;
          },
        ),
      ),
      GroupItemOptions(
        pushOptions: GroupItemPushOptions(
          name: tcontext.meta.filter,
          onPush: () async {
            onTapFilter();
          },
        ),
      ),

      GroupItemOptions(
        switchOptions: GroupItemSwitchOptions(
          name: tcontext.diversionRulesKeep,
          tips: tcontext.ispDiversionTips,
          switchValue: _keepDiversionRules,
          onSwitch: (bool value) async {
            _keepDiversionRules = value;
            setState(() {});
          },
        ),
      ),
      if (item.isRemote()) ...[
        GroupItemOptions(
          stringPickerOptions: GroupItemStringPickerOptions(
            name: tcontext.downloadProxyStrategy,
            selected: _proxyStrategy.name,
            tupleStrings: tupleStrings,
            onPicker: (String? selected) async {
              if (selected == null || selected == _proxyStrategy.name) {
                return;
              }
              if (selected == ProxyStrategy.preferProxy.name) {
                _proxyStrategy = ProxyStrategy.preferProxy;
              } else if (selected == ProxyStrategy.preferDirect.name) {
                _proxyStrategy = ProxyStrategy.preferDirect;
              } else if (selected == ProxyStrategy.onlyProxy.name) {
                _proxyStrategy = ProxyStrategy.onlyProxy;
              } else if (selected == ProxyStrategy.onlyDirect.name) {
                _proxyStrategy = ProxyStrategy.onlyDirect;
              } else {
                _proxyStrategy = ProxyStrategy.preferProxy;
              }

              setState(() {});
            },
          ),
        ),
        GroupItemOptions(
          timerIntervalPickerOptions: GroupItemTimerIntervalPickerOptions(
            name: tcontext.meta.updateInterval,
            tips: tcontext.meta.updateInterval5mTips,
            duration: _updateTimeInterval,
            showMilliSeconds: false,
            onPicker: (bool canceled, Duration? duration) async {
              if (canceled) {
                return;
              }
              if (duration != null) {
                if (duration.inDays > 365) {
                  duration = const Duration(days: 365);
                }
                if (duration.inMinutes < 5) {
                  duration = const Duration(minutes: 5);
                }
              }

              _updateTimeInterval = duration;
              setState(() {});
            },
          ),
        ),
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.meta.profileEditReloadAfterProfileUpdate,
            switchValue: _reloadAfterProfileUpdate,
            onSwitch: (bool value) async {
              _reloadAfterProfileUpdate = value;
              setState(() {});
            },
          ),
        ),
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.meta.profileEditTestLatencyAfterProfileUpdate,
            tips: tcontext.meta.profileEditTestLatencyAfterProfileUpdateTips,
            switchValue: _testLatencyAfterProfileUpdate,
            onSwitch: (bool value) async {
              _testLatencyAfterProfileUpdate = value;
              setState(() {});
            },
          ),
        ),
      ],
      GroupItemOptions(
        switchOptions: GroupItemSwitchOptions(
          name: tcontext.meta.profileEditTestLatencyAutoRemove,
          tips: tcontext.meta.profileEditTestLatencyAutoRemoveTips,
          switchValue: _testLatencyAutoRemove,
          onSwitch: (bool value) async {
            _testLatencyAutoRemove = value;
            setState(() {});
          },
        ),
      ),
      GroupItemOptions(
        switchOptions: GroupItemSwitchOptions(
          name: tcontext.meta.preferOutboundDNS,
          tips: item.outboundDns.join("\n"),
          switchValue: _preferOutboundDns,
          onSwitch: (bool value) async {
            _preferOutboundDns = value;
            if (item.outboundDns.isNotEmpty) {
              ServerManager.setDirty(true);
            }
            setState(() {});
          },
        ),
      ),
      GroupItemOptions(
        switchOptions: GroupItemSwitchOptions(
          name: "${tcontext.meta.remove} [Reality-X25519MLKEM768]",
          switchValue: _removeRealityX25519MLKEM768,
          tips:
              "If the server requires Xray-core >= v26.9.8, please turn off this switch.",
          onSwitch: (bool value) async {
            _removeRealityX25519MLKEM768 = value;
            ServerManager.setDirty(true);
            setState(() {});
          },
        ),
      ),
    ];
    groupOptions.add(GroupItem(options: options));
    return groupOptions;
  }

  void onTapUserAgent() async {
    final result = await GroupHelper.showUserAgent(
      context,
      HttpUtils.getUserAgentsByUa(_compatible, false),
      _append,
    );
    _compatible = result.item1;
    _append = result.item2;
    setState(() {});
  }

  void onTapFilter() async {
    _proxyFilter = await GroupHelper.showProxyFilter(context, _proxyFilter);
    setState(() {});
  }

  // karing-v2：v2rayN 订阅分组设置（aa 2026-12-07）：选前置/落地代
  // 理节点。点开节点选择页，选一个节点就把它的别名（tag）存下来；
  // 选“无”或返回就清空。别名存在分组的 prevProfile/nextProfile
  // 里，生成配置时按别名找节点组链。
  Future<void> onTapSelectChainProfile(bool isPrev) async {
    ProxyConfig? result = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: ServerSelectScreen.routeSettings(),
        builder: (context) => ServerSelectScreen(
          singleSelect: ServerSelectScreenSingleSelectedOption(
            selectedServer: ProxyConfig(),
            showNone: true,
            showAutoSelect: false,
            showUrltestGroup: false,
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
    // 选“无”会返回一个空节点（groupid 为空），当成清空。
    final tag = result.groupid.isEmpty ? "" : result.tag;
    if (isPrev) {
      _prevProfile = tag;
    } else {
      _nextProfile = tag;
    }
    setState(() {});
  }
}
