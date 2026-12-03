// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。

import 'dart:io';

class _KaringHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final HttpClient client = super.createHttpClient(context);
    // 与 HttpUtils._certificateCheck（http_utils.dart）一致：接受所有证书。
    // 该策略是仓库现有行为的全局化（main.dart 启动时安装，供 http 包
    // 默认客户端、图片加载等未单独设 badCertificateCallback 的请求使用）。
    client.badCertificateCallback =
        (X509Certificate cert, String host, int port) => true;
    return client;
  }
}

/// HttpOverrides 安装工具：main() 启动最先调用。
class HttpOverridesUtils {
  static void install() {
    HttpOverrides.global = _KaringHttpOverrides();
  }
}
