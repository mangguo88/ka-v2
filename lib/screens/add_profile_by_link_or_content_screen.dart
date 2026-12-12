// ignore_for_file: use_build_context_synchronously, empty_catches

import 'dart:async';

import 'package:after_layout/after_layout.dart';
import 'package:flutter/material.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/auto_conf_utils.dart';
import 'package:kav2/app/utils/http_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/system_scheme_utils.dart';
import 'package:kav2/app/utils/uri_utils.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/file_view_screen.dart';
import 'package:kav2/screens/group_helper.dart';
import 'package:kav2/screens/group_item_creator.dart';
import 'package:kav2/screens/group_item_options.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/text_field.dart';
import 'package:tuple/tuple.dart';

class AddProfileByLinkOrContentScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "AddProfileByLinkOrContentScreen");
  }

  static int pushed = 0;
  final String urlOrContent;
  final String? name;
  final String? ispId;
  final String? ispUser;
  final bool? autoAdd;
  final bool? xhwid;
  final List<String> outboundDns;
  // karing-v2：编辑分组时传本分组的 groupid（aa 2026-12-08：分组右
  // 键“编辑”进这页改链接/备注）。非空时保存走更新本分组，不新建
  // 分组；查重跳过本分组自己的链接和备注。
  final String? editGroupId;

  const AddProfileByLinkOrContentScreen({
    super.key,
    required this.urlOrContent,
    this.name,
    this.ispId,
    this.ispUser,
    this.autoAdd,
    this.xhwid,
    this.outboundDns = const [],
    this.editGroupId,
  });

  @override
  State<AddProfileByLinkOrContentScreen> createState() =>
      _AddProfileByLinkOrContentScreenState();
}

class _AddProfileByLinkOrContentScreenState
    extends LasyRenderingState<AddProfileByLinkOrContentScreen>
    with AfterLayoutMixin {
  final _textControllerLink = TextEditingController();
  final _textControllerRemark = TextEditingController();
  bool _loading = false;
  bool _keepDiversionRules = false;
  bool _append = true;
  List<String> _compatible = [];
  bool _xhwid = false;
  bool _preferOutboundDns = true;
  bool _removeRealityX25519MLKEM768 = true;
  List<String> outboundDns = [];
  String _website = "";
  String _decryptPasswordAES = "";
  String _decryptPasswordAGE = "";
  final RemoteContent _remoteContent = RemoteContent();
  ProxyFilter _proxyFilter = ProxyFilter();
  ProxyStrategy _downloadMode = ProxyStrategy.preferProxy;
  Duration? _updateTimeInterval = const Duration(hours: 12);
  bool _reloadAfterProfileUpdate = false;
  bool _testLatencyAfterProfileUpdate = false;
  bool _testLatencyAutoRemove = false;
  @override
  void initState() {
    ++AddProfileByLinkOrContentScreen.pushed;
    _compatible = HttpUtils.getUserAgents();
    _xhwid = widget.xhwid == true;
    String name = widget.name != null ? widget.name!.trim() : "";
    String urlOrContent = widget.urlOrContent.trim();
    _textControllerLink.text = urlOrContent;
    if (name.isNotEmpty) {
      _textControllerRemark.text = name;
    } else if (urlOrContent.isNotEmpty) {
      updateDnsByText();
      updateRemarkByText();
    }

    for (var dns in widget.outboundDns) {
      Uri? dnsUri = UriUtils.parseUrlFixIPV6(dns);
      if (dnsUri == null) {
        continue;
      }
      if (!SettingConfigItemDNS.isDNSValidScheme(dnsUri.scheme)) {
        continue;
      }
      if (dnsUri.host.isEmpty) {
        continue;
      }
      outboundDns.add(dns);
    }
    if (outboundDns.isNotEmpty) {
      _preferOutboundDns = true;
    }

    super.initState();
  }

  @override
  FutureOr<void> afterFirstLayout(BuildContext context) async {
    if (widget.autoAdd == true) {
      onAdd(context);
    }
  }

  @override
  void dispose() {
    --AddProfileByLinkOrContentScreen.pushed;
    _textControllerLink.dispose();
    _textControllerRemark.dispose();
    super.dispose();
  }

  void updateDnsByText() async {
    if (!mounted) {
      return;
    }
    final text = _textControllerLink.text.trim();
    if (text.isEmpty) {
      return;
    }
    Uri? uri = Uri.tryParse(text);
    if (uri != null &&
        (uri.isScheme(SystemSchemeUtils.getKav2Scheme()) ||
            uri.isScheme(SystemSchemeUtils.getClashScheme()) ||
            uri.isScheme(SystemSchemeUtils.getSingboxScheme()) ||
            uri.isScheme("https"))) {
      if (outboundDns.isEmpty) {
        final dns = uri.queryParameters["outbound-dns"];
        if (dns != null && dns.isNotEmpty) {
          outboundDns = dns.split(",");
        }
      }
    }
    if (outboundDns.isNotEmpty) {
      _preferOutboundDns = true;
    }
  }

  void updateRemarkByText() async {
    if (!mounted) {
      return;
    }
    if (_textControllerRemark.text.trim().isNotEmpty) {
      return;
    }
    ReturnResult<String> result = ProxyConfUtils.getUrlFromQRContent(
      _textControllerLink.text.trim(),
    );
    if (result.data == null) {
      return;
    }
    Uri? url = Uri.tryParse(result.data!);
    if (url == null || (!url.isScheme("http") && !url.isScheme("https"))) {
      return;
    }

    String? remarks;
    do {
      if (url.fragment.isNotEmpty) {
        remarks = url.fragment;
        break;
      }
      remarks = url.queryParameters['remarks'];
      if (remarks != null && remarks.isNotEmpty) {
        break;
      }
      remarks = url.queryParameters['name'];
      if (remarks != null && remarks.isNotEmpty) {
        break;
      }
    } while (false);

    if (remarks == null || remarks.isEmpty) {
      final titleResult = await HttpUtils.httpGetTitle(
        result.data!,
        _compatible.join(";"),
      );
      if (titleResult.data != null && titleResult.data!.length < 32) {
        remarks = titleResult.data!;
      }
    }

    if (remarks == null || remarks.isEmpty) {
      remarks = url.host;
    }

    try {
      remarks = Uri.decodeComponent(remarks);
    } catch (err) {}

    if (!mounted) {
      return;
    }
    if (_textControllerRemark.text.trim().isEmpty) {
      _textControllerRemark.value = _textControllerRemark.value.copyWith(
        text: remarks,
      );
    }
  }

  static ReturnResultError? validAddSubscription(
    BuildContext context,
    String remark,
    String url, {
    String? editGroupId,
  }) {
    final tcontext = Translations.of(context);
    if (url.isEmpty) {
      return ReturnResultError(tcontext.meta.profileUrlOrContentCannotEmpty);
    }
    /*const kUrlMaxLen = 8182;
    if ((url.startsWith("https://") || url.startsWith("http://")) &&
        url.length > kUrlMaxLen) {
      return ReturnResultError(
          tcontext.meta.urlTooLong);
    }*/
    // karing-v2：编辑分组时，同名/同链接的查重跳过本分组自己的值
    // （aa 2026-12-08：分组右键“编辑”进这页改链接/备注；不改链
    // 接时提交不能报“已存在”）。换成别的分组已有的链接/备注仍报错。
    final editGroup = editGroupId != null
        ? ServerManager.getByGroupId(editGroupId)
        : null;
    if (ServerManager.hasGroupByUrlOrPath(url) &&
        editGroup?.urlOrPath != url) {
      return ReturnResultError(tcontext.meta.profileExists);
    }
    if (remark.isEmpty) {
      return ReturnResultError(tcontext.meta.remarkCannotEmpty);
    }
    if (remark.length > kRemarkMaxLength) {
      return ReturnResultError(tcontext.meta.remarkTooLong);
    }
    if (ServerManager.hasGroupByRemark(remark) &&
        editGroup?.remark != remark) {
      return ReturnResultError(tcontext.meta.remarkExist);
    }

    return null;
  }

  Future<void> onAdd(BuildContext context) async {
    final tcontext = Translations.of(context);

    String remark = _textControllerRemark.text.trim();
    String url = _textControllerLink.text.trim();
    // karing-v2：新建分组不填订阅链接也能建（aa 2026-12-08：点新建
    // 分组直接进这页，有链接就添加订阅，没链接也照样建一个本地空
    // 分组）。链接为空时不走订阅流程，直接建本地分组。
    if (url.isEmpty) {
      if (remark.isEmpty) {
        DialogUtils.showAlertDialog(context, tcontext.meta.remarkCannotEmpty);
        return;
      }
      if (remark.length > kRemarkMaxLength) {
        DialogUtils.showAlertDialog(context, tcontext.meta.remarkTooLong);
        return;
      }
      // karing-v2：编辑分组且链接留空时，只改本分组的备注（aa
      // 2026-12-08：分组右键“编辑”进这页；不新建分组，备注重名只
      // 查重别的分组，没改备注直接返回）。
      final editGroupId = widget.editGroupId;
      if (editGroupId != null && editGroupId.isNotEmpty) {
        final editGroup = ServerManager.getByGroupId(editGroupId);
        if (editGroup == null) {
          return;
        }
        if (remark != editGroup.remark &&
            ServerManager.hasGroupByRemark(remark)) {
          DialogUtils.showAlertDialog(context, tcontext.meta.remarkExist);
          return;
        }
        editGroup.remark = remark;
        ServerManager.setDirty(true);
        await ServerManager.saveServerConfig();
        if (!mounted) {
          return;
        }
        Navigator.pop(context, true);
        return;
      }
      if (ServerManager.hasGroupByRemark(remark)) {
        DialogUtils.showAlertDialog(context, tcontext.meta.remarkExist);
        return;
      }
      final ok = ServerManager.addLocalCustomConfig(remark);
      if (!ok) {
        DialogUtils.showAlertDialog(context, tcontext.meta.remarkExist);
        return;
      }
      ServerManager.setDirty(true);
      await ServerManager.saveServerConfig();
      if (!mounted) {
        return;
      }
      // karing-v2：创建分组成功后直接返回，不再弹“添加成功/确定”
      // 对话框（aa 2026-12-08：回车或点勾就直接创建成功，不再
      // 弹出确定按钮）。失败时（备注为空/过长/重名）仍弹提示。
      Navigator.pop(context, true);
      return;
    }
    ReturnResultError? error = validAddSubscription(
      context,
      remark,
      url,
      editGroupId: widget.editGroupId,
    );
    if (error != null) {
      DialogUtils.showAlertDialog(context, error.message);
      return;
    }
    _loading = true;
    setState(() {});

    final result = await ServerManager.addRemoteConfig(
      // karing-v2：编辑分组时传本分组 groupid，loadFrom 走更新本分
      // 组（aa 2026-12-08：分组右键“编辑”）；新建时传空串建新分组。
      widget.editGroupId ?? "",
      remark,
      url,
      SubscriptionLinkType.unknown,
      _append,
      _compatible,
      _xhwid,
      _proxyFilter,
      [],
      _keepDiversionRules,
      false,
      _reloadAfterProfileUpdate,
      _testLatencyAfterProfileUpdate,
      _testLatencyAutoRemove,
      _downloadMode,
      _remoteContent,
      _updateTimeInterval,
      website: _website,
      ispId: widget.ispId,
      ispUser: widget.ispUser,
      decryptPasswordAES: _decryptPasswordAES,
      decryptPasswordAGE: _decryptPasswordAGE,
      outboundDns: outboundDns,
      preferOutboundDns: _preferOutboundDns,
      removeRealityX25519MLKEM768: _removeRealityX25519MLKEM768,
    );
    if (!mounted) {
      return;
    }
    _loading = false;
    setState(() {});
    if (result.error == null) {
      ServerManager.setDirty(true);
      await DialogUtils.showAlertDialog(context, tcontext.meta.addSuccess);
      if (!mounted) {
        return;
      }
      Navigator.pop(context, true);
      return;
    }
    if (!mounted) {
      return;
    }
    String err = result.error!.message;
    if (result.error!.message.contains("download profile failed:")) {
      if (result.error!.message.contains("401") ||
          result.error!.message.contains("403")) {
        err = tcontext.meta.profileAddFailedThenDownloadAndImport(
          p: result.error!.message,
        );
      } else if (result.error!.message.contains("HandshakeException:")) {
        err = tcontext.meta.profileAddFailedHandshakeException(
          p: result.error!.message,
        );
      }
    } else {
      if (result.error!.message.contains("FormatException:")) {
        err = tcontext.meta.profileAddFailedFormatException(
          p: result.error!.message,
        );
      } /*else if (result.error!.message.contains("Unexpected character")) {}*/ //clash
    }

    DialogUtils.showAlertDialog(
      context,
      err,
      showCopy: true,
      showFAQ: true,
      withVersion: true,
    );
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
                    width:
                        windowSize.width -
                        (!_loading && _remoteContent.text.isNotEmpty
                            ? 50 * 3
                            : 50 * 2),
                    child: Text(
                      tcontext.meta.profileAddUrlOrContent,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: ThemeConfig.kFontWeightTitle,
                        fontSize: ThemeConfig.kFontSizeTitle,
                      ),
                    ),
                  ),
                  if (!_loading && _remoteContent.text.isNotEmpty) ...[
                    InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            settings: FileViewScreen.routeSettings(),
                            builder: (context) => FileViewScreen(
                              title: tcontext.meta.profile,
                              content: _remoteContent.text,
                            ),
                          ),
                        );
                      },
                      child: const SizedBox(
                        width: 50,
                        height: 30,
                        child: Icon(Icons.file_present, size: 26),
                      ),
                    ),
                  ],
                  _loading
                      ? const Row(
                          children: [
                            SizedBox(width: 12),
                            SizedBox(
                              width: 26,
                              height: 26,
                              child: RepaintBoundary(
                                child: CircularProgressIndicator(),
                              ),
                            ),
                            SizedBox(width: 12),
                          ],
                        )
                      : InkWell(
                          onTap: () async {
                            await onAdd(context);
                          },
                          child: Tooltip(
                            message: tcontext.meta.save,
                            child: const SizedBox(
                              width: 50,
                              height: 30,
                              child: Icon(Icons.done, size: 26),
                            ),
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
                        TextFieldEx(
                          textInputAction: TextInputAction.next,
                          maxLines: 5,
                          controller: _textControllerLink,
                          decoration: InputDecoration(
                            labelText: tcontext.meta.profileUrlOrContent,
                            hintText: tcontext.meta.profileUrlOrContentHit,
                          ),
                          onChanged: (text) {
                            updateDnsByText();
                            updateRemarkByText();
                            setState(() {});
                          },
                          onSubmitted: (String? text) {
                            FocusScope.of(context).nextFocus();
                          },
                        ),
                        const SizedBox(height: 20),
                        TextFieldEx(
                          textInputAction: TextInputAction.done,
                          controller: _textControllerRemark,
                          decoration: InputDecoration(
                            labelText: tcontext.meta.remark,
                            hintText: tcontext.meta.required,
                            prefixIcon: const Icon(Icons.edit_note_outlined),
                          ),
                          // karing-v2：第 85 点（aa 2026-12-12）：创建分组
                          // 输入名称后按回车直接创建成功，不用再点上面
                          // 的勾。回车等同于点勾（调同一个 onAdd，校验
                          // 与报错一致）；加载中不响应，跟勾被转圈替换
                          // 时点不了保持一致。
                          onSubmitted: (String? text) {
                            if (!_loading) {
                              onAdd(context);
                            }
                          },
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

  Future<List<GroupItem>> getGroupOptions() async {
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
          onPush: _loading
              ? null
              : () async {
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
      GroupItemOptions(
        pushOptions: GroupItemPushOptions(
          name: tcontext.meta.filter,
          onPush: _loading
              ? null
              : () async {
                  onTapFilter();
                },
        ),
      ),
      GroupItemOptions(
        switchOptions: GroupItemSwitchOptions(
          name: tcontext.diversionRulesKeep,
          tips: tcontext.ispDiversionTips,
          switchValue: _keepDiversionRules,
          onSwitch: _loading
              ? null
              : (bool value) async {
                  _keepDiversionRules = value;
                  setState(() {});
                },
        ),
      ),
      GroupItemOptions(
        stringPickerOptions: GroupItemStringPickerOptions(
          name: tcontext.downloadProxyStrategy,
          selected: _downloadMode.name,
          tupleStrings: tupleStrings,
          onPicker: _loading
              ? null
              : (String? selected) async {
                  if (selected == null || selected == _downloadMode.name) {
                    return;
                  }
                  if (selected == ProxyStrategy.preferProxy.name) {
                    _downloadMode = ProxyStrategy.preferProxy;
                  } else if (selected == ProxyStrategy.preferDirect.name) {
                    _downloadMode = ProxyStrategy.preferDirect;
                  } else if (selected == ProxyStrategy.onlyProxy.name) {
                    _downloadMode = ProxyStrategy.onlyProxy;
                  } else if (selected == ProxyStrategy.onlyDirect.name) {
                    _downloadMode = ProxyStrategy.onlyDirect;
                  } else {
                    _downloadMode = ProxyStrategy.preferProxy;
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
          showSeconds: false,
          showMilliSeconds: false,
          onPicker: _loading
              ? null
              : (bool canceled, Duration? duration) async {
                  if (canceled) {
                    return;
                  }
                  if (duration != null && duration.inMinutes < 5) {
                    duration = const Duration(minutes: 5);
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
      GroupItemOptions(
        switchOptions: GroupItemSwitchOptions(
          name: tcontext.meta.profileEditTestLatencyAutoRemove,
          tips: tcontext.meta.profileEditTestLatencyAutoRemoveTips,
          switchValue: _testLatencyAutoRemove,
          onSwitch: _loading
              ? null
              : (bool value) async {
                  _testLatencyAutoRemove = value;
                  setState(() {});
                },
        ),
      ),
      GroupItemOptions(
        switchOptions: GroupItemSwitchOptions(
          name: tcontext.meta.preferOutboundDNS,
          tips: outboundDns.join("\n"),
          switchValue: _preferOutboundDns,
          onSwitch: (bool value) async {
            _preferOutboundDns = value;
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
}
