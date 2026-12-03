// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 注意：原文件应包含 Sentry 的 DSN 及初始化逻辑，但 DSN 未公开，
// 这里不编造任何真实 DSN，init 为空实现（即不上报），避免把假数据写成真数据。

abstract final class SentryUtilsPrivate {
  /// 调用方：lib/main.dart（仅当未关闭“改进数据”时调用）。
  /// 参数为 SettingConfig.kMaxDays.inDays。
  static Future<void> init(int maxDays) async {
    // 禁用实现：无 DSN，不初始化、不上报。
  }
}
