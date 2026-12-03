// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// ignore_for_file: unused_catch_stack

import 'dart:io';

/// 系统信息工具。
class SystemUtils {
  /// 取系统路由表文本。
  ///
  /// 调用方（net_check_screen.dart）把它放进 `ReturnResult<String>` 展示，
  /// 因此返回 Future<String>。各平台用系统自带命令取；命令不存在或执行
  /// 失败时返回错误说明（不编造路由内容），iOS/Android 等无此命令的平台
  /// 返回空字符串。
  static Future<String> getRouteTable() async {
    try {
      late final ProcessResult result;
      if (Platform.isWindows) {
        result = await Process.run('route', ['print']);
      } else if (Platform.isMacOS) {
        result = await Process.run('netstat', ['-rn']);
      } else if (Platform.isLinux || Platform.isAndroid) {
        result = await Process.run('ip', ['route']);
        if (result.exitCode != 0) {
          result = await Process.run('netstat', ['-rn']);
        }
      } else {
        return '';
      }
      final String stdoutText = result.stdout?.toString() ?? '';
      if (stdoutText.isNotEmpty) {
        return stdoutText;
      }
      final String stderrText = result.stderr?.toString() ?? '';
      if (stderrText.isNotEmpty) {
        return stderrText;
      }
      return 'getRouteTable failed: exitCode=${result.exitCode}';
    } catch (e) {
      return 'getRouteTable error: $e';
    }
  }
}
