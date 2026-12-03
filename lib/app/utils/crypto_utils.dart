// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。

import 'dart:io';

import 'package:crypto/crypto.dart';

abstract final class CryptoUtils {
  /// 调用方：lib/app/modules/auto_update_manager.dart。
  /// 计算下载文件的 SHA-256（小写十六进制）；文件不存在或读取失败时返回 null，
  /// 调用方对 null 的处理是不做校验直接继续。
  static Future<String?> getFileSha256(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return null;
      }
      final bytes = await file.readAsBytes();
      return sha256.convert(bytes).toString();
    } catch (_) {
      return null;
    }
  }
}
