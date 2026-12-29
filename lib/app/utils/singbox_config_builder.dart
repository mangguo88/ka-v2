// ignore_for_file: non_constant_identifier_names

import 'dart:io';

import 'package:kav2/app/modules/remote_config_manager.dart';
import 'package:kav2/app/modules/remote_isp_config_manager.dart';
import 'package:kav2/app/modules/server_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/deep_copy_utils.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/network_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/routing_scheme_utils.dart';
import 'package:kav2/app/utils/tsubasa_routing_utils.dart';
import 'package:kav2/app/utils/singbox_outbound.dart'
    hide SingboxOutboundOptions;
import 'package:kav2/i18n/strings.g.dart';
import 'package:tuple/tuple.dart';

enum SingboxExportType {
  karing,
  singbox,
  tvos,
}

//experimental
class SingboxExperimentalClashApi {
  String external_controller = "";
  String secret = "";

  SingboxExperimentalClashApi(
      {this.external_controller = "", this.secret = ""});

  Map<String, dynamic> toJson() => {
        'external_controller': external_controller,
        'secret': secret,
      };
}

class SingboxExperimentalDebug {
  int? max_threads;
  bool panic_on_fault = false;
  String? listen;
  String? trace_back; //https://pkg.go.dev/runtime/debug@master#SetTraceback

  SingboxExperimentalDebug(
      {this.max_threads, this.panic_on_fault = false, this.trace_back});

  Map<String, dynamic> toJson() => {
        'max_threads': max_threads,
        'panic_on_fault': panic_on_fault,
        'listen': listen,
        //'trace_back': trace_back,
      };
}

class SingboxExperimentalCacheFile {
  //ruleset 需要
  bool enabled = false;
  String path = "";
  String? cache_id;
  bool store_fakeip = true;

  SingboxExperimentalCacheFile(
      {this.enabled = false,
      this.path = "",
      this.cache_id,
      this.store_fakeip = true});
  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'path': path,
        //'cache_id': cache_id,
        'store_fakeip': store_fakeip,
      };
}

class SingboxExperimental {
  SingboxExperimentalClashApi clash_api = SingboxExperimentalClashApi();
  SingboxExperimentalDebug debug = SingboxExperimentalDebug();
  SingboxExperimentalCacheFile cache_file = SingboxExperimentalCacheFile();

  Map<String, dynamic> toJson() => {
        'clash_api': clash_api,
        'debug': debug,
        'cache_file': cache_file,
      };
}

//log
class SingboxLog {
  bool disabled = false;
  String level = "info"; //  "info","trace","debug","warn","error"
  String output = "";
  bool timestamp = true;

  SingboxLog(
      {this.disabled = false,
      this.level = "info",
      this.output = "",
      this.timestamp = true});

  Map<String, dynamic> toJson() => {
        'disabled': disabled,
        'level': level,
        'output': output,
        'timestamp': timestamp
      };
}

const String kProxyDirect = "DIRECT";
const String kProxyBlock = "BLOCK";
//rule
const String kOutboundTagBlock = "block_out";
const String kOutboundTagSelector = "selector_out";
const String kOutboundTagDirect = "direct_out";
const String kOutboundTagUrltest = "urltest_out";

const String kOutboundTypeBlock = "block";
const String kOutboundTypeDirect = "direct";
const String kOutboundTypeDns = "dns";
const String kOutboundTypeSelector = "selector";
const String kOutboundTypeUrltest = "urltest";

//dns
const String kDnsTagResolver = "dns_resolver_out";
const String kDnsTagOutbound = "dns_outbound_out";
const String kDnsTagDirect = "dns_direct_out";
const String kDnsTagProxy = "dns_proxy_out";
const String kDnsTagBlock = "dns_block_out";
const String kDnsTagFakeIp = "dns_fakeip_out";
const String kDnsTagHosts = "dns_hosts_out";

//dns server（sing-box 1.14 新格式；旧 address/address_resolver/
//address_strategy/client_subnet 写法在 1.14 已删，继续发会被核心拒掉）。
class SingboxDNSServerOptions {
  String type = ""; // udp/tcp/tls/https/quic/h3/local/dhcp/fakeip/hosts
  String tag = "";
  String server = ""; // 远端服务器地址（IP 或域名）；local/dhcp/fakeip 不用
  int? server_port; // 非默认端口才写
  String? path; // https/h3 的路径（非默认 /dns-query 才写）
  String? interface_; // dhcp 的网卡（非 auto 才写）；interface 是 Dart 保留字
  String? inet4_range; // fakeip
  String? inet6_range; // fakeip
  Map<String, List<String>>? predefined; // hosts：域名 -> IP 列表
  String? detour; // Dial Fields：出站
  String? domain_resolver; // Dial Fields：域名型 server 的解析器（替代 address_resolver）

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    ret['type'] = type;
    ret['tag'] = tag;
    if (server.isNotEmpty) {
      ret['server'] = server;
    }
    if (server_port != null) {
      ret['server_port'] = server_port;
    }
    if (path != null && path!.isNotEmpty) {
      ret['path'] = path;
    }
    if (interface_ != null && interface_!.isNotEmpty) {
      ret['interface'] = interface_;
    }
    if (inet4_range != null && inet4_range!.isNotEmpty) {
      ret['inet4_range'] = inet4_range;
    }
    if (inet6_range != null && inet6_range!.isNotEmpty) {
      ret['inet6_range'] = inet6_range;
    }
    if (predefined != null && predefined!.isNotEmpty) {
      ret['predefined'] = predefined;
    }
    if (detour != null) {
      ret['detour'] = detour;
    }
    if (domain_resolver != null) {
      ret['domain_resolver'] = domain_resolver;
    }
    return ret;
  }

  // 把一条旧地址字符串解析成新格式服务器对象（tag/detour/domainResolver 由调用方定）。
  // 写法参考 sing-box 官方迁移指南与 pub.dev sing_box 的 SingBoxDnsServer.parse：
  // local → {type: local}；dhcp://auto → {type: dhcp}；dhcp://en0 → {type: dhcp, interface: en0}；
  // 裸 IP/域名 → {type: udp}；udp/tcp/tls/quic/https/h3:// → 对应 type + server/server_port/path。
  // rcode:// 与 fakeip 不是服务器写法，返回 null（调用方改走规则动作：rcode 走 predefined，
  // fakeip 直接建 {type: fakeip} 条目）。
  static SingboxDNSServerOptions? parseAddress(
    String address, {
    required String tag,
    String? detour,
    String? domainResolver,
  }) {
    final input = address.trim();
    if (input.isEmpty) {
      return null;
    }
    final lower = input.toLowerCase();
    if (lower == 'local' || lower == 'system' || lower == 'local://') {
      return SingboxDNSServerOptions()
        ..type = 'local'
        ..tag = tag;
    }
    final schemeEnd = input.indexOf('://');
    if (schemeEnd < 0) {
      // 裸地址 → UDP
      return _remote(
        type: 'udp',
        tag: tag,
        hostPort: input,
        detour: detour,
        domainResolver: domainResolver,
      );
    }
    final scheme = lower.substring(0, schemeEnd);
    var rest = input.substring(schemeEnd + 3);
    if (scheme == 'dhcp') {
      final iface = rest.replaceAll('/', '').trim();
      return SingboxDNSServerOptions()
        ..type = 'dhcp'
        ..tag = tag
        ..interface_ =
            (iface.isNotEmpty && iface.toLowerCase() != 'auto') ? iface : null;
    }
    const schemeTypes = {
      'udp': 'udp',
      'tcp': 'tcp',
      'tls': 'tls',
      'https': 'https',
      'quic': 'quic',
      'h3': 'h3',
    };
    final type = schemeTypes[scheme];
    if (type == null) {
      // rcode://、fakeip、http:// 等旧写法在 1.14 没有对应的服务器类型。
      return null;
    }
    // 去掉 #fragment，分离 path（/xxx 或 ?xxx）
    final hash = rest.indexOf('#');
    if (hash >= 0) {
      rest = rest.substring(0, hash);
    }
    var path = '';
    final slash = rest.indexOf('/');
    final question = rest.indexOf('?');
    var cut = -1;
    if (slash >= 0 && (question < 0 || slash < question)) {
      cut = slash;
    } else if (question >= 0) {
      cut = question;
    }
    if (cut >= 0) {
      path = rest.substring(cut);
      rest = rest.substring(0, cut);
    }
    // 去掉 userinfo（a@b）
    final at = rest.lastIndexOf('@');
    if (at >= 0) {
      rest = rest.substring(at + 1);
    }
    if (path.startsWith('?')) {
      path = '/dns-query$path';
    }
    return _remote(
      type: type,
      tag: tag,
      hostPort: rest,
      detour: detour,
      domainResolver: domainResolver,
      // https/h3 的默认路径就是 /dns-query，不用写；其它路径才写。
      path: (type == 'https' || type == 'h3') &&
              path.isNotEmpty &&
              path != '/dns-query' &&
              path != '/'
          ? path
          : null,
    );
  }

  static SingboxDNSServerOptions _remote({
    required String type,
    required String tag,
    required String hostPort,
    String? detour,
    String? domainResolver,
    String? path,
  }) {
    final hostPortPair = _splitHostPort(hostPort);
    final host = hostPortPair.item1;
    final port = hostPortPair.item2;
    final o = SingboxDNSServerOptions()
      ..type = type
      ..tag = tag
      ..server = host;
    // 端口只在非默认时写（udp/tcp 53，tls/quic 853，https/h3 443）。
    final defaultPort = (type == 'tls' || type == 'quic')
        ? 853
        : ((type == 'https' || type == 'h3') ? 443 : 53);
    if (port != null && port != defaultPort) {
      o.server_port = port;
    }
    if (path != null && path.isNotEmpty) {
      o.path = path;
    }
    if (detour != null && detour.isNotEmpty) {
      o.detour = detour;
    }
    // 域名型 host 才需要 domain_resolver（IP 直连不需要解析）。
    if (domainResolver != null &&
        domainResolver.isNotEmpty &&
        InternetAddress.tryParse(host) == null) {
      o.domain_resolver = domainResolver;
    }
    return o;
  }

  // 拆 host:port（支持 [ipv6]:port 与 host:port；裸 IPv6 不带端口）。
  static Tuple2<String, int?> _splitHostPort(String hostPort) {
    if (hostPort.startsWith('[')) {
      final end = hostPort.indexOf(']');
      if (end > 0) {
        final host = hostPort.substring(1, end);
        final rest = hostPort.substring(end + 1);
        if (rest.startsWith(':')) {
          return Tuple2(host, int.tryParse(rest.substring(1)));
        }
        return Tuple2(host, null);
      }
    }
    final colon = hostPort.lastIndexOf(':');
    if (colon > 0 && hostPort.indexOf(':') == colon) {
      final port = int.tryParse(hostPort.substring(colon + 1));
      if (port != null) {
        return Tuple2(hostPort.substring(0, colon), port);
      }
    }
    return Tuple2(hostPort, null);
  }
}

//dns client
class SingboxDNSClientOptions {
  String strategy = "prefer_ipv4";
  bool? disable_cache;
  bool? disable_expire;
  int? cache_capacity;
  String? client_subnet; //realip

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};

    ret['strategy'] = strategy;
    if (disable_cache != null) {
      ret['disable_cache'] = disable_cache;
    }
    if (disable_expire != null) {
      ret['disable_expire'] = disable_expire;
    }
    if (cache_capacity != null) {
      ret['cache_capacity'] = cache_capacity;
    }
    if (client_subnet != null && client_subnet!.isNotEmpty) {
      ret['client_subnet'] = client_subnet;
    }
    return ret;
  }
}

//dns
class SingboxDNSOptions extends SingboxDNSClientOptions {
  List<SingboxDNSServerOptions> servers = [];
  List<dynamic> rules = [];
  String? final_;
  bool? reverse_mapping;
  //运行时结果(不进 toJson):供 my_profiles_screen 的 dns().error/.data 调用
  ReturnResultError? error;
  SingboxDNSOptions? data;

  @override
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    if (final_ != null) {
      ret['final'] = final_;
    }
    if (reverse_mapping != null) {
      ret['reverse_mapping'] = reverse_mapping;
    }
    ret['rules'] = rules;
    ret['servers'] = servers;
    ret.addAll(super.toJson());
    return ret;
  }
}

class SingboxNTPOptions {
  bool? enabled;
  String? server;
  int? server_port;
  String? interval;
  String? detour;

  SingboxNTPOptions({
    this.enabled,
    this.server,
    this.server_port,
    this.interval,
    this.detour,
  });

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};

    if (enabled != null) {
      ret['enabled'] = enabled;
    }
    if (server != null) {
      ret['server'] = server;
    }
    if (server_port != null) {
      ret['server_port'] = server_port;
    }
    if (interval != null) {
      ret['interval'] = interval;
    }
    if (detour != null) {
      ret['detour'] = detour;
    }
    return ret;
  }
}
//inbound listen

class SingboxInboundOptions {
  // 注意：sniff/sniff_override_destination/sniff_timeout/domain_strategy
  // 是旧版入站字段，在 sing-box 1.13 已删（继续发会被核心拒掉），
  // 改走路由规则动作（route 里开头的 sniff/resolve 规则），见 route()。
  String? detour;

  SingboxInboundOptions({this.detour});

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};

    if (detour != null) {
      ret['detour'] = detour;
    }

    return ret;
  }
}

class SingboxInboundListenOptions extends SingboxInboundOptions {
  String? listen;
  int? listen_port;
  String? tcp_keep_alive;
  String? tcp_keep_alive_interval;
  bool? tcp_fast_open;
  bool? tcp_multi_path;
  bool? udp_fragment;
  String? udp_timeout;

  SingboxInboundListenOptions({
    this.listen,
    this.listen_port,
    this.tcp_fast_open,
    this.tcp_multi_path,
    this.udp_fragment,
    this.udp_timeout,
  });

  @override
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};

    if (listen != null) {
      ret['listen'] = listen;
    }
    if (listen_port != null) {
      ret['listen_port'] = listen_port;
    }
    if (tcp_keep_alive != null) {
      ret['tcp_keep_alive'] = tcp_keep_alive;
    }
    if (tcp_keep_alive_interval != null) {
      ret['tcp_keep_alive_interval'] = tcp_keep_alive_interval;
    }
    if (tcp_fast_open != null) {
      ret['tcp_fast_open'] = tcp_fast_open;
    }
    if (tcp_multi_path != null) {
      ret['tcp_multi_path'] = tcp_multi_path;
    }
    if (udp_fragment != null) {
      ret['udp_fragment'] = udp_fragment;
    }
    if (udp_timeout != null) {
      ret['udp_timeout'] = udp_timeout;
    }

    ret.addAll(super.toJson());
    return ret;
  }
}

//inbound mixed
const String kInboundTagMixedRule = "mixed_in_rule";
const String kInboundTagMixedDirect = "mixed_in_direct";
const String kInboundTagMixedProxy = "mixed_in_proxy";

//inbound socks/http：独立协议入站，与 mixed_rule 入站一样走规则路由
//（route 里不给它们单列 inbound 规则，落到分流规则 + final 出站）。
const String kInboundTagSocks = "socks_in";
const String kInboundTagHttp = "http_in";

class SingboxInboundMixedOptions extends SingboxInboundListenOptions {
  String type = "mixed";
  String tag = "";
  bool set_system_proxy = false;
  // kav2: inbound auth users; empty means no auth (sing-box
  // mixed/socks/http "users" field).
  List<Map<String, String>> users = [];

  SingboxInboundMixedOptions({this.tag = "", this.set_system_proxy = false});

  @override
  Map<String, dynamic> toJson() => {
        'type': type,
        'tag': tag,
        if (users.isNotEmpty) 'users': users,
        // kav2: set_system_proxy is a karing Windows core extension;
        // official sing-box (Android libbox) rejects unknown fields.
        if (Platform.isWindows) 'set_system_proxy': set_system_proxy,
        ...super.toJson()
      };
}

class SingboxInboundSocksOptions extends SingboxInboundListenOptions {
  String type = "socks";
  String tag = "";
  bool set_system_proxy = false;
  // kav2: inbound auth users; empty means no auth (sing-box
  // mixed/socks/http "users" field).
  List<Map<String, String>> users = [];

  SingboxInboundSocksOptions({this.tag = "", this.set_system_proxy = false});

  @override
  Map<String, dynamic> toJson() => {
        'type': type,
        'tag': tag,
        if (users.isNotEmpty) 'users': users,
        // kav2: set_system_proxy is a karing Windows core extension;
        // official sing-box (Android libbox) rejects unknown fields.
        if (Platform.isWindows) 'set_system_proxy': set_system_proxy,
        ...super.toJson()
      };
}

class SingboxInboundHttpOptions extends SingboxInboundListenOptions {
  String type = "http";
  String tag = "";
  bool set_system_proxy = false;
  // kav2: inbound auth users; empty means no auth (sing-box
  // mixed/socks/http "users" field).
  List<Map<String, String>> users = [];

  SingboxInboundHttpOptions({this.tag = "", this.set_system_proxy = false});

  @override
  Map<String, dynamic> toJson() => {
        'type': type,
        'tag': tag,
        if (users.isNotEmpty) 'users': users,
        // kav2: set_system_proxy is a karing Windows core extension;
        // official sing-box (Android libbox) rejects unknown fields.
        if (Platform.isWindows) 'set_system_proxy': set_system_proxy,
        ...super.toJson()
      };
}

class SingboxInboundTunPlatformHttpProxyOptions {
  bool enabled = false;
  String server = "127.0.0.1";
  int server_port = 0;

  SingboxInboundTunPlatformHttpProxyOptions(
      {this.enabled = false, this.server = "127.0.0.1", this.server_port = 0});

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'server': server,
        'server_port': server_port,
      };
}

class SingboxInboundTunPlatformOptions {
  SingboxInboundTunPlatformHttpProxyOptions? http_proxy;
  bool? allow_bypass; //karing

  SingboxInboundTunPlatformOptions({this.http_proxy, this.allow_bypass});
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    if (http_proxy != null) {
      ret['http_proxy'] = http_proxy;
    }
    // kav2: allow_bypass is a karing core extension; official
    // sing-box rejects it in config (native side enables bypass itself).
    return ret;
  }
}

//inbound tun
class SingboxInboundTunOptions extends SingboxInboundListenOptions {
  static String tunModeMixed = "mixed";
  static String tunModeSystem = "system";
  static String tunModeGvisor = "gvisor";
  static List<String> privatev4Address = [
    "10.20.0.1",
    "10.21.0.1",
    "10.22.0.1",
    "172.20.0.1",
    "172.21.0.1",
    "172.22.0.1"
  ];
  static List<String> privatev6Address = [
    "fdfe:dcba:9876::1",
    "fdfe:dcbb:9876::1",
    "fdfe:dcbc:9876::1",
  ];

  //i4Address这地址如果和wg协议里的ip同网段,会造成android下bind失败
  static String i4Address = privatev4Address[0];
  static String i6Address = privatev6Address[0];
  static String ipv4Address = "";
  static String ipv6Address = "";
  String type = "tun";
  static String tag = "tun_in";
  String interface_name = "Karing TUN Network Adapter";
  List<String> address = []; //= ["$i6Address/126"];
  int mtu = 9000;
  bool auto_route = true;
  bool? auto_redirect = false;
  int? auto_redirect_input_mark;
  int? auto_redirect_output_mark;
  bool strict_route = false;
  //List<String>? route_address = ["0.0.0.0/1", "128.0.0.0/1","::/1", "8000::/1"];//1.10.0
  //List<String> route_exclude_address = ["0.0.0.0/31","::/127"];//1.10.0
  String? stack = "mixed";
  //List<String>? include_interface = ["lan0"];
  //List<String>? exclude_interface = ["lan1"];
  //List<int>? include_uid = [0];
  //List<String>? include_uid_range = ["1000-99999"];
  //List<int>? exclude_uid = [1000];
  //List<String>? exclude_uid_range = ["1000-99999"];
  //List<int>? include_android_user = [0, 10];
  List<String>? include_package; //= ["com.android.chrome"];
  List<String>? exclude_package; // = ["com.android.captiveportallogin"];
  /* "platform": {
    "http_proxy": {
      "enabled": false,
      "server": "127.0.0.1",
      "server_port": 8080
    }
  };*/
  SingboxInboundTunPlatformOptions? platform;

  @override
  Map<String, dynamic> toJson() => {
        'type': type,
        'tag': tag,
        'interface_name': interface_name,
        'address': address,
        //"route_address": route_address,
        //"route_exclude_address": route_exclude_address,
        'mtu': mtu,
        'auto_route': auto_route,
        'strict_route': strict_route,
        'stack': stack,
        'platform': platform,
        'include_package': include_package,
        'exclude_package': exclude_package,
        //"sniff": true,
        //"sniff_override_destination": false,
        //"domain_strategy": "ipv4_only",
        ...super.toJson()
      };
  static bool isSameSubMask(String ip) {
    if (ip == i4Address || ip == i6Address) {
      return true;
    }
    List<String> parts4 = i4Address.split(".");
    List<String> parts6 = i6Address.split(":");
    parts4 = parts4.sublist(0, parts4.length - 1);
    parts6 = parts6.sublist(0, parts6.length - 1);
    String v4Start = "${parts4.join(".")}.";
    String v6Start = "${parts6.join(":")}:";
    if (ip.startsWith(v4Start)) {
      return true;
    }
    if (ip.startsWith(v6Start)) {
      return true;
    }
    return false;
  }
}

//oubbound
class SingboxOutboundOptions {
  String type = "";
  String tag = "";

  SingboxOutboundOptions({this.type = "", this.tag = ""});
}

class SingboxOutboundDirect extends SingboxOutboundOptions {
  Map<String, dynamic> toJson() =>
      {'type': kOutboundTypeDirect, 'tag': kOutboundTagDirect};
}

class SingboxOutboundBlock extends SingboxOutboundOptions {
  Map<String, dynamic> toJson() =>
      {'type': kOutboundTypeBlock, 'tag': kOutboundTagBlock};
}

class SingboxOutboundUrltest extends SingboxOutboundOptions {
  String? url; //https://www.gstatic.com/generate_204
  String? method;
  String? interval;
  bool interrupt_exist_connections = false;
  String? default_;
  bool? retest_if_network_udpate;
  int? tolerance;
  String? idle_timeout;
  List<String> outbounds = [];

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    ret['type'] = kOutboundTypeUrltest;
    ret['tag'] = tag;
    if (url != null) {
      ret['url'] = url;
    }
    if (method != null && Platform.isWindows) {
      ret['method'] = method;
    }
    if (interval != null) {
      ret['interval'] = interval;
    }
    ret['interrupt_exist_connections'] = interrupt_exist_connections;
    if (default_ != null && Platform.isWindows) {
      ret['default'] = default_;
    }
    // kav2: karing core extension; official sing-box rejects it.
    if (retest_if_network_udpate != null && Platform.isWindows) {
      ret['retest_if_network_udpate'] = retest_if_network_udpate;
    }
    if (tolerance != null) {
      ret['tolerance'] = tolerance;
    }
    if (idle_timeout != null) {
      ret['idle_timeout'] = idle_timeout;
    }
    ret['outbounds'] = outbounds;
    return ret;
  }
}

class SingboxRouteRuleSetOptions {
  String type = "";
  String tag = "";
  String format = "";
  String? url;
  bool? is_asset;
  String? path;
  String? download_detour;
  //String update_interval = ""${h}h";";
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    ret['tag'] = tag;
    ret['type'] = type;
    ret['format'] = format;
    if (url != null) {
      ret['url'] = url;
    }
    if (is_asset != null) {
      ret['is_asset'] = is_asset;
    }
    if (path != null) {
      ret['path'] = path;
    }
    if (download_detour != null) {
      ret['download_detour'] = download_detour;
    }
    //ret['update_interval'] = update_interval;

    return ret;
  }

  SingboxRouteRuleSetOptions clone() {
    SingboxRouteRuleSetOptions option = SingboxRouteRuleSetOptions();
    option.tag = tag;
    option.type = type;
    option.format = format;
    option.url = url;
    option.download_detour = download_detour;
    return option;
  }
}

class SingboxRoute {
  String final_ = "";
  bool? find_process;
  bool? auto_detect_interface; //tun模式必须开启,否则内存会爆掉
  bool? override_android_vpn; //missing default interface 可能需要开启此标记解决
  // sing-box 1.14 要求：出站/ntp/规则集下载等要解析域名时，必须有
  // route.default_domain_resolver 或各出站自带的 domain_resolver，
  // 否则启动直接 FATAL（缺省解析器）。这里固定指到 resolver 服务器。
  Map<String, dynamic>? default_domain_resolver;
  List<dynamic> rules = [];
  List<dynamic> rule_set = [];

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    ret['final'] = final_;
    if (default_domain_resolver != null) {
      ret['default_domain_resolver'] = default_domain_resolver;
    }

    if (find_process != null) {
      ret['find_process'] = find_process;
    }
    if (auto_detect_interface != null) {
      ret['auto_detect_interface'] = auto_detect_interface;
    }
    if (override_android_vpn != null) {
      ret['override_android_vpn'] = override_android_vpn; //
    }
    ret['rules'] = rules;
    ret['rule_set'] = rule_set;
    return ret;
  }
}

class SingboxConfig {
  SingboxExperimental experimental = SingboxExperimental();
  SingboxLog log = SingboxLog();
  SingboxNTPOptions? ntp;
  SingboxDNSOptions dns = SingboxDNSOptions();
  List<dynamic> inbounds = [];
  List<dynamic> outbounds = [];
  List<dynamic> endpoints = [];
  SingboxRoute route = SingboxRoute();

  Map<String, dynamic> toJson() => {
        'experimental': experimental,
        'log': log,
        'ntp': ntp,
        'dns': dns,
        'inbounds': inbounds,
        'outbounds': outbounds,
        'endpoints': endpoints,
        'route': route
      };
}

class SingboxConfigBuilder {
  static SingboxExperimental experimental(String externalControllerHost,
      String pprofHost, String secret, String cache_file) {
    var setting = SettingManager.getConfig();
    SingboxExperimental exp = SingboxExperimental();
    exp.clash_api.external_controller =
        "$externalControllerHost:${setting.proxy.controlPort}";
    exp.clash_api.secret = secret;
    // kav2: Android cache-file lock timeout on restart; disable it
    // there (only stores fakeip/urltest cache, not needed for proxying).
    exp.cache_file.enabled = !Platform.isAndroid;
    exp.cache_file.path = cache_file;
    exp.debug.max_threads = null;

    exp.debug.listen = setting.dev.pprofPort == 0
        ? null
        : "$pprofHost:${setting.dev.pprofPort}";

    return exp;
  }

  static String logLevel() {
    if (const bool.fromEnvironment("dart.vm.product")) {
      var setting = SettingManager.getConfig();
      if (setting.dev.enableDebugLog) {
        return "trace";
      }
      return "error";
    }
    /*Error,
    Warn,
    Info,
    Debug,
    Trace,*/
    return "trace";
  }

  static SingboxLog log(String logPath) {
    SingboxLog lo = SingboxLog();
    lo.disabled = false;
    lo.timestamp = true;
    lo.level = logLevel();
    if (Platform.isIOS || Platform.isMacOS) {
      lo.output = logPath;
      //"stdout"; //文件回报chown operation not permitted
    } else {
      lo.output = logPath;
    }

    return lo;
  }

  static SingboxNTPOptions ntp() {
    var setting = SettingManager.getConfig();
    return SingboxNTPOptions(
        enabled: setting.ntp.enable,
        server: setting.ntp.server,
        server_port: setting.ntp.port,
        // kav2：同步间隔走设置（默认 12h），原来写死 "12h"。
        // sing-box 1.14：不写 detour 默认就是直连拨号；显式写 detour:
        // direct_out 会报 "detour to an empty direct outbound makes no
        // sense"（ERROR，时间同步失败），故不传 detour。
        interval: setting.ntp.interval.isEmpty ? "12h" : setting.ntp.interval);
  }

  static List<dynamic> endpoints(List<dynamic> outbounds) {
    // kav2：my-tailscale 从出站形态迁移到 Endpoint 形态（sing-box 1.12+，
    // 核心版本 1.14.0；出站形态的 tailscale 在 1.12 已移除，继续发进 outbounds
    // 会被核心拒掉）。Endpoint 字段写法与原来出站一致（auth_key/hostname/
    // state_directory/accept_routes/system_interface），外加 exit_node。
    // 来源是 ServerManager 里的 my-tailscale 节点（authKey/hostname 已由
    // syncCustomTailscaleServerFromSettings 同步），exitNode 以设置为准。
    // 注意：入参 outbounds 里已不含 tailscale（它在收集时即被排除），故
    // 这里直接读 ServerManager，不从 outbounds 里找。
    List<dynamic> ret = [];
    if (ServerManager.isCustomTailscaleAvailable()) {
      var server = ServerManager.getCustomTailscaleServer();
      if (server != null) {
        var options =
            SingboxOutboundTailscaleOptions.fromJsonStatic(server.raw) ??
            SingboxOutboundTailscaleOptions();
        var exitNode =
            SettingManager.getConfig().tailscale.exitNode.trim();
        options.exitNode = exitNode.isEmpty ? null : exitNode;
        var ep = options.toJson();
        ep["type"] = "tailscale";
        ep["tag"] = ServerManager.getCustomTailscaleServerTag();
        ret.add(ep);
      }
    }
    // kav2：第 62 点：my-warp 从出站形态迁移到 Endpoint 形态
    //（sing-box 1.13+ wireguard 出站已移除，1.11 已废弃；出站形态继续
    // 发会被核心以 unknown outbound type: wireguard 拒掉，aa 2026-12-11
    // 测延迟时已触发）。Endpoint 字段按 sing-box 1.14
    // WireGuardEndpointOptions：address（本地地址，必填）、private_key、
    // peers（address/port/public_key/allowed_ips/reserved）；节点存量
    // 字段是出站旧写法（server/server_port/peer_public_key/
    // local_address），这里逐个映射过去；allowed_ips 全 0 走全流量，
    // 跟原来 wireguard 出站一个效果。已用 sing-box 1.14.0 实测 check
    // 通过：route.final 与 DNS detour 指到该 endpoint tag 均可，
    // Clash API 里也能看到 my-warp，测延迟能走。
    if (ServerManager.isCustomWarpAvailable()) {
      var server = ServerManager.getCustomWarpServer();
      if (server != null) {
        // 注意：SingboxOutboundWireGuardOptions 没有自己的 fromJsonStatic
        //（不像 Tailscale），这里用实例 fromJson 读存量字段。
        var options = SingboxOutboundWireGuardOptions();
        if (server.raw is Map<String, dynamic>) {
          options.fromJson(server.raw);
        }
        // 关键字段缺一个就不发 endpoint（address 是必填，缺了核心直接
        // 拒掉整个配置）；节点是正常注册/导入生成的，字段都在。
        if ((options.local_address ?? []).isNotEmpty &&
            options.private_key.isNotEmpty &&
            (options.server ?? "").isNotEmpty &&
            options.peer_public_key.isNotEmpty) {
          var peer = <String, dynamic>{};
          if (options.server != null && options.server!.isNotEmpty) {
            peer["address"] = options.server;
          }
          if (options.server_port != null) {
            peer["port"] = options.server_port;
          }
          if (options.peer_public_key.isNotEmpty) {
            peer["public_key"] = options.peer_public_key;
          }
          peer["allowed_ips"] = ["0.0.0.0/0", "::/0"];
          if (options.reserved != null && options.reserved!.isNotEmpty) {
            peer["reserved"] = options.reserved;
          }
          var ep = <String, dynamic>{
            "type": "wireguard",
            "tag": ServerManager.getCustomWarpServerTag(),
            "address": options.local_address,
            "private_key": options.private_key,
            "peers": [peer],
          };
          if (options.mtu != null) {
            ep["mtu"] = options.mtu;
          }
          ret.add(ep);
        }
      }
    }
    return ret;
  }

  static SingboxDNSOptions dns(
      bool tunMode, SingboxExportType exportType, String? subnet) {
    var setting = SettingManager.getConfig();
    String regionCode = setting.regionCode.toLowerCase();

    var resolver = setting.dns.getResolverDns(regionCode, tunMode);
    var outbound = setting.dns.getOutboundDns(regionCode, tunMode);
    var direct = setting.dns.getDirectDns(regionCode, tunMode);
    var proxy = setting.dns.getProxyDns(regionCode, tunMode);

    String? clientSubnet;
    if (exportType != SingboxExportType.singbox) {
      if (setting.dns.enableClientSubnet) {
        clientSubnet = setting.dns.clientSubnet;
        if (clientSubnet.isEmpty) {
          clientSubnet = subnet;
        }
      }
    }

    // sing-box 1.14 新格式：一条地址 = 一个服务器条目（type + server），
    // 旧 address/addresses/address_resolver 写法已被删。
    // 第一组条目保留原 tag，其余加 -2/-3 后缀（DNS 规则里用逻辑 tag 匹配）。
    List<SingboxDNSServerOptions> addServers(
      List<String> addresses,
      String tag, {
      String? detour,
      String? domainResolver,
    }) {
      final ret = <SingboxDNSServerOptions>[];
      for (var i = 0; i < addresses.length; i++) {
        final entryTag = i == 0 ? tag : "$tag-${i + 1}";
        final entry = SingboxDNSServerOptions.parseAddress(
          addresses[i],
          tag: entryTag,
          detour: detour,
          domainResolver: domainResolver,
        );
        if (entry != null) {
          ret.add(entry);
        } else {
          // rcode://、fakeip 这类旧写法在 1.14 没有对应的服务器类型，
          // 只能丢弃（否则整个配置都会被核心拒掉）。
          Log.w("[dns] unsupported dns address[${addresses[i]}], removed");
        }
      }
      return ret;
    }

    SingboxDNSOptions dns = SingboxDNSOptions();
    dns.final_ = kDnsTagProxy;
    dns.strategy = setting.ipStrategy.name;
    // client_subnet（真实子网）改写到 dns 顶层；1.14 不再接受写在各服务器上。
    dns.client_subnet = clientSubnet;
    dns.cache_capacity = 1024;
      // sing-box 1.14：DNS 服务器不写 detour 就是默认直连拨号；显式写
      // detour: direct_out 会触发 "detour to an empty direct outbound
      // makes no sense"、服务启动即 FATAL（官方 1.14.0 二进制实测复现，
      // 且 sing-box check 拦不住它）。故这里不传 detour。
      dns.servers.addAll(addServers(
        outbound,
        kDnsTagOutbound,
        domainResolver: kDnsTagResolver,
      ));
    dns.servers.addAll(addServers(
      direct,
      kDnsTagDirect,
      domainResolver: kDnsTagResolver,
    ));
    {
      // kav2：WARP 启用时（规则模式/全局都一样），代理 DNS
      // （默认是 DoH，如 https://1.1.1.1/dns-query）的查询走 WARP 出站。
      final warpDetour =
          (setting.warp.enable && ServerManager.isCustomWarpAvailable())
              ? ServerManager.getCustomWarpServerTag()
              : null;
      dns.servers.addAll(addServers(
        proxy,
        kDnsTagProxy,
        detour: warpDetour,
        domainResolver: kDnsTagResolver,
      ));
    }
    // resolver 自身的域名型条目不能引用自己（会死循环），用 direct 解析。
    dns.servers.addAll(addServers(
      resolver,
      kDnsTagResolver,
      domainResolver: kDnsTagDirect,
    ));
    // 旧 dns_block_out 是 {address: "rcode://success"}，1.14 已删；
    // 拦截规则改走 {"action": "predefined", "rcode": "NOERROR"}，见 route()。

    if (setting.dns.proxyResolveMode ==
        SettingConfigItemDNSProxyResolveMode.fakeip) {
      // 旧顶层 dns.fakeip 在 1.14 已删（就是这次 FATAL 的根因），
      // 改成一个 fakeip 型 DNS 服务器条目。
      final fakeip = SingboxDNSServerOptions()
        ..type = "fakeip"
        ..tag = kDnsTagFakeIp
        ..inet4_range = "198.20.0.0/15";
      if (setting.ipStrategy.index >= IPStrategy.preferIPv4.index) {
        fakeip.inet6_range = "fc00::/18";
      }
      dns.servers.add(fakeip);
    }

    return dns;
  }

  static List<dynamic> inbounds(
      bool proxyAll,
      bool tunMode,
      List<NetInterfacesInfo> interfaces,
      SingboxExportType exportType,
      String? hostAddress, {
    // kav2：v2rayN 订阅分组设置（aa 2026-12-07）：自定义 Socks
    // 端口（分组级）。传了且 > 0 时，SOCKS 入站就用这个端口，不用全局
    // 的 setting.proxy.socksPort；不传或 <= 0 时用全局端口。
    int? customSocksPort,
    bool excludeSelfPackage = false,
  }) {
    var setting = SettingManager.getConfig();
    if (exportType == SingboxExportType.tvos) {
      tunMode = true;
    }

    List<dynamic> inbounds = [];
    if (tunMode) {
      String interval = durationTo(setting.tun.udpTimeout, "15s");
      SingboxInboundTunOptions tun = SingboxInboundTunOptions();
      // 入站 sniff 已改走 route 里的 sniff 规则动作（1.13 起入站字段已删）。
      tun.udp_timeout = interval; //todo 限制超时时间,改善大量空udp连接导致内存爆掉,尚未彻底解决泄露的问题

      if ((setting.tun.stack == SingboxInboundTunOptions.tunModeMixed ||
              setting.tun.stack == SingboxInboundTunOptions.tunModeSystem ||
              setting.tun.stack == SingboxInboundTunOptions.tunModeGvisor)) {
        tun.stack = setting.tun.stack;
      } else {
        tun.stack = SingboxInboundTunOptions.tunModeGvisor;
      }
        // kav2: Android proxy-only (TUN off, proxy on): no routes,
        // only platform http_proxy so apps use the local proxy port.
        // kav2: TUN capture only in global mode (aa 2026-12-16);
        // split mode stays proxy-only even if an old saved TUN flag is on.
        // kav2: split mode captures via TUN internally and
        // rules send domestic direct / foreign to node; the TUN
        // switch UI stays global-only (aa approved 2026-12-16 after
        // proxy-only capture missed domestic apps entirely).
        tun.auto_route = Platform.isWindows ? setting.tun.autoRoute : true;
        tun.strict_route = setting.tun.strictRoute;

      tun.address = ["${SingboxInboundTunOptions.i4Address}/30"];
      // kav2: proxy-only split mode carries no IPv6 address;
      // apps trying AAAA first hang on the route-less VPN network
      // while browsers fall back (aa 2026-12-16 domestic apps dead).
      if (setting.ipStrategy.index >= IPStrategy.preferIPv4.index) {
        tun.address.add("${SingboxInboundTunOptions.i6Address}/126");
      }

      if (Platform.isAndroid && excludeSelfPackage) {
        // See caller: yamabiko child must bypass TUN capture.
        // Per-app include mode lists apps to capture; dropping
        // ourselves there has the same bypass effect.
        if (setting.perapp.enable &&
            setting.perapp.isInclude &&
            setting.perapp.list.isNotEmpty) {
          tun.include_package = List.of(setting.perapp.list)
            ..remove(AppUtils.getId());
        } else {
          tun.exclude_package = <String>{
            AppUtils.getId(),
            if (setting.perapp.enable && !setting.perapp.isInclude)
              ...setting.perapp.list,
          }.toList();
        }
      } else if (Platform.isAndroid) {
        if (setting.perapp.enable) {
          if (setting.perapp.list.isNotEmpty) {
            //vpn自身必须走代理，不然会无法进行网络连接 https://github.com/dawei101/shadowsocks-android-java/blob/master/app/src/main/java/com/vm/shadowsocks/core/LocalVpnService.java
            if (setting.perapp.isInclude) {
              tun.include_package = [AppUtils.getId()];
              tun.include_package!.addAll(setting.perapp.list);
            } else {
              tun.exclude_package = setting.perapp.list;
            }
          }
        }
      }

      if (PlatformUtils.isMobile()) {
        // kav2: Android never appends http_proxy (upstream
        // default off). Apps honoring it entered via mixed inbound
        // and direct outbound carried 0 bytes, while TUN-captured
        // apps (WeChat) worked (aa 2026-12-17 screenshots).
        final appendHttp = setting.tun.appendHttpProxy && !Platform.isAndroid;
        if (appendHttp || setting.tun.allowBypass) {
          tun.platform = SingboxInboundTunPlatformOptions();
          if (appendHttp) {
            tun.platform!.http_proxy =
                SingboxInboundTunPlatformHttpProxyOptions(
                    enabled: true, server_port: setting.proxy.mixedRulePort);
            if (exportType == SingboxExportType.karing) {
              if (Platform.isIOS) {
                if (setting.proxy.host == SettingConfigItemProxy.hostNetwork) {
                  for (var face in interfaces) {
                    if (face.name.startsWith("en")) {
                      tun.platform!.http_proxy!.server = face.address;
                      break;
                    }
                  }
                }
              }
            } else if (exportType == SingboxExportType.tvos) {
              if (setting.proxy.host == SettingConfigItemProxy.hostNetwork) {
                if (hostAddress != null) {
                  tun.platform!.http_proxy!.server = hostAddress;
                }
              }
            }
          }
          if (Platform.isAndroid) {
            if (setting.tun.allowBypass &&
                (exportType != SingboxExportType.singbox)) {
              tun.platform!.allow_bypass = setting.tun.allowBypass;
            }
          }
        }
      }

      if (setting.tun.mtu != 0) {
        tun.mtu = setting.tun.mtu;
      }

      inbounds.add(tun.toJson());
    }
    // kav2: accounts set in the UI must really authenticate.
    // Local Mixed account always applies; the network-share account
    // applies while other hosts may connect. Both are valid on the
    // shared inbounds (same ports serve local and LAN clients).
    List<Map<String, String>> inboundUsers = [];
    void addInboundUser(String username, String password) {
      if (username.isNotEmpty &&
          password.isNotEmpty &&
          !inboundUsers.any((u) => u['username'] == username)) {
        inboundUsers.add({'username': username, 'password': password});
      }
    }

    addInboundUser(
        setting.proxy.socksLocalUsername, setting.proxy.socksLocalPassword);
    if (setting.proxy.getAllowAllInbounds()) {
      addInboundUser(setting.proxy.socksUsername, setting.proxy.socksPassword);
    }
    {
      SingboxInboundMixedOptions mixed = SingboxInboundMixedOptions();
      mixed.users = inboundUsers;
      mixed.tag = kInboundTagMixedDirect;
      mixed.listen = setting.proxy.host;
      mixed.listen_port = setting.proxy.mixedDirectPort;
      mixed.set_system_proxy = false;
      inbounds.add(mixed.toJson());
    }
    {
      SingboxInboundMixedOptions mixed = SingboxInboundMixedOptions();
      mixed.users = inboundUsers;
      mixed.tag = kInboundTagMixedProxy;
      mixed.listen = setting.proxy.host;
      mixed.listen_port = setting.proxy.mixedForwordPort;
      mixed.set_system_proxy = false;
      inbounds.add(mixed.toJson());
    }
    {
      SingboxInboundMixedOptions mixed = SingboxInboundMixedOptions();
      mixed.users = inboundUsers;
      mixed.tag = kInboundTagMixedRule;
      mixed.listen = setting.proxy.host;
      mixed.listen_port = setting.proxy.mixedRulePort;
      mixed.set_system_proxy = false;

      inbounds.add(mixed.toJson());
    }
    //独立 SOCKS 入站：端口为 0 表示不启用；启用时与 mixed_rule 入站一致，
    //不单列 route inbound 规则，走分流规则 + route.final_（规则路由）。
    // kav2：分组自定义 Socks 端口（customSocksPort > 0）优先于
    // 全局端口；没设就用全局端口。
    int socksPort = (customSocksPort != null && customSocksPort > 0)
        ? customSocksPort
        : setting.proxy.socksPort;
    if (socksPort > 0) {
      SingboxInboundSocksOptions socks = SingboxInboundSocksOptions();
      socks.users = inboundUsers;
      socks.tag = kInboundTagSocks;
      socks.listen = setting.proxy.host;
      socks.listen_port = socksPort;
      socks.set_system_proxy = false;
      inbounds.add(socks.toJson());
    }
    //独立 HTTP 入站：端口为 0 表示不启用；路由走向与 SOCKS 入站一致。
    if (setting.proxy.httpPort > 0) {
      SingboxInboundHttpOptions http = SingboxInboundHttpOptions();
      http.users = inboundUsers;
      http.tag = kInboundTagHttp;
      http.listen = setting.proxy.host;
      http.listen_port = setting.proxy.httpPort;
      http.set_system_proxy = false;
      inbounds.add(http.toJson());
    }

    return inbounds;
  }

  static List<dynamic> outbounds(
      bool proxyAll,
      Set<String> selectOutboundTags,
      Map<String, List<String>>? testGroupTags,
      Set<String>? urltestCustomGroupTags,
      List<dynamic> outbounds,
      dynamic selectOubbound,
      Set<String> allOutBoundsTags,
      List<String> frontProxy,
      SingboxExportType exportType) {
    var setting = SettingManager.getConfig();
    //String tagCurrent =
    //getOutboundFromCurrentSelector(proxyAll, selectOubbound, outbounds);
    List<dynamic> newoutbounds = [];
    // kav2：自动选择总开关关时，urltest interval 写 "-1s"（本仓库约定：
    // 不自动复测），出站本身保留在配置里，手动测延迟与 urltest 分组不受影响。
    String interval = setting.autoSelect.enable
        ? durationTo(setting.autoSelect.timerInterval, "8h")
        : "-1s";

    SingboxOutboundUrltest urltest = SingboxOutboundUrltest();
    urltest.type = kOutboundTypeUrltest;
    urltest.tag = kOutboundTagUrltest;
    urltest.url = setting.urlTest; //= "https://checkip.amazonaws.com";
    urltest.method = null;
    urltest.interval = interval;
    urltest.idle_timeout = urltest.interval;
    // kav2：延迟容差写进 urltest.tolerance（单位毫秒；0 不写，保持默认）。
    if (setting.autoSelect.tolerance.inMilliseconds > 0) {
      urltest.tolerance = setting.autoSelect.tolerance.inMilliseconds;
    }
    urltest.outbounds = selectOutboundTags.isNotEmpty
        ? selectOutboundTags.toList()
        : [kOutboundTagDirect];
    String selectDefault = ServerManager.getUse().selectDefault;
    if ((exportType != SingboxExportType.singbox) &&
        selectDefault.isNotEmpty &&
        selectOutboundTags.contains(selectDefault)) {
      urltest.default_ = selectDefault;
    }
    if ((exportType != SingboxExportType.singbox) &&
        setting.autoSelect.reTestIfNetworkUpdate) {
      urltest.retest_if_network_udpate = true;
    }

    for (var outbound in outbounds) {
      if (outbound["type"] == kOutboundTypeUrltest) {
        if (urltest.url != null) {
          outbound["url"] = urltest.url;
        }
        if (urltest.method != null) {
          outbound["method"] = urltest.method;
        }
        outbound["interval"] = interval;
        outbound["idle_timeout"] = interval;
      }
      String? detour = outbound["detour"];
      if (detour != null &&
          detour.isNotEmpty &&
          !selectOutboundTags.contains(detour)) {
        String? tag = outbound["tag"];
        Log.w("[$tag] detour[$detour] invalid , removed");
        outbound["detour"] = null;
      }
    }

    /*testGroupTags?.forEach((key, value) {
      SingboxOutboundUrltest urltest = SingboxOutboundUrltest();
      urltest.type = kOutboundTypeUrltest;
      urltest.tag = key;
      urltest.url = url;
      urltest.method = method;
      urltest.interval = kInterval; //不主动执行urltest
      urltest.idle_timeout = urltest.interval;
      if (!export && setting.autoSelect.reTestIfNetworkUpdate) {
        urltest.retest_if_network_udpate = true;
      }
      urltest.outbounds.addAll(value);
      newoutbounds.add(urltest.toJson());
    });*/
      // kav2: per-group front (chain) proxy. sing-box urltest
      // itself rejects a detour field (1.14 check), so each member
      // outbound dials through the front group tag instead. Guards:
      // front group must exist in this config, no preProxy cycles,
      // members already in the front group are skipped (self-loop),
      // and an existing detour is never overwritten.
      {
        var customUrltests = ServerManager.getCustomGroup().urltests;
        var byRemark = {for (var u in customUrltests) u.remark: u};
        Set<String> presentTags = {};
        for (var outbound in outbounds) {
          if (outbound["tag"] is String) presentTags.add(outbound["tag"]);
        }
        Set<String> memberTagsOf(dynamic ul) {
          Set<String> tags = {};
          for (var tag in ul.tags) {
            if (presentTags.contains(tag)) tags.add(tag);
          }
          for (var reg in ul.regexs) {
            tags.addAll(ServerManager.searchTagsIn(presentTags, reg));
          }
          return tags;
        }

        for (var ul in customUrltests) {
          if (ul.preProxy.isEmpty || ul.preProxy == ul.remark) continue;
          var pre = byRemark[ul.preProxy];
          if (pre == null) continue;
          String preTag = ServerManager.getUrltestTagForCustom(ul.preProxy);
          if (!presentTags.contains(preTag)) continue;
          var seen = <String>{ul.remark};
          var cur = ul.preProxy;
          bool cycle = false;
          while (cur.isNotEmpty) {
            if (!seen.add(cur)) {
              cycle = true;
              break;
            }
            cur = byRemark[cur]?.preProxy ?? "";
          }
          if (cycle) continue;
          Set<String> preMembers = memberTagsOf(pre);
          Set<String> members = memberTagsOf(ul);
          for (var outbound in outbounds) {
            String? tag = outbound["tag"];
            String? type = outbound["type"];
            if (tag == null || !members.contains(tag)) continue;
            if (preMembers.contains(tag)) continue;
            if (type == kOutboundTypeUrltest ||
                type == kOutboundTypeSelector ||
                type == kOutboundTypeBlock ||
                type == kOutboundTypeDirect) {
              continue;
            }
            if (outbound["detour"] == null || outbound["detour"] == "") {
              outbound["detour"] = preTag;
            }
          }
        }
      }
      if (frontProxy.isNotEmpty) {
        Set<String> outboundDetours = {};
        Set<String> chainTags = {};
        List<dynamic> chainOutbounds = [];

        for (var proxy in frontProxy) {
          for (var outbound in outbounds) {
            if (outbound["tag"] == proxy) {
              chainTags.add(proxy);
              chainOutbounds.add(outbound);
              break;
            }
          }
        }

        if (chainOutbounds.isNotEmpty) {
          for (int i = chainOutbounds.length - 1; i >= 1; --i) {
            String tag = chainOutbounds[i - 1]["tag"];
            chainOutbounds[i]["detour"] = tag;
          }
          for (var outbound in outbounds) {
            if (outbound["detour"] != null && outbound["detour"] != "") {
              outboundDetours.add(outbound["detour"]);
            }
          }
          for (var outbound in outbounds) {
            String? tag = outbound["tag"];
            String? type = outbound["type"];
            // kav2: sing-box rejects detour on urltest/selector/
            // block (unknown field) and on direct (unsupported), all
            // verified with sing-box 1.14 check; only real proxy
            // outbounds dial through the chain. Direct stays direct.
            if (type != kOutboundTypeUrltest &&
                type != kOutboundTypeSelector &&
                type != kOutboundTypeBlock &&
                type != kOutboundTypeDirect &&
                tag != null &&
                tag != "127.0.0.1" &&
                tag != "" &&
                !chainTags.contains(tag) &&
                !outboundDetours.contains(tag) &&
                (outbound["detour"] == null || outbound["detour"] == "")) {
              outbound["detour"] =
                  chainOutbounds[chainOutbounds.length - 1]["tag"];
            }
          }
        }
      }
    if ((exportType != SingboxExportType.singbox) &&
        (setting.tls.enableInsecure ||
            setting.tls.enableFragment ||
            setting.tls.enableMixedCaseSNI ||
            setting.tls.enablePadding ||
            setting.tls.minVersion.isNotEmpty)) {
      for (var outbound in outbounds) {
        var tls = outbound["tls"];
        var type = outbound["type"];
        switch (type) {
          case kOutboundTypeSelector:
          case kOutboundTypeUrltest:
          case kOutboundTypeBlock:
            continue;
        }
        if (tls == null) {
          continue;
        }
        if (tls["enabled"] != true) {
          continue;
        }
        if (setting.tls.enableInsecure) {
          tls["insecure"] = true;
        }
        // kav2：全局 TLS 最低版本，写进全部出站的 tls.min_version。
        if (setting.tls.minVersion.isNotEmpty) {
          tls["min_version"] = setting.tls.minVersion;
        }
        if (type != "vless" &&
            type != "vmess" &&
            type != "trojan" &&
            type != kOutboundTypeDirect) {
          continue;
        }
        if (setting.tls.enableFragment && Platform.isWindows) {
          outbound["tcp_fast_open"] = false;
          outbound["tls_fragment"] = {
            "enabled": true,
            "size": setting.tls.fragmentSize,
            "sleep": setting.tls.fragmentSleep
          };
        }
        if (Platform.isWindows &&
            (type == "vless" || type == "vmess" || type == "trojan")) {
          var transport = tls["transport"];
          if (transport != "ws" &&
              transport != "grpc" &&
              transport != "httpupgrade") {
            continue;
          }
          if (type == "vless") {
            var reality = tls["reality"];
            if (reality != null) {
              var enable = reality["enabled"];
              if (enable == true) {
                continue;
              }
            }
          }
          var tls_tricks = tls["tls_tricks"] ?? {};
          if (setting.tls.enableMixedCaseSNI) {
            tls_tricks["mixedcase_sni"] = true;
          }
          if (setting.tls.enablePadding) {
            tls_tricks["padding_mode"] = "random";
            tls_tricks["padding_size"] = setting.tls.paddingSize.isEmpty
                ? SettingConfigItemTLS.kPaddingSize
                : setting.tls.paddingSize;
            tls["utls"] = {
              "enabled": true,
              "fingerprint": "custom", //custom hiddify
            };
          }
          if (tls_tricks.isNotEmpty) {
            tls["tls_tricks"] = tls_tricks;
          }
        }
      }
    }
    if (setting.mux.enable) {
      for (var outbound in outbounds) {
        var type = outbound["type"];
        if (setting.mux.outboundTypes.contains(type)) {
          if (type == "vless") {
            if (outbound["flow"] != null && outbound["flow"] != "") {
              continue;
            }
          }
          outbound["multiplex"] = {
            "enabled": true,
            "protocol": setting.mux.protocol,
            "padding": setting.mux.padding,
            "max_streams": setting.mux.maxStream,
          };
        }
      }
    }

    allOutBoundsTags.add(urltest.tag);
    allOutBoundsTags.add(kOutboundTagDirect);
    allOutBoundsTags.add(kOutboundTagBlock);

    // kav2：第 41 点：v2rayN 规则的多节点故障转移。B 开着时，
    // 当前方案里出站为故障转移列表（>=2 个节点）的规则，各生成一个
    // urltest 出站（tag v2-failover-<规则序号>，顺序即用户排的
    // 顺序），规则指向它；节点都健康时 urltest 按延迟挑最快的，
    // 某个节点健康检查失败自动切到其他健康节点（不严格按排的顺序）。
    // 复测间隔与主自动选择组同一套（自动选择关着时写 "-1s"，
    // 即不自动复测）；不在出站列表里的节点不编入。
    if (setting.ruleSets.enableV2rayRouting && setting.ruleSets.lastNonTsubasaV2) {
      var v2raySchemes = V2rayRoutingSchemes.loadSync();
      var v2rayScheme = v2raySchemes.currentScheme;
      for (int i = 0; i < v2rayScheme.rules.length; ++i) {
        var v2rayRule = v2rayScheme.rules[i];
        if (!v2rayRule.enable || !v2rayRule.isFailoverMulti) {
          continue;
        }
        List<String> failoverTags = [];
        for (var tag in v2rayRule.failoverTags) {
          if (tag.isEmpty || failoverTags.contains(tag)) {
            continue;
          }
          if (!allOutBoundsTags.contains(tag)) {
            continue;
          }
          failoverTags.add(tag);
        }
        if (failoverTags.length < 2) {
          continue;
        }
        SingboxOutboundUrltest failover = SingboxOutboundUrltest();
        failover.type = kOutboundTypeUrltest;
        failover.tag = V2rayRoutingSchemes.failoverTag(i);
        failover.url = setting.urlTest;
        failover.method = null;
        failover.interval = interval;
        failover.idle_timeout = interval;
        if (setting.autoSelect.tolerance.inMilliseconds > 0) {
          failover.tolerance = setting.autoSelect.tolerance.inMilliseconds;
        }
        if ((exportType != SingboxExportType.singbox) &&
            setting.autoSelect.reTestIfNetworkUpdate) {
          failover.retest_if_network_udpate = true;
        }
        failover.outbounds = failoverTags;
        newoutbounds.add(failover.toJson());
        allOutBoundsTags.add(failover.tag);
      }
    }

    newoutbounds.addAll(outbounds);
    newoutbounds.add(urltest.toJson());

    newoutbounds.add(SingboxOutboundDirect().toJson());
    newoutbounds.add(SingboxOutboundBlock().toJson());

    return newoutbounds;
  }

  static SingboxRoute route(
      String geoSiteDir,
      String geoIpDir,
      String aclDir,
      List<int> sitecodesHashCode,
      List<int> ipcodesHashCode,
      List<int> aclcodesHashCode,
      // kav2：代理模式（SettingConfig.proxyMode* 四值）。
      // 之前这里是 bool proxyAll，现改为模式字符串：proxyAll 只保留
      // “全局代理”语义（mode == global），由下面派生，其余 !proxyAll
      // 分支（分流规则等）行为不变。
      String proxyMode,
      List<dynamic> outbounds,
      Set<String> allOutBoundsTags,
      dynamic selectOubbound,
      List<Tuple2<DiversionRulesGroup, ProxyConfig>> diversionGroups,
      List<dynamic> inbounds,
      SingboxDNSOptions dnsOptions,
      Map<String, List<String>>? staticIPs,
      String groupid,
      SingboxExportType exportType) {
    var setting = SettingManager.getConfig();
    bool proxyAll = proxyMode == SettingConfig.proxyModeGlobal;
    bool bypassMode = proxyMode == SettingConfig.proxyModeBypass;
    bool directMode = proxyMode == SettingConfig.proxyModeDirect;
    String regionCode = setting.regionCode.toLowerCase();
    if (!ipcodesHashCode.contains(regionCode.hashCode)) {
      regionCode = "";
    }
    var remoteConfig = RemoteConfigManager.getConfig();
    var remoteISPConfig = RemoteISPConfigManager.getConfig();
    String tagCurrent =
        getOutboundFromCurrentSelector(proxyAll, selectOubbound, outbounds);

    SingboxRoute route = SingboxRoute();
    route.find_process = !Platform.isIOS;
    route.auto_detect_interface = true; //windows下tun模式需要启用,否则会形成回环,爆内存
    // sing-box 1.14 要求：没有 default_domain_resolver 时，
    // 出站/ntp/规则集下载解析域名会直接 FATAL（缺省解析器）。
    route.default_domain_resolver = {"server": kDnsTagResolver};

    // kav2：直连模式 final 就是 direct，不经过任何代理出站；
    // 其余三种模式 final 仍为当前选中出站。
    route.final_ = directMode ? kOutboundTagDirect : tagCurrent;

    // kav2：WARP 全局模式：全部流量走 my-warp（直连模式除外，
    // 规则模式不改 final，只参与分流规则）。
    if (!directMode &&
        setting.warp.enable &&
        setting.warp.mode == SettingConfigItemUICloudflareWarp.modeGlobal &&
        ServerManager.isCustomWarpAvailable()) {
      route.final_ = ServerManager.getCustomWarpServerTag();
    }

    // 旧 dns.static_ips 在 sing-box 1.14 是 unknown field（FATAL），
    // 改成 hosts 型 DNS 服务器 + 置顶 DNS 规则，等价于原来的静态映射。
    if ((exportType != SingboxExportType.singbox)) {
      final staticIps = <String, List<String>>{};
      if (staticIPs != null) {
        staticIps.addAll(staticIPs);
      }
      if (setting.dns.enableStaticIP) {
        staticIps.addAll(setting.dns.staticIPs);
      }

      staticIps.forEach((key, value) {
        value.removeWhere((ele) {
          return !NetworkUtils.isIpv4(ele) && !NetworkUtils.isIpv6(ele);
        });
      });
      staticIps.removeWhere((key, value) {
        return value.isEmpty ||
            key.toLowerCase().endsWith(RemoteConfigManager.getConfig().host);
      });
      if (staticIps.isNotEmpty) {
        dnsOptions.servers.add(SingboxDNSServerOptions()
          ..type = "hosts"
          ..tag = kDnsTagHosts
          ..predefined = staticIps);
        // 置顶：静态映射优先于其它 DNS 规则。
        dnsOptions.rules.insert(0, {
          "domain": staticIps.keys.toList(),
          "server": kDnsTagHosts,
        });
      }
    }

    //注意:代理服务器域名的查询走的是下面这个,这个必须使用direct,否则可能会无法正常解析dns
    Set<String> dnsOutbounds = {};
    for (var outbound in outbounds) {
      String? type = outbound["type"];
      if (type == kOutboundTypeUrltest) {
      } else {
        String? server = outbound["server"]; //使用了detour的可能没有server字段
        if (server == null) {
          continue;
        }
        if (dnsOutbounds.contains(server)) {
          continue;
        }
        if (!NetworkUtils.isDomain(server, false)) {
          continue;
        }
        dnsOutbounds.add(server
            .toLowerCase()); //要转为小写,否则核心对比可能因为大小写失败(DNS query loopback in transport)
      }
    }
    if (dnsOutbounds.isNotEmpty) {
      dnsOptions.rules.add({
        "domain": dnsOutbounds.toList(),
        "server": kDnsTagOutbound,
        "name": "outbound[dns]",
        //"rewrite_ttl": 20,
      });
    }

    // 旧入站 sniff/domain_strategy 字段在 sing-box 1.13 已删（继续发会被核心拒掉），
    // 改走路由规则动作，放在所有路由规则最前面：
    // sniff 只嗅探不改走向（匹配后继续走后面的规则）；
    // resolve 只在入站域名需要解析时按 ipStrategy 解析（原 domain_strategy）。
    // sniff_override_destination 在 1.14 没有等价项，直接丢掉。
    final allInboundTags = <String>[];
    for (final e in inbounds) {
      if (e is Map && e["tag"] is String) {
        allInboundTags.add(e["tag"] as String);
      }
    }
    // kav2：规则/绕过大陆模式自动开嗅探（aa 2026-12-15：安卓
    // 分流无效、国内网站软件全走节点）。TUN 抓到的是 IP 没有域名，
    // 不嗅探 TLS/HTTP 里的域名，geosite 与域名规则永远匹配不上，
    // 全落 final 走节点；电脑系统代理自带域名所以没暴露。全局/直连
    // 不需要分流，仍按原设置。
    if ((setting.sniff.enable || (!proxyAll && !directMode)) &&
        allInboundTags.isNotEmpty) {
      route.rules.add({
        "inbound": allInboundTags,
        "action": "sniff",
      });
    }
    if (!proxyAll && setting.dns.enableInboundDomainResolve) {
      final resolveInbounds = [
        kInboundTagMixedRule,
        kInboundTagSocks,
        kInboundTagHttp,
      ].where((t) => allInboundTags.contains(t)).toList();
      if (resolveInbounds.isNotEmpty) {
        route.rules.add({
          "inbound": resolveInbounds,
          "action": "resolve",
          "strategy": setting.ipStrategy.name,
        });
      }
    }

    route.rules.add({
      "inbound": [kInboundTagMixedDirect],
      "outbound": kOutboundTagDirect,
      "name": "direct[all]",
    });

    route.rules.add({
      "inbound": [kInboundTagMixedProxy],
      // kav2：直连模式下 forward 入站的流量也直连，不走当前代理。
      "outbound": directMode ? kOutboundTagDirect : tagCurrent,
      "name": directMode ? "direct[mixed-proxy]" : "proxy[all]",
    });

    // 旧 {"protocol": "dns", "outbound": "dns_out"}：dns 出站在 1.13 已删，
    // 改走 hijack-dns 动作（把入站的 DNS 查询劫持进 dns 模块）。
    route.rules.add({
      "protocol": kOutboundTypeDns,
      "action": "hijack-dns",
    });
    if (setting.privateDirect) {
      route.rules.add({
        "ip_is_private": true,
        "outbound": kOutboundTagDirect,
        "name": "ip_is_private",
      });
    }
    bool enableFakeIp = setting.dns.proxyResolveMode ==
        SettingConfigItemDNSProxyResolveMode.fakeip;

    // kav2：直连模式不走任何分流规则（全部流量由 final=direct 兜底）；
    // 全局模式也不走（原有行为）。绕过大陆与规则模式走本块。
    if (!proxyAll && !directMode) {
      Set<String> geoSiteRuleSets = {};
      Set<String> geoIpRuleSets = {};
      // kav2：绕过大陆：geosite:cn 与 geoip:cn 走 direct，其余走 final
      //（当前代理出站）。放在所有分流规则之前；规则集定义由本块末尾的
      // geoSiteRuleSets/geoIpRuleSets 统一生成（与自定义规则的 geosite/geoip
      // 走同一条路：本地有 cn.srs 时走本地，否则走远程下载）。
      // 只在数据可用时加（codes 校验与自定义规则里 geosite/geoip 的写法一致，
      // 避免引用不存在的规则集导致核心加载失败）；不依赖
      // setting.ruleSets.enableGeoSite/enableGeoIp——模式本身就是用户的明确选择。
      // kav2 (aa 2026-12-28): tsubasa 专属规则文件
      // (tsubasa_routing.json)。仅当前节点是 tsubasa（指向本地
      // yamabiko SOCKS 10820）且 tsubasa规则开关开着时编入，
      // 排在内置/ka/v2 规则之前，优先级最高；普通节点不受影响。
      // 三组：直连 / 进隧道(tagCurrent) / 拦截。geosite/geoip
      // 只在本地有数据时引用（与 v2 规则同一套路）。
      {
        bool currentIsTsubasa = outbounds.any((o) =>
            o is Map &&
            o["tag"] == tagCurrent &&
            o["type"] == "socks" &&
            o["server"] == "127.0.0.1" &&
            o["server_port"] == 10820);
        var tsubasaRouting = TsubasaRouting.loadSync();
        if (currentIsTsubasa &&
            setting.ruleSets.selectedRule == "tsubasa" &&
            setting.ruleSets.enableTsubasaRouting &&
            tsubasaRouting.enable &&
            !tsubasaRouting.isEmpty) {
          final groups = <String, List<String>>{
            kOutboundTagDirect: tsubasaRouting.direct,
            tagCurrent: tsubasaRouting.proxy,
            kOutboundTagBlock: tsubasaRouting.block,
          };
          final groupNames = <String, String>{
            kOutboundTagDirect: "tsubasa直连",
            tagCurrent: "tsubasa进隧道",
            kOutboundTagBlock: "tsubasa拦截",
          };
          groups.forEach((outbound, entries) {
            List<String> suffix = [];
            List<String> domain = [];
            List<String> keyword = [];
            List<String> ipCidr = [];
            List<String> ruleSets = [];
            List<String> dnsRuleSets = [];
            for (var raw in entries) {
              String e = raw.trim();
              if (e.isEmpty) {
                continue;
              }
              String lower = e.toLowerCase();
              if (lower.startsWith("geosite:")) {
                String code = lower.substring(8);
                if (sitecodesHashCode.contains(code.hashCode)) {
                  geoSiteRuleSets.add(code);
                  ruleSets.add(getGeoSiteTag(code));
                  dnsRuleSets.add(getGeoSiteTag(code));
                }
              } else if (lower.startsWith("geoip:")) {
                String code = lower.substring(6);
                if (ipcodesHashCode.contains(code.hashCode)) {
                  geoIpRuleSets.add(code);
                  ruleSets.add(getGeoIpTag(code));
                }
              } else if (lower.startsWith("domain:")) {
                domain.add(lower.substring(7));
              } else if (lower.startsWith("keyword:")) {
                keyword.add(e.substring(8));
              } else if (e.contains("/") ||
                  NetworkUtils.isIpv4(e) ||
                  NetworkUtils.isIpv6(e)) {
                ipCidr.add(e.contains("/")
                    ? e
                    : (NetworkUtils.isIpv6(e) ? "$e/128" : "$e/32"));
              } else {
                suffix.add(lower);
              }
            }
            Map<String, List<dynamic>> fields = {};
            if (suffix.isNotEmpty) fields["domain_suffix"] = suffix;
            if (domain.isNotEmpty) fields["domain"] = domain;
            if (keyword.isNotEmpty) fields["domain_keyword"] = keyword;
            if (ipCidr.isNotEmpty) fields["ip_cidr"] = ipCidr;
            if (ruleSets.isNotEmpty) fields["rule_set"] = ruleSets;
            if (fields.isEmpty) {
              return;
            }
            String name = "${groupNames[outbound]}[tsubasa规则]";
            List<dynamic> ruleList = [];
            fields.forEach((k, v) => ruleList.add({k: v}));
            route.rules.add({
              "rules": ruleList,
              "outbound": outbound,
              "name": name,
              "type": "logical",
              "mode": "or",
            });
            // DNS 跟着走：直连域名用直连 DNS、进隧道用代理 DNS、
            // 拦截回空答案；ip_cidr/geoip 解析时匹配不到，不编。
            Map<String, List<dynamic>> dnsFields = {};
            if (suffix.isNotEmpty) dnsFields["domain_suffix"] = suffix;
            if (domain.isNotEmpty) dnsFields["domain"] = domain;
            if (keyword.isNotEmpty) dnsFields["domain_keyword"] = keyword;
            if (dnsRuleSets.isNotEmpty) dnsFields["rule_set"] = dnsRuleSets;
            if (dnsFields.isNotEmpty) {
              String dnsRule =
                  getDnsOutboundFromOutbound(outbound, enableFakeIp);
              if (setting.dns.enableRule || dnsRule == kDnsTagBlock) {
                List<dynamic> dnsRuleList = [];
                dnsFields.forEach((k, v) => dnsRuleList.add({k: v}));
                _addDiversionDnsRule(dnsOptions, {
                  "rules": dnsRuleList,
                  "name": "$name[dns]",
                  "type": "logical",
                  "mode": "or",
                }, dnsRule);
              }
            }
          });
        }
      }
      {
        // kav2: do NOT resolve first. A leading resolve action
        // forces every domain connection through core DNS before any
        // domain rule can match; when that resolve fails (or returns
        // a fake IP) the connection dies before the outbound and
        // never shows in the connection list (aa 2026-12-20: YouTube
        // missing entirely while alive.github.com via node and
        // Bilibili direct both worked). Resolve belongs right before
        // the geoip:cn expect-IPs fallback, after domain rules.
        // YouTube/Google video explicitly via current node, with
        // proxy DNS, so a polluted/CN answer can never send it direct.
        route.rules.add({
          "domain_suffix": [
            "youtube.com",
            "googlevideo.com",
            "ytimg.com",
            "ggpht.com",
            "youtube-nocookie.com",
          ],
          "outbound": tagCurrent,
          "name": "youtube[current]",
        });
        dnsOptions.rules.add({
          "domain_suffix": [
            "youtube.com",
            "googlevideo.com",
            "ytimg.com",
            "ggpht.com",
            "youtube-nocookie.com",
          ],
          "server": kDnsTagProxy,
          "name": "youtube[proxy][dns]",
        });
        // B站与 B站 CDN 明确直连（数据里有 bilibili/bilibili-cdn 分类）。
        for (final code in ["bilibili", "bilibili-cdn"]) {
          if (sitecodesHashCode.contains(code.hashCode)) {
            geoSiteRuleSets.add(code);
            route.rules.add({
              'rule_set': [getGeoSiteTag(code)],
              'outbound': kOutboundTagDirect,
              "name": "$code[geosite]",
            });
            dnsOptions.rules.add({
              "rule_set": [getGeoSiteTag(code)],
              "server": kDnsTagDirect,
              "name": "$code[geosite][dns]",
            });
          }
        }
        if (bypassMode && sitecodesHashCode.contains("cn".hashCode)) {
          geoSiteRuleSets.add("cn");
          route.rules.add({
            'rule_set': [getGeoSiteTag("cn")],
            'outbound': kOutboundTagDirect,
            "name": "cn[geosite]",
          });

          dnsOptions.rules.add({
            "rule_set": [getGeoSiteTag("cn")],
            "server": kDnsTagDirect,
            "name": "cn[geosite][dns]",
          });
        }
        // geoip:cn moved after diversion rules (see expect-IPs
        // fallback below) so domain rules match first.
      }

      // kav2：第 40 点 v2rayN 路由：B 开着时，把当前方案里启用的规则
      // 编在绕过大陆 cn 规则之后、Karing 分流组之前；先匹配先赢，手写规则
      // 优先于预置分组。B 关着时本块不产生任何规则。动作解析与分流规则
      // 同一套口径（direct/block/urltest/currentSelected/指定节点/
      // 按 tag 找节点/多节点故障转移）。
      // 第 41 点：规则集（geosite:/geoip:）编成 rule_set 引用并注册
      // 规则集数据（只在本地有该规则集数据时引用，跟绕过大陆 cn 规则
      // 同一套路；没有数据的那条规则集不编入，条件被掏空的规则整条
      // 跳过）；端口范围编 port_range；network / inbound 照抄；
      // domain 栏里的 "domain:" 前缀去掉再编（sing-box 只要裸域名）。
      if (setting.ruleSets.enableV2rayRouting && setting.ruleSets.lastNonTsubasaV2) {
        var schemes = V2rayRoutingSchemes.loadSync();
        var scheme = schemes.currentScheme;
        for (int ruleIndex = 0;
            ruleIndex < scheme.rules.length;
            ++ruleIndex) {
          var rule = scheme.rules[ruleIndex];
          if (!rule.enable || !rule.hasMatch) {
            continue;
          }
          String? ruleTag = V2rayRoutingSchemes.resolveOutboundTag(
            rule,
            tagCurrent,
            ruleIndex: ruleIndex,
          );
          if (ruleTag == null || ruleTag.isEmpty) {
            continue;
          }
          if (!allOutBoundsTags.contains(ruleTag)) {
            continue;
          }
          Map<String, List<dynamic>> rules = {};
          if (rule.domainSuffix.isNotEmpty) {
            rules["domain_suffix"] = rule.domainSuffix;
          }
          if (rule.domain.isNotEmpty) {
            rules["domain"] = rule.domain
                .map((e) =>
                    e.startsWith("domain:") ? e.substring(7) : e)
                .toList();
          }
          if (rule.domainKeyword.isNotEmpty) {
            rules["domain_keyword"] = rule.domainKeyword;
          }
          if (rule.domainRegex.isNotEmpty) {
            rules["domain_regex"] = rule.domainRegex;
          }
          if (rule.ipCidr.isNotEmpty) {
            rules["ip_cidr"] = rule.ipCidr;
          }
          if (rule.port.isNotEmpty) {
            rules["port"] = rule.port;
          }
          // sing-box rejects port 0; 0-65535 means all ports, drop it.
          final validPortRanges = rule.portRanges
              .where((e) => e.trim() != "0-65535")
              .map((e) => e.startsWith("0-") ? "1-${e.substring(2)}" : e)
              .toList();
          if (validPortRanges.isNotEmpty) {
            rules["port_range"] = validPortRanges;
          }
          if (rule.protocol.isNotEmpty) {
            rules["protocol"] = rule.protocol;
          }
          if (rule.network.isNotEmpty) {
            rules["network"] = [rule.network];
          }
          if (rule.inboundTag.isNotEmpty) {
            rules["inbound"] = [rule.inboundTag];
          }
          if (rule.ruleSet.isNotEmpty) {
            List<String> ruleSets = [];
            for (var rs in rule.ruleSet) {
              if (rs.startsWith("geosite:")) {
                String value = rs.substring(8);
                if (sitecodesHashCode.contains(value.hashCode)) {
                  ruleSets.add(rs);
                  geoSiteRuleSets.add(value);
                }
              } else if (rs.startsWith("geoip:")) {
                String value = rs.substring(6);
                if (ipcodesHashCode.contains(value.hashCode)) {
                  ruleSets.add(rs);
                  geoIpRuleSets.add(value);
                }
              } else if (rs.isNotEmpty) {
                ruleSets.add(rs);
              }
            }
            if (ruleSets.isNotEmpty) {
              rules["rule_set"] = ruleSets;
            }
          }
          if (rules.isEmpty) {
            continue;
          }
          List<dynamic> ruleList = [];
          rules.forEach((k, v) => ruleList.add({k: v}));
          String name = "${rule.name}[v2规则]";
          route.rules.add({
            "rules": ruleList,
            "outbound": ruleTag,
            "name": name,
            "type": "logical",
            // v2rayN rule fields are AND across fields (values in one
            // field are OR, already a list). "or" here made the preset
            // block-udp443 rule block all port 443 and all UDP, so v2
            // mode could not open any HTTPS site (aa 2026-12-14).
            "mode": "and",
          });

          rules.remove("ip_cidr");
          if (rules.isNotEmpty) {
            List<dynamic> ruleDNSList = [];
            rules.forEach((k, v) {
              if (k == "rule_set") {
                // DNS 规则里 geoip 匹配不到（解析时还没有 IP），
                // 跟 Karing 分流循环一样滤掉，只留 geosite。
                var ruleSetsNoGeoip = [];
                for (var rs in v) {
                  if (!(rs is String && rs.startsWith("geoip"))) {
                    ruleSetsNoGeoip.add(rs);
                  }
                }
                if (ruleSetsNoGeoip.isNotEmpty) {
                  ruleDNSList.add({k: ruleSetsNoGeoip});
                }
              } else {
                ruleDNSList.add({k: v});
              }
            });
            if (ruleDNSList.isNotEmpty) {
              String dnsRule =
                  getDnsOutboundFromOutbound(ruleTag, enableFakeIp);
              if (setting.dns.enableRule) {
                String fakeip = dnsRule == kDnsTagFakeIp ? "-fakeip" : "";
                _addDiversionDnsRule(dnsOptions, {
                  "rules": ruleDNSList,
                  "name": "$name[dns$fakeip]",
                  "type": "logical",
                  "mode": "and",
                }, dnsRule);
              } else if (dnsRule == kDnsTagBlock) {
                _addDiversionDnsRule(dnsOptions, {
                  "rules": ruleDNSList,
                  "name": "$name[dns]",
                  "type": "logical",
                  "mode": "and",
                }, dnsRule);
              }
            }
          }
        }
        // 第 41 点：当前方案配了自定义 sing-box rule-set，且是 http(s)
        // 的 .srs/.json 地址时，作为远程 rule_set 加进配置（tag 固定
        // v2-custom-ruleset，供规则的 rule_set 栏引用）；本地路径
        // 只存字段，不加进配置。
        String customRuleSet = scheme.customRuleSet.trim();
        if (customRuleSet.startsWith("http://") ||
            customRuleSet.startsWith("https://")) {
          SingboxRouteRuleSetOptions option = SingboxRouteRuleSetOptions();
          option.tag = V2rayRoutingSchemes.kCustomRuleSetTag;
          option.type = "remote";
          option.url = customRuleSet;
          option.format =
              customRuleSet.toLowerCase().endsWith(".json") ? "source" : "binary";
          option.download_detour = tagCurrent;
          route.rule_set.add(option.toJson());
        }
      }

      bool forword = remoteConfig.forwards.contains("*") ||
          remoteConfig.forwards.contains(regionCode);
      List<String> directDomains = [];
      if (!forword) {
        if (remoteConfig.sentry.isNotEmpty) {
          directDomains.add(remoteConfig.sentry);
        }
      }

      if (directDomains.isNotEmpty) {
        route.rules.add({
          "domain_suffix": directDomains,
          "outbound": kOutboundTagDirect,
          "name": "direct[ka规则]",
        });

        dnsOptions.rules.add({
          "domain_suffix": directDomains,
          "server": kDnsTagDirect,
          "name": "direct[ka规则][dns]",
        });
      }

      List<String> proxyDomains = [];
      Uri? uri = Uri.tryParse(setting.speedTest);
      if ((uri != null) && uri.host.isNotEmpty) {
        proxyDomains.add(uri.host);
      }
      if (forword) {
        if (remoteConfig.sentry.isNotEmpty) {
          proxyDomains.add(remoteConfig.sentry);
        }
      }
      if (proxyDomains.isNotEmpty) {
        route.rules.add({
          "domain_suffix": proxyDomains,
          "outbound": tagCurrent,
          "name": "current[ka规则]",
        });

        dnsOptions.rules.add({
          "domain_suffix": proxyDomains,
          "server": kDnsTagProxy,
          "name": "proxy[ka规则][dns]",
        });
      }
      if (remoteISPConfig.id.isNotEmpty &&
          remoteISPConfig.proxyDomains.isNotEmpty) {
        route.rules.add({
          "domain_suffix": remoteISPConfig.proxyDomains,
          "outbound": tagCurrent,
          "name": "current[isp]",
        });

        dnsOptions.rules.add({
          "domain_suffix": remoteISPConfig.proxyDomains,
          "server": kDnsTagProxy,
          "name": "proxy[isp][dns]",
        });
      }

      route.rules.add({
        "domain_suffix": [remoteConfig.host],
        "outbound": forword ? tagCurrent : kOutboundTagDirect,
        "name": forword ? "current[ka规则]" : "direct[ka规则]",
      });

      dnsOptions.rules.add({
        "domain_suffix": [remoteConfig.host],
        "server": kDnsTagProxy,
        "name": "proxy[ka规则][dns]",
      });
      /*if (Platform.isAndroid) {
        route.rules.add({
          "package_name": [AppUtils.getId()],
          "outbound": kOutboundTagDirect,
          "name": "direct[ka规则]",
        });
      }*/
      Set<String> aclRuleSets = {};

      bool hasRuleSet = false;
      var rulesets = ServerManager.getDiversionGroupConfig().ruleSetItems;
      Map<String, ServerDiversionGroupRuleSetItem> rulesetsMap = {};
      for (var rs in rulesets) {
        rulesetsMap[rs.tag] = rs;
      }
      bool geositeSetted = false;
      bool geoipSetted = false;
      Set<String> rSets = {};
      Set<String> ruleSets = {};
      String hostSuffixfix = ".${remoteConfig.host}";
      // kav2：第 40 点：A 关着时 Karing 分流组整段不编入
      //（纯 v2rayN 或无规则）；A 开着时与改动前完全一致。
      // kav2：第 53 点：机场（VPN服务商）分流组单独处理——
      // 只看“禁用VPN服务商分流规则”开关，跟 ka 开关无关
      //（跟私有网络直连一样，是独立的路由规则）。
      // 其他组（自定义、GeoSite、GeoIP、final、ACL）仍只在 ka 开着时编入。
      var diversionGroupsToApply = diversionGroups.where((item) {
        var rg = item.item1;
        bool isIspGroup = rg.groupid != ServerManager.getCustomGroupId() &&
            rg.groupid != ServerManager.getFinalGroupId() &&
            rg.groupid != ServerManager.getGeoSiteGroupId() &&
            rg.groupid != ServerManager.getGeoIpGroupId() &&
            rg.groupid != ServerManager.getAclGroupId();
        if (isIspGroup) {
          return !setting.ruleSets.disableISPDiversionGroup;
        }
        return setting.ruleSets.enableKaDiversion && !setting.ruleSets.lastNonTsubasaV2;
      }).toList();
      for (var item in diversionGroupsToApply) {
        DiversionRulesGroup rg = item.item1;
        ProxyConfig pc = item.item2;
        if (pc.groupid != ServerManager.getUrltestGroupId() &&
            pc.groupid != ServerManager.getCurrentSelectedGroupId()) {
          if (!allOutBoundsTags.contains(pc.tag)) {
            continue;
          }
        }
        if (pc.groupid != ServerManager.getUrltestGroupId()) {
          ServerConfigGroupItem? pcgroup =
              ServerManager.getByGroupId(pc.groupid);
          if (pcgroup == null || !pcgroup.enable) {
            continue;
          }
        }

        if (groupid.isNotEmpty) {
          if (rg.groupid != groupid) {
            continue;
          }
        }
        if (pc.groupid == ServerManager.getUrltestGroupId()) {
          pc.tag = ServerManager.getUrltestTagForCustom(pc.tag);
          if (!allOutBoundsTags.contains(pc.tag)) {
            continue;
          }
        }
        String ruleTag = pc.groupid == ServerManager.getCurrentSelectedGroupId()
            ? tagCurrent
            : pc.tag;
        if (rg.groupid == ServerManager.getFinalGroupId()) {
          route.final_ = pc.tag.isNotEmpty ? pc.tag : tagCurrent;
        } else if (rg.groupid == ServerManager.getGeoSiteGroupId()) {
          if (setting.ruleSets.enableGeoSite) {
            geoSiteRuleSets.add(rg.name);
            route.rules.add({
              'rule_set': [getGeoSiteTag(rg.name)],
              'outbound': ruleTag,
              "name": "${rg.name}[geosite]",
            });

            String dnsRule = getDnsOutboundFromOutbound(ruleTag, enableFakeIp);
            if (setting.dns.enableRule) {
              String fakeip = dnsRule == kDnsTagFakeIp ? "-fakeip" : "";
              _addDiversionDnsRule(dnsOptions, {
                "rule_set": [getGeoSiteTag(rg.name)],
                "name": "${rg.name}[geosite][dns$fakeip]",
              }, dnsRule);
            } else if (dnsRule == kDnsTagBlock) {
              _addDiversionDnsRule(dnsOptions, {
                "rule_set": [getGeoSiteTag(rg.name)],
                "name": "${rg.name}[geosite][dns]",
              }, dnsRule);
            }
          }
        } else if (rg.groupid == ServerManager.getGeoIpGroupId()) {
          if (setting.ruleSets.enableGeoIp) {
            if (!geositeSetted) {
              geositeSetted = true;

              _rulesetAddGeosite(
                  regionCode, setting, geoSiteRuleSets, route, dnsOptions);
            }

            geoIpRuleSets.add(rg.name);
            route.rules.add({
              'rule_set': [getGeoIpTag(rg.name)],
              'outbound': ruleTag,
              "name": "${rg.name}[geoip]",
            });
          }
        } else if (rg.groupid == ServerManager.getAclGroupId()) {
          if (setting.ruleSets.enableAcl) {
            if (!geositeSetted) {
              geositeSetted = true;

              _rulesetAddGeosite(
                  regionCode, setting, geoSiteRuleSets, route, dnsOptions);
            }
            if (!geoipSetted) {
              geoipSetted = true;
              _rulesetAddGeoip(regionCode, setting, geoIpRuleSets, route);
            }
            aclRuleSets.add(rg.name);
            route.rules.add({
              'rule_set': [getAclTag(rg.name)],
              'outbound': ruleTag,
              "name": "${rg.name}[acl]",
            });

            String dnsRule = getDnsOutboundFromOutbound(ruleTag, enableFakeIp);
            if (setting.dns.enableRule) {
              String fakeip = dnsRule == kDnsTagFakeIp ? "-fakeip" : "";
              _addDiversionDnsRule(dnsOptions, {
                "rule_set": [getAclTag(rg.name)],
                "name": "${rg.name}[acl][dns$fakeip]",
              }, dnsRule);
            } else if (dnsRule == kDnsTagBlock) {
              _addDiversionDnsRule(dnsOptions, {
                "rule_set": [getAclTag(rg.name)],
                "name": "${rg.name}[acl][dns]",
              }, dnsRule);
            }
          }
        } else {
          ServerConfigGroupItem? group = ServerManager.getByGroupId(rg.groupid);
          if (group == null || !group.enable) {
            continue;
          }
          if (group.groupid == ServerManager.getCustomGroupId()) {
            group.remark = t.meta.custom;
            /*if (setting.ruleSets.disableCustomDiversionGroup) {
              continue;
            }*/
            if (!group.enableDiversionRules) {
              continue;
            }
          } else {
            // kav2：第 53 点：禁用VPN服务商的判断已移到上面
            // 的 diversionGroupsToApply 过滤里（跟 ka 开关无关），
            // 这里只看分组自身的启用开关。
            if (!group.enableDiversionRules) {
              continue;
            }
          }
          if (Platform.isAndroid) {
            rg.package.remove(AppUtils.getId());
          }
          if (PlatformUtils.isPC()) {
            rg.processName.remove(PathUtils.getExeName());
            rg.processName.remove(PathUtils.serviceExeName());
            for (int i = 0; i < rg.processPath.length; ++i) {
              if (rg.processPath.contains(PathUtils.getExeName())) {
                rg.processPath.removeAt(i);
                --i;
              }
            }
          }

          for (int i = 0; i < rg.domainSuffix.length; ++i) {
            if (rg.domainSuffix[i] == remoteConfig.host ||
                rg.domainSuffix[i].contains(hostSuffixfix) ||
                rg.domainSuffix[i].contains(remoteConfig.sentry)) {
              rg.domainSuffix.removeAt(i);
              --i;
            }
          }
          for (int i = 0; i < rg.domainKeyword.length; ++i) {
            if (rg.domainKeyword[i] == remoteConfig.host ||
                rg.domainKeyword[i].contains(hostSuffixfix) ||
                rg.domainKeyword[i].contains(remoteConfig.sentry)) {
              rg.domainKeyword.removeAt(i);
              --i;
            }
          }
          for (int i = 0; i < rg.domain.length; ++i) {
            if (rg.domain[i] == remoteConfig.host ||
                rg.domain[i].contains(hostSuffixfix) ||
                rg.domain[i].contains(remoteConfig.sentry)) {
              rg.domain.removeAt(i);
              --i;
            }
          }

          if (rg.domainSuffix.isNotEmpty ||
              rg.domainKeyword.isNotEmpty ||
              rg.domain.isNotEmpty ||
              rg.domainRegex.isNotEmpty ||
              rg.ipCidr.isNotEmpty ||
              rg.port.isNotEmpty ||
              rg.protocol.isNotEmpty ||
              rg.networkType.isNotEmpty ||
              rg.wifiSsid.isNotEmpty ||
              rg.wifiBssid.isNotEmpty ||
              rg.ruleSet.isNotEmpty ||
              rg.ruleSetBuildIn.isNotEmpty ||
              rg.package.isNotEmpty ||
              rg.processName.isNotEmpty ||
              rg.processPath.isNotEmpty ||
              rg.processDir.isNotEmpty) {
            String name = "${rg.name}[${group.remark}]";
            Map<String, List<dynamic>> rules = {};

            if (rg.domainSuffix.isNotEmpty) {
              rules["domain_suffix"] = rg.domainSuffix;
            }
            if (rg.domain.isNotEmpty) {
              rules["domain"] = rg.domain;
            }
            if (rg.domainKeyword.isNotEmpty) {
              rules["domain_keyword"] = rg.domainKeyword;
            }
            if (rg.domainRegex.isNotEmpty) {
              rules["domain_regex"] = rg.domainRegex;
            }
            if (rg.ipCidr.isNotEmpty) {
              rules["ip_cidr"] = rg.ipCidr;
            }
            if (rg.port.isNotEmpty) {
              rules["port"] = rg.port;
            }
            if (rg.protocol.isNotEmpty) {
              rules["protocol"] = rg.protocol;
            }
            if (rg.networkType.isNotEmpty) {
              rules["network_type"] = rg.networkType;
            }
            if (rg.wifiSsid.isNotEmpty) {
              rules["wifi_ssid"] = rg.wifiSsid;
            }
            if (rg.wifiBssid.isNotEmpty) {
              rules["wifi_bssid"] = rg.wifiBssid;
            }
            if (Platform.isAndroid) {
              if (rg.package.isNotEmpty) {
                rules["package_name"] = rg.package;
              }
            }
            if (PlatformUtils.isPC()) {
              if (rg.processName.isNotEmpty) {
                rules["process_name"] = rg.processName;
              }
              if (rg.processPath.isNotEmpty) {
                rules["process_path"] = rg.processPath;
              }
              if (rg.processDir.isNotEmpty) {
                rules["process_path_regex"] =
                    DiversionRulesGroup.appendProcessPathRegex(rg.processDir);
              }
            }

            List<String> rsets = [];
            if (rg.ruleSet.isNotEmpty) {
              for (var rs in rg.ruleSet) {
                if (rulesetsMap[rs] != null) {
                  if (rSets.contains(rs)) {
                    continue;
                  }
                  rSets.add(rs);
                  rsets.add(rs);
                }
              }
              if (rsets.isNotEmpty) {
                hasRuleSet = true;
                rules["rule_set"] = rsets;
              }
            }
            if (rg.ruleSetBuildIn.isNotEmpty) {
              for (var rs in rg.ruleSetBuildIn) {
                if (rSets.contains(rs)) {
                  continue;
                }
                rSets.add(rs);
                List<String> parts = rs.split(":");
                if (parts.length != 2) {
                  continue;
                }
                String value = parts[1].trim();

                switch (parts[0].trim()) {
                  case "geosite":
                    if (setting.ruleSets.enableGeoSite) {
                      if ((exportType != SingboxExportType.singbox) ||
                          setting.ruleSets.useRemoteGeoSite) {
                        if (sitecodesHashCode.contains(value.hashCode)) {
                          rsets.add(rs);
                          geoSiteRuleSets.add(value);
                        }
                      }
                    }
                    break;
                  case "geoip":
                    if (setting.ruleSets.enableGeoIp) {
                      if ((exportType != SingboxExportType.singbox) ||
                          setting.ruleSets.useRemoteGeoIp) {
                        if (ipcodesHashCode.contains(value.hashCode)) {
                          rsets.add(rs);
                          geoIpRuleSets.add(value);
                        }
                      }
                    }
                    break;
                  case "acl":
                    if (setting.ruleSets.enableAcl) {
                      if ((exportType != SingboxExportType.singbox) ||
                          setting.ruleSets.useRemoteAcl) {
                        if (aclcodesHashCode.contains(value.hashCode)) {
                          rsets.add(rs);
                          aclRuleSets.add(value);
                        }
                      }
                    }
                    break;
                }
              }
              if (rsets.isNotEmpty) {
                hasRuleSet = true;
                rules["rule_set"] = rsets;
              }
            }
            if (rules.isEmpty) {
              continue;
            }
            List<dynamic> ruleList = [];
            rules.forEach((k, v) => ruleList.add({k: v}));
            route.rules.add({
              "rules": ruleList,
              "outbound": ruleTag,
              "name": name,
              "type": "logical",
              "mode": rg.or ? "or" : "and",
            });

            rules.remove("ip_cidr");
            if (rules.isNotEmpty) {
              List<dynamic> ruleDNSList = [];
              rules.forEach((k, v) {
                if (k == "rule_set") {
                  var rule_sets = v as List<String>;
                  var rule_sets_no_geoip = [];
                  for (int i = 0; i < rule_sets.length; ++i) {
                    if (!rule_sets[i].startsWith("geoip")) {
                      rule_sets_no_geoip.add(rule_sets[i]);
                    }
                  }
                  if (rule_sets_no_geoip.isNotEmpty) {
                    ruleDNSList.add({k: rule_sets_no_geoip});
                  }
                } else {
                  ruleDNSList.add({k: v});
                }
              });
              if (ruleDNSList.isNotEmpty) {
                String dnsRule =
                    getDnsOutboundFromOutbound(ruleTag, enableFakeIp);
                if (setting.dns.enableRule) {
                  String fakeip = dnsRule == kDnsTagFakeIp ? "-fakeip" : "";
                  _addDiversionDnsRule(dnsOptions, {
                    "rules": ruleDNSList,
                    "name": "$name[dns$fakeip]",
                    "type": "logical",
                    "mode": rg.or ? "or" : "and",
                  }, dnsRule);
                } else if (dnsRule == kDnsTagBlock) {
                  _addDiversionDnsRule(dnsOptions, {
                    "rules": ruleDNSList,
                    "name": "$name[dns]",
                    "type": "logical",
                    "mode": rg.or ? "or" : "and",
                  }, dnsRule);
                }
              }
            }
          }
        }
      }

      // kav2: expect-IPs fallback after the user's v2/ka rules
      // so it never preempts them: a domestic domain missed by
      // geosite resolves to a CN IP and goes direct instead of
      // buffering through the node (Bilibili CDN). Resolve sits
      // here, not at the top, and is skipped in fakeip mode (a fake
      // IP never matches geoip:cn and dialing it breaks the
      // connection); domain rules above already decided the rest.
      if (!enableFakeIp && ipcodesHashCode.contains("cn".hashCode)) {
        if (allInboundTags.isNotEmpty) {
          route.rules.add({
            "inbound": allInboundTags,
            "action": "resolve",
            "strategy": setting.ipStrategy.name,
            "name": "resolve[expect-ips]",
          });
        }
        geoIpRuleSets.add("cn");
        route.rules.add({
          'rule_set': [getGeoIpTag("cn")],
          'outbound': kOutboundTagDirect,
          "name": "cn[geoip][expect-ips]",
        });
      }
      if (regionCode.isNotEmpty) {
        if (!geositeSetted) {
          geositeSetted = true;
          if (setting.ruleSets.autoAppendRegionGeoSite) {
            _rulesetAddGeosite(
                regionCode, setting, geoSiteRuleSets, route, dnsOptions);
          }
        }
        if (!geoipSetted) {
          geoipSetted = true;
          if (setting.ruleSets.autoAppendRegionGeoIp) {
            _rulesetAddGeoip(regionCode, setting, geoIpRuleSets, route);
          }
        }
      }

      var use = ServerManager.getUse();
      Uri? uriGeoSite = Uri.tryParse(remoteConfig.geosite);
      Uri? uriGeoIp = Uri.tryParse(remoteConfig.geoip);
      Uri? uriAcl = Uri.tryParse(remoteConfig.acl);
      String? downloadDetourGeoSite = uriGeoSite != null &&
              use.rulesetDirectDownload.contains(uriGeoSite.host)
          ? kOutboundTagDirect
          : tagCurrent;
      String? downloadDetourGeoIp =
          uriGeoIp != null && use.rulesetDirectDownload.contains(uriGeoIp.host)
              ? kOutboundTagDirect
              : tagCurrent;
      String? downloadDetourAcl =
          uriAcl != null && use.rulesetDirectDownload.contains(uriAcl.host)
              ? kOutboundTagDirect
              : tagCurrent;
      for (var rs in geoSiteRuleSets) {
        SingboxRouteRuleSetOptions option = SingboxRouteRuleSetOptions();
        option.tag = getGeoSiteTag(rs);
        option.format = "binary";
        if (geoSiteDir.isEmpty ||
            setting.ruleSets.useRemoteGeoSite ||
            (exportType != SingboxExportType.karing)) {
          option.type = "remote";
          option.url = "${remoteConfig.geosite}/$rs.srs";
          option.download_detour = downloadDetourGeoSite;
        } else {
          option.type = "local";
        }
        if (exportType == SingboxExportType.karing) {
          option.is_asset = null; // kav2: official sing-box rejects is_asset; native side extracts assets to disk
          option.path = "flutter_assets/assets/datas/geosite/$rs.srs";
        }

        route.rule_set.add(option.toJson());
      }
      for (var rs in geoIpRuleSets) {
        SingboxRouteRuleSetOptions option = SingboxRouteRuleSetOptions();
        option.tag = getGeoIpTag(rs);
        option.format = "binary";
        if (geoIpDir.isEmpty ||
            setting.ruleSets.useRemoteGeoIp ||
            (exportType != SingboxExportType.karing)) {
          option.type = "remote";
          option.url = "${remoteConfig.geoip}/$rs.srs";
          option.download_detour = downloadDetourGeoIp;
        } else {
          option.type = "local";
        }
        if (exportType == SingboxExportType.karing) {
          option.is_asset = null; // kav2: official sing-box rejects is_asset; native side extracts assets to disk
          option.path = "flutter_assets/assets/datas/geoip/$rs.srs";
        }

        route.rule_set.add(option.toJson());
      }
      for (var rs in aclRuleSets) {
        SingboxRouteRuleSetOptions option = SingboxRouteRuleSetOptions();
        option.tag = getAclTag(rs);
        option.format = "binary";
        if (aclDir.isEmpty ||
            setting.ruleSets.useRemoteAcl ||
            (exportType != SingboxExportType.karing)) {
          option.type = "remote";
          option.url = "${remoteConfig.acl}/$rs.srs";
          option.download_detour = downloadDetourAcl;
        } else {
          option.type = "local";
        }
        if (exportType == SingboxExportType.karing) {
          option.is_asset = null; // kav2: official sing-box rejects is_asset; native side extracts assets to disk
          option.path = "flutter_assets/assets/datas/acl/$rs.srs";
        }

        route.rule_set.add(option.toJson());
      }
      if (hasRuleSet) {
        for (var rs in rulesets) {
          if (rs.url == null) {
            continue;
          }
          if (!rSets.contains(rs.tag)) {
            continue;
          }
          if (ruleSets.contains(rs.tag)) {
            continue;
          }
          ruleSets.add(rs.tag);

          Uri? uri = Uri.tryParse(rs.url!);
          SingboxRouteRuleSetOptions option = rs.clone();
          option.download_detour =
              uri != null && use.rulesetDirectDownload.contains(uri.host)
                  ? kOutboundTagDirect
                  : tagCurrent;

          route.rule_set.add(option.toJson());
        }
      }
    }

    if (enableFakeIp) {
      dnsOptions.rules.add({
        //"inbound": [SingboxInboundTunOptions.tag],
        "query_type": ["A", "AAAA"],
        "server": kDnsTagFakeIp,
        "rewrite_ttl": 1,
        "disable_cache": true,
        "name": "[dns-fakeip]",
      });
    }

    // kav2 (aa 2026-12-27): 当前节点是 tsubasa（sing-box 里
    // 是指向本地 yamabiko SOCKS 10820 的 socks 出站）时，代理
    // DNS 固定走隧道：服务器固定为 DoH 1.1.1.1/8.8.8.8（与
    // yamabiko.toml 的 dns 同值），detour 固定指当前出站，不受
    // 用户 DNS 设置与 proxyResolveMode=direct 影响。SOCKS 串联
    // 下分流在 sing-box 做、域名可能在 yamabiko 侧解析，两边
    // DNS 不一致会分流错位（国内绕远路/国外直连打不开），固定
    // 同一组 DNS 且都经隧道解析才一致。直连 DNS（国内域名）
    // 不动，仍走本地/223.5.5.5。
    bool currentIsTsubasaSocks = outbounds.any((o) =>
        o is Map &&
        o["tag"] == tagCurrent &&
        o["type"] == "socks" &&
        o["server"] == "127.0.0.1" &&
        o["server_port"] == 10820);
    if (currentIsTsubasaSocks &&
        route.final_ != kOutboundTagDirect &&
        route.final_ != kOutboundTagBlock) {
      dnsOptions.servers.removeWhere((s) =>
          s.tag == kDnsTagProxy || s.tag.startsWith("$kDnsTagProxy-"));
      const fixedProxyDns = [
        "https://1.1.1.1/dns-query",
        "https://8.8.8.8/dns-query",
      ];
      for (var i = 0; i < fixedProxyDns.length; i++) {
        final entry = SingboxDNSServerOptions.parseAddress(
          fixedProxyDns[i],
          tag: i == 0 ? kDnsTagProxy : "$kDnsTagProxy-${i + 1}",
          detour: tagCurrent,
        );
        if (entry != null) {
          dnsOptions.servers.add(entry);
        }
      }
    }

    // 代理 DNS 服务器的 detour：按最终出站定（dns() 里设的 WARP detour
    // 会被这里覆盖，与原来行为一致）。
    // 注意：每组地址会展开成多个条目（第一条保留原 tag，其余加 -2/-3 后缀），
    // 这里按逻辑 tag 匹配，-2/-3 条目一起改。
    for (var server in dnsOptions.servers) {
      if (server.tag == kDnsTagProxy ||
          server.tag.startsWith("$kDnsTagProxy-")) {
        // sing-box 1.14：detour 指向空 direct 出站会 FATAL（见 dns() 注释）；
        // 走直连时不写 detour（默认直连拨号，行为一致），走代理时才写 tagCurrent。
        // 注：tagCurrent 为 direct_out 的情况（无节点时）已被上一分支
        // route.final_ == direct_out 拦住，不会进 else 分支。
        // tsubasa 当前节点在 sing-box 里是指向 yamabiko 的 socks
        // 出站（2026-12-27 改架构，不再是占位空 direct），detour
        // 指它就是 DNS 经隧道解析，固定如此（见上 currentIsTsubasaSocks）。
        bool currentIsEmptyDirect = outbounds.any((o) =>
            o is Map && o["tag"] == tagCurrent && o["type"] == "direct");
        if (route.final_ == kOutboundTagDirect ||
            route.final_ == kOutboundTagBlock ||
            currentIsEmptyDirect) {
          server.detour = null;
        } else {
          server.detour = setting.dns.proxyResolveMode ==
                      SettingConfigItemDNSProxyResolveMode.direct &&
                  !currentIsTsubasaSocks
              ? null
              : tagCurrent;
        }
      }
      // local/dhcp/fakeip 是本地解析，不走 detour、不用 domain_resolver
      //（parseAddress 里本来就没给它们设，这里是兜底）。
      if (server.type == "local" ||
          server.type == "dhcp" ||
          server.type == "fakeip") {
        server.detour = null;
        server.domain_resolver = null;
      }
    }

    dnsOptions.final_ = getDnsOutboundFinalFromOutbound(route.final_);
      if (setting.dns.ttl.inSeconds > 0) {
        var ttl = setting.dns.ttl;
        if (ttl.inDays > 365) {
          ttl = const Duration(days: 365);
        }
        if (ttl.inSeconds < 5) {
          ttl = const Duration(seconds: 5);
        }
        for (var rule in dnsOptions.rules) {
          if (rule is Map) {
            // fakeip 与 predefined（拦截）规则不重写 TTL：
            // fakeip 的 TTL 由它自带的 rewrite_ttl=1 定；
            // predefined 规则不查服务器，TTL 无意义。
            if (rule["server"] != kDnsTagFakeIp &&
                rule["action"] != "predefined") {
              rule["rewrite_ttl"] = ttl.inSeconds;
            }
          }
        }
      }

    // sing-box 1.14 的 DNS/路由规则不接受 name 字段（unknown field 会 FATAL），
    // 导出时一律去掉（name 只在 Karing 内部展示用，不进核心配置）。
    for (var rule in dnsOptions.rules) {
      if (rule is Map) {
        rule.remove("name");
      }
    }
    for (var rule in route.rules) {
      if (rule is Map) {
        rule.remove("name");
      }
    }

    return route;
  }

  static void optimizationOutboundsByRoute(List<dynamic> outbounds,
      Set<String> urltestCustomGroupTags, SingboxRoute route) {
    Set<String> obs = {};
    for (var r in route.rules) {
      if (r["outbound"] != null) {
        obs.add(r["outbound"]);
      }
    }
    for (int i = 0; i < outbounds.length; ++i) {
      var outbound = outbounds[i];
      if (outbound["type"] == kOutboundTypeUrltest) {
        var tag = outbound["tag"];
        if (tag != null) {
          if (!obs.contains(tag)) {
            outbounds[i]["interval"] = "-1s";
          }
        }
      }
    }
  }

  static String getOutboundFromCurrentSelector(
      bool proxyAll, dynamic selectOubbound, List<dynamic> outbounds) {
    late String tag;
    if (proxyAll) {
      if (selectOubbound != null) {
        tag = selectOubbound["tag"];
      } else {
        tag = kOutboundTagUrltest;
      }
    } else {
      if (selectOubbound != null) {
        tag = selectOubbound["tag"];
      } else {
        if (outbounds.isEmpty) {
          tag = kOutboundTagDirect;
        } else {
          tag = kOutboundTagUrltest;
        }
      }
    }
    return tag;
  }

  static String getGeoSiteTag(String rule) {
    return "geosite:$rule";
  }

  static String getGeoIpTag(String rule) {
    return "geoip:$rule";
  }

  static String getAclTag(String rule) {
    return "acl:$rule";
  }

  // 分流 DNS 规则：拦截（block）不能再指到已删的 dns_block_out 服务器，
  // 改走 predefined 动作（直接回 NOERROR 空答案，不查任何服务器）。
  // 其它（direct/proxy/fakeip）仍指到对应的服务器。
  static void _addDiversionDnsRule(
    SingboxDNSOptions dnsOptions,
    Map<String, dynamic> rule,
    String dnsRule,
  ) {
    if (dnsRule == kDnsTagBlock) {
      rule["action"] = "predefined";
      rule["rcode"] = "NOERROR";
    } else {
      rule["server"] = dnsRule;
    }
    dnsOptions.rules.add(rule);
  }

  static String getDnsOutboundFromOutbound(
      String outbound, bool? dnsEnableFakeIp) {
    switch (outbound) {
      case kOutboundTagBlock:
        return kDnsTagBlock;
      case kOutboundTagDirect:
        return kDnsTagDirect;
    }

    if (dnsEnableFakeIp == true) {
      return kDnsTagFakeIp;
    }
    return kDnsTagProxy;
  }

  static String getDnsOutboundFinalFromOutbound(String outbound) {
    switch (outbound) {
      case kOutboundTagBlock:
        // dns.final_ 只能指到真实存在的服务器（旧 dns_block_out 已删），
        // 拦截出站兜底时改走 direct 解析。
        return kDnsTagDirect;
      case kOutboundTagDirect:
        return kDnsTagDirect;
    }

    return kDnsTagProxy;
  }

  static bool canBuildOutbound(ProxyConfig config) {
    if (config.raw == null) {
      return false;
    }
    if (config.raw is! Map) {
      return false;
    }
    return true;
  }

  static dynamic buildOutbound(ProxyConfig config) {
    if (!canBuildOutbound(config)) {
      return null;
    }
    // kav2 (aa 2026-12-27): tsubasa 改走本地 SOCKS 通道。
    // 原生 adapter/TUN 模式需要管理员权限建网卡、抢默认路由，
    // 与 sing-box TUN/系统代理互相截流，真机反复出现显示已连接
    // 但无流量无网络。yamabiko 的 socks-listen 模式不需管理员、
    // 不建网卡，测延迟已实测经它真往返通；sing-box 把该走节点
    // 的流量转给它，国内直连/国外进隧道仍由 ka/v2 分流规则定。
    if (config.type == "tsubasa") {
      return {
        "type": "socks",
        "tag": config.tag,
        "server": "127.0.0.1",
        "server_port": 10820,
        "version": "5",
      };
    }
    //singbox导入的,老的数据可能存在raw里的tag和config里的tag没有同步的情况,这里订正一下
    if (config.raw["tag"] != config.tag) {
      config.raw["tag"] = config.tag;
    }

    var values = DeepCopyUtils.mapCopy(config.raw);
    values.remove("groupid");
    values.remove("ip");
    values.remove("attach");
    values.remove("latency");
    values.remove("latency_time");
    values.remove("_type");
    values.remove("outlet_ip");
    values.remove("outlet_region");
    // kav2：第 82 点：只存不发的字段绝不能进生成配置——
    // sing-box 1.14 对出站 JSON 是严格校验，未知字段整个配置失
    // 效、服务起不来（已用 sing-box 1.14.0 实测：raw["mux"] 报
    // unknown field "mux"，raw["finalmask"] 报 unknown field
    // "finalmask"）。所以这里统一剥掉：
    // ① finalmask：v2rayN 的显示项，sing-box 完全不认，只存
    // 在节点数据里供编辑显示；
    // ② mux：旧键，节点 Mux 现在改存 sing-box 认的 multiplex，
    // 这里当安全网（旧节点还带着 mux 时也不让它漏进去）。
    values.remove("finalmask");
    values.remove("mux");
    // kav2: core_type 是节点内核选择（sing_box/xray），只存节点数据，sing-box 不认。
    values.remove("core_type");
    // kav2: tls_fragment / tls.tls_tricks are hiddify/karing core
    // extensions; official sing-box (Android) rejects them.
    if (!Platform.isWindows) {
      values.remove("tls_fragment");
      final tlsMap = values["tls"];
      if (tlsMap is Map) {
        tlsMap.remove("tls_tricks");
      }
    }
    // ③ SS/SOCKS 的 transport 与 tls：编辑器里照 v2rayN 样子
    // 显示、只存不发，sing-box 的这两个出站没有这两个字段
    // （实测 SS 带 transport 报 unknown field "transport"）；
    // HTTP 的 transport 同理，但 HTTP 的 tls 是真字段，留着。
    final outboundType = values["type"];
    if (outboundType == "shadowsocks" || outboundType == "socks") {
      values.remove("transport");
      values.remove("tls");
    } else if (outboundType == "http") {
      values.remove("transport");
    }
    // ④ transport 里 sing-box 不认的显示用字段也剥掉（只存不发）：
    // gRPC 的 mode/authority（sing-box 的 grpc transport 只有
    // service_name）、TCP+http 伪装的 host/path（sing-box 的 tcp
    // transport 只有 header）；旧节点 transport 是 kcp（sing-box
    // 没有 KCP transport）时整个 transport 段去掉、当纯 TCP 用。
    final transport = values["transport"];
    if (transport is Map) {
      if (transport["type"] == "kcp") {
        values.remove("transport");
      } else {
        transport.remove("mode");
        transport.remove("authority");
        if (transport["type"] == "tcp") {
          transport.remove("host");
          transport.remove("path");
        }
      }
    }

    return values;
  }

  static void _rulesetAddGeosite(
      String regionCode,
      SettingConfig setting,
      Set<String> geoSiteRuleSets,
      SingboxRoute route,
      SingboxDNSOptions dnsOptions) {
    if (regionCode.isNotEmpty) {
      if (setting.ruleSets.enableGeoSite) {
        if (SettingConfigItemRuleSets.hasGeoSiteData(regionCode)) {
          geoSiteRuleSets.add(regionCode);
          route.rules.add({
            'rule_set': [getGeoSiteTag(regionCode)],
            'outbound': kOutboundTagDirect,
            "name": "$regionCode[geosite]",
          });

          dnsOptions.rules.add({
            "rule_set": [getGeoSiteTag(regionCode)],
            "server": kDnsTagDirect,
            "name": "$regionCode[geosite][dns]",
          });
        }
      }
    }
  }

  static void _rulesetAddGeoip(String regionCode, SettingConfig setting,
      Set<String> geoIpRuleSets, SingboxRoute route) {
    if (regionCode.isNotEmpty) {
      if (setting.ruleSets.enableGeoIp) {
        geoIpRuleSets.add(regionCode);
        route.rules.add({
          'rule_set': [getGeoIpTag(regionCode)],
          'outbound': kOutboundTagDirect,
          "name": "$regionCode[geoip]",
        });
      }
    }
  }

  static String durationTo(Duration duration, String defaultInterval) {
    String interval = defaultInterval;
    List<String> dur = duration.toString().split(".")[0].split(":");
    if (dur.length == 3) {
      int h = int.parse(dur[0]);
      int m = int.parse(dur[1]);
      int s = int.parse(dur[2]);
      if (h != 0 || m != 0 || s != 0) {
        interval = "";
        if (h != 0) {
          interval += "${h}h";
        }
        if (m != 0) {
          interval += "${m}m";
        }
        if (s != 0) {
          interval += "${s}s";
        }
      }
    }
    return interval;
  }
}
