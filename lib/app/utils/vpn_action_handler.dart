// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 调用方核对：lib/screens/home_screen.dart:1057-1059 赋值
// _vpnConnect/_vpnDisconnect/_vpnReconnect（签名均为
// Future<void> Function(String from, bool background)）；
// lib/screens/scheme_handler.dart:47-70、lib/tray.dart:196-204 调用
// .call("scheme"/"menu", background)。
// 本文件只做回调持有与转发，不实现任何 VPN 启停逻辑。

abstract final class VpnActionHandler {
  static Future<void> Function(String from, bool background)? vpnConnect;
  static Future<void> Function(String from, bool background)? vpnDisconnect;
  static Future<void> Function(String from, bool background)? vpnReconnect;
}
