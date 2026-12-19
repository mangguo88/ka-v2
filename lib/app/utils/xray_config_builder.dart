// karing-v2: Xray 内核切换第一期（Windows，aa 2026-12-17）。
// 把节点 raw（sing-box 出站字段）翻译成 Xray JSON 配置。
// 纯函数、不依赖 Flutter，方便本地用 xray 二进制实测生成配置。
import 'dart:convert';

class XrayConfigBuilder {
  static const String kCoreSingBox = "sing_box";
  static const String kCoreXray = "xray";

  // Xray 支持的协议；TUIC/AnyTLS/Naive/HY2/WireGuard 等 Xray 不支持，
  // 编辑页锁定 sing_box（对照 v2rayN：不支持的导入时固定 sing_box）。
  static const Set<String> supportedTypes = {
    "vmess",
    "vless",
    "trojan",
    "shadowsocks",
    "socks",
    "http",
  };

  static bool supportsType(String type) => supportedTypes.contains(type);

  static String coreTypeOf(Map<dynamic, dynamic>? raw) {
    final v = raw?["core_type"];
    return v == kCoreXray ? kCoreXray : kCoreSingBox;
  }

  static Map<String, dynamic> _map(dynamic v) {
    if (v is Map) {
      return v.map((k, value) => MapEntry(k.toString(), value));
    }
    return {};
  }

  static String _s(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v == null) return "";
    return v.toString();
  }

  static int _i(Map<String, dynamic> m, String key, int fallback) {
    final v = m[key];
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? "") ?? fallback;
  }

  /// 生成完整 Xray 配置：本地 socks 入站（internalPort）→ 节点出站。
  /// sing-box 前置负责入站端口 10818/10819、分流与 TUN，
  /// 当前节点出站指向这个 socks 入口（双进程串联）。
  static Map<String, dynamic> build({
    required String type,
    required Map<String, dynamic> raw,
    required int internalPort,
  }) {
    return {
      "log": {"loglevel": "warning"},
      "inbounds": [
        {
          "tag": "kav2-xray-in",
          "listen": "127.0.0.1",
          "port": internalPort,
          "protocol": "socks",
          "settings": {"auth": "noauth", "udp": true},
          "sniffing": {
            "enabled": true,
            "destOverride": ["http", "tls", "quic"],
          },
        },
      ],
      "outbounds": [
        buildOutbound(type: type, raw: raw),
        {"tag": "direct", "protocol": "freedom"},
        {"tag": "block", "protocol": "blackhole"},
      ],
      "routing": {
        "domainStrategy": "AsIs",
        "rules": [
          {
            "type": "field",
            "inboundTag": ["kav2-xray-in"],
            "outboundTag": "proxy",
          },
        ],
      },
    };
  }

  /// 负载均衡配置（对照 v2rayN/Xray balancer）：多节点出站 lb-<序号>，
  /// routing.balancers leastLoad 按 observatory 探测的延迟/负载分发，
  /// 入站规则用 balancerTag 而不是 outboundTag。
  static Map<String, dynamic> buildLoadBalance({
    required List<Map<String, dynamic>> nodes,
    required int internalPort,
  }) {
    final outbounds = <Map<String, dynamic>>[];
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final outbound = buildOutbound(
        type: _s(node, "_type"),
        raw: node,
      );
      outbound["tag"] = "lb-$i";
      outbounds.add(outbound);
    }
    outbounds.add({"tag": "direct", "protocol": "freedom"});
    outbounds.add({"tag": "block", "protocol": "blackhole"});
    return {
      "log": {"loglevel": "warning"},
      "inbounds": [
        {
          "tag": "kav2-xray-in",
          "listen": "127.0.0.1",
          "port": internalPort,
          "protocol": "socks",
          "settings": {"auth": "noauth", "udp": true},
          "sniffing": {
            "enabled": true,
            "destOverride": ["http", "tls", "quic"],
          },
        },
      ],
      "outbounds": outbounds,
      "observatory": {
        "subjectSelector": ["lb-"],
        "probeUrl": "https://www.google.com/generate_204",
        "probeInterval": "10s",
        "enableConcurrency": true,
      },
      "routing": {
        "domainStrategy": "AsIs",
        "balancers": [
          {
            "tag": "kav2-lb",
            "selector": ["lb-"],
            "strategy": {"type": "leastLoad"},
          },
        ],
        "rules": [
          {
            "type": "field",
            "inboundTag": ["kav2-xray-in"],
            "balancerTag": "kav2-lb",
          },
        ],
      },
    };
  }

  /// Combined config: optional single proxy node plus any number of
  /// load-balance groups, each with its own socks inbound port.
  /// groups: list of {port:int, nodes:List<Map>} ; single may be null.
  static Map<String, dynamic> buildCombined({
    Map<String, dynamic>? single,
    int singlePort = 0,
    required List<Map<String, dynamic>> groups,
  }) {
    final inbounds = <Map<String, dynamic>>[];
    final outbounds = <Map<String, dynamic>>[];
    final balancers = <Map<String, dynamic>>[];
    final rules = <Map<String, dynamic>>[];
    Map<String, dynamic> socksIn(String tag, int port) => {
          "tag": tag,
          "listen": "127.0.0.1",
          "port": port,
          "protocol": "socks",
          "settings": {"auth": "noauth", "udp": true},
          "sniffing": {
            "enabled": true,
            "destOverride": ["http", "tls", "quic"],
          },
        };
    if (single != null) {
      inbounds.add(socksIn("kav2-xray-in", singlePort));
      outbounds.add(buildOutbound(type: _s(single, "_type"), raw: single));
      rules.add({
        "type": "field",
        "inboundTag": ["kav2-xray-in"],
        "outboundTag": "proxy",
      });
    }
    for (var g = 0; g < groups.length; g++) {
      final nodes = (groups[g]["nodes"] as List).cast<Map<String, dynamic>>();
      final port = groups[g]["port"] as int;
      final inTag = "kav2-lb-in-$g";
      inbounds.add(socksIn(inTag, port));
      for (var i = 0; i < nodes.length; i++) {
        final outbound =
            buildOutbound(type: _s(nodes[i], "_type"), raw: nodes[i]);
        outbound["tag"] = "lb$g-$i";
        outbounds.add(outbound);
      }
      balancers.add({
        "tag": "kav2-lb-$g",
        "selector": ["lb$g-"],
        "strategy": {"type": "leastLoad"},
      });
      rules.add({
        "type": "field",
        "inboundTag": [inTag],
        "balancerTag": "kav2-lb-$g",
      });
    }
    outbounds.add({"tag": "direct", "protocol": "freedom"});
    outbounds.add({"tag": "block", "protocol": "blackhole"});
    return {
      "log": {"loglevel": "warning"},
      "inbounds": inbounds,
      "outbounds": outbounds,
      if (groups.isNotEmpty)
        "observatory": {
          "subjectSelector": ["lb"],
          "probeUrl": "https://www.google.com/generate_204",
          "probeInterval": "10s",
          "enableConcurrency": true,
        },
      "routing": {
        "domainStrategy": "AsIs",
        if (balancers.isNotEmpty) "balancers": balancers,
        "rules": rules,
      },
    };
  }

  static Map<String, dynamic> buildOutbound({
    required String type,
    required Map<String, dynamic> raw,
  }) {
    final address = _s(raw, "server");
    final port = _i(raw, "server_port", 0);
    final outbound = <String, dynamic>{"tag": "proxy"};

    switch (type) {
      case "vmess":
        outbound["protocol"] = "vmess";
        outbound["settings"] = {
          "vnext": [
            {
              "address": address,
              "port": port,
              "users": [
                {
                  "id": _s(raw, "uuid"),
                  "alterId": _i(raw, "alter_id", 0),
                  "security": _s(raw, "security").isEmpty
                      ? "auto"
                      : _s(raw, "security"),
                },
              ],
            },
          ],
        };
        break;
      case "vless":
        outbound["protocol"] = "vless";
        final user = <String, dynamic>{
          "id": _s(raw, "uuid"),
          "encryption": _s(raw, "encryption").isEmpty
              ? "none"
              : _s(raw, "encryption"),
        };
        if (_s(raw, "flow").isNotEmpty) {
          user["flow"] = _s(raw, "flow");
        }
        outbound["settings"] = {
          "vnext": [
            {
              "address": address,
              "port": port,
              "users": [user],
            },
          ],
        };
        break;
      case "trojan":
        outbound["protocol"] = "trojan";
        outbound["settings"] = {
          "servers": [
            {"address": address, "port": port, "password": _s(raw, "password")},
          ],
        };
        break;
      case "shadowsocks":
        outbound["protocol"] = "shadowsocks";
        outbound["settings"] = {
          "servers": [
            {
              "address": address,
              "port": port,
              "method": _s(raw, "method"),
              "password": _s(raw, "password"),
            },
          ],
        };
        break;
      case "socks":
        outbound["protocol"] = "socks";
        outbound["settings"] = {
          "servers": [
            {
              "address": address,
              "port": port,
              if (_s(raw, "username").isNotEmpty)
                "users": [
                  {"user": _s(raw, "username"), "pass": _s(raw, "password")},
                ],
            },
          ],
        };
        break;
      case "http":
        outbound["protocol"] = "http";
        outbound["settings"] = {
          "servers": [
            {
              "address": address,
              "port": port,
              if (_s(raw, "username").isNotEmpty)
                "users": [
                  {"user": _s(raw, "username"), "pass": _s(raw, "password")},
                ],
            },
          ],
        };
        break;
      default:
        outbound["protocol"] = type;
        outbound["settings"] = {};
    }

    final stream = _streamSettings(raw);
    if (stream.isNotEmpty) {
      outbound["streamSettings"] = stream;
    }
    // Mux：节点 multiplex.enabled 开着时 Xray 侧真生效。
    if (_map(raw["multiplex"])["enabled"] == true ||
        _map(raw["mux"])["enabled"] == true) {
      outbound["mux"] = {"enabled": true, "concurrency": 8};
    }
    return outbound;
  }

  static Map<String, dynamic> _streamSettings(Map<String, dynamic> raw) {
    final transport = _map(raw["transport"]);
    final tls = _map(raw["tls"]);
    final reality = _map(tls["reality"]);
    final utls = _map(tls["utls"]);

    var network = _s(transport, "type");
    if (network.isEmpty) network = "tcp";
    // sing-box 的 http transport 是 HTTP/2，Xray 里叫 h2。
    if (network == "http") network = "h2";

    final stream = <String, dynamic>{"network": network};

    // 安全层：reality > tls > none。
    if (reality["enabled"] == true) {
      stream["security"] = "reality";
      stream["realitySettings"] = {
        "serverName": _s(tls, "server_name"),
        "fingerprint": _s(utls, "fingerprint").isEmpty
            ? "chrome"
            : _s(utls, "fingerprint"),
        "publicKey": _s(reality, "public_key"),
        "shortId": _s(reality, "short_id"),
        if (_s(reality, "spider_x").isNotEmpty)
          "spiderX": _s(reality, "spider_x"),
      };
    } else if (tls["enabled"] == true) {
      stream["security"] = "tls";
      final alpn = tls["alpn"];
      stream["tlsSettings"] = {
        "serverName": _s(tls, "server_name"),
        "allowInsecure": tls["insecure"] == true,
        if (alpn is List && alpn.isNotEmpty)
          "alpn": alpn.map((e) => e.toString()).toList(),
        if (_s(utls, "fingerprint").isNotEmpty)
          "fingerprint": _s(utls, "fingerprint"),
      };
    } else {
      stream["security"] = "none";
    }

    switch (network) {
      case "ws":
        final headers = <String, dynamic>{};
        final host = _transportHost(transport);
        if (host.isNotEmpty) headers["Host"] = host;
        stream["wsSettings"] = {
          "path": _s(transport, "path").isEmpty ? "/" : _s(transport, "path"),
          if (headers.isNotEmpty) "headers": headers,
        };
        break;
      case "h2":
        final host = _transportHost(transport);
        stream["httpSettings"] = {
          "path": _s(transport, "path").isEmpty ? "/" : _s(transport, "path"),
          if (host.isNotEmpty) "host": [host],
        };
        break;
      case "grpc":
        stream["grpcSettings"] = {
          "serviceName": _s(transport, "service_name"),
          "multiMode": _s(transport, "mode") == "multi",
          if (_s(transport, "authority").isNotEmpty)
            "authority": _s(transport, "authority"),
        };
        break;
      case "httpupgrade":
        stream["httpupgradeSettings"] = {
          "path": _s(transport, "path").isEmpty ? "/" : _s(transport, "path"),
          if (_transportHost(transport).isNotEmpty)
            "host": _transportHost(transport),
        };
        break;
      case "xhttp":
        final extra = _s(transport, "extra");
        dynamic extraJson;
        if (extra.isNotEmpty) {
          try {
            extraJson = jsonDecode(extra);
          } catch (_) {}
        }
        stream["xhttpSettings"] = {
          "path": _s(transport, "path").isEmpty ? "/" : _s(transport, "path"),
          if (_transportHost(transport).isNotEmpty)
            "host": _transportHost(transport),
          if (_s(transport, "mode").isNotEmpty)
            "mode": _s(transport, "mode"),
          if (extraJson is Map) "extra": extraJson,
        };
        break;
      case "kcp":
        // KCP：sing-box 没有，Xray 真生效（seed/伪装类型照 v2rayN 存的）。
        final header = _map(transport["header"]);
        stream["kcpSettings"] = {
          "mtu": _i(transport, "mtu", 1350),
          "tti": _i(transport, "tti", 50),
          "uplinkCapacity": _i(transport, "uplink_capacity", 12),
          "downlinkCapacity": _i(transport, "downlink_capacity", 100),
          "congestion": transport["congestion"] == true,
          "header": {
            "type": _s(header, "type").isEmpty ? "none" : _s(header, "type"),
          },
          if (_s(transport, "seed").isNotEmpty) "seed": _s(transport, "seed"),
        };
        break;
      case "tcp":
        final header = _map(transport["header"]);
        if (_s(header, "type") == "http") {
          final host = _transportHost(transport);
          stream["tcpSettings"] = {
            "header": {
              "type": "http",
              "request": {
                "path": [
                  _s(transport, "path").isEmpty
                      ? "/"
                      : _s(transport, "path"),
                ],
                if (host.isNotEmpty)
                  "headers": {
                    "Host": [host],
                  },
              },
            },
          };
        }
        break;
    }

    // Finalmask：v2rayN 存的是 JSON 文本（{"tcp":[...],"udp":[...]}），
    // sing-box 不认只存不发；Xray 侧解析后真生效。解析不了就不发，
    // 避免整个配置被 Xray 拒绝。
    final finalmask = raw["finalmask"];
    if (finalmask is Map) {
      stream["finalmask"] = finalmask;
    } else if (finalmask is String && finalmask.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(finalmask);
        if (decoded is Map) {
          stream["finalmask"] = decoded;
        }
      } catch (_) {}
    }

    return stream;
  }

  static String _transportHost(Map<String, dynamic> transport) {
    final host = transport["host"];
    if (host is List && host.isNotEmpty) return host.first.toString();
    if (host is String) return host;
    final headers = _map(transport["headers"]);
    final h = headers["Host"] ?? headers["host"];
    if (h is List && h.isNotEmpty) return h.first.toString();
    if (h is String) return h;
    return "";
  }
}
