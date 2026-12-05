// 最小占位实现：按调用方接口编写，非原作者代码。无原生端，不做真实 VPN/系统代理操作。
class ProxyOption {
  final String host;
  final int port;

  ProxyOption(this.host, this.port);
}

class ProxyManager {
  void setExcludeDevices(Set<String> devices) {}
}
