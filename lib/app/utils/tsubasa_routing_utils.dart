// ignore_for_file: empty_catches

import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:path/path.dart' as path;

// kav2 (aa 2026-12-28): tsubasa 专属分流规则文件（B 方案）。
// 单独存 tsubasa_routing.json（应用配置目录，可随备份带走），
// 三组：直连 / 进隧道 / 拦截。仅当前节点是 tsubasa 且
// tsubasa规则开关开着时，编进 sing-box 路由且排在 ka/v2
// 规则之前（优先级最高）；普通节点完全不受影响。
// 每行一条，写法：
//   example.com        域名后缀（含子域名）
//   domain:example.com 完整域名
//   keyword:ads        域名关键字
//   geosite:cn         规则集（本地有数据才生效）
//   geoip:cn           规则集（本地有数据才生效）
//   1.2.3.4 / 1.2.3.0/24  IP / 网段
//   # 开头             注释，保存时丢弃
class TsubasaRouting {
  bool enable = true;
  List<String> direct = [];
  List<String> proxy = [];
  List<String> block = [];

  static const String kFileName = "tsubasa_routing.json";

  int get entryCount => direct.length + proxy.length + block.length;
  bool get isEmpty => entryCount == 0;

  Map<String, dynamic> toJson() => {
        "enable": enable,
        "direct": direct,
        "proxy": proxy,
        "block": block,
      };

  void fromJson(Map<String, dynamic> map) {
    enable = map["enable"] ?? true;
    direct = _list(map["direct"]);
    proxy = _list(map["proxy"]);
    block = _list(map["block"]);
  }

  static List<String> _list(dynamic v) {
    if (v is List) {
      return v
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return [];
  }

  // 编辑页多行文本 -> 条目列表（去空行/注释/重复，保序）。
  static List<String> parseLines(String text) {
    List<String> ret = [];
    for (var line in text.split("\n")) {
      String s = line.trim();
      if (s.isEmpty || s.startsWith("#")) {
        continue;
      }
      // 一行里用逗号/空格分隔多条也认。
      for (var part in s.split(RegExp(r"[,\s]+"))) {
        String p = part.trim();
        if (p.isNotEmpty && !ret.contains(p)) {
          ret.add(p);
        }
      }
    }
    return ret;
  }

  // ---- 持久化：与 v2 路由方案同一套（FileSaver + 内存缓存）----
  static TsubasaRouting? _cache;
  static String? _lastSavedJson;
  static String _savePath = "";
  static final FileSaver _fileSaver = FileSaver();

  static Future<String> _filePath() async {
    if (_savePath.isNotEmpty) {
      return _savePath;
    }
    String dir = await PathUtils.profileDir();
    _savePath = path.join(dir, kFileName);
    _fileSaver.setSavePath(_savePath);
    return _savePath;
  }

  static Future<TsubasaRouting> load() async {
    if (_cache != null) {
      return _cache!;
    }
    TsubasaRouting ret = TsubasaRouting();
    try {
      String filePath = await _filePath();
      File file = File(filePath);
      if (await file.exists()) {
        String content = await file.readAsString();
        if (content.isNotEmpty) {
          ret.fromJson(jsonDecode(content));
        }
      }
    } catch (err) {}
    _cache = ret;
    _lastSavedJson = jsonEncode(ret.toJson());
    return ret;
  }

  // 配置生成是同步的：缓存命中直接返回；未命中时 Windows
  // 便携目录下同步读一次；读不到返回默认空规则（不影响分流）。
  static TsubasaRouting loadSync() {
    if (_cache != null) {
      return _cache!;
    }
    TsubasaRouting ret = TsubasaRouting();
    try {
      String filePath = "";
      if (_savePath.isNotEmpty) {
        filePath = _savePath;
      } else if (Platform.isWindows) {
        filePath =
            path.join(PathUtils.profileDirForPortableMode(), kFileName);
      }
      if (filePath.isNotEmpty) {
        File file = File(filePath);
        if (file.existsSync()) {
          String content = file.readAsStringSync();
          if (content.isNotEmpty) {
            ret.fromJson(jsonDecode(content));
          }
        }
      }
    } catch (err) {}
    _cache = ret;
    _lastSavedJson = jsonEncode(ret.toJson());
    return ret;
  }

  static Future<void> save() async {
    if (_cache == null) {
      return;
    }
    try {
      await _filePath();
      await _fileSaver.saveAsJson(_cache);
      String currentJson = jsonEncode(_cache!.toJson());
      if (currentJson != _lastSavedJson) {
        _lastSavedJson = currentJson;
        SettingManager.setDirty(true);
      }
    } catch (err) {}
  }

  static void setCache(TsubasaRouting data) {
    _cache = data;
  }
}
