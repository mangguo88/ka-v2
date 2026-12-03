// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 调用方核对：lib/app/modules/auto_update_manager.dart:392 调
// AutoupdateUtils.getAutoupdate(body, checkByProxy)，返回
// ReturnResult<List<AutoupdateItem>>；lib/app/modules/remote_config_manager.dart:144
// 调 AutoupdateUtils.getRemoteConfig(checkByProxy)，返回 ReturnResult<RemoteConfig>。
// 注意类名是 AutoupdateUtils（小写 u），与本文件原有的 AutoUpdateUtils 不同。
// 历史提交 dddc6aff（2026-02-28）证实作者把 KaringUtils.getAutoupdate/
// getRemoteConfig 改名搬到了这里，但新定义一直没推上来；10a12bd3 证实
// getAutoupdate 的第 2 个参数就是 checkByProxy。
// 两个函数的取数逻辑照抄同一份旧实现 KaringUtils.getAutoupdate/getRemoteConfig，
// 只把取端口改成 getPortsByPrefer(checkByProxy)。
// body 参数的准确含义未能考证（调用方：距上次检查超 12 小时为 true）；
// 这里不因 body 跳过取数，始终完整取一次，并在注释里留待核对。

import 'dart:convert';
import 'dart:io';

import 'package:karing/app/local_services/vpn_service.dart';
import 'package:karing/app/modules/remote_config.dart';
import 'package:karing/app/modules/remote_config_manager.dart';
import 'package:karing/app/runtime/return_result.dart';
import 'package:karing/app/utils/http_utils.dart';
import 'package:karing/app/utils/log.dart';
import 'package:karing/app/utils/version_compare_utils.dart';

abstract final class AutoUpdateUtils {
  /// 当前版本是否低于最新版本（有新版本返回 true）。
  /// 任一版本号为空或无法解析时返回 false，不抛异常。
  static bool hasNewVersion(String currentVersion, String latestVersion) {
    if (currentVersion.isEmpty || latestVersion.isEmpty) {
      return false;
    }
    try {
      return VersionCompareUtils.compareVersion(
            currentVersion,
            latestVersion,
          ) <
          0;
    } catch (_) {
      return false;
    }
  }

  /// 当前版本是否大于等于给定版本。
  /// 任一版本号为空或无法解析时返回 false，不抛异常。
  static bool isCurrentNewerOrEqual(
    String currentVersion,
    String latestVersion,
  ) {
    if (currentVersion.isEmpty || latestVersion.isEmpty) {
      return false;
    }
    try {
      return VersionCompareUtils.compareVersion(
            currentVersion,
            latestVersion,
          ) >=
          0;
    } catch (_) {
      return false;
    }
  }
}

/// 远端更新清单里的一条（调用方 auto_update_manager.dart 用到的字段：
/// platform/updateChannel/version/url/abis/channels/sha256）。
/// 与旧版 KaringAutoupdateItem 字段一致，另加 sha256；
/// fromJson 按同名字段读，version_channel 正确写进 this.updateChannel
///（旧版 KaringAutoupdateItem.fromJson 里局部变量遮住了字段名，
///  self-add 会抛 ConcurrentModificationError，这里不照抄那个写法）。
class AutoupdateItem {
  String platform = "";

  List<String> channels = [];

  List<String> abis = [];
  String version = "";
  String url = "";
  String fileName = "";
  List<String> updateChannel = []; //stable, beta
  bool force = false;
  String sha256 = "";

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    platform = map["platform"] ?? "";

    var channelsTmp = map["channels"] ?? [];
    for (var i in channelsTmp) {
      channels.add(i as String);
    }

    var abisTmp = map["abis"] ?? [];
    for (var i in abisTmp) {
      abis.add(i as String);
    }

    version = map["version"] ?? "";
    url = map["url"] ?? "";
    fileName = map["file_name"] ?? "";
    var updateChannelTmp = map["version_channel"] ?? [];
    for (var i in updateChannelTmp) {
      updateChannel.add(i as String);
    }
    force = map["force"] ?? false;
    sha256 = map["sha256"] ?? "";
  }
}

abstract final class AutoupdateUtils {
  static Future<ReturnResult<List<AutoupdateItem>>> getAutoupdate(
      bool body, bool checkByProxy) async {
    // body 含义未能考证，见文件头注释；这里始终完整取一次。
    String url = RemoteConfigManager.getConfig().autoUpdate;
    late ReturnResult<String> response;
    List<int?> ports = await VPNService.getPortsByPrefer(checkByProxy);
    for (var port in ports) {
      response = await HttpUtils.httpGetRequest(
          url, port, null, const Duration(seconds: 10), null, null);
      if (response.error == null) {
        break;
      }
    }
    List<AutoupdateItem> items = [];
    if (response.error != null) {
      return ReturnResult(error: response.error);
    }
    try {
      if (response.data!.isNotEmpty) {
        var decodedResponse = jsonDecode(response.data!);
        if (decodedResponse is List) {
          for (var i in decodedResponse) {
            AutoupdateItem item = AutoupdateItem();
            item.fromJson(i);
            if (item.platform == Platform.operatingSystem) {
              items.add(item);
            }
          }
        }
      }
    } catch (err, _) {
      Log.i('AutoupdateUtils getAutoupdate exception ${err.toString()}');
    }
    return ReturnResult(data: items);
  }

  static Future<ReturnResult<RemoteConfig>> getRemoteConfig(
      bool checkByProxy) async {
    RemoteConfig rc = RemoteConfig();
    String url = RemoteConfigManager.getConfig().config;
    late ReturnResult<String> response;
    List<int?> ports = await VPNService.getPortsByPrefer(checkByProxy);

    for (var port in ports) {
      response = await HttpUtils.httpGetRequest(
          url, port, null, const Duration(seconds: 10), null, null);
      if (response.error == null) {
        break;
      }
    }

    if (response.error != null) {
      return ReturnResult(error: response.error);
    }
    try {
      if (response.data!.isNotEmpty) {
        var decodedResponse = jsonDecode(response.data!);
        rc.fromJson(decodedResponse);
      }
    } catch (err, _) {
      Log.i('AutoupdateUtils getRemoteConfig exception ${err.toString()}');
    }
    return ReturnResult(data: rc);
  }
}
