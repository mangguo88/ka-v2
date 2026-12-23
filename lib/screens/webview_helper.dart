
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/url_launcher_utils.dart';
import 'package:kav2/screens/inapp_webview_screen.dart';
import 'package:kav2/screens/richtext_viewer.screen.dart';

class WebviewHelper {
  /// karing-v2：读本地 HTML 资源文件（如隐私政策），base64 后以 data: URI
  /// 走原 WebView 展示（aa 2026-12-09：隐私政策改成本地内容，karing、
  /// V2Ray 点了跳 GitHub）。不走远程 URL，不用改 InAppWebViewScreen。
  static Future<bool> loadLocalHtml(
    BuildContext context,
    String assetPath,
    String viewTag, {
    String? title,
  }) async {
    String html;
    try {
      html = await rootBundle.loadString(assetPath);
    } catch (e) {
      return false;
    }
    if (!context.mounted) {
      return false;
    }
    // WebView 加载 data: URI 在部分平台显示空白，改走原生文本页。
    var text = html
        .replaceAll(RegExp(r"<style[\s\S]*?</style>"), "")
        .replaceAll(RegExp(r"<head[\s\S]*?</head>"), "")
        // karing-v2：标题不带 # 号显示（aa 2026-12-23）。
        .replaceAll(RegExp(r"<h1[^>]*>"), "")
        .replaceAll(RegExp(r"<h2[^>]*>"), "")
        .replaceAll(RegExp(r"</(h1|h2|p|li|div)>"), "\n\n")
        .replaceAll(RegExp(r"<br[^>]*>"), "\n")
        .replaceAll(RegExp(r"<[^>]+>"), "")
        .replaceAll("&amp;", "&")
        .replaceAll("&lt;", "<")
        .replaceAll("&gt;", ">")
        .trim();
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: RichtextViewScreen.routeSettings(),
        builder: (context) =>
            RichtextViewScreen(title: title ?? "", file: "", content: text),
      ),
    );
    return true;
  }

  static Future<bool> loadUrl(
    BuildContext context,
    String url,
    String viewTag, {
    String? title,
    bool useInappWebViewForPC = false,
    bool inappWebViewOpenExternal = false,
    Map<String, String>? headers,
    Map<String, String>? cookies,
    Map<String, String>? localStorage,
  }) async {
    if (PlatformUtils.isPC()) {
      if (!useInappWebViewForPC) {
        ReturnResultError? error = await UrlLauncherUtils.loadUrl(url);
        return error != null;
      }
    }

    if (await InAppWebViewScreen.makeSureEnvironmentCreated()) {
      if (!context.mounted) {
        return true;
      }

      await Navigator.push(
        context,
        MaterialPageRoute(
          settings: InAppWebViewScreen.routeSettings(viewTag),
          builder: (context) => InAppWebViewScreen(
            title: title ?? "",
            url: url,
            showOpenExternal: inappWebViewOpenExternal,
            headers: headers,
            cookies: cookies,
            localStorage: localStorage,
          ),
        ),
      );
      return true;
    }
    ReturnResultError? error = await UrlLauncherUtils.loadUrl(url);
    return error != null;
  }
}
