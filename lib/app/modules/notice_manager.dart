// ignore_for_file: empty_catches, unused_catch_stack

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_lifecycle_state_notify.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/http_utils.dart';
import 'package:kav2/app/utils/karing_utils.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/notice_utils.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:vpn_service/state.dart';

class NoticeItem {
  bool readed = true;
  String updateTime = "";
  String expireTime = "";
  String title = "";
  String content = "";
  String url = "";

  Map<String, dynamic> toJson() => {
    "readed": readed,
    'update_time': updateTime,
    'expire_time': expireTime,
    "title": title,
    "content": content,
    "url": url,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    readed = map["readed"] ?? true;
    updateTime = map["update_time"] ?? "";
    expireTime = map["expire_time"] ?? "";
    title = map["title"] ?? "";
    content = map["content"] ?? "";
    url = map["url"] ?? "";
  }

  static NoticeItem fromJsonStatic(Map<String, dynamic>? map) {
    NoticeItem config = NoticeItem();
    config.fromJson(map);
    return config;
  }
}

class Notice {
  String latestCheck = "";
  // karing-v2：有新版发布时记下新版号和当时正在用的版本号，
  // 关于页据此在版本号前面显示“更新”（aa 2026-12-23）；装了
  // 新版后当前版本号变了，这个标记就不再显示。
  String latestVersionTag = "";
  String latestVersionFor = "";
  List<NoticeItem> items = [];

  Map<String, dynamic> toJson() => {
    'latest_check': latestCheck,
    'latest_version_tag': latestVersionTag,
    'latest_version_for': latestVersionFor,
    "items": items,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    latestCheck = map["latest_check"] ?? "";
    latestVersionTag = map["latest_version_tag"] ?? "";
    latestVersionFor = map["latest_version_for"] ?? "";
    var its = map["items"];
    var now = DateTime.now();
    for (var i in its) {
      NoticeItem item = NoticeItem.fromJsonStatic(i);
      DateTime? et = DateTime.tryParse(item.expireTime);
      DateTime? ut = DateTime.tryParse(item.updateTime);
      if (et != null) {
        if (now.isAfter(et)) {
          continue;
        }
      } else {
        if (ut != null && now.difference(ut).inDays > 30) {
          continue;
        }
      }

      items.add(item);
    }
    items.sort(sort);
  }

  static Notice fromJsonStatic(Map<String, dynamic>? map) {
    Notice config = Notice();
    config.fromJson(map);
    return config;
  }

  NoticeItem? getByUpdateTime(String updateTime) {
    for (var i in items) {
      if (i.updateTime == updateTime) {
        return i;
      }
    }
    return null;
  }

  NoticeItem? getFirstUnread() {
    for (var i in items) {
      if (i.readed == false) {
        return i;
      }
    }
    return null;
  }

  int sort(NoticeItem a, NoticeItem b) {
    DateTime ua = DateTime.parse(a.updateTime);
    DateTime ub = DateTime.parse(b.updateTime);

    return ub.compareTo(ua);
  }
}

class NoticeLoadAndCheck {
  bool _checking = false;
  final FileSaver _fileSaver = FileSaver();
  final Duration _checkDuration = const Duration(hours: 3);
  Duration _duration = const Duration(hours: 3);
  Notice _notice = Notice();

  String name = "";
  String url = "";
  String filePath = "";

  Function()? checkUpdate;
  Notice get notice => _notice;

  Future<Notice> _loadConfig(String filePath) async {
    var file = File(filePath);
    bool exists = await file.exists();
    if (!exists) {
      return Notice();
    }
    try {
      String content = await file.readAsString();
      if (content.isNotEmpty) {
        var config = jsonDecode(content);
        Notice notice = Notice();
        notice.fromJson(config);
        return notice;
      }
    } catch (err, stacktrace) {}
    return Notice();
  }

  Future<void> load() async {
    if (filePath.isEmpty) {
      return;
    }
    _notice = await _loadConfig(filePath);
  }

  void clear() {
    _notice.latestCheck = "";
    _notice.items.clear();
  }

  Future<void> save() async {
    if (filePath.isEmpty) {
      return;
    }
    _fileSaver.setSavePath(filePath);
    await _fileSaver.saveAsJson(_notice);
  }

  Future<void> check() async {
    if (url.isEmpty) {
      return;
    }
    if (_checking) {
      return;
    }
    if (SettingManager.getConfig().checkByProxy) {
      final started = await VPNService.getStarted();
      if (!started) {
        return;
      }
      if (VPNService.currentIsDirect()) {
        return;
      }
    }

    var last = DateTime.tryParse(_notice.latestCheck);
    DateTime now = DateTime.now();
    if (last != null) {
      Duration dur = now.difference(last);
      if (dur.inSeconds < _duration.inSeconds) {
        return;
      }
    }

    _notice.latestCheck = now.toString();
    _checking = true;

    try {
      ReturnResult<RawNoticeItem> gnotice = await Kav2Utils.getNotice(
        url,
        SettingManager.getConfig().checkByProxy,
      );
      _checking = false;
      if (gnotice.error != null) {
        _duration = const Duration(minutes: 10);
        save();
        return;
      }
      _duration = _checkDuration;
      // karing-v2：第 59 点更正（aa 2026-12-11 19:34）：远端通知
      // notice2.json 里有标题与内容都空的占位条目（Windows 那条），
      // 之前直接插进列表，通知页里多一条空白。标题与内容都空就不插。
      if (gnotice.data!.title.isEmpty && gnotice.data!.content.isEmpty) {
        save();
        return;
      }
      DateTime? et = DateTime.tryParse(gnotice.data!.expireTime);
      DateTime? ut = DateTime.tryParse(gnotice.data!.updateTime);
      if (et != null) {
        if (now.isAfter(et)) {
          save();
          return;
        }
      } else {
        if (ut != null && now.difference(ut).inDays > 30) {
          save();
          return;
        }
      }
      NoticeItem? item = _notice.getByUpdateTime(gnotice.data!.updateTime);
      if (item != null) {
        save();
        return;
      }

      NoticeItem newItem = NoticeItem();
      newItem.readed = false;
      newItem.updateTime = gnotice.data!.updateTime;
      newItem.expireTime = gnotice.data!.expireTime;
      newItem.title = name.isEmpty
          ? gnotice.data!.title
          : "[$name]${gnotice.data!.title}";
      newItem.content = gnotice.data!.content;
      newItem.url = gnotice.data!.url;
      _notice.items.insert(0, newItem);
      save();

      Future.delayed(const Duration(milliseconds: 300), () async {
        checkUpdate?.call();
      });
    } catch (err, _) {
      _checking = false;
      Log.w("NoticeManager._check exception ${err.toString()}");
    }

    Future.delayed(_duration, () async {
      await check();
    });
  }
}

class NoticeManager {
  static final List<void Function()> onEventCheck = [];

  static final NoticeLoadAndCheck _selfNotice = NoticeLoadAndCheck();

  static Future<void> init() async {
    // KAV2 第一批全修（aa 2026-12-19 批准）：断开上游通知通道，
    // 不再拉取 dot.karing.app/notice2.json；url 留空使 check()
    // 直接返回，只保留本地法律声明通知（_seedFirstUseNotice）。
    _selfNotice.url = "";
    _selfNotice.filePath = await PathUtils.noticeFilePath();
    _selfNotice.checkUpdate = _onCheckUpdate;
    await _selfNotice.load();
    // karing-v2：第 59 点更正（aa 2026-12-11 19:34：我理解错了，不是
    // 取消这条通知，是把空白通知改成法律声明与隐私政策内容）。恢复第
    // 38 点的 _seedFirstUseNotice：首次使用在通知列表为空时种一条
    // “隐私政策与法律声明”通知（标题 + 全文内容），本地生成、不走
    // 远程 URL；已有通知就不再种，避免重复。
    _seedFirstUseNotice();

    VPNService.onEventStateChanged.add((
      FlutterVpnServiceState state,
      Map<String, String> params,
    ) async {
      if (state == FlutterVpnServiceState.connected) {
        Future.delayed(const Duration(seconds: 3), () async {
          _checkNewVersion();
        });
      }
    });
    AppLifecycleStateNofity.onStateResumed(null, () {
      Future.delayed(const Duration(seconds: 3), () async {
        _checkNewVersion();
      });
    });
    Future.delayed(const Duration(seconds: 3), () async {
      _checkNewVersion();
    });
  }

  static Future<void> uninit() async {}

  static List<Notice> getNotices() {
    return [_selfNotice.notice];
  }

  // karing-v2：有新版发布、且还没装上时返回 true，关于页在
  // 版本号前面显示“更新”二字（aa 2026-12-23）。
  static bool hasNewVersion(String currentVersion) {
    final notice = _selfNotice.notice;
    if (notice.latestVersionTag.isNotEmpty) {
      return notice.latestVersionFor.isEmpty ||
          notice.latestVersionFor == currentVersion;
    }
    for (var item in notice.items) {
      if (item.title.startsWith("新版本发布：")) {
        return true;
      }
    }
    return false;
  }

  static void _onCheckUpdate() {
    Future.delayed(const Duration(milliseconds: 300), () async {
      for (var callback in onEventCheck) {
        callback();
      }
    });
  }

  static const String _legalNoticeContent =
      "隐私政策\n"
      "本项目不收集、存储或传输任何用户信息，不获取任何个人数据，不进行任何数据上报，也不会向任何第三方分享或出售任何数据。\n"
      "\n"
      "法律声明\n"
      "一、项目来源与知识产权声明\n"
      "本项目基于开源项目 karing 与 v2rayN 等多款代理软件借鉴修改后进行二次开发而来。karing 与 v2rayN 及其他代理软件的相关知识产权（包括但不限于商标权、著作权）归其各自权利人所有。本项目尊重并承认上述权利，不主张对 karing、v2rayN 及其他代理软件原有知识产权的任何权利。\n"
      "\n"
      "二、使用范围\n"
      "本项目仅供技术交流与学习研究使用，不设置任何收费规则，不开展任何商业活动，不以营利为目的。\n"
      "\n"
      "三、政策更新与停止分享\n"
      "本项目可能因法律法规、行业标准或业务变化等原因，不定期更新本声明，或停止分享本项目，恕不另行通知。请定期查阅本声明，以了解最新内容。";

  static void _seedFirstUseNotice() {
    // karing-v2：通知内容对应法律声明新版（aa 2026-12-23），已有
    // 这条通知的直接更新正文，不重复种一条。
    for (var item in _selfNotice.notice.items) {
      if (item.title == "隐私政策与法律声明") {
        if (item.content != _legalNoticeContent) {
          item.content = _legalNoticeContent;
          _selfNotice.save();
        }
        return;
      }
    }
    if (_selfNotice.notice.items.isNotEmpty) {
      return;
    }
    final now = DateTime.now();
    NoticeItem item = NoticeItem();
    item.readed = false;
    item.updateTime = now.toString();
    item.expireTime = "2099-12-31";
    item.title = "隐私政策与法律声明";
    item.content = _legalNoticeContent;
    item.url = "";
    _selfNotice.notice.items.insert(0, item);
    _selfNotice.save();
  }

  static bool _checkingNewVersion = false;

  // karing-v2：以后有新版发布自动发一条通知并附项目地址跳转链接
  // （aa 2026-12-23）。查自己仓库 kav2 的 Releases 最新版；首次
  // 只记基线不通知已有版本，之后发布的新版每个版本只通知一次，
  // 点通知跳项目地址（Releases 页）。
  static Future<void> _checkNewVersion() async {
    if (_checkingNewVersion) {
      return;
    }
    final now = DateTime.now();
    final last = DateTime.tryParse(_selfNotice.notice.latestCheck);
    if (last != null && now.difference(last).inHours < 3) {
      return;
    }
    _checkingNewVersion = true;
    try {
      const apiUrl =
          "https://api.github.com/repos/mangguo88/kav2/releases/latest";
      ReturnResult<String>? response;
      for (var port in await VPNService.getPortsByPrefer(false)) {
        response = await HttpUtils.httpGetRequest(
          apiUrl,
          port,
          {"Accept": "application/vnd.github+json"},
          const Duration(seconds: 10),
          "KAV2",
          null,
        );
        if (response.error == null) {
          break;
        }
      }
      if (response == null || response.error != null) {
        // 还没有 Release（404）或网络失败时先记基线，之后发布的新版
        // 发布时间晚于基线，能正常通知，不会被当成已有版本跳过。
        if (last == null) {
          _selfNotice.notice.latestCheck = now.toString();
          _selfNotice.save();
        }
        return;
      }
      final decoded = jsonDecode(response.data ?? "");
      if (decoded is! Map) {
        return;
      }
      final tag = (decoded["tag_name"] ?? "").toString();
      final htmlUrl = (decoded["html_url"] ?? "").toString();
      final publishedAt =
          DateTime.tryParse((decoded["published_at"] ?? "").toString());
      if (tag.isEmpty || publishedAt == null) {
        return;
      }
      final baseline = last;
      _selfNotice.notice.latestCheck = now.toString();
      if (baseline == null || !publishedAt.isAfter(baseline)) {
        _selfNotice.save();
        return;
      }
      _selfNotice.notice.latestVersionTag = tag;
      _selfNotice.notice.latestVersionFor =
          await AppUtils.getPackgetVersion();
      final url = htmlUrl.isNotEmpty
          ? htmlUrl
          : "https://github.com/mangguo88/kav2/releases";
      final title = "新版本发布：$tag";
      for (var item in _selfNotice.notice.items) {
        if (item.title == title || item.url == url) {
          _selfNotice.save();
          return;
        }
      }
      NoticeItem item = NoticeItem();
      item.readed = false;
      item.updateTime = publishedAt.toLocal().toString();
      item.expireTime = now.add(const Duration(days: 90)).toString();
      item.title = title;
      final body = (decoded["body"] ?? "").toString().trim();
      item.content =
          "KAV2 有新版本 $tag 发布。\n\n${body.isEmpty ? "" : "$body\n\n"}项目地址：https://github.com/mangguo88/kav2/releases";
      item.url = url;
      _selfNotice.notice.items.insert(0, item);
      _selfNotice.save();
      _onCheckUpdate();
    } catch (err, _) {
      Log.w("NoticeManager._checkNewVersion exception ${err.toString()}");
    } finally {
      _checkingNewVersion = false;
    }
  }

  static Future<void> save() async {
    await _selfNotice.save();
  }
}
