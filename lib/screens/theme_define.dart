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
