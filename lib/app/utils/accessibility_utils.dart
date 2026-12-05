// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// ignore_for_file: unused_catch_stack

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// 无障碍开关工具。
///
/// 调用方只用到三个静态成员：读取/设置一个进程内开关，以及在开关打开时
/// 向屏幕阅读器播报一条文本。开关本身只保存在内存里：原实现是否落盘未知，
/// 仓库里没有任何调用方把 SettingConfig 的 `accessibility` 字段同步进来，
/// 因此这里不臆测持久化逻辑，只做内存开关 + 播报守卫。
class AccessibilityUtils {
  static bool _enabled = false;

  static bool getAccessibilityEnabled() {
    return _enabled;
  }

  static void setAccessibilityEnabled(bool value) {
    _enabled = value;
  }

  static void announce(BuildContext context, String message) {
    if (!_enabled || message.isEmpty) {
      return;
    }
    final TextDirection direction =
        Directionality.maybeOf(context) ?? TextDirection.ltr;
    SemanticsService.sendAnnouncement(View.of(context), message, direction);
  }
}
