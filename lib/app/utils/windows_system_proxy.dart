// Windows 系统代理真实现：写注册表 + WinINet 通知。
//
// 背景：vpn-service 占位包的 setSystemProxy/getSystemProxyEnable/
// cleanSystemProxy 都是空操作（无原生端），所以“自动设置系统代理”开关
// 在 KA-V2 里实际什么都没干——Windows 设置里的代理不会被改。
// 这里用注册表方式真正把系统代理设上：
//   HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings
//   ProxyEnable=1, ProxyServer=分协议串, ProxyOverride=绕过列表
// 写完调 WinINet 的 InternetSetOption（SETTINGS_CHANGED + REFRESH）
// 通知系统立即生效（不重启浏览器也生效）。
//
// HTTP 与 SOCKS 端口分开设：ProxyServer 用分协议写法
//   http=127.0.0.1:<httpPort>;https=127.0.0.1:<httpPort>;socks=127.0.0.1:<socksPort>
// httpPort/socksPort 来自设置里的独立端口（未启用则沿用 mixed 规则端口）。
//
// 只在 Windows 上调用（Platform.isWindows 守门）；macOS/Linux 不走这里
//（仍是占位空操作，与之前一致）；Android 不走系统代理
//（VPNService.getSupportSystemProxy() 在移动端返回 false）。
//
// 参考：WinINet InternetSetOption 文档；注册表键值与 Windows 设置
// “代理服务器”面板一致；分协议 ProxyServer 写法为 Windows 标准格式。

import 'dart:ffi';
import 'dart:io';

import 'package:karing/app/utils/log.dart';
import 'package:win32_registry/win32_registry.dart';

abstract final class WindowsSystemProxy {
  static const String _keyPath =
      r'Software\Microsoft\Windows\CurrentVersion\Internet Settings';

  // WinINet InternetSetOption 选项值（wininet.h；win32 包未导出 WinINet，
  // 这里直接用数值常量 + dart:ffi 调 wininet.dll）。
  static const int _internetOptionSettingsChanged = 39;
  static const int _internetOptionRefresh = 37;

  /// 拼 Windows 分协议代理服务器串：http/https 用 httpPort，socks 用 socksPort。
  static String buildProxyServer(String host, int httpPort, int socksPort) {
    return 'http=$host:$httpPort;https=$host:$httpPort;socks=$host:$socksPort';
  }

  /// 拼 ProxyOverride（绕过列表）：设置里的域名 + `<local>`（绕过本地地址）。
  /// bypassEnabled 为 false 时返回空串（不绕过）。
  static String buildProxyOverride(
      List<String> bypassDomains, bool bypassEnabled) {
    if (!bypassEnabled) {
      return '';
    }
    var domains = bypassDomains
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (!domains.contains('<local>')) {
      domains.add('<local>');
    }
    return domains.join(';');
  }

  /// 启用系统代理（HTTP/SOCKS 端口分开设）。
  static Future<void> setProxy({
    required String host,
    required int httpPort,
    required int socksPort,
    required List<String> bypassDomains,
    required bool bypassEnabled,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    var proxyServer = buildProxyServer(host, httpPort, socksPort);
    var proxyOverride = buildProxyOverride(bypassDomains, bypassEnabled);
    try {
      final key = Registry.openPath(
        RegistryHive.currentUser,
        path: _keyPath,
        desiredAccessRights: AccessRights.allAccess,
      );
      try {
        key.createValue(
            RegistryValue('ProxyEnable', RegistryValueType.int32, 1));
        key.createValue(RegistryValue(
            'ProxyServer', RegistryValueType.string, proxyServer));
        key.createValue(RegistryValue(
            'ProxyOverride', RegistryValueType.string, proxyOverride));
      } finally {
        key.close();
      }
    } catch (err) {
      Log.w('WindowsSystemProxy setProxy failed: $err');
      rethrow;
    }
    _notifySettingsChanged();
  }

  /// 当前系统代理是否就是我们设的这一套（地址与端口都对得上）。
  /// 用于关代理前判断：是我们设的才清，避免清掉用户自己设的代理。
  static Future<bool> isOurProxyEnabled({
    required String host,
    required int httpPort,
    required int socksPort,
  }) async {
    if (!Platform.isWindows) {
      return false;
    }
    var expected = buildProxyServer(host, httpPort, socksPort);
    try {
      final key = Registry.openPath(
        RegistryHive.currentUser,
        path: _keyPath,
      );
      try {
        var enabled = key.getValueAsInt('ProxyEnable') ?? 0;
        if (enabled != 1) {
          return false;
        }
        var server = key.getValueAsString('ProxyServer') ?? '';
        return server == expected;
      } finally {
        key.close();
      }
    } catch (err) {
      Log.w('WindowsSystemProxy isOurProxyEnabled failed: $err');
      return false;
    }
  }

  /// 清掉系统代理（改回直连）。只把 ProxyEnable 改 0，ProxyServer 保留
  /// （下次启用时直接改回 1 即可）。
  static Future<void> clearProxy() async {
    if (!Platform.isWindows) {
      return;
    }
    try {
      final key = Registry.openPath(
        RegistryHive.currentUser,
        path: _keyPath,
        desiredAccessRights: AccessRights.allAccess,
      );
      try {
        key.createValue(
            RegistryValue('ProxyEnable', RegistryValueType.int32, 0));
      } finally {
        key.close();
      }
    } catch (err) {
      Log.w('WindowsSystemProxy clearProxy failed: $err');
      rethrow;
    }
    _notifySettingsChanged();
  }

  /// 通知系统代理设置已变（不调它，注册表改了也要等浏览器重启才生效）。
  /// 用 dart:ffi 直接调 wininet.dll 的 InternetSetOption（win32 包未导出
  /// WinINet，故不用 win32 包）。失败不致命（注册表已写，重启后生效）。
  static void _notifySettingsChanged() {
    try {
      final wininet = DynamicLibrary.open('wininet.dll');
      final internetSetOption = wininet.lookupFunction<
          Int32 Function(Pointer<Void> hInternet, Uint32 dwOption,
              Pointer<Void> lpBuffer, Uint32 dwBufferLength),
          int Function(Pointer<Void> hInternet, int dwOption,
              Pointer<Void> lpBuffer, int dwBufferLength)>('InternetSetOption');
      internetSetOption(
          nullptr, _internetOptionSettingsChanged, nullptr, 0);
      internetSetOption(nullptr, _internetOptionRefresh, nullptr, 0);
    } catch (err) {
      Log.w('WindowsSystemProxy notify failed: $err');
    }
  }
}
