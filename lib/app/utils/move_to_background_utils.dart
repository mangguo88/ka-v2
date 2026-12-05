// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// ignore_for_file: unused_catch_stack

import 'dart:io';

import 'package:move_to_background/move_to_background.dart';

/// 把应用切到后台的工具。
///
/// 插件 API 已按 pubspec 锁定的 KaringX fork
/// （ref 9720fa00946af134caf04b05702230d4329f857f）核对：
/// `MoveToBackground.moveTaskToBack()`，`Future<void>`，通道名
/// 'move_to_background'。该插件只实现 Android/iOS，其它平台直接跳过。
class MoveToBackgroundUtils {
  /// 切到后台。调用方常传 duration: Duration(milliseconds: 300)，
  /// 即先等指定时间再切后台；不传则立即切。
  static Future<void> moveToBackground({Duration? duration}) async {
    try {
      if (duration != null) {
        await Future.delayed(duration);
      }
      if (Platform.isAndroid || Platform.isIOS) {
        await MoveToBackground.moveTaskToBack();
      }
    } catch (_) {}
  }
}
