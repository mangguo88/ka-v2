import 'dart:io';

import 'package:flutter/material.dart';
import 'package:kav2/screens/theme_data_dark.dart';
import 'package:kav2/screens/theme_data_light.dart';
import 'package:kav2/screens/theme_define.dart';

class Themes with ChangeNotifier {
  String _theme = '';
  void setTheme(String theme, bool notify) {
    if (_theme == theme) {
      return;
    }
    switch (theme) {
      case ThemeDefine.kThemeSystem:
      case ThemeDefine.kThemeLight:
      case ThemeDefine.kThemeDark:
      case ThemeDefine.kThemeDarkTeal:
      case ThemeDefine.kThemeDarkGreen:
      case ThemeDefine.kThemeDarkBlue:
        _theme = theme;
      default:
        return;
    }
    if (!notify) {
      return;
    }

    notifyListeners();
  }

  void refresh() => notifyListeners();

  String theme() {
    return _theme;
  }


  ThemeData? _appearanceData(BuildContext context) {
    final t = ThemeDefine.appearanceTheme();
    if (t == null) return null;
    final base = t.dark
        ? ThemeDataDark.theme(context)
        : ThemeDataLight.theme(context);
    final accent = ThemeDefine.accentColor(context);
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: t.dark ? Brightness.dark : Brightness.light,
      primary: accent,
      surface: t.bg,
      surfaceContainerLow: t.panel,
      secondaryContainer: t.toolbar,
      onSurface: t.text,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(t.radius),
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: t.bg,
      cardTheme: CardThemeData(color: t.panel, shape: shape),
      dialogTheme: DialogThemeData(backgroundColor: t.panel, shape: shape),
      popupMenuTheme: PopupMenuThemeData(color: t.panel, shape: shape),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(t.radius),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: shape),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: shape),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: shape),
      ),
      chipTheme: ChipThemeData(shape: shape),
    );
  }

  ThemeData getTheme(BuildContext context) {
    final appearance = _appearanceData(context);
    if (appearance != null) return appearance;
    var brightness = MediaQuery.platformBrightnessOf(context);
    switch (_theme) {
      case ThemeDefine.kThemeLight:
        return ThemeDataLight.theme(context);
      case ThemeDefine.kThemeDark:
        return ThemeDataDark.theme(context);
      case ThemeDefine.kThemeDarkTeal:
        return ThemeDataDark.themeTeal(context);
      case ThemeDefine.kThemeDarkGreen:
        return ThemeDataDark.themeGreen(context);
      case ThemeDefine.kThemeDarkBlue:
        return ThemeDataDark.themeBlue(context);
    }
    //ThemeDefine.kThemeSystem:
    return brightness == Brightness.dark
        ? ThemeDataDark.theme(context)
        : ThemeDataLight.theme(context);
  }

  Color? getThemeColor(BuildContext context) {
    final appearance = ThemeDefine.appearanceTheme();
    if (appearance != null) return appearance.bg;
    var brightness = MediaQuery.platformBrightnessOf(context);
    switch (_theme) {
      case ThemeDefine.kThemeLight:
        return ThemeDataLight.mainBgColor;
      case ThemeDefine.kThemeDark:
      case ThemeDefine.kThemeDarkTeal:
      case ThemeDefine.kThemeDarkGreen:
        return ThemeDataDark.mainBgColor;
      case ThemeDefine.kThemeDarkBlue:
        return const Color(0xFF0B1220);
    }
    // ThemeDefine.kThemeSystem:
    return brightness == Brightness.dark
        ? ThemeDataDark.mainBgColor
        : ThemeDataLight.mainBgColor;
  }

  Color getThemeInvertColor(BuildContext context) {
    var brightness = MediaQuery.platformBrightnessOf(context);
    switch (_theme) {
      case ThemeDefine.kThemeLight:
        return ThemeDataDark.mainBgColor;
      case ThemeDefine.kThemeDark:
      case ThemeDefine.kThemeDarkTeal:
      case ThemeDefine.kThemeDarkGreen:
      case ThemeDefine.kThemeDarkBlue:
        return ThemeDataLight.mainBgColor;
    }
    // ThemeDefine.kThemeSystem:
    return brightness == Brightness.dark
        ? ThemeDataLight.mainBgColor
        : ThemeDataDark.mainBgColor;
  }

  ThemeMode themeMode() {
    final appearance = ThemeDefine.appearanceTheme();
    if (appearance != null) {
      return appearance.dark ? ThemeMode.dark : ThemeMode.light;
    }
    switch (_theme) {
      case ThemeDefine.kThemeSystem:
        return ThemeMode.system;
      case ThemeDefine.kThemeLight:
        return ThemeMode.light;
      case ThemeDefine.kThemeDark:
      case ThemeDefine.kThemeDarkTeal:
      case ThemeDefine.kThemeDarkGreen:
      case ThemeDefine.kThemeDarkBlue:
        return ThemeMode.dark;
    }
    return ThemeMode.light;
  }

  ThemeData themeData(BuildContext context) {
    final appearance = _appearanceData(context);
    if (appearance != null) return appearance;
    var brightness = MediaQuery.platformBrightnessOf(context);
    switch (_theme) {
      case ThemeDefine.kThemeSystem:
        return brightness == Brightness.dark
            ? ThemeDataDark.theme(context)
            : ThemeDataLight.theme(context);
      case ThemeDefine.kThemeLight:
        return ThemeDataLight.theme(context);
      case ThemeDefine.kThemeDark:
        return ThemeDataDark.theme(context);
      case ThemeDefine.kThemeDarkTeal:
        return ThemeDataDark.themeTeal(context);
      case ThemeDefine.kThemeDarkGreen:
        return ThemeDataDark.themeGreen(context);
      case ThemeDefine.kThemeDarkBlue:
        return ThemeDataDark.themeBlue(context);
    }
    return ThemeDataLight.theme(context);
  }

  Brightness? getStatusBarBrightness(BuildContext context) {
    if (Platform.isIOS) {
      var brightness = MediaQuery.platformBrightnessOf(context);
      switch (_theme) {
        case ThemeDefine.kThemeSystem:
          return brightness == Brightness.dark
              ? Brightness.dark
              : Brightness.light;
        case ThemeDefine.kThemeLight:
          return Brightness.light;
        case ThemeDefine.kThemeDark:
        case ThemeDefine.kThemeDarkTeal:
        case ThemeDefine.kThemeDarkGreen:
        case ThemeDefine.kThemeDarkBlue:
          return Brightness.dark;
      }
    }
    return null;
  }

  Brightness? getStatusBarIconBrightness(BuildContext context) {
    if (Platform.isAndroid) {
      var brightness = MediaQuery.platformBrightnessOf(context);
      switch (_theme) {
        case ThemeDefine.kThemeSystem:
          return brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark;
        case ThemeDefine.kThemeLight:
          return Brightness.dark;
        case ThemeDefine.kThemeDark:
        case ThemeDefine.kThemeDarkTeal:
        case ThemeDefine.kThemeDarkGreen:
        case ThemeDefine.kThemeDarkBlue:
          return Brightness.light;
      }
    }
    return null;
  }
}
