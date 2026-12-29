import "package:flutter/material.dart";
import "package:kav2/app/modules/setting_manager.dart";
import "package:kav2/screens/theme_define.dart";
import "package:kav2/screens/themes.dart";
import "package:provider/provider.dart";

/// kav2：外观主题（aa 2026-12-29 选定 A/B/C/D/E/G/J/P + 默认主题，
/// 自定义色彩可叠加）。点一套立即切换整个面板，不用重启；不做搜索。
class AppearanceThemeScreen extends StatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "AppearanceThemeScreen");
  }

  const AppearanceThemeScreen({super.key});

  @override
  State<AppearanceThemeScreen> createState() => _AppearanceThemeScreenState();
}

class _AppearanceThemeScreenState extends State<AppearanceThemeScreen> {
  late HSVColor _hsv;
  late final TextEditingController _hex;

  @override
  void initState() {
    super.initState();
    final color =
        ThemeDefine.customThemeColor() ?? ThemeDefine.accentColor(context);
    _hsv = HSVColor.fromColor(color);
    _hex = TextEditingController(text: _hexOf(color));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  String _hexOf(Color c) {
    String two(int v) => v.toRadixString(16).padLeft(2, "0").toUpperCase();
    return "#${two((c.r * 255).round())}${two((c.g * 255).round())}"
        "${two((c.b * 255).round())}";
  }

  Future<void> _applyTheme(String key) async {
    SettingManager.getConfig().ui.appearanceTheme = key;
    SettingManager.setDirty(true);
    await SettingManager.save();
    if (!mounted) return;
    Provider.of<Themes>(context, listen: false).refresh();
    setState(() {});
  }

  Future<void> _applyCustom(Color? color) async {
    SettingManager.getConfig().ui.customThemeColor =
        color == null ? "" : _hexOf(color);
    SettingManager.setDirty(true);
    await SettingManager.save();
    if (!mounted) return;
    Provider.of<Themes>(context, listen: false).refresh();
    setState(() {});
  }

  // 真实面板缩略图：左侧栏 + 分组 + 节点行 + 右侧连接 + 底部状态，
  // 用该主题自己的色板画，一眼看出色彩和版面（aa 要求不要色条占位）。
  Widget _miniPanel(AppearanceThemeInfo? t) {
    final bg = t?.bg ?? ThemeDefine.webBg(context);
    final panel = t?.panel ?? ThemeDefine.webPanel(context);
    final toolbar = t?.toolbar ?? ThemeDefine.webToolbar(context);
    final border = t?.border ?? ThemeDefine.webBorder(context);
    final text = t?.text ?? ThemeDefine.bodyTextColor(context);
    final dim = t?.dim ?? ThemeDefine.webDim(context);
    final accent = t?.accent ?? ThemeDefine.accentColor(context);
    final radius = t?.radius ?? 4;
    Widget row(String name, String proto, String lat, bool selected) {
      return Container(
        margin: const EdgeInsets.only(bottom: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? accent : panel,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: selected ? accent : border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? (accent.computeLuminance() > 0.45
                            ? Colors.black
                            : Colors.white)
                      : text,
                ),
              ),
            ),
            Text(proto, style: TextStyle(fontSize: 8, color: selected ? Colors.white70 : dim)),
            const SizedBox(width: 6),
            Text(
              lat,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : const Color(0xFF22C55E),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      height: 118,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 26,
            color: toolbar,
            child: Column(
              children: [
                const SizedBox(height: 6),
                Icon(Icons.shield, size: 14, color: accent),
                const SizedBox(height: 8),
                Icon(Icons.list, size: 13, color: dim),
                const SizedBox(height: 8),
                Icon(Icons.grid_view, size: 13, color: dim),
                const Spacer(),
                Icon(Icons.settings, size: 13, color: dim),
                const SizedBox(height: 6),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(radius),
                        ),
                        child: const Text(
                          "tsu隧道 [1]",
                          style: TextStyle(fontSize: 8, color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        "所有 (42)",
                        style: TextStyle(fontSize: 8, color: dim),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  row("🇸🇬 tsubasa", "tsubasa", "122", true),
                  row("🇺🇸 56达拉斯", "vless", "186", false),
                  row("🇯🇵 东京 01", "hy2", "94", false),
                  const Spacer(),
                  Row(
                    children: [
                      Icon(Icons.shield, size: 11, color: accent),
                      const SizedBox(width: 3),
                      Text(
                        "已连接",
                        style: TextStyle(fontSize: 8, color: text),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: 52,
            padding: const EdgeInsets.all(5),
            color: toolbar,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "当前连接",
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    color: text,
                  ),
                ),
                const SizedBox(height: 4),
                Text("122 ms", style: TextStyle(fontSize: 10, color: accent)),
                Text("↓ 8.6 MB/s", style: TextStyle(fontSize: 8, color: dim)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _themeCard(AppearanceThemeInfo? t) {
    final key = t?.key ?? "default";
    final selected = SettingManager.getConfig().ui.appearanceTheme == key;
    return InkWell(
      onTap: () => _applyTheme(key),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? ThemeDefine.accentColor(context)
                : ThemeDefine.webBorder(context),
            width: selected ? 2.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _miniPanel(t),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    t?.name ?? "默认主题",
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (selected)
                  Text(
                    "✓ 使用中",
                    style: TextStyle(
                      color: ThemeDefine.accentColor(context),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            Text(
              t == null ? "现在的面板，原样保留" : "点一下立即切换",
              style: TextStyle(
                fontSize: 12,
                color: ThemeDefine.webDim(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slider(String label, double value, double max, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(width: 72, child: Text(label)),
        Expanded(
          child: Slider(value: value, max: max, onChanged: onChanged),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width > 760 ? 3 : (width > 480 ? 2 : 1);
    final previewColor = _hsv.toColor();
    const presets = [
      Color(0xFF43A047),
      Color(0xFF0071E3),
      Color(0xFF7C3AED),
      Color(0xFFFF00C8),
      Color(0xFFF97316),
      Color(0xFFE53935),
      Color(0xFF84CC16),
      Color(0xFFD4A017),
      Color(0xFF00B8D4),
      Color(0xFFEC407A),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text("外观主题")),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text(
            "点一套立即切换整个面板，不用重启。主题只换色彩和版面，"
            "不改节点、分流、开关功能。",
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: columns,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: columns == 1 ? 1.55 : 1.18,
            children: [
              _themeCard(null),
              ...ThemeDefine.kAppearanceThemes.map(_themeCard),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            "自定义色彩",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text("可叠加在任意主题上：版面用主题的，颜色换自己的。"),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: presets
                .map(
                  (c) => InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() {
                      _hsv = HSVColor.fromColor(c);
                      _hex.text = _hexOf(c);
                    }),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: ThemeDefine.webBorder(context),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          _slider("色相", _hsv.hue, 360, (v) {
            setState(() {
              _hsv = _hsv.withHue(v);
              _hex.text = _hexOf(_hsv.toColor());
            });
          }),
          _slider("鲜艳程度", _hsv.saturation, 1, (v) {
            setState(() {
              _hsv = _hsv.withSaturation(v);
              _hex.text = _hexOf(_hsv.toColor());
            });
          }),
          _slider("明暗", _hsv.value, 1, (v) {
            setState(() {
              _hsv = _hsv.withValue(v);
              _hex.text = _hexOf(_hsv.toColor());
            });
          }),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: previewColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: ThemeDefine.webBorder(context)),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 130,
                child: TextField(
                  controller: _hex,
                  decoration: const InputDecoration(
                    labelText: "色号",
                    hintText: "#7C3AED",
                  ),
                  onSubmitted: (v) {
                    var s = v.trim();
                    if (s.startsWith("#")) s = s.substring(1);
                    final n = int.tryParse(s, radix: 16);
                    if (n != null && s.length == 6) {
                      setState(() {
                        _hsv = HSVColor.fromColor(Color(0xFF000000 | n));
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(
                onPressed: () => _applyCustom(previewColor),
                child: const Text("应用这个颜色"),
              ),
              OutlinedButton(
                onPressed: () => _applyCustom(previewColor),
                child: const Text("保存为我的主题"),
              ),
              OutlinedButton(
                onPressed: () => _applyCustom(null),
                child: const Text("恢复默认绿"),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
