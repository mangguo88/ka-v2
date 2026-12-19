import 'package:kav2/app/modules/remote_config.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/version_compare_utils.dart';

// KAV2 第一批全修（aa 2026-12-19 批准）：断开上游远程配置通道。
// 不再拉取 dot.karing.app/config.json，也不再加载本地保存的上游
// 远程配置覆盖值，getConfig() 始终返回本地默认值（RemoteConfig
// 字段默认值）；forwards/nowarp/规则集地址等停在默认值。
class RemoteConfigManager {
  static final List<void Function()> onEventCheck = [];
  static final RemoteConfig _config = RemoteConfig();

  static Future<void> init() async {}

  static Future<void> uninit() async {}

  static RemoteConfig getConfig() {
    return _config;
  }

  static bool rejectSentrySubmit() {
    var minVersion = _config.sentryMinVersion;
    if (minVersion.isNotEmpty) {
      String version = AppUtils.getBuildinVersion();
      if (VersionCompareUtils.compareVersion(version, minVersion) < 0) {
        return true;
      }
    }
    return false;
  }

  static bool rejectAnalyticsSubmit() {
    var minVersion = _config.analyticsMinVersion;
    if (minVersion.isNotEmpty) {
      String version = AppUtils.getBuildinVersion();
      if (VersionCompareUtils.compareVersion(version, minVersion) < 0) {
        return true;
      }
    }
    return false;
  }
}
