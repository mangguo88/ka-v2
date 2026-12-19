// ignore_for_file: empty_catches, no_leading_underscores_for_local_identifiers

import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/remote_config.dart';
import 'package:kav2/app/modules/remote_config_manager.dart';
import 'package:kav2/app/modules/remote_isp_config.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/http_utils.dart';
import 'package:kav2/app/utils/install_referrer_utils.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/notice_utils.dart';
import 'package:kav2/app/utils/url_launcher_utils.dart';

class Kav2AutoupdateItem {
  String platform = "";

  List<String> channels = [];

  List<String> abis = [];
  String version = "";
  String url = "";
  String fileName = "";
  List<String> updateChannel = []; //stable, beta
  bool force = false;
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    platform = map["platform"] ?? "";

    var _channels = map["channels"] ?? [];
    for (var i in _channels) {
      channels.add(i as String);
    }

    var _abis = map["abis"] ?? [];
    for (var i in _abis) {
      abis.add(i as String);
    }
    version = map["version"] ?? "";
    url = map["url"] ?? "";
    fileName = map["file_name"] ?? "";
    var updateChannel = map["version_channel"] ?? [];
    for (var i in updateChannel) {
      updateChannel.add(i as String);
    }
    force = map["force"] ?? false;
  }
}

class Kav2NoticeItem {
  String platform = "";
  String channel = "";
  String updateTime = "";
  String expireTime = "";
  String title = "";
  String content = "";
  String url = "";
  String versionRegex = "";
  String regionCode = "";

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    platform = map["platform"] ?? "";
    channel = map["channel"] ?? "";
    updateTime = map["update_time"] ?? "";
    expireTime = map["expire_time"] ?? "";
    title = map["title"] ?? "";
    content = map["content"] ?? "";
    url = map["url"] ?? "";
    versionRegex = map["version_regex"] ?? "";
    regionCode = (map["region_code"] ?? "").toLowerCase();
  }
}

abstract final class Kav2Utils {
  static Future<ReturnResult<List<Kav2AutoupdateItem>>>
      getAutoupdate() async {
    String url = RemoteConfigManager.getConfig().autoUpdate;
    late ReturnResult<String> response;
    List<int?> ports = await VPNService.getPortsByPrefer(false);
    for (var port in ports) {
      response = await HttpUtils.httpGetRequest(
          url, port, null, const Duration(seconds: 10), null, null);
      if (response.error == null) {
        break;
      }
    }
    List<Kav2AutoupdateItem> items = [];
    if (response.error != null) {
      return ReturnResult(error: response.error);
    }
    try {
      if (response.data!.isNotEmpty) {
        var decodedResponse = jsonDecode(response.data!);
        if (decodedResponse is List) {
          for (var i in decodedResponse) {
            Kav2AutoupdateItem item = Kav2AutoupdateItem();
            item.fromJson(i);
            if (item.platform == Platform.operatingSystem) {
              items.add(item);
            }
          }
        }
      }
    } catch (err, _) {
      Log.i('Kav2Utils getAutoupdate exception ${err.toString()}');
    }
    return ReturnResult(data: items);
  }

  static Future<ReturnResult<RemoteConfig>> getRemoteConfig() async {
    RemoteConfig rc = RemoteConfig();
    String url = RemoteConfigManager.getConfig().config;
    late ReturnResult<String> response;
    List<int?> ports = await VPNService.getPortsByPrefer(false);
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
      Log.i('Kav2Utils getRemoteConfig exception ${err.toString()}');
    }
    return ReturnResult(data: rc);
  }

  static Future<ReturnResult<RemoteISPConfig>> getRemoteISPConfig(
      String ispId) async {
    if (ispId.isEmpty) {
      return ReturnResult(error: ReturnResultError("ISP code is empty"));
    }

    RemoteISPConfig rc = RemoteISPConfig();
    String url = await UrlLauncherUtils.reorganizationUrlWithAnchor(
        RemoteConfigManager.getConfig().ispPrepare(ispId),
        bodyLen: int.tryParse(ispId) ?? 0);
    late ReturnResult<String> response;
    List<int?> ports = await VPNService.getPortsByPrefer(false);
    for (var port in ports) {
      response = await HttpUtils.httpGetRequest(
          url, port, null, const Duration(seconds: 5), null, null);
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
      Log.i('Kav2Utils getRemoteISPConfig exception ${err.toString()}');
    }
    return ReturnResult(data: rc);
  }

  // 2026-12-03 修：调用方 notice_manager.dart:203 传 2 个参数
  // getNotice(url, checkByProxy) 且要 ReturnResult<RawNoticeItem>，
  // 旧版只有 1 个参数、返回 ReturnResult<Kav2NoticeItem>。
  // 历史提交 1f52c28e 证实新版调用形式就是 (url, checkByProxy)，
  // 只是定义一直没推上来。checkByProxy 为 true 时走代理端口
  // （getPortsByPrefer(true) 优先转发端口，与 auto_update_manager
  // checkByProxy 时只用 mixedForwardPort 的做法一致）；返回时把
  // Kav2NoticeItem 的 5 个公共字段转成 RawNoticeItem，过滤逻辑
  // （平台/渠道/地区/版本/过期）与旧版一字未动。
  static Future<ReturnResult<RawNoticeItem>> getNotice(
      String url, bool checkByProxy) async {
    if (url.isEmpty) {
      return ReturnResult(error: ReturnResultError("url is empty"));
    }
    var settingConfig = SettingManager.getConfig();

    String regionCode = settingConfig.regionCode.toLowerCase();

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
    String version = AppUtils.getBuildinVersion();
    try {
      if (response.data!.isNotEmpty) {
        var decodedResponse = jsonDecode(response.data!);
        if (decodedResponse is List) {
          String channelName = await InstallReferrerUtils.getString();
          for (var i in decodedResponse) {
            Kav2NoticeItem item = Kav2NoticeItem();
            item.fromJson(i);
            if (item.platform == Platform.operatingSystem) {
              List channels = item.channel.split(",");
              if (channels.contains("*") || channels.contains(channelName)) {
                List regionCodes = item.regionCode.split(",");
                if (item.regionCode.isEmpty ||
                    regionCodes.contains("*") ||
                    regionCodes.contains(regionCode)) {
                  List versions = item.versionRegex.split(",");
                  if (item.versionRegex.isEmpty ||
                      versions.contains("*") ||
                      versions.contains(version)) {
                    if (item.expireTime.isNotEmpty) {
                      DateTime? date = DateTime.tryParse(item.expireTime);
                      if (date != null && date.isBefore(DateTime.now())) {
                        return ReturnResult(data: _toRawNoticeItem(item));
                      }
                    } else {
                      return ReturnResult(data: _toRawNoticeItem(item));
                    }
                  }
                }
              }
            }
          }
        }
      }
    } catch (err, _) {
      Log.i('Kav2Utils getNotice exception ${err.toString()}');
    }
    return ReturnResult(error: ReturnResultError("not found"));
  }

  static RawNoticeItem _toRawNoticeItem(Kav2NoticeItem item) {
    RawNoticeItem ret = RawNoticeItem();
    ret.updateTime = item.updateTime;
    ret.expireTime = item.expireTime;
    ret.title = item.title;
    ret.content = item.content;
    ret.url = item.url;
    return ret;
  }
}
