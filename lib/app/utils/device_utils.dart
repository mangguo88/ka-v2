// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// ignore_for_file: unused_catch_stack

import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

/// 设备相关工具。
class DeviceUtils {
  /// 方向控制是否应禁用。
  ///
  /// 返回 true 时，调用方（main.dart、settings_screen.dart、tv_mode_screen.dart）
  /// 会隐藏“自动旋转”开关、跳过 SystemChrome.setPreferredOrientations。
  /// 电视设备（Android TV / Leanback）方向固定，改方向没有意义；桌面端
  /// （Windows/macOS/Linux）没有屏幕方向的概念。电视判定逻辑与
  /// SettingConfigItemUI.maybeTv()（setting_manager.dart）一致。
  static Future<bool> disableOrientation() async {
    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      return true;
    }
    if (Platform.isAndroid) {
      try {
        final deviceInfo = await DeviceInfoPlugin().deviceInfo;
        if (deviceInfo is AndroidDeviceInfo) {
          final systemFeatures = deviceInfo.systemFeatures;
          if (systemFeatures.contains("android.hardware.type.television") ||
              systemFeatures.contains("android.software.leanback")) {
            return true;
          }
        }
      } catch (_) {}
    }
    return false;
  }
}
