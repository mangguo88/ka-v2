// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 唯一调用方：lib/app/modules/server_manager.dart 的 testDNSConnectLatency，
// 用于把 DNS 服务器地址列表解析成 sing-box DNS 服务器配置，再经
// ClashApi.dnsQuery 发给本地 Clash API 做延迟测试。
// 注意：解析出的 tag 命名规则、batch 服务器的 wire 格式原作者未公开，
// 这里用确定性的最小实现（见 SingboxDNSTryParseList 注释）。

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
    ret['servers'] = servers;
    return ret;
  }

  @override
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    // 注意：父类 SingboxDNSServerOptions 没有 fromJson，这里直接读字段。
    tag = map["tag"] ?? "";
    address = map["address"];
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
/// 原实现未公开，这里做最小实现：每条非空地址生成一个
/// SingboxDNSServerOptions（address=原地址、detour=传入值、
/// address_resolver/strategy 取自 resolver），tag 按顺序编为
/// dns-latency-<序号>（同一批内唯一，供调用方收集 detourTags 用）；
/// 遇到空地址返回错误。原 tag 命名规则未知，调用方只用 tag 做内部引用，
/// 不依赖具体取值。
ReturnResult<List<SingboxDNSServerOptions>> SingboxDNSTryParseList(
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
    SingboxDNSServerOptions server = SingboxDNSServerOptions();
    server.tag = "dns-latency-$i";
    server.address = url;
    if (detour != null && detour.isNotEmpty) {
      server.detour = detour;
    }
    if (resolver?.server != null && resolver!.server!.isNotEmpty) {
      server.address_resolver = resolver.server;
    }
    if (resolver?.strategy != null && resolver!.strategy!.isNotEmpty) {
      server.strategy = resolver.strategy;
    }
    servers.add(server);
  }
  return ReturnResult(data: servers);
}
