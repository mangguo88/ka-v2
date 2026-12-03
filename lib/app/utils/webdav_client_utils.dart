// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 调用方核对：lib/screens/backup_and_sync_webdav_screen.dart:341 connect、
// :387 list、:444 upload、:654 download、:685 delete；:353 处注释掉的
// isInnerError 未启用，本文件仍提供保守实现（恒返回 false，不跳过重试）。
// 结构与已恢复的 webdav_utils.dart（旧 webdav_client 版）对应，
// 客户端换成 pubspec 里的 webdav_client_plus（WebdavClient）。
// connect 首参为 getsocksLocalProxyUrl 返回的 "PROXY [auth@]127.0.0.1:端口"
// 字串（可为 null 表示直连），与 HttpClient.findProxy 返回值格式一致。

// ignore_for_file: unused_catch_stack
import 'dart:io';

import 'package:dio/io.dart';
import 'package:karing/app/runtime/return_result.dart';
import 'package:webdav_client_plus/webdav_client_plus.dart';

abstract final class WebdavClientUtils {
  static const String _prefix = "karing/";

  static Future<ReturnResult<WebdavClient>> connect(
    String? proxyUrl,
    String url,
    String user,
    String password,
  ) async {
    final WebdavClient client;
    if (user.trim().isEmpty && password.trim().isEmpty) {
      client = WebdavClient.noAuth(url: url.trim());
    } else {
      client = WebdavClient.basicAuth(
        url: url.trim(),
        user: user.trim(),
        pwd: password.trim(),
      );
    }
    if (proxyUrl != null && proxyUrl.isNotEmpty) {
      final String proxy = proxyUrl;
      client.setHttpClientAdapter(
        IOHttpClientAdapter(
          createHttpClient: () {
            final HttpClient httpClient = HttpClient()
              ..idleTimeout = const Duration(seconds: 3);
            httpClient.findProxy = (Uri uri) => proxy;
            return httpClient;
          },
        ),
      );
    }

    client.setHeaders({'accept-charset': 'utf-8'});

    // Set the connection server timeout time in milliseconds.
    client.setConnectTimeout(8000);

    // Test whether the service can connect
    try {
      await client.ping();
    } catch (err, stacktrace) {
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
    try {
      await client.mkdir(_prefix);
    } catch (err, stacktrace) {
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
    return ReturnResult(data: client);
  }

  static Future<ReturnResult<List<String>>> list(
    WebdavClient client,
  ) async {
    try {
      final list = await client.readDir(_prefix);
      final names = <String>[];
      for (final item in list) {
        if (item.isDir) continue;
        names.add(item.name);
      }
      return ReturnResult(data: names);
    } catch (err, stacktrace) {
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
  }

  static Future<ReturnResultError?> upload(
    WebdavClient client, {
    required String relativePath,
    required String localPath,
  }) async {
    try {
      await client.writeFile(
        localPath,
        _prefix + relativePath,
      );
    } catch (err, stacktrace) {
      return ReturnResultError(err.toString());
    }
    return null;
  }

  static Future<ReturnResultError?> delete(
    WebdavClient client,
    String relativePath,
  ) async {
    try {
      await client.remove(_prefix + relativePath);
    } catch (err, stacktrace) {
      return ReturnResultError(err.toString());
    }
    return null;
  }

  static Future<ReturnResultError?> download(
    WebdavClient client, {
    required String relativePath,
    required String localPath,
  }) async {
    try {
      await client.readFile(
        _prefix + relativePath,
        localPath,
      );
    } catch (err, stacktrace) {
      return ReturnResultError(err.toString());
    }
    return null;
  }

  /// 原实现语义未公开；保守返回 false，即不把任何错误判定为内网错误，
  /// 调用方会继续尝试下一个代理地址，不会提前中断重试。
  static bool isInnerError(String message) {
    return false;
  }
}
