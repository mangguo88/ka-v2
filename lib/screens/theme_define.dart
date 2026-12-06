import 'package:flutter/material.dart';

class ThemeDefine {
  static const kColorBlue = Colors.blue;
  static final kColorBlueWithAlpha = Colors.blue[400];
  static const kColorGrey = Colors.grey;
  static const kColorGreenBright = Color.fromARGB(255, 8, 199, 15);

  /// karing-v2：首页选中项的主题色（网页版效果图：默认主题绿 #43a047，
  /// 选中行/胶囊/激活按钮都用实心主题色底）。
  /// 浅色下用效果图默认绿，深色下跟随当前主题的主色（深色青/深色绿/深蓝）。
  static Color accentColor(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.brightness == Brightness.light) {
      return const Color(0xFF43A047);
    }
    return theme.colorScheme.primary;
  }

  /// karing-v2：九宫格卡片宽度（网页版效果图：默认 164、紧凑 120、宽松 198，
  /// 自定义滑块范围 105–340）。
  static const double kGridCardWidthDefault = 164;
  static const double kGridCardWidthCompact = 120;
  static const double kGridCardWidthLoose = 198;
  static const double kGridCardWidthMin = 105;
  static const double kGridCardWidthMax = 340;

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
