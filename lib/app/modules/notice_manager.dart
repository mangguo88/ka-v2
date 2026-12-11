// ignore_for_file: empty_catches, unused_catch_stack

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/remote_config_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/runtime/return_result.dart';
import 'package:kav2/app/utils/app_lifecycle_state_notify.dart';
import 'package:kav2/app/utils/file_utils.dart';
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
  List<NoticeItem> items = [];

  Map<String, dynamic> toJson() => {
    'latest_check': latestCheck,
    "items": items,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    latestCheck = map["latest_check"] ?? "";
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
    var remoteConfig = RemoteConfigManager.getConfig();

    _selfNotice.url = remoteConfig.notice;
    _selfNotice.filePath = await PathUtils.noticeFilePath();
    _selfNotice.checkUpdate = _onCheckUpdate;
    await _selfNotice.load();
    // karing-v2：第 59 点：取消首次使用默认发的“隐私政策与法律声明”
    // 通知（aa 2026-12-11 17:24：第一次使用点下一步到节点面板后，
    // 不想要这条默认发的空白通知）。第 38 点的 _seedFirstUseNotice
    // 已删，这里顺手清掉已存的那条（标题 + 过期 2099-12-31 + 无 url
    // 三者都对上才删），清完写回；以后新装不再种。
    int before = _selfNotice.notice.items.length;
    _selfNotice.notice.items.removeWhere((item) =>
        item.title == "隐私政策与法律声明" &&
        item.expireTime == "2099-12-31" &&
        item.url.isEmpty);
    if (_selfNotice.notice.items.length != before) {
      await _selfNotice.save();
    }

    VPNService.onEventStateChanged.add((
      FlutterVpnServiceState state,
      Map<String, String> params,
    ) async {
      if (state == FlutterVpnServiceState.connected) {
        Future.delayed(const Duration(seconds: 3), () async {
          _selfNotice.check();
        });
      }
    });
    AppLifecycleStateNofity.onStateResumed(null, () {
      Future.delayed(const Duration(seconds: 3), () async {
        _selfNotice.check();
      });
    });
    Future.delayed(const Duration(seconds: 3), () async {
      _selfNotice.check();
    });
  }

  static Future<void> uninit() async {}

  static List<Notice> getNotices() {
    return [_selfNotice.notice];
  }

  static void _onCheckUpdate() {
    Future.delayed(const Duration(milliseconds: 300), () async {
      for (var callback in onEventCheck) {
        callback();
      }
    });
  }

  static Future<void> save() async {
    await _selfNotice.save();
  }
}
