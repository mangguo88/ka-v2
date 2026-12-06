// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 唯一调用方：lib/app/modules/server_manager.dart 的 testDNSConnectLatency，
// 用于把 DNS 服务器地址列表解析成 sing-box DNS 服务器配置，再经
// ClashApi.dnsQuery 发给本地 Clash API 做延迟测试。
// 注意：解析出的 tag 命名规则、batch 服务器的 wire 格式原作者未公开，
// 这里用确定性的最小实现（见 singboxDnsTryParseList 注释）。

import 'package:karing/app/runtime/return_result.dart';
import 'package:karing/app/utils/singbox_config_builder.dart';

/// DNS 查询的域名解析器配置（调用方用命名参数 server/strategy 构造）。
class SingboxDNSDomainResolver {
  String? server;
  String? strategy;

  SingboxDNSDomainResolver({this.server, this.strategy});

  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = {};
    if (server != null && server!.isNotEmpty) {
      ret['server'] = server;
    }
    if (strategy != null && strategy!.isNotEmpty) {
      ret['strategy'] = strategy;
    }
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    server = map["server"];
    strategy = map["strategy"];
  }

  static SingboxDNSDomainResolver? fromJsonStatic(Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxDNSDomainResolver options = SingboxDNSDomainResolver();
    options.fromJson(map);
    return options;
  }
}

/// 一组 DNS 服务器的批量引用：tag 是本 batch 自身的 tag，
/// servers 是它引用的各 DNS 服务器 tag 列表。
/// 调用方：SingboxDNSServerBatchOptions(tag, servers: [...])。
class SingboxDNSServerBatchOptions extends SingboxDNSServerOptions {
  List<String> servers = [];

  SingboxDNSServerBatchOptions(String tag, {List<String>? servers}) {
    this.tag = tag;
    this.servers = servers ?? [];
  }

  @override
  Map<String, dynamic> toJson() {
    Map<String, dynamic> ret = super.toJson();
    // batch 不是真正的 DNS 服务器，不带 type（父类 toJson 恒写 type，
    // 这里的 type 是空串，带上会被核心/扩展拒掉；原来也没有 type）。
    ret.remove('type');
    ret['servers'] = servers;
    return ret;
  }

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    // 注意：父类 SingboxDNSServerOptions 没有 fromJson，这里直接读字段。
    tag = map["tag"] ?? "";
    var list = map["servers"];
    if (list is List) {
      servers = list.map((e) => e.toString()).toList();
    }
  }

  static SingboxDNSServerBatchOptions? fromJsonStatic(
      Map<String, dynamic>? map) {
    if (map == null) {
      return null;
    }
    SingboxDNSServerBatchOptions options =
        SingboxDNSServerBatchOptions(map["tag"] ?? "");
    options.fromJson(map);
    return options;
  }
}

/// 把 DNS 服务器地址字符串列表解析成 sing-box DNS 服务器配置。
/// 参数：urls 为地址列表（如 8.8.8.8、tls://...、https://...），
/// detour 为空表示直连、不为空表示走该出站，resolver 为域名解析器配置。
/// sing-box 1.14 新格式：每条地址用 SingboxDNSServerOptions.parseAddress
/// 解析成一个带 type 的服务器条目（local/dhcp/udp/tls/https 等），
/// tag 按顺序编为 dns-latency-<序号>（同一批内唯一，供调用方收集
/// detourTags 用）；遇到空地址返回错误。
/// 注意：旧写法里写在各服务器上的 address_resolver/strategy 在 1.14 已删，
/// address_resolver 改走 domain_resolver（只在 host 是域名时才配，
/// IP 直连不需要解析），strategy 改由请求级的 req.strategy 传
///（见 server_manager.dart testDNSConnectLatency），不再写服务器上。
/// rcode://、fakeip 这类旧写法没有对应的服务器类型，解析失败即报错。
ReturnResult<List<SingboxDNSServerOptions>> singboxDnsTryParseList(
  List<String> urls,
  String? detour,
  SingboxDNSDomainResolver? resolver,
) {
  List<SingboxDNSServerOptions> servers = [];
  for (int i = 0; i < urls.length; ++i) {
    String url = urls[i].trim();
    if (url.isEmpty) {
      return ReturnResult(
          error: ReturnResultError("SingboxDNSTryParseList: empty dns url"));
    }
    final server = SingboxDNSServerOptions.parseAddress(
      url,
      tag: "dns-latency-$i",
      detour: (detour != null && detour.isNotEmpty) ? detour : null,
      domainResolver: (resolver?.server != null &&
              resolver!.server!.isNotEmpty)
          ? resolver.server
          : null,
    );
    if (server == null) {
      return ReturnResult(
          error: ReturnResultError(
              "SingboxDNSTryParseList: unsupported dns url[$url]"));
    }
    servers.add(server);
  }
  return ReturnResult(data: servers);
}
