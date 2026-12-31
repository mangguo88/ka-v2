import 'package:flutter/material.dart';
import 'package:kav2/app/modules/setting_manager.dart';

/// kav2：主题色 7 种拾取器里的一种（网页版效果图同款：主色/悬停色/亮色）。
class ThemeAccentInfo {
  const ThemeAccentInfo(this.key, this.name, this.main, this.hover, this.light);

  final String key;
  final String name;
  final Color main;
  final Color hover;
  final Color light;
}


/// kav2：外观主题色板（aa 2026-12-29 选定 A/B/C/D/E/G/J/P，
/// 当前面板为默认主题）。每套是独立面板版面（导航位置/行样式/
/// 状态栏形态都不同），不是只换颜色；E/G 的
/// 搜索框按 aa 要求不做。自定义色彩叠加时整套版面按其色相重染。
class AppearanceThemeInfo {
  const AppearanceThemeInfo({
    required this.key,
    required this.name,
    required this.dark,
    required this.bg,
    required this.panel,
    required this.toolbar,
    required this.rowAlt,
    required this.rowHover,
    required this.thead,
    required this.border,
    required this.borderSoft,
    required this.text,
    required this.dim,
    required this.protoBg,
    required this.protoText,
    required this.accent,
    required this.radius,
    required this.layout,
    required this.rowHeight,
    required this.rowGap,
  });
  final String key;
  final String name;
  final bool dark;
  final Color bg;
  final Color panel;
  final Color toolbar;
  final Color rowAlt;
  final Color rowHover;
  final Color thead;
  final Color border;
  final Color borderSoft;
  final Color text;
  final Color dim;
  final Color protoBg;
  final Color protoText;
  final Color accent;
  final double radius;
  // layout: glass/apple/neon/warm/topnav/pro/forest/navy
  final String layout;
  final double rowHeight;
  final double rowGap;

  AppearanceThemeInfo recolored(Color custom) {
    Color c(Color v) => ThemeDefine.panelColor(v, custom: custom);
    return AppearanceThemeInfo(
      key: key, name: name, dark: dark,
      bg: c(bg), panel: c(panel), toolbar: c(toolbar),
      rowAlt: c(rowAlt), rowHover: c(rowHover), thead: c(thead),
      border: c(border), borderSoft: c(borderSoft),
      // 正文保持原明暗，保证可读；只染版面色。
      text: text, dim: c(dim),
      protoBg: c(protoBg), protoText: c(protoText),
      accent: custom, radius: radius, layout: layout,
      rowHeight: rowHeight, rowGap: rowGap,
    );
  }

  // aa 2026-12-31: light/dark button flips the CURRENT
  // appearance theme itself, not back to default. Same layout,
  // palette lightness inverted keeping hue.
  AppearanceThemeInfo brightnessVariant(bool wantLight) {
    if (wantLight == !dark) return this;
    Color inv(Color v) {
      final hsl = HSLColor.fromColor(v);
      final l = wantLight
          ? (0.96 - hsl.lightness * 0.78).clamp(0.14, 0.96)
          : (0.08 + (1 - hsl.lightness) * 0.82).clamp(0.08, 0.92);
      return hsl
          .withLightness(l)
          .withSaturation((hsl.saturation * 0.75).clamp(0.0, 1.0))
          .toColor()
          .withValues(alpha: v.a);
    }
    return AppearanceThemeInfo(
      key: key, name: name, dark: !wantLight,
      bg: inv(bg), panel: inv(panel), toolbar: inv(toolbar),
      rowAlt: inv(rowAlt), rowHover: inv(rowHover), thead: inv(thead),
      border: inv(border), borderSoft: inv(borderSoft),
      text: inv(text), dim: inv(dim),
      protoBg: inv(protoBg), protoText: inv(protoText),
      accent: accent, radius: radius, layout: layout,
      rowHeight: rowHeight, rowGap: rowGap,
    );
  }
}

class ThemeDefine {
  static const kColorBlue = Colors.blue;
  static final kColorBlueWithAlpha = Colors.blue[400];
  static const kColorGrey = Colors.grey;
  static const kColorGreenBright = Color.fromARGB(255, 8, 199, 15);

  /// kav2：主题色 7 种（网页版效果图同款，点色板立即全站换色）。
  /// 存进配置的是 key（默认 "green"），中文名只做显示。
  static const List<ThemeAccentInfo> kThemeAccents = [
    ThemeAccentInfo(
      "green",
      "绿色",
      Color(0xFF43A047),
      Color(0xFF388E3C),
      Color(0xFF66BB6A),
    ),
    ThemeAccentInfo(
      "darkgreen",
      "墨绿",
      Color(0xFF0E6B3A),
      Color(0xFF0A5730),
      Color(0xFF2FBF71),
    ),
    ThemeAccentInfo(
      "navy",
      "藏青",
      Color(0xFF1D4E79),
      Color(0xFF173D5E),
      Color(0xFF3A8FD9),
    ),
    ThemeAccentInfo(
      "blue",
      "蓝色",
      Color(0xFF1E88E5),
      Color(0xFF1565C0),
      Color(0xFF42A5F5),
    ),
    ThemeAccentInfo(
      "purple",
      "紫色",
      Color(0xFF8E24AA),
      Color(0xFF6A1B9A),
      Color(0xFFAB47BC),
    ),
    ThemeAccentInfo(
      "orange",
      "橙色",
      Color(0xFFEF8A17),
      Color(0xFFCF7206),
      Color(0xFFFFA726),
    ),
    ThemeAccentInfo(
      "red",
      "红色",
      Color(0xFFE53935),
      Color(0xFFC62828),
      Color(0xFFEF5350),
    ),
  ];


  static const List<AppearanceThemeInfo> kAppearanceThemes = [
    AppearanceThemeInfo(key:"a_dark_glass",name:"A · 深色玻璃",dark:true,bg:Color(0xFF06231F),panel:Color(0xFF0A2E2A),toolbar:Color(0xFF072723),rowAlt:Color(0xFF0B332E),rowHover:Color(0xFF0E4038),thead:Color(0xFF0A2E2A),border:Color(0xFF1D4A42),borderSoft:Color(0xFF173D36),text:Color(0xFFEAFFF5),dim:Color(0xFF9FD8C7),protoBg:Color(0xFF0A2E2A),protoText:Color(0xFF2BF0AA),accent:Color(0xFF12D98F),radius:12,layout:"glass",rowHeight:32,rowGap:3),
    AppearanceThemeInfo(key:"b_apple",name:"B · 苹果极简",dark:false,bg:Color(0xFFF5F5F7),panel:Colors.white,toolbar:Color(0xFFFBFBFD),rowAlt:Color(0xFFF5F5F7),rowHover:Color(0xFFEAF3FF),thead:Color(0xFFEDEEF2),border:Color(0xFFD9DCE3),borderSoft:Color(0xFFE6E8EE),text:Color(0xFF1D1D1F),dim:Color(0xFF6E6E73),protoBg:Color(0xFFE3F0FF),protoText:Color(0xFF0066CC),accent:Color(0xFF0071E3),radius:12,layout:"apple",rowHeight:48,rowGap:6),
    AppearanceThemeInfo(key:"c_neon",name:"C · 霓虹赛博",dark:true,bg:Color(0xFF0D0618),panel:Color(0xFF170B2E),toolbar:Color(0xFF120826),rowAlt:Color(0xFF1D0F3A),rowHover:Color(0xFF2A1450),thead:Color(0xFF241047),border:Color(0xFF4A1D8F),borderSoft:Color(0xFF34156B),text:Color(0xFFF5EEFF),dim:Color(0xFFB39DDB),protoBg:Color(0xFF2A1450),protoText:Color(0xFF00E5FF),accent:Color(0xFFFF00C8),radius:12,layout:"neon",rowHeight:50,rowGap:8),
    AppearanceThemeInfo(key:"d_warm",name:"D · 暖色圆润",dark:false,bg:Color(0xFFFFF6EC),panel:Colors.white,toolbar:Color(0xFFFFEEDD),rowAlt:Color(0xFFFFF1E2),rowHover:Color(0xFFFFE4C7),thead:Color(0xFFFFE0BD),border:Color(0xFFF0C9A0),borderSoft:Color(0xFFF7DCC0),text:Color(0xFF3D2A1A),dim:Color(0xFF8A6D55),protoBg:Color(0xFFFFE4C7),protoText:Color(0xFFC75B00),accent:Color(0xFFF97316),radius:24,layout:"warm",rowHeight:50,rowGap:8),
    AppearanceThemeInfo(key:"e_topnav",name:"E · 顶部导航",dark:false,bg:Color(0xFFEEF0FF),panel:Colors.white,toolbar:Color(0xFFFFFFFF),rowAlt:Color(0xFFF1F2FF),rowHover:Color(0xFFE4E6FF),thead:Color(0xFFE8EAFF),border:Color(0xFFCBD0F5),borderSoft:Color(0xFFDEE1FA),text:Color(0xFF1E1B4B),dim:Color(0xFF6366A3),protoBg:Color(0xFFE0E3FF),protoText:Color(0xFF4338CA),accent:Color(0xFF4F46E5),radius:14,layout:"topnav",rowHeight:44,rowGap:0),
    AppearanceThemeInfo(key:"g_pro",name:"G · 专业数据表",dark:true,bg:Color(0xFF0A1628),panel:Color(0xFF0F2038),toolbar:Color(0xFF0C1B30),rowAlt:Color(0xFF12263F),rowHover:Color(0xFF173354),thead:Color(0xFF162E4D),border:Color(0xFF24466B),borderSoft:Color(0xFF1B3656),text:Color(0xFFE6F0FA),dim:Color(0xFF8FB0CC),protoBg:Color(0xFF173354),protoText:Color(0xFF38BDF8),accent:Color(0xFF0284C7),radius:4,layout:"pro",rowHeight:34,rowGap:0),
    AppearanceThemeInfo(key:"j_forest",name:"J · 森林深绿",dark:true,bg:Color(0xFF061A12),panel:Color(0xFF0B2A1C),toolbar:Color(0xFF082216),rowAlt:Color(0xFF0F3524),rowHover:Color(0xFF14452E),thead:Color(0xFF123D29),border:Color(0xFF1E5C3D),borderSoft:Color(0xFF174A31),text:Color(0xFFECFDF3),dim:Color(0xFF8FC7A6),protoBg:Color(0xFF14452E),protoText:Color(0xFFA3E635),accent:Color(0xFF84CC16),radius:14,layout:"forest",rowHeight:48,rowGap:6),
    AppearanceThemeInfo(key:"p_navy_gold",name:"P · 海军鎏金",dark:true,bg:Color(0xFF070D24),panel:Color(0xFF0B1430),toolbar:Color(0xFF091128),rowAlt:Color(0xFF101B3D),rowHover:Color(0xFF16244D),thead:Color(0xFF131F42),border:Color(0xFF8A6D2F),borderSoft:Color(0xFF2A3560),text:Color(0xFFF5EEDD),dim:Color(0xFFA8A29E),protoBg:Color(0xFF1A2447),protoText:Color(0xFFFACC15),accent:Color(0xFFD4A017),radius:4,layout:"navy",rowHeight:52,rowGap:0),
  ];

  static AppearanceThemeInfo? appearanceTheme() {
    final key = SettingManager.getConfig().ui.appearanceTheme;
    for (final t in kAppearanceThemes) {
      if (t.key == key) {
        // aa 2026-12-31: 自定义颜色改的是整个版面色彩，
        // 不是只改图标色与滑动条色。整套色板按自定义色相
        // 重染（保留各色原明暗层次），版面结构不变。
        final wantLight =
            SettingManager.getConfig().ui.theme == kThemeLight;
        final v = t.brightnessVariant(wantLight);
        final custom = customThemeColor();
        return custom == null ? v : v.recolored(custom);
      }
    }
    return null;
  }

  /// 把一个版面色按自定义色的色相重染：保留原色明暗与透明度，
  /// 鲜艳程度随自定义色缩放。无自定义色时原样返回。
  /// 图标色不走这里（A 左侧图标保持白色）。
  static Color panelColor(Color base, {Color? custom}) {
    final c = custom ?? customThemeColor();
    if (c == null) return base;
    final hsl = HSLColor.fromColor(base);
    final target = HSLColor.fromColor(c);
    // 近黑/近白/灰色本身无色相，染了只会发脏，保持原样。
    if (hsl.saturation < 0.08) return base;
    // 已是目标色相（如色板已重染）不再二次加饱和。
    final dh = (hsl.hue - target.hue).abs();
    if (dh < 1 || dh > 359) return base;
    final sat = (hsl.saturation * (0.35 + target.saturation)).clamp(0.0, 1.0);
    return hsl
        .withHue(target.hue)
        .withSaturation(sat)
        .toColor()
        .withValues(alpha: base.a);
  }

  static String appearanceThemeName() =>
      appearanceTheme()?.name ?? "默认主题";

  /// aa 2026-12-31：自定义色彩默认使用现在的外观主题参数。
  /// 取当前主题原始主色（不叠加已应用的自定义色）；默认主题
  /// 取设置里选的主题色。一键恢复默认主题数值也回到这里。
  static Color baseAccentColor() {
    final key = SettingManager.getConfig().ui.appearanceTheme;
    for (final t in kAppearanceThemes) {
      if (t.key == key) return t.accent;
    }
    return accentInfo(SettingManager.getConfig().ui.themeAccent).main;
  }

  static Color? customThemeColor() {
    var v = SettingManager.getConfig().ui.customThemeColor.trim();
    if (v.startsWith("#")) v = v.substring(1);
    if (v.length != 6) return null;
    final n = int.tryParse(v, radix: 16);
    return n == null ? null : Color(0xFF000000 | n);
  }

  static double get appearanceRadius => appearanceTheme()?.radius ?? 4;
  static String get appearanceLayout => appearanceTheme()?.layout ?? "default";
  static bool get isCardRowLayout =>
      const {"glass","apple","neon","warm","forest"}.contains(appearanceLayout);

  /// 按 key 取主题色信息，未知 key 回落到默认绿色。
  static ThemeAccentInfo accentInfo(String key) {
    for (final accent in kThemeAccents) {
      if (accent.key == key) {
        return accent;
      }
    }
    return kThemeAccents.first;
  }

  /// 当前选中主题色的中文名。
  static String accentName(String key) {
    return accentInfo(key).name;
  }

  /// kav2：首页选中项的主题色（网页版效果图：默认主题绿 #43a047，
  /// 选中行/胶囊/激活按钮都用实心主题色底）。
  /// 浅色和深色都用用户在设置页选的主题色；深色下选中行文字仍为白色、
  /// 浅色下为深色文字（见 home_screen_widgets.dart，那边不动）。
  static Color accentColor(BuildContext context) {
    return customThemeColor() ??
        appearanceTheme()?.accent ??
        accentInfo(SettingManager.getConfig().ui.themeAccent).main;
  }

  /// kav2：九宫格卡片宽度（网页版效果图：默认 164、紧凑 120、宽松 198，
  /// 自定义滑块范围 105–340）。
  static const double kGridCardWidthDefault = 164;
  static const double kGridCardWidthCompact = 120;
  static const double kGridCardWidthLoose = 198;
  static const double kGridCardWidthMin = 105;
  static const double kGridCardWidthMax = 340;

  // ------------------------------------------------------------------
  // kav2：网页版效果图色板（唯一标准，index.html :root 与
  // html[data-theme=light] 的实测值）。首页顶栏/表格/胶囊/状态栏
  // 直接用这套颜色，不跟随全局 ThemeData 的灰色系。
  // ------------------------------------------------------------------
  // 浅色。
  static const Color kWebBgLight = Color(0xFFF3F8F4);
  static const Color kWebPanelLight = Color(0xFFFFFFFF);
  static const Color kWebToolbarLight = Color(0xFFEEF5EF);
  static const Color kWebRowLight = Color(0xFFFFFFFF);
  static const Color kWebRowAltLight = Color(0xFFF7FAF8);
  static const Color kWebRowHoverLight = Color(0xFFEDF5EF);
  static const Color kWebTheadLight = Color(0xFFE4EFE6);
  static const Color kWebBorderLight = Color(0xFFC9DCCD);
  static const Color kWebBorderSoftLight = Color(0xFFDFE9E1);
  static const Color kWebTextLight = Color(0xFF17211A);
  static const Color kWebDimLight = Color(0xFF55645A);
  static const Color kWebTheadTextLight = Color(0xFF243528);
  static const Color kWebInputLineLight = Color(0xFF93AC99);
  // 浅色延迟三档。
  static const Color kWebLatGoodLight = Color(0xFF1E8A3C);
  static const Color kWebLatMidLight = Color(0xFFA67C00);
  static const Color kWebLatBadLight = Color(0xFFD32F2F);
  // 浅色协议标签。
  static const Color kWebProtoBgLight = Color(0xFFDCF2E1);
  static const Color kWebProtoTextLight = Color(0xFF17663A);
  // 深色。
  static const Color kWebBgDark = Color(0xFF17171A);
  static const Color kWebPanelDark = Color(0xFF1F1F23);
  static const Color kWebToolbarDark = Color(0xFF26262B);
  static const Color kWebRowDark = Color(0xFF1F1F23);
  static const Color kWebRowAltDark = Color(0xFF242429);
  static const Color kWebRowHoverDark = Color(0xFF2B2B31);
  static const Color kWebTheadDark = Color(0xFF2D2D33);
  static const Color kWebBorderDark = Color(0xFF3A3A41);
  static const Color kWebBorderSoftDark = Color(0xFF2E2E34);
  static const Color kWebTextDark = Color(0xFFE9E9EC);
  static const Color kWebDimDark = Color(0xFF9C9CA6);
  static const Color kWebInputLineDark = Color(0xFF55555E);
  // 深色延迟三档。
  static const Color kWebLatGoodDark = Color(0xFF69C24A);
  static const Color kWebLatMidDark = Color(0xFFD9B23C);
  static const Color kWebLatBadDark = Color(0xFFE5534B);
  // 深色协议标签。
  static const Color kWebProtoBgDark = Color(0xFF23402A);
  static const Color kWebProtoTextDark = Color(0xFFA5D6A7);

  /// 按当前主题取网页版色板（isLight=true 取浅色值）。
  static bool isLightTheme(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light;

  static Color webBg(BuildContext context) =>
      panelColor(appearanceTheme()?.bg ??
      (isLightTheme(context) ? kWebBgLight : kWebBgDark));
  static Color webPanel(BuildContext context) =>
      panelColor(appearanceTheme()?.panel ??
      (isLightTheme(context) ? kWebPanelLight : kWebPanelDark));
  static Color webToolbar(BuildContext context) =>
      panelColor(appearanceTheme()?.toolbar ??
      (isLightTheme(context) ? kWebToolbarLight : kWebToolbarDark));
  static Color webRowAlt(BuildContext context) =>
      panelColor(appearanceTheme()?.rowAlt ??
      (isLightTheme(context) ? kWebRowAltLight : kWebRowAltDark));
  static Color webRowHover(BuildContext context) =>
      panelColor(appearanceTheme()?.rowHover ??
      (isLightTheme(context) ? kWebRowHoverLight : kWebRowHoverDark));
  static Color webThead(BuildContext context) =>
      panelColor(appearanceTheme()?.thead ??
      (isLightTheme(context) ? kWebTheadLight : kWebTheadDark));
  static Color webBorder(BuildContext context) =>
      panelColor(appearanceTheme()?.border ??
      (isLightTheme(context) ? kWebBorderLight : kWebBorderDark));
  static Color webBorderSoft(BuildContext context) =>
      panelColor(appearanceTheme()?.borderSoft ??
      (isLightTheme(context) ? kWebBorderSoftLight : kWebBorderSoftDark));
  static Color webDim(BuildContext context) =>
      panelColor(appearanceTheme()?.dim ??
      (isLightTheme(context) ? kWebDimLight : kWebDimDark));
  static Color webProtoBg(BuildContext context) =>
      panelColor(appearanceTheme()?.protoBg ??
      (isLightTheme(context) ? kWebProtoBgLight : kWebProtoBgDark));
  static Color webProtoText(BuildContext context) =>
      panelColor(appearanceTheme()?.protoText ??
      (isLightTheme(context) ? kWebProtoTextLight : kWebProtoTextDark));

  /// 延迟三档颜色（网页版阈值：<250 绿、≤600 黄、>600 与 -1 红）。
  static Color webLatGood(BuildContext context) =>
      isLightTheme(context) ? kWebLatGoodLight : kWebLatGoodDark;
  static Color webLatMid(BuildContext context) =>
      isLightTheme(context) ? kWebLatMidLight : kWebLatMidDark;
  static Color webLatBad(BuildContext context) =>
      isLightTheme(context) ? kWebLatBadLight : kWebLatBadDark;

  // ------------------------------------------------------------------
  // kav2：正文字体——用户明确要求“黑色粗体”（深色下白色粗体），
  // 字体颜色不与背景相近。这是用户对网页版 400/600 字重体系的明确
  // 覆盖，首页正文一律用这套字重与字色。
  // ------------------------------------------------------------------
  static const FontWeight kFontWeightBody = FontWeight.w700;
  static const FontWeight kFontWeightSecondary = FontWeight.w600;

  /// 正文主色：浅色纯黑、深色纯白。
  static Color bodyTextColor(BuildContext context) =>
      appearanceTheme()?.text ??
      (isLightTheme(context) ? Colors.black : Colors.white);

  /// 选中行/选中胶囊的文字色：浅色纯黑、深色纯白（绿底上对比度足够）。
  static Color selectedTextColor(BuildContext context) =>
      accentColor(context).computeLuminance() > 0.45
          ? Colors.black
          : Colors.white;

  // ------------------------------------------------------------------
  // kav2：字体大小倍率（设置页“界面”组“字体大小”，默认 1.0）。
  // scaledFontSize(基准字号) 供表格/九宫格/胶囊/状态栏调用；改了设置
  // 后首页重建即生效，不用重启。
  // ------------------------------------------------------------------
  static double get fontScale => SettingManager.getConfig().ui.fontScale;

  static double scaledFontSize(double base) => base * fontScale;

  /// “所有”分组的哨兵 id（网页版胶囊“所有”：显示全部节点）。
  static const String kAllGroupsId = "__all__";

  static const String kThemeSystem = "system";
  static const String kThemeLight = "light";
  static const String kThemeDark = "dark";

  // kav2 新增配色：只在设置页选择，首页不放主题栏。
  // 深色青为默认配色（v2rayN 深色风格），其余为深色绿、深蓝。
  static const String kThemeDarkTeal = "dark_teal";
  static const String kThemeDarkGreen = "dark_green";
  static const String kThemeDarkBlue = "dark_blue";

  static const BorderRadiusGeometry kBorderRadius = BorderRadius.all(
    Radius.circular(0),
  );
}
