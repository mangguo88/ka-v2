import 'package:flutter/material.dart';
import 'package:kav2/app/modules/board_provider_manager.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_scheme_actions.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/system_scheme_utils.dart';
import 'package:kav2/app/utils/url_launcher_utils.dart';
import 'package:kav2/app/utils/vpn_action_handler.dart';
import 'package:kav2/screens/add_profile_by_link_or_content_screen.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/group_helper.dart';
import 'package:window_manager/window_manager.dart';

class SchemeHandler {
  static Future<ReturnResultError?> handle(
    BuildContext context,
    String url,
  ) async {
    Uri? uri = Uri.tryParse(url);
    if (uri == null) {
      return ReturnResultError("parse url failed: $url");
    }
    if (uri.isScheme(SystemSchemeUtils.getClashScheme())) {
      if (uri.host == "install-config") {
        return await _installConfig(context, uri);
      }
    } else if (uri.isScheme(SystemSchemeUtils.getSingboxScheme())) {
      if (uri.host == "import-remote-profile") {
        return await _installConfig(context, uri);
      }
    } else if (uri.isScheme(SystemSchemeUtils.getKav2Scheme())) {
      if (uri.host == AppSchemeActions.connectAction()) {
        if (VpnActionHandler.vpnConnect != null) {
          bool background = false;
          try {
            background = uri.queryParameters["background"] == "true";
          } catch (err) {}
          VpnActionHandler.vpnConnect!.call("scheme", background);
        }
        return null;
      } else if (uri.host == AppSchemeActions.disconnectAction()) {
        if (VpnActionHandler.vpnDisconnect != null) {
          bool background = false;
          try {
            background = uri.queryParameters["background"] == "true";
          } catch (err) {}
          VpnActionHandler.vpnDisconnect!.call("scheme", background);
        }
        return null;
      } else if (uri.host == AppSchemeActions.reconnectAction()) {
        if (VpnActionHandler.vpnReconnect != null) {
          bool background = false;
          try {
            background = uri.queryParameters["background"] == "true";
          } catch (err) {}
          VpnActionHandler.vpnReconnect!.call("scheme", background);
        }
        return null;
      } else if (uri.host == AppSchemeActions.installConfigAction()) {
        return await _installConfig(context, uri);
      } else if (uri.host == AppSchemeActions.restoreBackup()) {
        return await _restoreBackup(context, uri);
      } else if (uri.host == AppSchemeActions.appleTVHost()) {
        if (PlatformUtils.isMobile()) {
          return GroupHelper.showAppleTVByUrl(context, url);
        }
      } else {
        return ReturnResultError("unsupport action: ${uri.host}");
      }
    }
    return ReturnResultError("unsupport scheme: ${uri.scheme}");
  }

  static Future<ReturnResultError?> _installConfig(
    BuildContext context,
    Uri uri,
  ) async {
    if (PlatformUtils.isPC()) {
      await windowManager.show();
    }
    String? name;
    String? url;
    bool? xhwid;
    List<String> outboundDns = [];
    String? ispId;
    String? ispUser;

    try {
      name = uri.queryParameters["name"];
      url = uri.queryParameters["url"];
      if (uri.scheme == SystemSchemeUtils.getKav2Scheme()) {
        ispId = uri.queryParameters["isp-id"];
        ispUser = uri.queryParameters["isp-user"];
      }
      final dns = uri.queryParameters["outbound-dns"];
      if (dns != null && dns.isNotEmpty) {
        outboundDns = dns.split(",");
      }
      String? xh =
          uri.queryParameters["x-hwid"] ??
          uri.queryParameters["xhwid"] ??
          uri.queryParameters["hwid"];
      if (xh != null) {
        if (xh == "true" || xh == "1" || xh == "yes") {
          xhwid = true;
        } else if (xh == "false" || xh == "0" || xh == "no") {
          xhwid = false;
        }
      }
    } catch (err, stacktrace) {
      if (!context.mounted) {
        return null;
      }
      DialogUtils.showExceptionDialog(context, err, stacktrace);
      return ReturnResultError(err.toString(), stacktrace: stacktrace);
    }
    name ??= uri.fragment;
    if (name.isNotEmpty) {
      try {
        name = Uri.decodeComponent(name);
      } catch (err) {}
    }
    if (url != null) {
      try {
        url = Uri.decodeComponent(url);
      } catch (err) {}
    }
    if (ispId != null) {
      try {
        ispId = Uri.decodeComponent(ispId);
      } catch (err) {}
    }
    if (ispUser != null) {
      try {
        ispUser = Uri.decodeComponent(ispUser);
      } catch (err) {}
    }
    if (url == null || url.isEmpty) {
      return ReturnResultError("url empty");
    }
    BoardProviderConfig? provider;
    if (ispId != null && ispId.isNotEmpty) {
      provider = BoardProviderManager.getBindedProvider();
      if (provider == null) {
        final isp = await BoardProviderManager.getProvider(ispId);
        if (isp.error == null) {
          if (isp.data!.id.isNotEmpty) {
            provider = isp.data!;
          }
        }
      }
    }
    if (provider != null) {
      outboundDns = provider.outboundDns;
    }
    if (!context.mounted) {
      return null;
    }
    ReturnResultError? result = await addConfigBySubscriptionLink(
      context,
      url,
      name,
      ispUser,
      provider,
      false,
      xhwid,
      outboundDns,
    );
    if (result == null) {
      if (provider != null) {
        BoardProviderManager.setBindedProvider(provider.id);
      }
    }

    return result;
  }

  static Future<ReturnResultError?> _restoreBackup(
    BuildContext context,
    Uri uri,
  ) async {
    if (PlatformUtils.isPC()) {
      await windowManager.show();
    }
    String? url = uri.queryParameters["url"];
    if (url != null) {
      try {
        url = Uri.decodeComponent(url);
      } catch (err) {}
    }
    if (url == null || url.isEmpty) {
      return ReturnResultError("decode query param url failed");
    }
    if (!context.mounted) {
      return ReturnResultError("page unmounted");
    }
    return GroupHelper.restoreBackupFromUrl(context, url);
  }

  static Future<ReturnResultError?> addConfigBySubscriptionLink(
    BuildContext context,
    String urlOrContent,
    String? name,
    String? ispUser,
    BoardProviderConfig? ispConfig,
    bool autoAdd,
    bool? xhwid,
    List<String> outboundDns,
  ) async {
    ServerConfigGroupItem? item = ServerManager.getGroupByUrlOrPath(
      urlOrContent,
    );
    if (item != null) {
      Log.w("$urlOrContent already exists, skip add");
      return null;
    }
    int kMaxPush = 1;
    if (AddProfileByLinkOrContentScreen.pushed >= kMaxPush) {
      return ReturnResultError("addprofile request already exists");
    }
    UrlLauncherUtils.closeWebview();
    if (!context.mounted) {
      return null;
    }

    bool? ok = await Navigator.push(
      context,
      MaterialPageRoute(
        settings: AddProfileByLinkOrContentScreen.routeSettings(),
        builder: (context) => AddProfileByLinkOrContentScreen(
          urlOrContent: urlOrContent,
          name: name,
          ispId: ispConfig?.id,
          ispUser: ispUser,
          autoAdd: autoAdd,
          xhwid: xhwid,
          outboundDns: outboundDns,
        ),
      ),
    );
    if (ok != true) {
      return ReturnResultError("addprofile failed or canceled by user");
    }

    return null;
  }
}
