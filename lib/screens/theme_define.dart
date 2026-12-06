import 'package:flutter/material.dart';
import 'package:karing/app/modules/setting_manager.dart';

/// karing-v2：主题色 7 种拾取器里的一种（网页版效果图同款：主色/悬停色/亮色）。
class ThemeAccentInfo {
  const ThemeAccentInfo(this.key, this.name, this.main, this.hover, this.light);

  final String key;
  final String name;
  final Color main;
  final Color hover;
  final Color light;
}

class ThemeDefine {
  static const kColorBlue = Colors.blue;
  static final kColorBlueWithAlpha = Colors.blue[400];
  static const kColorGrey = Colors.grey;
  static const kColorGreenBright = Color.fromARGB(255, 8, 199, 15);

  /// karing-v2：主题色 7 种（网页版效果图同款，点色板立即全站换色）。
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

  /// karing-v2：首页选中项的主题色（网页版效果图：默认主题绿 #43a047，
  /// 选中行/胶囊/激活按钮都用实心主题色底）。
  /// 浅色和深色都用用户在设置页选的主题色；深色下选中行文字仍为白色、
  /// 浅色下为深色文字（见 home_screen_widgets.dart，那边不动）。
  static Color accentColor(BuildContext context) {
    return accentInfo(SettingManager.getConfig().ui.themeAccent).main;
  }

  /// karing-v2：九宫格卡片宽度（网页版效果图：默认 164、紧凑 120、宽松 198，
  /// 自定义滑块范围 105–340）。
  static const double kGridCardWidthDefault = 164;
  static const double kGridCardWidthCompact = 120;
  static const double kGridCardWidthLoose = 198;
  static const double kGridCardWidthMin = 105;
  static const double kGridCardWidthMax = 340;

  // ------------------------------------------------------------------
  // karing-v2：网页版效果图色板（唯一标准，index.html :root 与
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
      isLightTheme(context) ? kWebBgLight : kWebBgDark;
  static Color webPanel(BuildContext context) =>
      isLightTheme(context) ? kWebPanelLight : kWebPanelDark;
  static Color webToolbar(BuildContext context) =>
      isLightTheme(context) ? kWebToolbarLight : kWebToolbarDark;
  static Color webRowAlt(BuildContext context) =>
      isLightTheme(context) ? kWebRowAltLight : kWebRowAltDark;
  static Color webRowHover(BuildContext context) =>
      isLightTheme(context) ? kWebRowHoverLight : kWebRowHoverDark;
  static Color webThead(BuildContext context) =>
      isLightTheme(context) ? kWebTheadLight : kWebTheadDark;
  static Color webBorder(BuildContext context) =>
      isLightTheme(context) ? kWebBorderLight : kWebBorderDark;
  static Color webBorderSoft(BuildContext context) =>
      isLightTheme(context) ? kWebBorderSoftLight : kWebBorderSoftDark;
  static Color webDim(BuildContext context) =>
      isLightTheme(context) ? kWebDimLight : kWebDimDark;
  static Color webProtoBg(BuildContext context) =>
      isLightTheme(context) ? kWebProtoBgLight : kWebProtoBgDark;
  static Color webProtoText(BuildContext context) =>
      isLightTheme(context) ? kWebProtoTextLight : kWebProtoTextDark;

  /// 延迟三档颜色（网页版阈值：<250 绿、≤600 黄、>600 与 -1 红）。
  static Color webLatGood(BuildContext context) =>
      isLightTheme(context) ? kWebLatGoodLight : kWebLatGoodDark;
  static Color webLatMid(BuildContext context) =>
      isLightTheme(context) ? kWebLatMidLight : kWebLatMidDark;
  static Color webLatBad(BuildContext context) =>
      isLightTheme(context) ? kWebLatBadLight : kWebLatBadDark;

  // ------------------------------------------------------------------
  // karing-v2：正文字体——用户明确要求“黑色粗体”（深色下白色粗体），
  // 字体颜色不与背景相近。这是用户对网页版 400/600 字重体系的明确
  // 覆盖，首页正文一律用这套字重与字色。
  // ------------------------------------------------------------------
  static const FontWeight kFontWeightBody = FontWeight.w700;
  static const FontWeight kFontWeightSecondary = FontWeight.w600;

  /// 正文主色：浅色纯黑、深色纯白。
  static Color bodyTextColor(BuildContext context) =>
      isLightTheme(context) ? Colors.black : Colors.white;

  /// 选中行/选中胶囊的文字色：浅色纯黑、深色纯白（绿底上对比度足够）。
  static Color selectedTextColor(BuildContext context) =>
      isLightTheme(context) ? Colors.black : Colors.white;

  // ------------------------------------------------------------------
  // karing-v2：字体大小倍率（设置页“界面”组“字体大小”，默认 1.0）。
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

  // karing-v2 新增配色：只在设置页选择，首页不放主题栏。
  // 深色青为默认配色（v2rayN 深色风格），其余为深色绿、深蓝。
  static const String kThemeDarkTeal = "dark_teal";
  static const String kThemeDarkGreen = "dark_green";
  static const String kThemeDarkBlue = "dark_blue";

  static const BorderRadiusGeometry kBorderRadius = BorderRadius.all(
    Radius.circular(0),
  );
}
