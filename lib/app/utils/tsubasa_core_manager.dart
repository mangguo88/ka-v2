// karing-v2: tsubasa 隧道第一期（Windows，aa 2026-12-25）。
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
import 'package:path/path.dart' as path;

class TsubasaCoreManager {
  static Process? _process;
  static String _currentTag = "";
  static String _stderrTail = "";

  static bool get isRunning => _process != null;
  static String get currentTag => _currentTag;

  static bool isTsubasa(ProxyConfig server) => server.type == "tsubasa";

  static String exePath() => path.join(PathUtils.exeDir(), "yamabiko.exe");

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
      tunAddr = "10.9.0.2/24";
    }
    final lines = <String>[
      "# 由 KAV2 生成（tsubasa规则，隧道内部分流）",
      "password = ${_tomlString(password)}",
      "exits = [${_tomlString("kav2=$server:$port")}]",
      "tun-addr = ${_tomlString(tunAddr)}",
      'mode = "adapter"',
      "",
      "[route]",
      'domestic = "cn"',
      "",
      "[fec]",
      "enabled = true",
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
      if (obfs != "true") {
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
    if (_process != null && _currentTag == server.tag) {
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
    try {
      await File(configPath).writeAsString(buildToml(raw), flush: true);
    } catch (err) {
      return "写 tsubasa 配置失败：$err";
    }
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
    _stderrTail = "";
    process.stderr.transform(utf8.decoder).listen((data) {
      _stderrTail = _stderrTail + data;
      if (_stderrTail.length > 4000) {
        _stderrTail = _stderrTail.substring(_stderrTail.length - 4000);
      }
      Log.w("yamabiko: $data");
    });
    process.stdout.transform(utf8.decoder).listen((data) {
      Log.d("yamabiko: $data");
    });
    var exited = false;
    process.exitCode.then((_) {
      exited = true;
      if (identical(_process, process)) {
        _process = null;
        _currentTag = "";
      }
    });
    // 原生 TUN 建网卡需要一点时间；进程先退就把原因报出来。
    for (var i = 0; i < 30; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
      if (exited) {
        return "yamabiko.exe 启动后退出：${_stderrTail.trim()}（原生隧道需要管理员权限，请以管理员身份运行 KAV2，并确认服务端已开 -streams）";
      }
    }
    return null;
  }

  static Future<void> stop() async {
    final process = _process;
    _process = null;
    _currentTag = "";
    if (process != null) {
      process.kill();
    }
  }
}
