// 最小占位实现：按调用方接口编写，非原作者代码。无原生端，不做真实 VPN/系统代理操作。
abstract class VpnServicePlatform {
  static VpnServicePlatform? _instance;

  static VpnServicePlatform get instance {
    _instance ??= _StubVpnServicePlatform();
    return _instance!;
  }

  static set instance(VpnServicePlatform value) {
    _instance = value;
  }
}

class _StubVpnServicePlatform extends VpnServicePlatform {}
