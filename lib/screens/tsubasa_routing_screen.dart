import 'package:flutter/material.dart';
import 'package:kav2/app/utils/tsubasa_routing_utils.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:kav2/screens/widgets/square_switch.dart';

// kav2 (aa 2026-12-28): tsubasa规则配置编辑页。
// 三组多行文本：直连 / 进隧道 / 拦截，每行一条，
// 存 tsubasa_routing.json；仅当前节点是 tsubasa 时生效，
// 优先级高于 ka/v2 规则。保存后下次重连生效。
class TsubasaRoutingScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "TsubasaRoutingScreen");
  }

  const TsubasaRoutingScreen({super.key});

  @override
  State<TsubasaRoutingScreen> createState() => _TsubasaRoutingScreenState();
}

class _TsubasaRoutingScreenState
    extends LasyRenderingState<TsubasaRoutingScreen> {
  final TextEditingController _direct = TextEditingController();
  final TextEditingController _proxy = TextEditingController();
  final TextEditingController _block = TextEditingController();
  bool _enable = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var data = await TsubasaRouting.load();
    if (!mounted) {
      return;
    }
    setState(() {
      _enable = data.enable;
      _direct.text = data.direct.join("\n");
      _proxy.text = data.proxy.join("\n");
      _block.text = data.block.join("\n");
      _loading = false;
    });
  }

  Future<void> _save() async {
    var data = await TsubasaRouting.load();
    data.enable = _enable;
    data.direct = TsubasaRouting.parseLines(_direct.text);
    data.proxy = TsubasaRouting.parseLines(_proxy.text);
    data.block = TsubasaRouting.parseLines(_block.text);
    await TsubasaRouting.save();
    if (!mounted) {
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  void dispose() {
    _direct.dispose();
    _proxy.dispose();
    _block.dispose();
    super.dispose();
  }

  Widget _section(String title, String hint, TextEditingController c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: ThemeConfig.kFontWeightTitle,
              fontSize: ThemeConfig.kFontSizeListItem,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: const TextStyle(
              fontSize: ThemeConfig.kFontSizeListSubItem,
              fontWeight: ThemeConfig.kFontWeightListSubItem,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: c,
            minLines: 4,
            maxLines: 10,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: "每行一条",
            ),
          ),
        ],
      ),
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
                        "tsubasa规则配置",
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
                    child: _loading
                        ? const SizedBox.shrink()
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(10, 0, 10, 0),
                                child: Text(
                                  "tsubasa 专属分流，单独存 tsubasa_routing.json。仅当前节点是 tsubasa 时生效，排在 ka/v2 规则之前，先匹配先赢；普通节点不受影响。保存后下次重连生效。\n写法：example.com 域名后缀；domain:example.com 完整域名；keyword:ads 关键字；geosite:cn / geoip:cn 规则集；1.2.3.4 或 1.2.3.0/24 IP/网段；# 开头是注释。",
                                  style: const TextStyle(
                                    fontSize:
                                        ThemeConfig.kFontSizeListSubItem,
                                    fontWeight:
                                        ThemeConfig.kFontWeightListSubItem,
                                  ),
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(10, 10, 10, 0),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      "启用 tsubasa 专属规则",
                                      style: TextStyle(
                                        fontSize:
                                            ThemeConfig.kFontSizeListItem,
                                      ),
                                    ),
                                    SquareSwitch(
                                      value: _enable,
                                      onChanged: (value) {
                                        setState(() {
                                          _enable = value;
                                        });
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              _section("直连", "命中的域名/IP 不进隧道，走本地网络。", _direct),
                              _section("进隧道", "命中的域名/IP 强制走 tsubasa 隧道。", _proxy),
                              _section("拦截", "命中的域名/IP 直接拦截，不连接。", _block),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(10, 16, 10, 20),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    ElevatedButton(
                                      onPressed: _save,
                                      child: const Text("保存"),
                                    ),
                                    const SizedBox(width: 16),
                                    OutlinedButton(
                                      onPressed: () =>
                                          Navigator.pop(context),
                                      child: const Text("取消"),
                                    ),
                                  ],
                                ),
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
}
