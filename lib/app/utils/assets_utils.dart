import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;

abstract class AssetsUtils {
  static Future<bool> copyTo(String key, String savePath) async {
    final bytes = await rootBundle.load(key);
    final file = File(savePath);
    await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return await file.exists();
  }

  static String userAgreementPath({bool isChinese = false}) {
    return isChinese
        ? 'assets/txts/user_agreement_cn.txt'
        : 'assets/txts/user_agreement_en.txt';
  }

  static String privacyPolicyPath() {
    return 'assets/txts/privacy_policy_en.txt';
  }

  static Future<String> loadUserAgreement(bool isChinese) async {
    final path = userAgreementPath(isChinese: isChinese);
    try {
      return await rootBundle.loadString(path, cache: false);
    } catch (err) {
      return "loading $path failed: $err";
    }
  }
}
