import "dart:convert";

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
  // aa 2026-12-31：外观主题页本身不随所选主题变色。整页固定
  // 浅色中性色，选谁只把绿框和「✓ 使用中」移到谁身上；
  // 缩略图仍各显示各的实际外观。主面板照常立即切换。
  static const Color _pageBg = Color(0xFFF6F7F6);
  static const Color _pageCard = Colors.white;
  static const Color _pageText = Color(0xFF1D1D1F);
  static const Color _pageDim = Color(0xFF6E6E73);
  static const Color _pageBorder = Color(0xFFD9DCE3);
  static const Color _selected = Color(0xFF43A047);

  late HSVColor _hsv;
  Color? _keptColor;
  late final TextEditingController _hex;

  @override
  void initState() {
    super.initState();
    // aa 2026-12-31：自定义色彩默认使用现在的外观主题参数，
    // 打开页面滑杆就停在当前主题主色的数值上，从这里再调。
    final color = ThemeDefine.baseAccentColor();
    _hsv = HSVColor.fromColor(color);
    _hex = TextEditingController(text: _hexOf(color));
  }

  // aa 2026-12-31: use default values = sliders back to current
  // theme initial values; chosen color/hex stay unchanged.
  void _resetToThemeDefaults({bool keepColor = false}) {
    final color = ThemeDefine.baseAccentColor();
    setState(() {
      if (keepColor) {
        _keptColor = _keptColor ?? _hsv.toColor();
      } else {
        _keptColor = null;
        _hex.text = _hexOf(color);
      }
      _hsv = HSVColor.fromColor(color);
    });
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
    // 换了主题，自定义滑杆跟到新主题的默认参数。
    _resetToThemeDefaults();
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

  // aa 2027-01-01: restore the current theme's own colour
  // (not a fixed green): clear the custom colour so the panel
  // returns to whichever theme is selected now (B back to B,
  // A back to A, default back to default), and sync the hex
  // box and sliders to that theme's default parameters.
  Future<void> _restoreCurrentThemeColor() async {
    await _applyCustom(null);
    if (!mounted) return;
    _resetToThemeDefaults();
  }

  // aa 2026-12-31：创建主题栏真保存。保存的都存在这里，
  // 每条记名称/当时版面/颜色，可查看数值、点使用立即切换。
  List<Map<String, String>> _createdThemes() {
    final raw = SettingManager.getConfig().ui.createdThemes.trim();
    if (raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map(
            (e) => {
              "name": "${e["name"] ?? ""}",
              "theme": "${e["theme"] ?? "default"}",
              "color": "${e["color"] ?? ""}",
            },
          )
          .where((e) => e["color"]!.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveCreatedTheme(Color color) async {
    final ui = SettingManager.getConfig().ui;
    final list = _createdThemes();
    list.add({
      "name": "我的主题 ${list.length + 1}",
      "theme": ui.appearanceTheme,
      "color": _hexOf(color),
    });
    ui.createdThemes = jsonEncode(list);
    SettingManager.setDirty(true);
    await SettingManager.save();
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _useCreatedTheme(Map<String, String> entry) async {
    final ui = SettingManager.getConfig().ui;
    ui.appearanceTheme = entry["theme"] ?? "default";
    ui.customThemeColor = entry["color"] ?? "";
    SettingManager.setDirty(true);
    await SettingManager.save();
    if (!mounted) return;
    Provider.of<Themes>(context, listen: false).refresh();
    // aa 2026-12-31：选了创建主题，色号/滑杆同步显示该主题颜色。
    final color = _colorOfHex(entry["color"] ?? "");
    setState(() {
      _keptColor = null;
      _hsv = HSVColor.fromColor(color);
      _hex.text = _hexOf(color);
    });
  }

  String _themeNameOf(String key) {
    for (final t in ThemeDefine.kAppearanceThemes) {
      if (t.key == key) return t.name;
    }
    return "默认主题";
  }

  Color _colorOfHex(String hex) {
    var s = hex.trim();
    if (s.startsWith("#")) s = s.substring(1);
    final n = int.tryParse(s, radix: 16);
    return n == null ? _selected : Color(0xFF000000 | n);
  }

  // 真实面板缩略图（aa 2026-12-30）：每套按实际版面画，不再全一样。
  // 左右栏恢复后：A/B/C/D/J/P 左侧全功能栏、E/G 顶部全功能栏，
  // 右侧都是默认信息栏；区别在导航位置、行形态、数据卡、状态栏。
  Widget _miniPanel(AppearanceThemeInfo? t) {
    final layout = t?.layout ?? "default";
    final bg = t?.bg ?? ThemeDefine.kWebBgLight;
    final panel = t?.panel ?? ThemeDefine.kWebPanelLight;
    final toolbar = t?.toolbar ?? ThemeDefine.kWebToolbarLight;
    final border = t?.border ?? ThemeDefine.kWebBorderLight;
    final text = t?.text ?? ThemeDefine.kWebTextLight;
    final dim = t?.dim ?? ThemeDefine.kWebDimLight;
    final accent = t?.accent ?? _selected;
    final radius = t?.radius ?? 4;
    final cardRow = const {"glass", "apple", "neon", "warm", "forest"}
        .contains(layout);
    final floatingRail = const {"apple", "warm", "forest"}
        .contains(layout);
    final topBar = layout == "topnav" || layout == "pro";

    Widget miniRow(String name, String proto, String lat, bool selected) {
      final fg = selected
          ? (layout == "default" || cardRow
                ? (accent.computeLuminance() > 0.45
                      ? Colors.black
                      : Colors.white)
                : text)
          : text;
      return Container(
        height: layout == "pro" ? 15 : 19,
        margin: EdgeInsets.only(bottom: cardRow ? 4 : 0),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: selected
              ? (cardRow || layout == "default"
                    ? accent
                    : accent.withValues(alpha: 0.22))
              : (cardRow ? panel : Colors.transparent),
          borderRadius: BorderRadius.circular(cardRow ? radius : 0),
          border: cardRow
              ? Border.all(
                  color: layout == "neon" ? accent : border,
                  width: layout == "neon" ? 1.2 : 1,
                )
              : Border(
                  bottom: BorderSide(
                    color: layout == "navy" ? accent : border,
                    width: layout == "navy" ? 0.8 : 0.5,
                  ),
                ),
          boxShadow: layout == "neon"
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.45),
                    blurRadius: 5,
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            if (layout == "navy") ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  border: Border.all(color: accent, width: 0.7),
                ),
                child: Text(
                  proto,
                  style: TextStyle(fontSize: 6.5, color: accent),
                ),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
            if (layout != "navy")
              Text(
                proto,
                style: TextStyle(
                  fontSize: 7,
                  color: selected && (cardRow || layout == "default")
                      ? fg.withValues(alpha: 0.8)
                      : dim,
                ),
              ),
            const SizedBox(width: 5),
            Text(
              lat,
              style: TextStyle(
                fontSize: 8,
                fontWeight: FontWeight.w700,
                color: selected && (cardRow || layout == "default")
                    ? fg
                    : const Color(0xFF22C55E),
              ),
            ),
          ],
        ),
      );
    }

    Widget rows() => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        miniRow("🇸🇬 tsubasa", "tsubasa", "122", true),
        miniRow("🇺🇸 56达拉斯", "vless", "186", false),
        miniRow("🇯🇵 东京 01", "hy2", "94", false),
        if (layout == "pro" || layout == "navy")
          miniRow("🇭🇰 香港 02", "trojan", "68", false),
      ],
    );

    Widget pills() => Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(
              layout == "pro" || layout == "navy" ? 2 : 999,
            ),
          ),
          child: const Text(
            "tsu隧道 [1]",
            style: TextStyle(fontSize: 7.5, color: Colors.white),
          ),
        ),
        const SizedBox(width: 4),
        Text("所有 (42)", style: TextStyle(fontSize: 7.5, color: dim)),
        const Spacer(),
        Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(
              layout == "pro" || layout == "navy" ? 2 : 999,
            ),
          ),
          child: const Icon(Icons.add, size: 10, color: Colors.white),
        ),
      ],
    );

    // 左侧全功能栏：品牌+重启/TUN/列表/图表/分流/深浅色/主题/扫码/设置
    Widget leftRail() {
      Widget ic(IconData i, [Color? c]) =>
          Icon(i, size: 10, color: c ?? dim);
      return Container(
        width: layout == "apple" ? 30 : 26,
        margin: floatingRail
            ? const EdgeInsets.fromLTRB(4, 4, 0, 4)
            : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: toolbar,
          borderRadius: floatingRail
              ? BorderRadius.circular(radius)
              : BorderRadius.zero,
          border: Border(
            right: BorderSide(
              color: layout == "navy" || layout == "neon" ? accent : border,
              width: layout == "navy" ? 1.4 : 1,
            ),
          ),
        ),
        child: Column(
          children: [
            const SizedBox(height: 4),
            Icon(Icons.public, size: 13, color: accent),
            Text(
              "KAV2",
              style: TextStyle(
                fontSize: 6,
                fontWeight: FontWeight.w900,
                color: text,
              ),
            ),
            const SizedBox(height: 4),
            ic(Icons.refresh),
            const SizedBox(height: 3),
            Text(
              "TUN",
              style: TextStyle(
                fontSize: 6,
                fontWeight: FontWeight.w800,
                color: const Color(0xFFFB8C00),
              ),
            ),
            const SizedBox(height: 3),
            ic(Icons.view_list, accent),
            if (layout != "glass") ...[
              const SizedBox(height: 3),
              ic(Icons.grid_view),
            ],
            const SizedBox(height: 3),
            ic(Icons.alt_route),
            const Spacer(),
            ic(Icons.light_mode),
            const SizedBox(height: 3),
            ic(Icons.palette_outlined, accent),
            const SizedBox(height: 3),
            ic(Icons.qr_code_scanner),
            const SizedBox(height: 3),
            ic(Icons.settings_outlined),
            const SizedBox(height: 4),
          ],
        ),
      );
    }

    // 右侧默认信息栏：信息/当前代理/当前连接
    Widget rightPanel() => Container(
      width: 46,
      padding: const EdgeInsets.all(4),
      color: toolbar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "信息",
            style: TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.w900,
              color: text,
            ),
          ),
          Text("运行 0:00", style: TextStyle(fontSize: 6.5, color: dim)),
          const SizedBox(height: 3),
          Text(
            "当前代理",
            style: TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
          Text("tsubasa", style: TextStyle(fontSize: 6.5, color: dim)),
          Text("延迟 122", style: TextStyle(fontSize: 6.5, color: dim)),
          const SizedBox(height: 3),
          Text(
            "当前连接",
            style: TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
          Text("↓8.6 MB/s", style: TextStyle(fontSize: 6.5, color: dim)),
        ],
      ),
    );

    Widget statusBar() {
      if (layout == "forest") {
        // 底部居中浮动状态坞
        return Center(
          child: Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: toolbar,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.shield, size: 10, color: accent),
                const SizedBox(width: 3),
                Text(
                  "已连接 · tsubasa",
                  style: TextStyle(fontSize: 7.5, color: text),
                ),
              ],
            ),
          ),
        );
      }
      final dark = layout == "topnav";
      return Container(
        height: 16,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        color: dark ? const Color(0xFF2E2A7A) : toolbar,
        child: Row(
          children: [
            Icon(Icons.shield, size: 10, color: accent),
            const SizedBox(width: 3),
            Text(
              layout == "glass" ? "已连接 当前节点：🇸🇬 tsubasa" : "已连接",
              style: TextStyle(
                fontSize: 7.5,
                color: dark ? Colors.white : text,
              ),
            ),
            const Spacer(),
            Text(
              "proxy ↓8.6 MB/s",
              style: TextStyle(
                fontSize: 7,
                color: dark ? Colors.white70 : dim,
              ),
            ),
          ],
        ),
      );
    }

    Widget mainArea() => Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (layout == "navy") ...[
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: "KAV2 · ",
                      style: TextStyle(fontSize: 11, color: text),
                    ),
                    TextSpan(
                      text: "Nocturne",
                      style: TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
            ],
            pills(),
            const SizedBox(height: 4),
            rows(),
          ],
        ),
      ),
    );

    Widget body;
    if (topBar) {
      // E/G：顶部全功能栏，无左侧栏；E 多四张数据卡+深蓝底栏
      Widget tic(IconData i, [Color? c]) =>
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Icon(i, size: 11, color: c ?? dim),
          );
      body = Column(
        children: [
          Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            color: toolbar,
            child: Row(
              children: [
                Icon(Icons.public, size: 12, color: accent),
                const SizedBox(width: 3),
                Text(
                  "KAV2",
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    color: text,
                  ),
                ),
                const SizedBox(width: 8),
                tic(Icons.refresh),
                Text(
                  "TUN",
                  style: TextStyle(
                    fontSize: 7,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFFB8C00),
                  ),
                ),
                const SizedBox(width: 5),
                tic(Icons.view_list, accent),
                tic(Icons.grid_view),
                tic(Icons.alt_route),
                tic(Icons.light_mode),
                tic(Icons.palette_outlined, accent),
                tic(Icons.qr_code_scanner),
                tic(Icons.settings_outlined),
              ],
            ),
          ),
          if (layout == "topnav")
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
              child: Row(
                children: [
                  for (final e in [
                    ("当前节点", "tsubasa"),
                    ("分流规则", "v2·完美"),
                    ("下载", "8.6 MB/s"),
                    ("上传", "1.2 MB/s"),
                  ])
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: panel,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.$1,
                              style: TextStyle(fontSize: 6.5, color: dim),
                            ),
                            Text(
                              e.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                                color: text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [mainArea(), rightPanel()],
            ),
          ),
          statusBar(),
        ],
      );
    } else {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          leftRail(),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [mainArea(), rightPanel()],
                  ),
                ),
                statusBar(),
              ],
            ),
          ),
        ],
      );
    }

    return Container(
      height: 124,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: bg,
        gradient: const {"glass", "neon", "forest"}.contains(layout)
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [bg, accent.withValues(alpha: 0.22), bg],
              )
            : null,
        borderRadius: BorderRadius.circular(layout == "default" ? 4 : radius),
        border: Border.all(color: border),
      ),
      child: body,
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
          color: _pageCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? _selected : _pageBorder,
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
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _pageText,
                    ),
                  ),
                ),
                if (selected)
                  Text(
                    "✓ 使用中",
                    style: const TextStyle(
                      color: _selected,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            Text(
              t == null ? "现在的面板，原样保留" : "点一下立即切换",
              style: const TextStyle(fontSize: 12, color: _pageDim),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    double max,
    String valueText,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(label, style: const TextStyle(color: _pageText)),
        ),
        Expanded(
          child: Slider(
            value: value,
            max: max,
            activeColor: _selected,
            inactiveColor: _pageBorder,
            onChanged: onChanged,
          ),
        ),
        // aa 2026-12-31：调节条显示数值供参考。
        SizedBox(
          width: 56,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: _pageText,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width > 760 ? 3 : (width > 480 ? 2 : 1);
    final previewColor = _keptColor ?? _hsv.toColor();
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
    return Theme(
      data: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: _pageBg,
        colorScheme: const ColorScheme.light(
          primary: _selected,
          surface: _pageBg,
          onSurface: _pageText,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: _pageBg,
          foregroundColor: _pageText,
          elevation: 0,
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: _pageText),
          bodyLarge: TextStyle(color: _pageText),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _selected,
            foregroundColor: Colors.white,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: _pageText,
            side: const BorderSide(color: _pageBorder),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          labelStyle: TextStyle(color: _pageDim),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: _pageBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: _selected),
          ),
        ),
      ),
      child: Scaffold(
        backgroundColor: _pageBg,
        appBar: AppBar(title: const Text("外观主题")),
        body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text(
            "点一套立即切换主面板，不用重启。本页颜色不变，"
            "选中谁谁显示使用中。主题只换色彩和版面，"
            "不改节点、分流、开关功能。",
            style: TextStyle(color: _pageText),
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
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: _pageText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            "可叠加在任意主题上：版面用主题的，颜色换自己的。"
            "默认使用「${ThemeDefine.appearanceThemeName()}」的参数，"
            "从这里再调。",
            style: const TextStyle(color: _pageDim),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: presets
                .map(
                  (c) => InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() {
                      _keptColor = null;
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
                          color: _pageBorder,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          _slider("色相", _hsv.hue, 360, "${_hsv.hue.round()}°", (v) {
            setState(() {
              _hsv = _hsv.withHue(v);
              _keptColor = null;
              _hex.text = _hexOf(_hsv.toColor());
            });
          }),
          _slider(
            "鲜艳程度",
            _hsv.saturation,
            1,
            "${(_hsv.saturation * 100).round()}%",
            (v) {
              setState(() {
                _hsv = _hsv.withSaturation(v);
                _keptColor = null;
                _hex.text = _hexOf(_hsv.toColor());
              });
            },
          ),
          _slider("明暗", _hsv.value, 1, "${(_hsv.value * 100).round()}%", (v) {
            setState(() {
              _hsv = _hsv.withValue(v);
              _keptColor = null;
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
                  border: Border.all(color: _pageBorder),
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
                        _keptColor = null;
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
                onPressed: () => _saveCreatedTheme(previewColor),
                child: const Text("保存为我的主题"),
              ),
              OutlinedButton(
                onPressed: () {
                  // aa 2026-12-31：恢复当前主题数值只恢复滑杆数值，
                  // 不恢复颜色——已选/已应用的颜色保持不变，
                  // 面板颜色不动（不清除 customThemeColor）。
                  _resetToThemeDefaults(keepColor: true);
                },
                child: const Text("使用默认数值"),
              ),
              OutlinedButton(
                onPressed: _restoreCurrentThemeColor,
                child: const Text("恢复当前主题色"),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            "创建主题",
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: _pageText,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            "点「保存为我的主题」就添加一条到这里，保存的都存在这里，"
            "可查看、点使用立即切换。",
            style: TextStyle(color: _pageDim),
          ),
          const SizedBox(height: 10),
          ..._createdThemes().map((entry) {
            final ui = SettingManager.getConfig().ui;
            final inUse =
                ui.appearanceTheme == entry["theme"] &&
                ui.customThemeColor.toUpperCase() ==
                    (entry["color"] ?? "").toUpperCase();
            final color = _colorOfHex(entry["color"] ?? "");
            final hsv = HSVColor.fromColor(color);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _pageCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: inUse ? _selected : _pageBorder,
                  width: inUse ? 2.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _pageBorder),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry["name"] ?? "",
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _pageText,
                          ),
                        ),
                        Text(
                          "${_themeNameOf(entry["theme"] ?? "default")} · "
                          "${entry["color"]} · 色相 ${hsv.hue.round()}° · "
                          "鲜艳 ${(hsv.saturation * 100).round()}% · "
                          "明暗 ${(hsv.value * 100).round()}%",
                          style: const TextStyle(
                            fontSize: 12,
                            color: _pageDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (inUse) ...[
                    const Text(
                      "✓ 使用中",
                      style: TextStyle(
                        color: _selected,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    // aa 2027-01-01: tap once to use, the button
                    // becomes cancel; tap cancel to return to
                    // the currently selected default theme. The
                    // created theme itself is kept.
                    OutlinedButton(
                      onPressed: _restoreCurrentThemeColor,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFC62828),
                        side: const BorderSide(color: Color(0xFFC62828)),
                      ),
                      child: const Text("取消"),
                    ),
                  ],
                  if (!inUse)
                    OutlinedButton(
                      onPressed: () => _useCreatedTheme(entry),
                      child: const Text("使用"),
                    ),
                ],
              ),
            );
          }),
          const SizedBox(height: 24),
        ],
        ),
      ),
    );
  }
}
