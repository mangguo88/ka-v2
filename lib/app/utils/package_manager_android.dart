// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 调用方核对：lib/screens/packageid_multi_select_android_screen.dart:95
// getInstalledPackages(onValid:)、:104 kAndroidFlagSystem、:138 kRemoved、
// :144-146 sortByName、:165 getInstalledPackageIcon；
// lib/screens/perapp_android_screen.dart:86、:113、:131、:137-139、:158 同上；
// lib/screens/net_connections_screen.dart:367、:382 同上（无参调用）；
// lib/screens/diversion_group_custom_edit_screen.dart:69 只用 List<PackageInfoEx>。
// PackageInfo/PackageInfoImpl 的关系：android_package_manager 包只导出
// 抽象类 PackageInfo（impl 不导出），调用方写的 PackageInfoImpl(包名)
// 在本仓库无定义，故由本文件定义；PackageInfoEx 亦然。
// 非安卓平台一律返回空列表/空图标，不崩溃。

// ignore_for_file: unused_catch_stack
import 'dart:io';
import 'dart:typed_data';

import 'package:android_package_manager/android_package_manager.dart';
import 'package:flutter/material.dart';

/// 仅由包名构造的最小 PackageInfo（应用信息未知），供“已卸载/不存在”
/// 的包名占位用，对应调用方 PackageInfoImpl(papp) 的写法。
class PackageInfoImpl extends PackageInfo {
  PackageInfoImpl(String packageName)
    : super(
        installLocation: AndroidInstallLocation.unspecified,
        packageName: packageName,
      );
}

/// 调用方使用的条目：原始包信息 + 显示名 + 缓存的图标。
class PackageInfoEx {
  PackageInfo info;
  String name;
  Image? icon;

  PackageInfoEx({PackageInfo? info, this.name = "", this.icon})
    : info = info ?? PackageInfoImpl("");
}

abstract final class PackageManagerAndroid {
  /// android.content.pm.ApplicationInfo.FLAG_SYSTEM
  static const int kAndroidFlagSystem = 1;

  /// 已卸载（列表中不存在）的包名占位显示名。
  /// 注意：原值未公开，此处为最小实现占位，如与原版不一致只影响占位文案。
  static const String kRemoved = "(removed)";

  static int sortByName(PackageInfoEx a, PackageInfoEx b) {
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  /// 取已安装应用列表；[onValid] 返回 false 的包会被跳过。
  /// 非安卓平台返回空列表；取应用名失败时回落为包名；全程不抛异常。
  static Future<List<PackageInfoEx>> getInstalledPackages({
    bool Function(PackageInfo)? onValid,
  }) async {
    if (!Platform.isAndroid) {
      return [];
    }
    final List<PackageInfoEx> result = [];
    try {
      final AndroidPackageManager pm = AndroidPackageManager();
      final List<PackageInfo>? packages = await pm.getInstalledPackages();
      if (packages == null) {
        return result;
      }
      for (final PackageInfo info in packages) {
        final String? packageName = info.packageName;
        if (packageName == null || packageName.isEmpty) {
          continue;
        }
        if (onValid != null && !onValid(info)) {
          continue;
        }
        String name = packageName;
        try {
          name =
              await pm.getApplicationLabel(packageName: packageName) ?? name;
        } catch (_) {}
        result.add(PackageInfoEx(info: info, name: name));
      }
    } catch (_) {}
    return result;
  }

  /// 取指定包的图标；先用列表中已缓存的图标，取不到时走系统接口。
  /// 非安卓平台或取不到时返回 null，不抛异常。
  static Future<Image?> getInstalledPackageIcon(
    List<PackageInfoEx> packages,
    String packageName,
  ) async {
    if (!Platform.isAndroid) {
      return null;
    }
    try {
      PackageInfoEx? found;
      for (final PackageInfoEx item in packages) {
        if (item.info.packageName == packageName) {
          found = item;
          break;
        }
      }
      if (found != null && found.icon != null) {
        return found.icon;
      }
      final Uint8List? bytes = await AndroidPackageManager()
          .getApplicationIcon(packageName: packageName);
      if (bytes == null || bytes.isEmpty) {
        return null;
      }
      final Image image = Image.memory(bytes);
      if (found != null) {
        found.icon = image;
      }
      return image;
    } catch (_) {
      return null;
    }
  }
}
