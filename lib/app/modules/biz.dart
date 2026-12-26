//import 'package:device_info_plus/device_info_plus.dart';

import 'package:flutter/cupertino.dart';
import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/auto_update_manager.dart';
import 'package:kav2/app/modules/board_provider_notice_manager.dart';
import 'package:kav2/app/modules/notice_manager.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_lifecycle_state_notify.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/main_channel_utils.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/common_dialog.dart';
import 'package:kav2/screens/dialog_utils.dart';

class Biz {
  static final List<void Function()> onEventInitFinish = [];
  static final List<void Function()> onEventInitHomeFinish = [];
  static final List<void Function()> onEventInitAllFinish = [];
  static void Function(String)? onEventSingletonInstance;
  static bool _initFinish = false;
  static bool _initHomeFinish = false;
  static Future<ReturnResultError?> Function(String from)?
  onEventRequestStartVPN;
  static void Function()? onEventExit;
  static void Function(bool)? onEventVPNStateChanged;

  // karing-v2：服务是不是只为测延迟启动的（aa 2026-12-09：点测延迟
  // 不应变成已连接、不应开系统代理；只有双击节点才连接）。测延迟的
  // 表在启动服务前设 true，测完断开服务时设 false；首页据此不把
  // “已连接”、图标转动当成用户已连接来显示。用户双击节点连接时也
  // 要清掉它（测延迟中途双击，测完就不再断开）。
  static bool get isTestOnlyServiceStart =>
      VPNService.testOnlyServiceStart;
  static set isTestOnlyServiceStart(bool value) =>
      VPNService.testOnlyServiceStart = value;

  static Future<void> init(bool launchAtStartup) async {
    //await PersistStorage.init();

    await ServerManager.init();
    await VPNService.init();
    MainChannel.init();

    for (var callback in onEventInitFinish) {
      callback();
    }
    _initFinish = true;
    Log.d("initFinish");
    initAllFinish();

    AppLifecycleStateNofity.init();
    NoticeManager.init();
    BoardProviderNoticeManager.init();
  }

  static Future<void> uninit() async {
    BoardProviderNoticeManager.uninit();
    await NoticeManager.uninit();
    await AutoUpdateManager.uninit();
    AppLifecycleStateNofity.uninit();
    MainChannel.uninit();
    await VPNService.uninit();
    await ServerManager.uninit();
  }

  static void clearCache() {
    //PersistStorage.cleanAll();
  }

  static void initHomeFinish() {
    for (var callback in onEventInitHomeFinish) {
      callback();
    }
    _initHomeFinish = true;
    Log.d("initHomeFinish");
    initAllFinish();
  }

  static void initAllFinish() {
    if (_initFinish && _initHomeFinish) {
      Log.d("initAllFinish");
      for (var callback in onEventInitAllFinish) {
        callback();
      }
    }
  }

  static Future<bool> startOrRestartIfDirtyVPN(
    BuildContext context,
    String from, {
    bool showConnecting = true,
  }) async {
    if (!context.mounted) {
      return false;
    }
    final tcontext = Translations.of(context);
    // karing-v2：测延迟不弹“连接中”（aa 2026-12-23，这步多余）。
    if (showConnecting) {
      DialogUtils.showLoadingDialog(context, text: tcontext.meta.connecting);
    }
    ReturnResultError? err = await Biz._startOrRestartIfDirtyVPN(from);
    if (!context.mounted) {
      return false;
    }
    if (showConnecting) {
      Navigator.pop(context);
    }
    if (err != null) {
      CommonDialog.handleStartError(context, err);
      return false;
    }

    return true;
  }

  static Future<ReturnResultError?> _startOrRestartIfDirtyVPN(
    String from,
  ) async {
    if (onEventRequestStartVPN != null) {
      return await onEventRequestStartVPN!(from);
    }
    return ReturnResultError("startOrRestartIfDirtyVPN failed: no provider");
  }

  static void quit() {
    Future.delayed(const Duration(milliseconds: 10), () {
      if (onEventExit != null) {
        onEventExit!();
      }
    });
  }

  static void vpnStateChanged(bool isConnected) {
    if (onEventVPNStateChanged != null) {
      onEventVPNStateChanged!(isConnected);
    }
  }
}
