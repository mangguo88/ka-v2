import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';

abstract final class AppUtils {
  static Future<String> getPackgetVersion() async {
    try {
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      // karing-v2: CI builds already carry the build number as the
      // last version component (1.2.27.<build>); don't duplicate it.
      // Windows: productVersion has no "+<build>", so buildNumber is
      // empty and version already is 1.2.27.<build> — appending
      // ".<empty>" gave a trailing dot and failed startup validation.
      String version = packageInfo.version.trim().replaceAll("+", ".");
      while (version.endsWith(".")) {
        version = version.substring(0, version.length - 1);
      }
      final buildNumber = packageInfo.buildNumber.trim();
      if (buildNumber.isEmpty || version.endsWith(".$buildNumber")) {
        return version;
      }
      return "$version.$buildNumber";
    } catch (e) {
      return getBuildinVersion();
    }
  }

  static String getName() {
    return "KA-V2";
  }

  static String getReleaseVersion() {
    List<String> v = getBuildinVersion().split(".");
    return "${v[0]}.${v[1]}.${v[2]}+${v[3]}";
  }

  static String getBuildinVersion() {
    return "1.2.27.3004";
  }

  static String getId() {
    // karing-v2: Android applicationId is com.mangguo.kav2;
    // per-app lists must match the real package (2026-12-16).
    if (Platform.isAndroid) {
      return "com.mangguo.kav2";
    }
    return "com.nebula.karing";
  }

  static String getGroupId() {
    return "group.com.nebula.karing";
  }

  static String getBundleId() {
    if (Platform.isIOS || Platform.isMacOS) {
      return "com.nebula.karing.karingService";
    }
    return "";
  }

  static String getICloudContainerId() {
    return "iCloud.com.nebula.karing";
  }

  static String getTermsOfServiceUrl() {
    switch (Platform.operatingSystem) {
      case "android":
        return "https://play.google.com/intl/en-US_us/about/play-terms/index.html";
      case "ios":
      case "macos":
        return "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";
      default:
        return "";
    }
  }
}
