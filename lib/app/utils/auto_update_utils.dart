// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 调用方核对：lib/app/modules/auto_update_manager.dart:12、
// lib/app/modules/remote_config_manager.dart:14 只 import，未引用本文件任何符号；
// 两处版本比较实际走 VersionCompareUtils，本文件只提供基于它的最小版本比较辅助。

import 'package:karing/app/utils/version_compare_utils.dart';

abstract final class AutoUpdateUtils {
  /// 当前版本是否低于最新版本（有新版本返回 true）。
  /// 任一版本号为空或无法解析时返回 false，不抛异常。
  static bool hasNewVersion(String currentVersion, String latestVersion) {
    if (currentVersion.isEmpty || latestVersion.isEmpty) {
      return false;
    }
    try {
      return VersionCompareUtils.compareVersion(
            currentVersion,
            latestVersion,
          ) <
          0;
    } catch (_) {
      return false;
    }
  }

  /// 当前版本是否大于等于给定版本。
  /// 任一版本号为空或无法解析时返回 false，不抛异常。
  static bool isCurrentNewerOrEqual(
    String currentVersion,
    String latestVersion,
  ) {
    if (currentVersion.isEmpty || latestVersion.isEmpty) {
      return false;
    }
    try {
      return VersionCompareUtils.compareVersion(
            currentVersion,
            latestVersion,
          ) >=
          0;
    } catch (_) {
      return false;
    }
  }
}
