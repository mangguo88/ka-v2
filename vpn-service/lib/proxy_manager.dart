// 最小占位实现：按调用方接口编写，非原作者代码。无原生端，不做真实 VPN/系统代理操作。
class ProxyOption {
  final String host;
  final int port;
  //独立端口启用时用独立端口，否则与 port（mixed 规则端口或其有效 HTTP 端口）相同；
  //原生端未实现时忽略这两个字段，不影响现有行为。
  final int? httpPort;
  final int? socksPort;

  ProxyOption(this.host, this.port, {this.httpPort, this.socksPort});
}

class ProxyManager {
  void setExcludeDevices(Set<String> devices) {}
}
