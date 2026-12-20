// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。

import 'dart:io';

import 'package:kav2/app/modules/setting_manager.dart';

class _Kav2HttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final HttpClient client = super.createHttpClient(context);
    // 与 HttpUtils._certificateCheck 一致：默认验证书，设置里打开
    // allowInsecureCertificate（自签订阅）才放行（aa 2026-12-20）。
    client.badCertificateCallback =
        (X509Certificate cert, String host, int port) =>
            SettingManager.getConfig().allowInsecureCertificate;
    return client;
  }
}

/// HttpOverrides 安装工具：main() 启动最先调用。
class HttpOverridesUtils {
  static void install() {
    HttpOverrides.global = _Kav2HttpOverrides();
  }
}
