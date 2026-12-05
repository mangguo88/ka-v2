// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。

import 'package:flutter/material.dart';

/// 进程图标工具。
class IconUtils {
  /// 取 Windows 进程的图标。
  ///
  /// 调用方（net_connections_screen.dart）只在 Windows 分支调用，返回值
  /// 为 `Future<Image?>`，null 表示无图标。
  /// 保守实现返回 null：调用方传入的只是进程名（netstat2 口径，见
  /// NetConnectionStateIn.process），无法直接定位可执行文件，原实现
  /// 如何从进程名解析图标未知，这里不编造图标。调用方已有无图标回退
  /// （Future.value(null)）。
  static Future<Image?> getProcessIcon(String process) async {
    return null;
  }
}
