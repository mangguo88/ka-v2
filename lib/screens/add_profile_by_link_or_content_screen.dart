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
import 'package:kav2/screens/theme_define.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/text_field.dart';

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
  // karing-v2：创建分组/订阅面板改版（aa 2026-12-20 批准效果图）：
  // 上面保留配置链接/内容一栏，下面 v2rayN 式左名右值。
  final _textControllerRegex = TextEditingController();
  final _textControllerSort = TextEditingController(text: "0");
  final _textControllerInterval = TextEditingController(text: "0");
  final _textControllerPrev = TextEditingController();
  final _textControllerNext = TextEditingController();
  final _textControllerPreSocksPort = TextEditingController();
  bool _enableUpdate = true;
  String _initialSortText = "0";
  String _convertTarget = "";
  bool _loading = false;
  final bool _keepDiversionRules = false;
  final bool _append = true;
  List<String> _compatible = [];
  bool _xhwid = false;
  bool _preferOutboundDns = true;
  final bool _removeRealityX25519MLKEM768 = true;
  List<String> outboundDns = [];
  final String _website = "";
  final String _decryptPasswordAES = "";
  final String _decryptPasswordAGE = "";
  final RemoteContent _remoteContent = RemoteContent();
  final ProxyFilter _proxyFilter = ProxyFilter();
  final ProxyStrategy _downloadMode = ProxyStrategy.preferProxy;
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

    final editGroupId = widget.editGroupId;
    if (editGroupId != null && editGroupId.isNotEmpty) {
      final item = ServerManager.getByGroupId(editGroupId);
      if (item != null) {
        _enableUpdate = item.enableUpdate;
        _convertTarget = item.convertTarget;
        _reloadAfterProfileUpdate = item.reloadAfterProfileUpdate;
        _testLatencyAfterProfileUpdate = item.testLatencyAfterProfileUpdate;
        _testLatencyAutoRemove = item.testLatencyAutoRemove;
        _textControllerRegex.text = item.proxyFilter.keywordOrRegx;
        _textControllerSort.text = item.index.toString();
        _initialSortText = _textControllerSort.text;
        _textControllerInterval.text =
            (item.updateDuration?.inMinutes ?? 0).toString();
        _textControllerPrev.text = item.prevProfile;
        _textControllerNext.text = item.nextProfile;
        _textControllerPreSocksPort.text =
            item.preSocksPort > 0 ? item.preSocksPort.toString() : "";
      }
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
    _textControllerRegex.dispose();
    _textControllerSort.dispose();
    _textControllerInterval.dispose();
    _textControllerPrev.dispose();
    _textControllerNext.dispose();
    _textControllerPreSocksPort.dispose();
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

  // 面板里的排序/前置/落地等字段落到刚建好（或编辑的）分组上。
  Future<void> _applyPanelFields(String remark) async {
    ServerConfigGroupItem? item;
    final editGroupId = widget.editGroupId;
    if (editGroupId != null && editGroupId.isNotEmpty) {
      item = ServerManager.getByGroupId(editGroupId);
    }
    item ??= ServerManager.getConfig()
        .items
        .where((e) => e.remark == remark)
        .firstOrNull;
    if (item == null) {
      return;
    }
    // 排序没改过就不动（新分组保留自动序号，不被默认 0 覆盖）。
    if (_textControllerSort.text.trim() != _initialSortText) {
      final sort = int.tryParse(_textControllerSort.text.trim());
      if (sort != null) {
        item.index = sort;
      }
    }
    item.updateDuration = _enableUpdate ? _updateTimeInterval : null;
    item.prevProfile = _textControllerPrev.text.trim();
    item.nextProfile = _textControllerNext.text.trim();
    item.preSocksPort = _preSocksPortValue();
    item.convertTarget = _convertTarget;
    item.enableUpdate = _enableUpdate;
    item.reloadAfterProfileUpdate = _reloadAfterProfileUpdate;
    item.testLatencyAfterProfileUpdate = _testLatencyAfterProfileUpdate;
    item.testLatencyAutoRemove = _testLatencyAutoRemove;
    ServerManager.setDirty(true);
    await ServerManager.saveServerConfig();
  }

  int _preSocksPortValue() {
    final value = int.tryParse(_textControllerPreSocksPort.text.trim()) ?? 0;
    return value > 0 && value <= 65535 ? value : 0;
  }

  Future<void> onAdd(BuildContext context) async {
    final tcontext = Translations.of(context);

    String remark = _textControllerRemark.text.trim();
    final preSocksPortText = _textControllerPreSocksPort.text.trim();
    if (preSocksPortText.isNotEmpty &&
        (int.tryParse(preSocksPortText) == null ||
            int.parse(preSocksPortText) < 0 ||
            int.parse(preSocksPortText) > 65535)) {
      DialogUtils.showAlertDialog(context, "自定义配置的Socks端口须为 0-65535，留空或 0 表示不设置");
      return;
    }
    String url = _textControllerLink.text.trim();
    final regex = _textControllerRegex.text.trim();
    _proxyFilter.keywordOrRegx = regex;
    _proxyFilter.method =
        regex.isEmpty ? ProxyFilterMethod.all : ProxyFilterMethod.include;
    final intervalMinutes =
        int.tryParse(_textControllerInterval.text.trim()) ?? 0;
    _updateTimeInterval = !_enableUpdate
        ? null
        : intervalMinutes > 0
            ? Duration(minutes: intervalMinutes < 5 ? 5 : intervalMinutes)
            : const Duration(hours: 12);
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
        await _applyPanelFields(remark);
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
      await _applyPanelFields(remark);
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
      convertTarget: _convertTarget,
      prevProfile: _textControllerPrev.text.trim(),
      nextProfile: _textControllerNext.text.trim(),
      preSocksPort: _preSocksPortValue(),
      enableUpdate: _enableUpdate,
    );
    if (!mounted) {
      return;
    }
    _loading = false;
    setState(() {});
    if (result.error == null) {
      await _applyPanelFields(remark);
      if (!mounted) {
        return;
      }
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
    final accent = ThemeDefine.accentColor(context);
    final border = Theme.of(context).dividerColor;
    return Scaffold(
      appBar: PreferredSize(preferredSize: Size.zero, child: AppBar()),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
          child: Column(
            children: [
              Row(
                children: [
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: const SizedBox(
                      width: 36,
                      height: 30,
                      child: Icon(Icons.arrow_back_ios_outlined, size: 24),
                    ),
                  ),
                  Text(
                    "创建分组/订阅",
                    style: const TextStyle(
                      fontWeight: ThemeConfig.kFontWeightTitle,
                      fontSize: ThemeConfig.kFontSizeTitle,
                    ),
                  ),
                  const Spacer(),
                  if (!_loading && _remoteContent.text.isNotEmpty)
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
                        width: 36,
                        height: 30,
                        child: Icon(Icons.file_present, size: 24),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        "配置链接 / 内容",
                        style: TextStyle(color: accent, fontSize: 14),
                      ),
                      const SizedBox(height: 6),
                      TextFieldEx(
                        textInputAction: TextInputAction.next,
                        maxLines: 4,
                        controller: _textControllerLink,
                        decoration: const InputDecoration(
                          hintText:
                              "可填配置链接、节点内容，或留空（支持 Clash、V2ray、Stash、Karing、Sing-box、Shadowsocks、Sub、Github 配置链接）",
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (text) {
                          updateDnsByText();
                          updateRemarkByText();
                        },
                      ),
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: border),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          children: [
                            _row("别名", _field(_textControllerRemark,
                                hint: "给这个分组起个名字",
                                onSubmitted: () {
                              if (!_loading) onAdd(context);
                            })),
                            _row(
                              "启用更新",
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final updateSwitch = Switch(
                                    value: _enableUpdate,
                                    activeThumbColor: accent,
                                    onChanged: _loading
                                        ? null
                                        : (v) =>
                                            setState(() => _enableUpdate = v),
                                  );
                                  final intervalField = _field(
                                      _textControllerInterval,
                                      keyboard: TextInputType.number);
                                  if (constraints.maxWidth < 320) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        updateSwitch,
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            const Text("自动更新间隔 (分钟)",
                                                softWrap: false),
                                            const SizedBox(width: 10),
                                            Expanded(child: intervalField),
                                          ],
                                        ),
                                      ],
                                    );
                                  }
                                  return Row(
                                    children: [
                                      updateSwitch,
                                      const Text("自动更新间隔 (分钟)",
                                          softWrap: false),
                                      const SizedBox(width: 10),
                                      SizedBox(
                                        width: 110,
                                        child: intervalField,
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                            _switchRow(
                                tcontext
                                    .meta.profileEditReloadAfterProfileUpdate,
                                _reloadAfterProfileUpdate,
                                (v) => _reloadAfterProfileUpdate = v,
                                accent),
                            _switchRow(
                                "ⓘ ${tcontext.meta.profileEditTestLatencyAfterProfileUpdate}",
                                _testLatencyAfterProfileUpdate,
                                (v) => _testLatencyAfterProfileUpdate = v,
                                accent),
                            _switchRow(
                                "ⓘ ${tcontext.meta.profileEditTestLatencyAutoRemove}",
                                _testLatencyAutoRemove,
                                (v) => _testLatencyAutoRemove = v,
                                accent),
                            _row(
                                "别名正则过滤",
                                _field(_textControllerRegex,
                                    hint: "普通分组此处请留空")),
                            _row(
                              "订阅转换目标类型",
                              DropdownButtonFormField<String>(
                                initialValue: _convertTarget,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                      value: "",
                                      child: Text("不需要转换时请留空")),
                                  DropdownMenuItem(
                                      value: "clash", child: Text("clash")),
                                  DropdownMenuItem(
                                      value: "singbox",
                                      child: Text("singbox")),
                                  DropdownMenuItem(
                                      value: "v2ray", child: Text("v2ray")),
                                  DropdownMenuItem(
                                      value: "mixed", child: Text("mixed")),
                                ],
                                onChanged: _loading
                                    ? null
                                    : (v) => setState(
                                        () => _convertTarget = v ?? ""),
                              ),
                            ),
                            _row(
                              "排序",
                              Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: 160,
                                  child: _field(_textControllerSort,
                                      keyboard: TextInputType.number),
                                ),
                              ),
                            ),
                            _row(
                                "前置代理别名",
                                _field(_textControllerPrev,
                                    hint: "请确保别名存在并唯一")),
                            _row(
                                "落地代理别名",
                                _field(_textControllerNext,
                                    hint: "请确保别名存在并唯一")),
                            _row(
                                "自定义配置的Socks端口",
                                _field(_textControllerPreSocksPort,
                                    hint:
                                        "* 自定义配置的Socks端口值，可不设置；当设置此值后，将使用Xray",
                                    keyboard: TextInputType.number),
                                last: true),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: accent),
                              onPressed:
                                  _loading ? null : () => onAdd(context),
                              child: _loading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Text("确定"),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: accent),
                              onPressed: _loading
                                  ? null
                                  : () => Navigator.pop(context),
                                child: const Text("取消"),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        "创建新分组时：上方配置链接留空即可，其余左名右值不变",
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String name, Widget value, {bool last = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(
        children: [
          SizedBox(
              width: MediaQuery.of(context).size.width < 600 ? 128 : 190,
              child: Text(name)),
          Expanded(child: value),
        ],
      ),
    );
  }

  Widget _switchRow(
      String name, bool value, ValueChanged<bool> onChanged, Color accent) {
    return _row(
      name,
      Align(
        alignment: Alignment.centerLeft,
        child: Switch(
          value: value,
          activeThumbColor: accent,
          onChanged: _loading
              ? null
              : (v) => setState(() => onChanged(v)),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller, {
    String? hint,
    TextInputType? keyboard,
    VoidCallback? onSubmitted,
  }) {
    return TextFieldEx(
      controller: controller,
      keyboardType: keyboard,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onSubmitted: (_) => onSubmitted?.call(),
    );
  }
}
