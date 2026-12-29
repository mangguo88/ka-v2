// kav2: tsubasa 隧道第一期（Windows，aa 2026-12-25）。
// 二次改写接入：不搬运上游界面/代码，只按官方公开的链接格式与
// yamabiko.toml 配置格式生成配置，拉起程序目录下的官方 yamabiko.exe
// 原生 TUN 模式。分流由隧道客户端内部规则做（国内直连、国外进
// 隧道），不经本地 SOCKS 串联；选 tsubasa规则时 ka/v2 规则变灰。
// 核心不随包分发（许可证），缺失时中文报错说明放法。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

class TsubasaCoreManager {
  static Process? _process;
  static String _currentTag = "";
  // kav2 (aa 2026-12-28 全面排查)：运行身份按配置指纹判，
  // 不只看 tag——编辑当前节点改服务器/密码、或切到另一组同名
  // 节点时 tag 没变，旧隧道会继续跑旧配置。
  static String _currentFingerprint = "";

  static String _fingerprintOf(ProxyConfig server) {
    final raw = server.raw is Map ? server.raw as Map : const {};
    String v(String k) => (raw[k] ?? "").toString();
    return [
      server.groupid,
      server.tag,
      v("server"),
      v("server_port"),
      v("password"),
      v("obfs"),
      v("look"),
      v("sni"),
      v("tun_addr"),
      v("transport"),
      v("x-transport"),
      v("fec"),
      v("cc"),
      v("streams"),
      v("hop"),
      v("paths"),
      v("hello"),
    ].join("|");
  }
  static String _stderrTail = "";
  // kav2 (aa 2026-12-27): last unexpected native-tunnel exit,
  // shown in the right panel instead of a bare "no connections" so
  // a screenshot carries the reason. Cleared on a clean start.
  static String _lastExitInfo = "";
  static String _diagLogPath = "";

  static bool get isRunning => _process != null;
  // Local SOCKS port sing-box dials for the tsubasa outbound.
  static const int socksPort = 10820;
  static String get currentTag => _currentTag;
  static String get lastExitInfo => _lastExitInfo;

  static void _diag(String line) {
    Log.w("yamabiko-diag: $line");
    if (_diagLogPath.isEmpty) return;
    try {
      File(_diagLogPath).writeAsStringSync(
          "${DateTime.now().toIso8601String()} $line\n",
          mode: FileMode.append);
    } catch (_) {}
  }

  static bool isTsubasa(ProxyConfig server) => server.type == "tsubasa";

  static String exePath() => path.join(PathUtils.exeDir(), "yamabiko.exe");

  // kav2 (aa 2026-12-29, scheme A): Android ships the same
  // official yamabiko core cross-compiled as libyamabiko.so in
  // jniLibs; exec it from nativeLibraryDir in socks-listen mode,
  // exactly like Windows. No second TUN, sing-box still splits.
  static String _androidExePath = "";
  static Future<String> coreExePath() async {
    if (!Platform.isAndroid) return exePath();
    if (_androidExePath.isNotEmpty) return _androidExePath;
    try {
      const channel = MethodChannel("io.nebula.vpn_service");
      final dir = await channel.invokeMethod<String>("nativeLibraryDir");
      if (dir != null && dir.isNotEmpty) {
        _androidExePath = path.join(dir, "libyamabiko.so");
      }
    } catch (err) {
      Log.w("tsubasa nativeLibraryDir: $err");
    }
    return _androidExePath;
  }

  static bool get supported => Platform.isWindows || Platform.isAndroid;

  static String _tomlString(String value) =>
      '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

  /// 由节点 raw 生成 yamabiko.toml（原生 adapter/TUN 模式）。
  static String buildToml(Map<String, dynamic> raw) {
    final server = (raw["server"] ?? "").toString();
    final port = raw["server_port"] ?? 15300;
    final password = (raw["password"] ?? "").toString();
    var tunAddr = (raw["tun_addr"] ?? "").toString();
    if (tunAddr.isEmpty || tunAddr.endsWith("/24") && tunAddr.contains(".0/")) {
      // 链接给的是网段时官方客户端会自选地址；手写配置需要具体地址。
      // kav2 (aa 2026-12-27): 不要用默认 10.9.0.2。测延迟临时
      // SOCKS 实例和手机端默认都占 .2，服务端 hub 按内层地址分发
      // 回包，同地址时后握手/已退出的旧会话抢走回包路由：TCP
      // streams 由出口开连接还能通，DNS 等 UDP 回包无应答，浏览器
      // 显示无互联网而延迟/隧道计数都正常（官方 README 明说同
      // 地址时 DNS gets no answers）。原生隧道固定用 .3，测延迟
      // 临时实例用 .4（见 buildSocksToml），互不抢路由。
      tunAddr = "10.9.0.3/24";
    }
    // kav2 (aa 2026-12-27, ryty1/tsuxray 0.4.3 对照): 链接里
    // 的 x-transport/fec/cc/streams/hop/paths 以前导入时全被丢掉，
    // 配置只剩 fec 开关，等于单路径 UDP 裸跑，油管速度只有人家
    // 零头。按对方真机验证过的取值补齐：多通道上限 4、FEC
    // gen=8+target+harq、streams.tcp 开 udp 关、auto 映射
    // faketcp-auto（UDP 优先、被封回退 faketcp）。旧节点 raw 里
    // 没存这些参数时用同一套默认值，不用重新导入。
    bool flag(String key, bool fallback) {
      final v = (raw[key] ?? "").toString().toLowerCase();
      if (v.isEmpty) return fallback;
      return v == "1" || v == "true" || v == "on" || v == "yes";
    }

    var transport =
        (raw["transport"] ?? raw["x-transport"] ?? "auto").toString().toLowerCase();
    if (transport == "auto") transport = "faketcp-auto";
    if (transport == "tcp") transport = "faketcp";
    if (!["udp", "faketcp", "faketcp-auto"].contains(transport)) {
      transport = "faketcp-auto";
    }
    final paths =
        (int.tryParse((raw["paths"] ?? "").toString()) ?? 4).clamp(1, 4);
    final hop = (raw["hop"] ?? "").toString().trim();
    final hopOk = hop == "0" ||
        RegExp(r"^[0-9]+(\.[0-9]+)?(ms|s|m|h)$").hasMatch(hop);
    final lines = <String>[
      "# 由 KAV2 生成（tsubasa规则，隧道内部分流）",
      "password = ${_tomlString(password)}",
      "exits = [${_tomlString("kav2=$server:$port")}]",
      "tun-addr = ${_tomlString(tunAddr)}",
      'mode = "adapter"',
      "transport = ${_tomlString(transport)}",
      "paths = $paths",
      if (hopOk) "hop = ${_tomlString(hop)}",
      // DNS 明确走隧道（官方默认同值，写死防本地网络解析器污染/
      // sing-box fakeip 残留把浏览器解析带偏）。
      'dns = ["1.1.1.1", "8.8.8.8"]',
      "",
      "[route]",
      'domestic = "cn"',
      "",
      "[fec]",
      "enabled = ${flag("fec", true)}",
      "gen = 8",
      "harq = true",
      "target = 0.0005",
      "",
      "[cc]",
      // cc=auto 按实测丢包决定（对方实现），桌面端暂无丢包数据
      // 时保持关，与 cc=0 一致；cc=1 才开 Copa。
      "enabled = ${flag("cc", false)}",
      "",
      "[streams]",
      "tcp = ${flag("streams", true)}",
      "udp = false",
    ];
    final obfs = (raw["obfs"] ?? "").toString();
    final look = (raw["look"] ?? "").toString();
    final sni = (raw["sni"] ?? "").toString();
    if (look.isNotEmpty) {
      // 官方格式：look/look-name 是顶层字段（所有 [section] 之前），
      // 与 obfs 二选一，用 look 时 [obfs] enabled = false。
      // 写进 [obfs] 段会报 unknown config key "obfs.look"。
      lines.insertAll(5, [
        "look = ${_tomlString(look)}",
        if (sni.isNotEmpty) "look-name = ${_tomlString(sni)}",
      ]);
      lines.addAll(["", "[obfs]", "enabled = false"]);
    } else if (obfs.isNotEmpty && obfs != "off" && obfs != "false") {
      lines.addAll(["", "[obfs]", "enabled = true"]);
      // obfs=tls 只表示混淆开：不写 prefix，核心按线路选前缀
      // （UDP 无前缀、faketcp 才是 TLS 头），写死 tls 是可被
      // 一条规则识别的指纹（ryty1/tsuxray 0.4.3 对照）。
      if (obfs != "true" && obfs != "tls") {
        lines.add("prefix = ${_tomlString(obfs)}");
      }
    }
    return lines.join("\n");
  }

  /// 拉起原生隧道。成功返回 null，失败返回中文原因。
  static Future<String?> startNative(ProxyConfig server) async {
    if (!Platform.isWindows) {
      return "tsubasa规则第一期只支持 Windows，安卓请先用 ka/v2 规则";
    }
    if (_process != null && _currentFingerprint == _fingerprintOf(server)) {
      return null;
    }
    await stop();
    final exe = exePath();
    if (!await File(exe).exists()) {
      return "找不到 yamabiko.exe：请把官方 yamabiko 程序（yamabiko.exe 和 wintun.dll）放到 KAV2 程序目录下再启动 tsubasa 节点";
    }
    if (!await File(path.join(PathUtils.exeDir(), "wintun.dll")).exists()) {
      return "程序目录缺少 wintun.dll：原生隧道建虚拟网卡需要它，请与 yamabiko.exe 一起放到 KAV2 程序目录下";
    }
    final raw = server.raw is Map
        ? (server.raw as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    if ((raw["server"] ?? "").toString().isEmpty ||
        (raw["password"] ?? "").toString().isEmpty) {
      return "tsubasa 节点不完整：缺少服务器地址或密码，请重新导入 tsubasa:// 链接";
    }
    final profileDir = await PathUtils.profileDir();
    final configPath = path.join(profileDir, "yamabiko.toml");
    // Diagnostic log beside the generated config (aa 2026-12-27):
    // every native start truncates it, core output and exit events
    // are appended, so one file shows why traffic never entered.
    _diagLogPath = path.join(profileDir, "yamabiko.log");
    try {
      await File(_diagLogPath).writeAsString("");
    } catch (_) {}
    try {
      await File(configPath).writeAsString(buildToml(raw), flush: true);
    } catch (err) {
      return "写 tsubasa 配置失败：$err";
    }
    _diag("startNative tag=${server.tag} exe=$exe config=$configPath");
    Process process;
    try {
      process = await Process.start(
        exe,
        ["-config", configPath],
        workingDirectory: PathUtils.exeDir(),
      );
    } catch (err) {
      return "启动 yamabiko.exe 失败：$err（原生隧道需要管理员权限，请以管理员身份运行 KAV2）";
    }
    _process = process;
    _currentTag = server.tag;
    _currentFingerprint = _fingerprintOf(server);
    _resetNic();
    _stderrTail = "";
    // kav2 (aa 2026-12-27): do not wait a fixed 3s here; that
    // alone made every tsubasa start feel 3-4s slow. Return as soon
    // as the core prints its first log line (it is up and building
    // the adapter; sing-box startup after this covers the rest), or
    // after a short early-exit window. Config/admin failures exit
    // almost immediately and are still reported with stderr.
    final firstOutput = Completer<void>();
    void noteOutput() {
      if (!firstOutput.isCompleted) firstOutput.complete();
    }

    process.stderr.transform(utf8.decoder).listen((data) {
      _stderrTail = _stderrTail + data;
      if (_stderrTail.length > 4000) {
        _stderrTail = _stderrTail.substring(_stderrTail.length - 4000);
      }
      Log.w("yamabiko: $data");
      _diag("stderr: ${data.trim()}");
      noteOutput();
    });
    process.stdout.transform(utf8.decoder).listen((data) {
      Log.d("yamabiko: $data");
      _diag("stdout: ${data.trim()}");
      noteOutput();
    });
    var exited = false;
    var exitCodeValue = -1;
    process.exitCode.then((code) {
      exited = true;
      exitCodeValue = code;
      if (identical(_process, process)) {
        _process = null;
        _currentTag = "";
        _currentFingerprint = "";
        // Unexpected exit after a reported-good start used to be
        // silent: sing-box stayed green, connection count 0, no
        // traffic, no reason anywhere (aa 2026-12-27). Record it.
        _lastExitInfo =
            "yamabiko 已退出 code=$code ${_stderrTail.trim()}".trim();
        _diag("exit code=$code stderr=${_stderrTail.trim()}");
      }
      noteOutput();
    });
    await firstOutput.future
        .timeout(const Duration(milliseconds: 800), onTimeout: () {});
    // kav2 (aa 2026-12-27): first log line is not proof of a
    // good start. A core that fails to build the adapter (no admin
    // rights, adapter conflict) prints its error first and exits
    // right after; returning on that line raced the exit handler
    // and reported success with the tunnel dead. Give it a short
    // grace window to die in, still far under the old fixed 3s.
    if (!exited) {
      await Future.delayed(const Duration(milliseconds: 600));
    }
    if (exited) {
      // Let stderr flush so the reason is not empty.
      await Future.delayed(const Duration(milliseconds: 50));
      _diag("startNative failed exit=$exitCodeValue");
      return "yamabiko.exe 启动后退出：${_stderrTail.trim()}（原生隧道需要管理员权限，请以管理员身份运行 KAV2，并确认服务端已开 -streams）";
    }
    _lastExitInfo = "";
    _diag("startNative ok pid=${process.pid}");
    return null;
  }

  /// kav2 (aa 2026-12-27): run yamabiko in socks-listen mode
  /// as the permanent tsubasa channel. No adapter, no admin rights,
  /// no default-route fight: sing-box captures (system proxy / TUN
  /// in global mode), splits domestic-direct vs tunnel by ka/v2
  /// rules, and dials this SOCKS outbound for tunnel traffic. The
  /// latency probe already proved this path end to end. Returns
  /// null on success, a Chinese reason on failure.
  static Future<String?> startSocks(ProxyConfig server) async {
    if (!supported) {
      return "tsubasa 节点只支持 Windows 和安卓";
    }
    if (_process != null && _currentFingerprint == _fingerprintOf(server)) {
      return null;
    }
    await stop();
    final exe = await coreExePath();
    if (exe.isEmpty || !await File(exe).exists()) {
      return Platform.isAndroid
          ? "安卓包缺少 yamabiko 核心（libyamabiko.so），请下载最新完整包"
          : "找不到 yamabiko.exe：请把官方 yamabiko 程序放到 KAV2 程序目录下再启动 tsubasa 节点";
    }
    final raw = server.raw is Map
        ? (server.raw as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    if ((raw["server"] ?? "").toString().isEmpty ||
        (raw["password"] ?? "").toString().isEmpty) {
      return "tsubasa 节点不完整：缺少服务器地址或密码，请重新导入 tsubasa:// 链接";
    }
    final profileDir = await PathUtils.profileDir();
    final configPath = path.join(profileDir, "yamabiko.toml");
    _diagLogPath = path.join(profileDir, "yamabiko.log");
    try {
      await File(_diagLogPath).writeAsString("");
      await File(configPath)
          .writeAsString(buildSocksToml(raw, socksPort), flush: true);
    } catch (err) {
      return "写 tsubasa 配置失败：$err";
    }
    _diag("startSocks tag=${server.tag} port=$socksPort");
    Process process;
    try {
      process = await Process.start(exe, ["-config", configPath],
          workingDirectory:
              Platform.isAndroid ? profileDir : PathUtils.exeDir(),
          environment: Platform.isAndroid
              ? {
                  "HOME": profileDir,
                  "TMPDIR": profileDir,
                  "XDG_CACHE_HOME": profileDir,
                }
              : null);
    } catch (err) {
      return "启动 yamabiko 核心失败：$err";
    }
    _process = process;
    _currentTag = server.tag;
    _currentFingerprint = _fingerprintOf(server);
    _stderrTail = "";
    process.stderr.transform(utf8.decoder).listen((data) {
      _stderrTail = _stderrTail + data;
      if (_stderrTail.length > 4000) {
        _stderrTail = _stderrTail.substring(_stderrTail.length - 4000);
      }
      Log.w("yamabiko: $data");
      _diag("stderr: ${data.trim()}");
    });
    process.stdout.transform(utf8.decoder).listen((data) {
      Log.d("yamabiko: $data");
      _diag("stdout: ${data.trim()}");
    });
    var exited = false;
    process.exitCode.then((code) {
      exited = true;
      if (identical(_process, process)) {
        _process = null;
        _currentTag = "";
        _currentFingerprint = "";
        _lastExitInfo =
            "yamabiko 已退出 code=$code ${_stderrTail.trim()}".trim();
        _diag("exit code=$code stderr=${_stderrTail.trim()}");
      }
    });
    // Wait until the SOCKS port actually listens (or the core dies):
    // sing-box must not go green dialing a dead outbound.
    for (var i = 0; i < 100 && !exited; i++) {
      try {
        final s = await Socket.connect("127.0.0.1", socksPort,
            timeout: const Duration(milliseconds: 50));
        await s.close();
        // kav2 (aa 2026-12-28 全面排查)：10820 能连上不等于
        // 自己拉起的进程在监听——孤儿 yamabiko/别的程序占口时新
        // 进程 bind 失败退出，连上的却是旧配置。确认进程还活着。
        await Future.delayed(const Duration(milliseconds: 150));
        if (exited) {
          break;
        }
        _lastExitInfo = "";
        _diag("startSocks ok pid=${process.pid}");
        return null;
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
    }
    await Future.delayed(const Duration(milliseconds: 50));
    _diag("startSocks failed exited=$exited stderr=${_stderrTail.trim()}");
    // 失败清理：不 kill 不清状态的话之后同节点启动直接假成功、
    // 健康检查看 isRunning 为真不复活，绿着指向死口。
    if (identical(_process, process)) {
      _process = null;
      _currentTag = "";
      _currentFingerprint = "";
    }
    try {
      process.kill();
    } catch (_) {}
    return "yamabiko 启动失败：${_stderrTail.trim()}";
  }

  static Future<void> stop() async {
    _resetNic();
    final process = _process;
    _process = null;
    _currentTag = "";
    _currentFingerprint = "";
    _lastExitInfo = "";
    if (process != null) {
      _diag("stop pid=${process.pid}");
    }
    if (process != null) {
      process.kill();
      // 等进程真退出、虚拟网卡路由清掉，再让 sing-box 节点接管，
      // 否则残留 TUN 路由会截住 sing-box 流量连不上网。
      try {
        await process.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
  }

  // ---- 测延迟（真接通）与流量计数（aa 2026-12-26）----
  static Map<String, List<int>> _nicBaseline = {};
  static DateTime? _nicAt;
  static (int, int, String)? _nicCache;

  static void _resetNic() {
    _nicBaseline = {};
    _nicAt = null;
    _nicCache = null;
  }

  /// 读 Windows 网卡计数，返回隧道启动以来 (上行, 下行, 网卡名)。
  /// 优先名字像虚拟网卡的，找不到取增量最大的那块。
  static Future<(int, int, String)?> trafficCounters() async {
    // SOCKS architecture: traffic flows through sing-box, its own
    // connection/traffic counters are the real ones now.
    return null;
    // ignore: dead_code
    if (!Platform.isWindows || _process == null) return null;
    final now = DateTime.now();
    if (_nicAt != null &&
        now.difference(_nicAt!) < const Duration(milliseconds: 900)) {
      return _nicCache;
    }
    _nicAt = now;
    try {
      final result = await Process.run("powershell", [
        "-NoProfile",
        "-Command",
        "Get-NetAdapterStatistics | Select-Object Name,ReceivedBytes,SentBytes | ConvertTo-Json -Compress",
      ]).timeout(const Duration(seconds: 5));
      final decoded = jsonDecode(result.stdout.toString().trim());
      final rows = decoded is List ? decoded : [decoded];
      (int, int, String)? best;
      var bestScore = -1;
      (int, int, String)? physical;
      var physicalScore = -1;
      String? virtualName;
      for (final row in rows) {
        if (row is! Map) continue;
        final name = (row["Name"] ?? "").toString();
        final recv = (row["ReceivedBytes"] as num?)?.toInt() ?? 0;
        final sent = (row["SentBytes"] as num?)?.toInt() ?? 0;
        final base = _nicBaseline.putIfAbsent(name, () => [sent, recv]);
        final up = (sent - base[0]).clamp(0, 1 << 62);
        final down = (recv - base[1]).clamp(0, 1 << 62);
        final lower = name.toLowerCase();
        final virtual = lower.contains("yamabiko") ||
            lower.contains("wintun") ||
            lower.contains("tsubasa") ||
            lower.contains("tun");
        if (virtual) virtualName = name;
        final score = (virtual ? 1 << 40 : 0) + up + down;
        if (score > bestScore) {
          bestScore = score;
          best = (up, down, name);
        }
        if (!virtual && up + down > physicalScore) {
          physicalScore = up + down;
          physical = (up, down, name);
        }
      }
      // wintun 网卡（如 yamabiko0）驱动常不报计数、恒为 0，
      // 这时用物理网卡增量兜底，名字仍显示虚拟网卡。
      if (best != null && best.$1 + best.$2 == 0 && physical != null) {
        best = (physical.$1, physical.$2, virtualName ?? physical.$3);
      }
      _nicCache = best;
      return best;
    } catch (err) {
      Log.w("tsubasa trafficCounters: $err");
      return _nicCache;
    }
  }

  static String buildSocksToml(Map<String, dynamic> raw, int socksPort) {
    // 官方示例：socks-listen 在 tun-addr 之处用则不建网卡、不需
    // 管理员；tun-addr 可留作内层地址（"write one if another
    // device on the server has that"）。去掉 adapter 模式与分流
    // 段，只留代理模式；内层地址改 .4，与原生隧道 .3 和默认 .2
    // 都不同，测延迟的临时会话退出后不抢原生隧道的回包路由
    // （同地址时 DNS 无应答，aa 2026-12-27 真机无网根因）。
    // dns 行保留不删（aa 2026-12-27 固定隧道 DNS）：SOCKS 收到
    // 域名时由 yamabiko 在隧道内解析，固定 1.1.1.1/8.8.8.8 与
    // sing-box 代理 DNS 同值，两边解析一致，不被本地解析器污染
    // 导致分流错位（国内绕远路/国外直连打不开）。
    final lines = buildToml(raw)
        .split("\n")
        .where((l) =>
            !l.startsWith("tun-addr") &&
            !l.startsWith("mode =") &&
            l.trim() != "[route]" &&
            !l.startsWith("domestic"))
        .toList();
    if (Platform.isAndroid) {
      // kav2 (aa 2026-12-29): faketcp needs raw sockets (root
      // on Android); force plain UDP, paths/FEC still apply.
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].startsWith("transport =")) {
          lines[i] = 'transport = "udp"';
        }
      }
    }
    // socks-listen/tun-addr 是顶层字段，插在第一个 [section] 之前。
    final idx = lines.indexWhere((l) => l.trim().startsWith("["));
    lines.insertAll(idx < 0 ? lines.length : idx, [
      'socks-listen = "127.0.0.1:$socksPort"',
      'tun-addr = "10.9.0.4/24"',
    ]);
    return lines.join("\n");
  }

  /// 真测延迟：隧道已在跑就直接请求测速地址（流量进 TUN）；
  /// 没跑就临时拉起 yamabiko SOCKS 模式，经隧道请求后关掉。
  /// 成功返回毫秒，失败返回 null。
  // kav2 (aa 2026-12-28 全面排查)：tsubasa 测延迟全局串行。
  // 并行临时实例同配置文件、同内层地址互相踩，延迟记错节点。
  static Future<void> _latencyQueue = Future.value();

  static Future<int?> testLatency(
      ProxyConfig server, String url, int timeoutSec) {
    final run = _latencyQueue.then((_) => _testLatencyInner(server, url, timeoutSec));
    _latencyQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  static Future<int?> _testLatencyInner(
      ProxyConfig server, String url, int timeoutSec) async {
    try {
      return await _testLatencyBody(server, url, timeoutSec);
    } catch (err) {
      Log.w("tsubasa testLatency: $err");
      return null;
    }
  }

  static Future<int?> _testLatencyBody(
      ProxyConfig server, String url, int timeoutSec) async {
    if (!supported) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return null;
    final timeout = Duration(seconds: timeoutSec.clamp(3, 15));
    if (_process != null &&
        _currentFingerprint == _fingerprintOf(server)) {
      // SOCKS 通道在跑且就是这个节点：经它测真往返。
      // 隧道跑的是别的 tsubasa 节点时不能拿它的延迟记到这个
      // 节点头上，走下面临时实例测自己的。
      return _httpDelayViaSocks(socksPort, uri, timeout);
    }
    final exe = await coreExePath();
    if (exe.isEmpty || !await File(exe).exists()) return null;
    final raw = server.raw is Map
        ? (server.raw as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    if ((raw["server"] ?? "").toString().isEmpty ||
        (raw["password"] ?? "").toString().isEmpty) {
      return null;
    }
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final probePort = probe.port;
    await probe.close();
    final profileDir = await PathUtils.profileDir();
    final configPath = path.join(profileDir, "yamabiko-latency.toml");
    await File(configPath)
        .writeAsString(buildSocksToml(raw, probePort), flush: true);
    Process? process;
    try {
      process = await Process.start(exe, ["-config", configPath],
          workingDirectory:
              Platform.isAndroid ? profileDir : PathUtils.exeDir(),
          environment: Platform.isAndroid
              ? {
                  "HOME": profileDir,
                  "TMPDIR": profileDir,
                  "XDG_CACHE_HOME": profileDir,
                }
              : null);
      var stderrTail = "";
      process.stderr.transform(utf8.decoder).listen((d) {
        stderrTail = stderrTail + d;
        if (stderrTail.length > 2000) {
          stderrTail = stderrTail.substring(stderrTail.length - 2000);
        }
        Log.w("yamabiko-latency: $d");
      });
      process.stdout.transform(utf8.decoder).listen((_) {});
      var exited = false;
      process.exitCode.then((_) => exited = true);
      // 等 SOCKS 口监听（最多约 4 秒）。aa 2026-12-27：轮询粒度
      // 从 200+100ms 缩到 50+25ms，口一开立刻测，不白等。
      var listening = false;
      for (var i = 0; i < 80 && !exited; i++) {
        try {
          final s = await Socket.connect("127.0.0.1", probePort,
              timeout: const Duration(milliseconds: 50));
          await s.close();
          listening = true;
          break;
        } catch (_) {
          await Future.delayed(const Duration(milliseconds: 25));
        }
      }
      if (!listening) {
        Log.w("tsubasa socks not listening exited=$exited: $stderrTail");
        return null;
      }
      // SOCKS 口先监听、隧道会话后建立，第一次连接常失败，
      // 间隔重试几次，成功一次即返回真数值。
      int? warmup;
      for (var attempt = 0; attempt < 4 && !exited; attempt++) {
        final ms = await _httpDelayViaSocks(
            probePort, uri, const Duration(seconds: 6));
        if (ms != null) {
          // 第一次含隧道会话建立，只作预热；第二次才是真延迟。
          if (warmup != null) return ms;
          warmup = ms;
          continue;
        }
        if (warmup != null) return warmup;
        // aa 2026-12-27: session usually establishes within a few
        // hundred ms; a fixed 1s retry sleep was pure waiting.
        await Future.delayed(const Duration(milliseconds: 200));
      }
      if (warmup != null) return warmup;
      Log.w("tsubasa socks delay failed: $stderrTail");
      return null;
    } catch (err) {
      Log.w("tsubasa testLatency: $err");
      return null;
    } finally {
      // kav2 (aa 2026-12-27): wait for the temporary SOCKS
      // instance to really exit before returning, so its session
      // cannot race/kick the native tunnel started right after.
      if (process != null) {
        process.kill();
        try {
          await process.exitCode.timeout(const Duration(seconds: 1));
        } catch (_) {}
      }
    }
  }



  /// 最小 TLS ClientHello（带 SNI），只为让目标服务器回包测往返，
  /// 不做完整握手。服务器回 ServerHello 或 alert 都算到达。
  static List<int> _tlsClientHello(String host) {
    final hostBytes = utf8.encode(host);
    List<int> u16(int v) => [(v >> 8) & 0xff, v & 0xff];
    // server_name 扩展
    final sni = <int>[
      0, 0, ...u16(hostBytes.length + 5), ...u16(hostBytes.length + 3),
      0, ...u16(hostBytes.length), ...hostBytes,
    ];
    // supported_groups: x25519, secp256r1, secp384r1
    final groups = <int>[0, 10, 0, 8, 0, 6, 0, 29, 0, 23, 0, 24];
    // ec_point_formats: uncompressed
    final formats = <int>[0, 11, 0, 2, 1, 0];
    // signature_algorithms
    final sigalgs = <int>[
      0, 13, 0, 18, 0, 16, 4, 3, 8, 4, 4, 1, 5, 3, 8, 5, 5, 1, 8, 6, 6, 1,
    ];
    final extensions = <int>[...sni, ...groups, ...formats, ...sigalgs];
    final ciphers = <int>[
      0xc0, 0x2b, 0xc0, 0x2f, 0xc0, 0x2c, 0xc0, 0x30, 0xcc, 0xa9, 0xcc,
      0xa8, 0xc0, 0x13, 0xc0, 0x14, 0x00, 0x9c, 0x00, 0x9d, 0x00, 0x2f,
      0x00, 0x35,
    ];
    final body = <int>[
      0x03, 0x03, // TLS 1.2
      ...List<int>.generate(32, (i) => (i * 37 + 11) & 0xff), // random
      0, // session id 长度
      ...u16(ciphers.length), ...ciphers,
      1, 0, // compression: null
      ...u16(extensions.length), ...extensions,
    ];
    final handshake = <int>[
      1, (body.length >> 16) & 0xff, (body.length >> 8) & 0xff,
      body.length & 0xff, ...body,
    ];
    return <int>[0x16, 0x03, 0x01, ...u16(handshake.length), ...handshake];
  }

  static Future<int?> _httpDelayViaSocks(
      int socksPort, Uri uri, Duration timeout) async {
    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect("127.0.0.1", socksPort, timeout: timeout);
      final reader = _SocketReader(socket);
      // SOCKS5 无认证握手。
      socket.add([5, 1, 0]);
      final hello = await reader.read(2, timeout);
      if (hello.length < 2 || hello[1] != 0) return null;
      final hostBytes = utf8.encode(uri.host);
      final port = uri.hasPort
          ? uri.port
          : (uri.scheme == "https" ? 443 : 80);
      socket.add([
        5, 1, 0, 3, hostBytes.length, ...hostBytes,
        (port >> 8) & 0xff, port & 0xff,
      ]);
      final head = await reader.read(4, timeout);
      if (head.length < 4 || head[1] != 0) return null;
      final atyp = head[3];
      final addrLen = atyp == 1
          ? 4
          : atyp == 4
              ? 16
              : (await reader.read(1, timeout)).first;
      await reader.read(addrLen + 2, timeout);
      // 不能取消监听再做 TLS：Dart Socket 是单订阅流，listen 后再
      // secure/first 必抛 Bad state，这正是测延迟恒 -1 的根因
      // （aa 2026-12-26）。也不能量到 SOCKS CONNECT 成功就停表：
      // yamabiko 先回成功再异步拨目标，量到的只是本地握手
      // （aa 真机 12ms，不是到目标的真往返）。https 改为手发
      // TLS ClientHello 经隧道到目标、等服务器回包首字节才停表；
      // http 发 GET 读首字节。全程用同一个 reader，不二次监听。
      if (uri.scheme == "https") {
        socket.add(_tlsClientHello(uri.host));
        final first = await reader.read(1, timeout);
        sw.stop();
        // 0x16=ServerHello、0x15=TLS alert，都证明数据经隧道
        // 到了目标服务器并返回，是真往返。
        if (first.isEmpty || (first.first != 0x16 && first.first != 0x15)) {
          return null;
        }
        return sw.elapsedMilliseconds;
      }
      final pathQ = uri.path.isEmpty ? "/" : uri.path;
      socket.write(
          "GET $pathQ HTTP/1.1\r\nHost: ${uri.host}\r\nConnection: close\r\n\r\n");
      final first = await reader.read(1, timeout);
      sw.stop();
      if (first.isEmpty) return null;
      return sw.elapsedMilliseconds;
    } catch (err) {
      Log.w("tsubasa socks delay: $err");
      return null;
    } finally {
      socket?.destroy();
    }
  }
}

class _SocketReader {
  _SocketReader(Socket socket) {
    _sub = socket.listen((data) {
      _buf.addAll(data);
      _wake();
    }, onError: (_) => _wake(), onDone: () {
      _done = true;
      _wake();
    });
  }
  final List<int> _buf = [];
  late final StreamSubscription<List<int>> _sub;
  Completer<void>? _waiter;
  bool _done = false;

  void _wake() {
    final w = _waiter;
    _waiter = null;
    w?.complete();
  }

  Future<List<int>> read(int n, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (_buf.length < n && !_done) {
      final left = deadline.difference(DateTime.now());
      if (left.isNegative) break;
      _waiter = Completer<void>();
      await _waiter!.future.timeout(left, onTimeout: () {});
    }
    final take = _buf.take(n).toList();
    _buf.removeRange(0, take.length);
    return take;
  }

  void detach() {
    _sub.cancel();
  }

}
