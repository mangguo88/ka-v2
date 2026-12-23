import 'dart:ui';

import 'package:flutter_single_instance/flutter_single_instance.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:screen_retriever/screen_retriever.dart';

class WindowBounds {
  static bool _windowBoundsDirty = false;

  // Restores the window to its last saved position/size
  static Future<bool> loadWindowBounds() async {
    final windowConfig = SettingManager.getConfig().window;
    if (windowConfig.width <= 0 || windowConfig.height <= 0) {
      return false;
    }
    if (windowConfig.x < 0) {
      windowConfig.x = 0;
    }
    if (windowConfig.y < 0) {
      windowConfig.y = 0;
    }
    // karing-v2：默认打开版面（aa 2026-12-23）：存的宽度比默认
    // 1080 窄时打开自动拉到默认宽，表格全部内容+右侧栏刚好显示；
    // 打开后仍可手动拉窄（最小宽不变）。
    if (windowConfig.width <
        SettingConfigItemWindow.kDefaultWindowSize.width) {
      windowConfig.width = SettingConfigItemWindow.kDefaultWindowSize.width;
    }
    if (windowConfig.height < SettingConfigItemWindow.kMinWindowSize.height) {
      windowConfig.height = SettingConfigItemWindow.kMinWindowSize.height;
    }
    final bounds = Rect.fromLTWH(
      windowConfig.x,
      windowConfig.y,
      windowConfig.width,
      windowConfig.height,
    );
    try {
      final displays = await screenRetriever.getAllDisplays();
      final fitsAnyDisplay = displays.any((display) {
        final visiblePosition = display.visiblePosition ?? Offset.zero;
        final visibleSize = display.visibleSize ?? display.size;
        return (visiblePosition & visibleSize).overlaps(bounds);
      });
      if (!fitsAnyDisplay) {
        return false;
      }
    } catch (err) {
      return false;
    }

    await windowManager.setBounds(bounds);
    return true;
  }

  static Future<void> saveWindowBounds() async {
    if (!_windowBoundsDirty) {
      return;
    }
    _windowBoundsDirty = false;
    await SettingManager.save();
  }

  static Future<void> updateWindowBounds() async {
    if (!PlatformUtils.isPC()) {
      return;
    }
    final bounds = await windowManager.getBounds();
    if (bounds.width < SettingConfigItemWindow.kMinWindowSize.width - 1 ||
        bounds.height < SettingConfigItemWindow.kMinWindowSize.height - 1) {
      return;
    }
    if (bounds.left <= -SettingConfigItemWindow.kMinWindowSize.width - 1 ||
        bounds.top <= -SettingConfigItemWindow.kMinWindowSize.height - 1) {
      return;
    }
    final windowConfig = SettingManager.getConfig().window;
    windowConfig.x = bounds.left;
    windowConfig.y = bounds.top;
    windowConfig.width = bounds.width;
    windowConfig.height = bounds.height;
    _windowBoundsDirty = true;
  }
}
