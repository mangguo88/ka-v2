// 原文件未公开，按调用方接口补的最小实现；不改变原有行为之外的功能。
// 调用方核对：lib/app/modules/board_provider_notice_manager.dart:248
// 调 NoticeUtils.parseNotice(result.data!)（2026-12-03 修：原 .item2
// 是错的，httpPostRequest 返回 ReturnResult<String>），返回值取
// expireTime/updateTime/title/content/url；
// lib/app/modules/notice_manager.dart:15 只 import，未引用本文件任何符号。
// RawNoticeItem 在本仓库其他位置无定义，由本文件定义，字段与
// NoticeItem / KaringNoticeItem 的 JSON 键保持一致。

import 'dart:convert';

class RawNoticeItem {
  String updateTime = "";
  String expireTime = "";
  String title = "";
  String content = "";
  String url = "";

  Map<String, dynamic> toJson() => {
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
    updateTime = map["update_time"] ?? "";
    expireTime = map["expire_time"] ?? "";
    title = map["title"] ?? "";
    content = map["content"] ?? "";
    url = map["url"] ?? "";
  }

  static RawNoticeItem fromJsonStatic(Map<String, dynamic>? map) {
    RawNoticeItem item = RawNoticeItem();
    item.fromJson(map);
    return item;
  }
}

abstract final class NoticeUtils {
  /// 解析服务端下发的单条公告。
  /// [body] 为响应体：JSON 字符串，或已解码的 Map/List。
  /// 解析失败或内容为空时返回 null，不抛异常（调用方已处理 null）。
  static Future<RawNoticeItem?> parseNotice(dynamic body) async {
    try {
      if (body == null) {
        return null;
      }
      if (body is Map<String, dynamic>) {
        return RawNoticeItem.fromJsonStatic(body);
      }
      if (body is Map) {
        return RawNoticeItem.fromJsonStatic(
          Map<String, dynamic>.from(body),
        );
      }
      if (body is List) {
        for (var i in body) {
          if (i is Map) {
            return RawNoticeItem.fromJsonStatic(
              Map<String, dynamic>.from(i),
            );
          }
        }
        return null;
      }
      if (body is String) {
        if (body.isEmpty) {
          return null;
        }
        var decoded = jsonDecode(body);
        return await parseNotice(decoded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
