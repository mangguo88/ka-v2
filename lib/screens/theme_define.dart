import 'package:flutter/material.dart';

class ThemeDefine {
  static const kColorBlue = Colors.blue;
  static final kColorBlueWithAlpha = Colors.blue[400];
  static const kColorGrey = Colors.grey;
  static const kColorGreenBright = Color.fromARGB(255, 8, 199, 15);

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
