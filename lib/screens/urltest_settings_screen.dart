import 'package:flutter/material.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/clash_api.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/theme_define.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/square_switch.dart';

class UrlTestSettingsScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "UrlTestSettingsScreen");
  }

  const UrlTestSettingsScreen({super.key});

  @override
  State<UrlTestSettingsScreen> createState() => _UrlTestSettingsScreenState();
}

class _UrlTestSettingsScreenState
    extends LasyRenderingState<UrlTestSettingsScreen> {
  List _searchedData = [];
  bool _autoPicking = false;

  // Probe every candidate address through the current node and keep
  // the fastest as the latency-test address (aa 2026-12-14).
  Future<void> _autoPickFastest() async {
    final current = ServerManager.getMostRecent();
    if (current == null) {
      await DialogUtils.showAlertDialog(context, "还没有用过的节点，先双击一个节点连接后再自动选择");
      return;
    }
    setState(() => _autoPicking = true);
    final settings = SettingManager.getConfig();
    String? bestUrl;
    int? bestDelay;
    // Probe all addresses in parallel so picking takes about as long
    // as the slowest single probe, not the sum of all of them.
    final urls = _searchedData.cast<String>();
    final results = await Future.wait(urls.map(
      (url) => ClashApi.getDelay(
        settings.proxy.controlPort,
        current.tag,
        5,
        url: url,
      ),
    ));
    for (var i = 0; i < urls.length; i++) {
      final delay = int.tryParse(results[i].data ?? "");
      if (delay != null && delay > 0 && (bestDelay == null || delay < bestDelay)) {
        bestDelay = delay;
        bestUrl = urls[i];
      }
    }
    if (!mounted) return;
    setState(() => _autoPicking = false);
    if (bestUrl == null) {
      await DialogUtils.showAlertDialog(
          context, "全部地址都测不通，先确认节点已连接（盾牌变绿）再试");
      return;
    }
    settings.urlTest = bestUrl;
    SettingManager.setDirty(true);
    SettingManager.save();
    setState(() {});
    await DialogUtils.showAlertDialog(
        context, "已切换到最快地址：\n$bestUrl\n当前节点测得 $bestDelay ms");
  }

  @override
  void initState() {
    _buildData();
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
    SettingManager.save();
  }

  void _buildData() {
    List<String> list = [];
    for (var item in SettingManager.getConfig().urlTestList) {
      if (!SettingConfig.kUrlTestList.contains(item)) {
        list.add(item);
      }
    }

    list.addAll(SettingConfig.kUrlTestList);
    _searchedData = list;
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
                      child: Text(
                        tcontext.meta.url,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: ThemeConfig.kFontWeightTitle,
                          fontSize: ThemeConfig.kFontSizeTitle,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () async {
                        onTapAdd();
                      },
                      child: const SizedBox(
                        width: 50,
                        height: 30,
                        child: Icon(Icons.add_outlined, size: 26),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text("自动选择测延迟地址",
                          style: TextStyle(fontSize: 15)),
                    ),
                    SquareSwitch(
                      value: SettingManager.getConfig().urlTestAutoPick,
                      onChanged: (value) async {
                        SettingManager.getConfig().urlTestAutoPick = value;
                        SettingManager.setDirty(true);
                        SettingManager.save();
                        setState(() {});
                        if (value) {
                          await _autoPickFastest();
                        }
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _autoPicking ? null : _autoPickFastest,
                    icon: _autoPicking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome, size: 18),
                    label: Text(_autoPicking
                        ? "正在逐个测速…"
                        : "自动选择最快测延迟地址（用当前节点逐个测）"),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Expanded(child: _loadListView()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loadListView() {
    Size windowSize = MediaQuery.of(context).size;
    return Scrollbar(
      thumbVisibility: true,
      child: ListView.separated(
        itemCount: _searchedData.length,
        itemBuilder: (BuildContext context, int index) {
          var current = _searchedData[index];
          return createWidget(current, windowSize);
        },
        separatorBuilder: (BuildContext context, int index) {
          return const Divider(height: 1, thickness: 0.3);
        },
      ),
    );
  }

  Widget createWidget(dynamic current, Size windowSize) {
    const double rightWidth = 30.0;
    double centerWidth = windowSize.width - rightWidth - 20;
    var settingConfig = SettingManager.getConfig();
    return Material(
      color: settingConfig.urlTest == current
          ? ThemeDefine.kColorBlueWithAlpha
          : null,
      borderRadius: ThemeDefine.kBorderRadius,
      child: InkWell(
        onTap: () {
          SettingManager.getConfig().urlTest = current;
          SettingManager.setDirty(true);
          Navigator.pop(context);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          width: double.infinity,
          height: ThemeConfig.kListItemHeight2,
          child: Row(
            children: [
              Row(
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: centerWidth,
                            child: Text(
                              current,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: ThemeConfig.kFontSizeGroupItem,
                              ),
                            ),
                          ),
                          if (!SettingConfig.kUrlTestList.contains(
                            current,
                          )) ...[
                            SizedBox(
                              width: rightWidth,
                              height: ThemeConfig.kListItemHeight2 - 2,
                              child: InkWell(
                                onTap: () async {
                                  onTapDelete(current);
                                },
                                child: const Icon(
                                  Icons.remove_circle_outlined,
                                  size: 26,
                                  color: Colors.red,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void onTapAdd() async {
    final tcontext = Translations.of(context);
    String? text = await DialogUtils.showTextInputDialog(
      context,
      tcontext.meta.url,
      "",
      null,
      null,
      null,
      (text) {
        text = text.trim();
        Uri? uri = Uri.tryParse(text);
        if (uri == null || (uri.scheme != "https" && uri.scheme != "http")) {
          DialogUtils.showAlertDialog(context, tcontext.meta.urlInvalid);
          return false;
        }

        return true;
      },
    );
    if (text != null &&
        !SettingConfig.kUrlTestList.contains(text) &&
        !SettingManager.getConfig().urlTestList.contains(text)) {
      SettingManager.getConfig().urlTestList.add(text);
      SettingManager.save();
      _buildData();
      setState(() {});
    }
  }

  void onTapDelete(String url) {
    SettingManager.getConfig().urlTestList.remove(url);
    SettingManager.save();
    _buildData();
    setState(() {});
  }
}
