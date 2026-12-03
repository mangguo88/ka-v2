// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 调用方核对：lib/screens/perapp_macos_screen.dart:77 getProcessList、
// :104 getProcessIcon、:61-62 用 .name/.identifier、:85 用 .hasIcon；
// lib/screens/net_connections_screen.dart:372 getProcessList、
// :398 getProcessIcon(_macosProcessInfoList, connection.process)。
// getProcessList 语义为“可供分应用选择的应用列表”，最小实现扫描
// /Applications 与 ~/Applications 下的 .app，读 Info.plist（XML 形式）
// 取 CFBundleIdentifier/CFBundleName；读不到有效 identifier 的不收入
// 列表（不编造 identifier）。非 macOS 返回空列表，不崩溃。
// 图标（.icns）解析未实现：hasIcon 恒为 false，getProcessIcon 恒返回 null。

// ignore_for_file: unused_catch_stack
import 'dart:io';

import 'package:flutter/material.dart';

class MacosProcessInfo {
  String name;
  String identifier;
  bool hasIcon;

  MacosProcessInfo({
    this.name = "",
    this.identifier = "",
    this.hasIcon = false,
  });
}

abstract final class ProcessUtilsMacos {
  static String? _plistString(String content, String key) {
    final RegExp reg = RegExp(
      "<key>$key</key>\\s*<string>([^<]*)</string>",
    );
    return reg.firstMatch(content)?.group(1)?.trim();
  }

  static Future<List<MacosProcessInfo>> getProcessList() async {
    if (!Platform.isMacOS) {
      return [];
    }
    final List<MacosProcessInfo> result = [];
    final Set<String> seen = {};
    try {
      final List<String> appDirs = ["/Applications"];
      final String? home = Platform.environment["HOME"];
      if (home != null && home.isNotEmpty) {
        appDirs.add("$home/Applications");
      }
      for (final String dir in appDirs) {
        final Directory directory = Directory(dir);
        if (!await directory.exists()) {
          continue;
        }
        await for (final FileSystemEntity entity in directory.list()) {
          try {
            if (entity is! Directory) {
              continue;
            }
            if (!entity.path.endsWith(".app")) {
              continue;
            }
            final File plist = File(
              "${entity.path}/Contents/Info.plist",
            );
            if (!await plist.exists()) {
              continue;
            }
            final String content = await plist.readAsString();
            final String? identifier = _plistString(
              content,
              "CFBundleIdentifier",
            );
            if (identifier == null || identifier.isEmpty) {
              continue;
            }
            if (!seen.add(identifier)) {
              continue;
            }
            String name =
                _plistString(content, "CFBundleName") ??
                _plistString(content, "CFBundleDisplayName") ??
                "";
            if (name.isEmpty) {
              final String base = entity.path.split("/").last;
              name = base.endsWith(".app")
                  ? base.substring(0, base.length - 4)
                  : base;
            }
            result.add(
              MacosProcessInfo(
                name: name,
                identifier: identifier,
                hasIcon: false,
              ),
            );
          } catch (_) {
            continue;
          }
        }
      }
    } catch (_) {}
    result.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return result;
  }

  /// 最小实现未解析 .icns 图标，恒返回 null（调用方已处理 null）。
  static Future<Image?> getProcessIcon(
    List<MacosProcessInfo> processList,
    String identifier,
  ) async {
    return null;
  }
}
