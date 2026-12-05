// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 注意：签名逻辑原作者未公开，这里是保守实现——不加签、不发真实请求，
// 只按调用方约定的参数/返回值形状返回空值，避免编造数据。

import 'package:tuple/tuple.dart';

abstract final class AppUrlUtilsPrivate {
  /// 调用方：lib/app/utils/app_url_utils.dart。
  /// 原实现会对 params 做签名后拼成 query 字符串；原签名算法未公开，
  /// 这里只把原 params 原样拼成 query 字符串返回，不加签。
  static String signQueryParams(
    String version,
    int bodyLen,
    Map<String, dynamic> params,
  ) {
    if (params.isEmpty) {
      return "";
    }
    return params.entries.map((e) => "${e.key}=${e.value}").join("&");
  }

  /// 调用方：lib/app/modules/remote_config_manager.dart（_loadConfig/_check）。
  /// 返回值赋给 RemoteConfig.lifelineMap（`Map<String, List<String>>`）。
  /// 原解析逻辑未公开，保守返回空 Map。
  static Future<Map<String, List<String>>> parseLifeline(
    String name,
    dynamic lifeline,
  ) async {
    return {};
  }
}

/// 调用方：lib/app/modules/board_provider_manager.dart、
/// lib/app/modules/board_provider_notice_manager.dart。
/// 三个函数都返回 Tuple3<主 URL, 备用 URL, 请求 body>（调用方取
/// .item1/.item2/.item3，其中 item3 传给 HttpUtils.httpPostRequest 的
/// String body 参数）；原 URL/body 生成逻辑未公开，保守返回空值，
/// 调用方拿到空 URL 后请求会失败并走原有的失败分支，不编造真实地址。
abstract final class BoardProviderPrivate {
  static Tuple3<String, String, String> getBycodeUrlAndBody({
    required String app,
    required String version,
    required String did,
    required String code,
  }) {
    return const Tuple3("", "", "");
  }

  static Tuple3<String, String, String> getNotifyIntegrationUrlAndBody({
    required String app,
    required String version,
    required String did,
    required String url,
    required String type,
  }) {
    return const Tuple3("", "", "");
  }

  static Tuple3<String, String, String> getNoticePushUrlAndBody({
    required String app,
    required String version,
    required String did,
    required String pid,
  }) {
    return const Tuple3("", "", "");
  }
}
