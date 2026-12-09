import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/url_launcher_utils.dart';
import 'package:kav2/screens/inapp_webview_screen.dart';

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
    final dataUri =
        'data:text/html;charset=utf-8;base64,${base64Encode(utf8.encode(html))}';
    return loadUrl(
      context,
      dataUri,
      viewTag,
      title: title,
      useInappWebViewForPC: true,
    );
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
