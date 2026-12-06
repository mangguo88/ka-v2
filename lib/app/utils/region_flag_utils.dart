// KA-V2：节点国旗工具（网页版效果图：列表与九宫格节点名前显示国旗，
// 认不到显示地球图标）。旗面直接用已依赖的 dash_flags 包（与
// region_settings_screen.dart 同款 CountryFlag），不再另存 SVG。
// 识别顺序与网页版 FLAG_RULES 一致：先按别名+地址全文匹配 22 条
// 地区关键词，再按独立大写片段（SG/HK/JP/US 等）兜底，
// 最后按 .us 域名兜底；都命中失败返回 null，调用方显示地球图标。
// 注意：22 个具名地区 + XX 地球兜底 = 23 个 SVG 资源（网页版计数
// 是 23 个 SVG，并非 23 个国家）。

import 'package:dash_flags/dash_flags.dart' as country_flags;
import 'package:flutter/material.dart';

class RegionFlagUtils {
  /// 列表国旗高度（网页版 16x12）。
  static const double kListFlagHeight = 12;

  /// 九宫格国旗高度：默认 18x14、紧凑 14x11、宽松 22x17（网页版）。
  static const double kGridFlagHeight = 14;
  static const double kGridFlagHeightCompact = 11;
  static const double kGridFlagHeightLoose = 17;

  /// 22 个具名地区（网页版 FLAG_RULES 顺序）-> 全名/城市关键词。
  /// 这里只放全名与城市名，不放裸的两字母代码（裸代码用单词边界
  /// 匹配，避免 "in" 误中 "Singapore" 这类假命中）。
  static const Map<String, List<String>> _regionKeywords = {
    'hk': ['香港', 'Hong Kong'],
    'sg': ['新加坡', 'Singapore'],
    'jp': ['日本', '东京', '大阪', 'Japan', 'Tokyo', 'Osaka'],
    'tw': ['台湾', '台北', 'Taiwan', 'Taipei'],
    'kr': ['韩国', '首尔', 'Korea', 'Seoul'],
    'us': [
      '美国',
      '达拉斯',
      '洛杉矶',
      '硅谷',
      '西雅图',
      '芝加哥',
      '纽约',
      '圣何塞',
      'Dallas',
      'Los Angeles',
      'Seattle',
      'Chicago',
      'New York',
      'San Jose',
    ],
    'gb': ['英国', '伦敦', 'London'],
    'de': ['德国', '法兰克福', 'Germany', 'Frankfurt'],
    'fr': ['法国', '巴黎', 'France', 'Paris'],
    'ca': ['加拿大', '多伦多', '温哥华', 'Canada', 'Toronto', 'Vancouver'],
    'au': ['澳大利亚', '澳洲', '悉尼', 'Australia', 'Sydney'],
    'in': ['印度', 'India'],
    'ru': ['俄罗斯', 'Russia'],
    'nl': ['荷兰', 'Netherlands'],
    'th': ['泰国', '曼谷', 'Thailand', 'Bangkok'],
    'vn': ['越南', 'Vietnam'],
    'my': ['马来西亚', 'Malaysia'],
    'id': ['印度尼西亚', '印尼', 'Indonesia'],
    'ph': ['菲律宾', 'Philippines'],
    'tr': ['土耳其', 'Turkey'],
    'ar': ['阿根廷', 'Argentina'],
    'br': ['巴西', 'Brazil'],
  };

  /// 22 个地区代码（FLAG_RULES 顺序），供独立片段匹配用。
  static const List<String> _regionCodes = [
    'hk',
    'sg',
    'jp',
    'tw',
    'kr',
    'us',
    'gb',
    'de',
    'fr',
    'ca',
    'au',
    'in',
    'ru',
    'nl',
    'th',
    'vn',
    'my',
    'id',
    'ph',
    'tr',
    'ar',
    'br',
  ];

  /// 独立片段 -> 地区代码（UK 也是英国）。
  static const Map<String, String> _tokenToCode = {
    'uk': 'gb',
  };

  /// 从节点信息识别地区代码（小写两字母），认不到返回 null。
  /// [tag] 节点别名，[server] 节点地址，[outletRegion] 出口地区（若有）。
  static String? detectCountryCode({
    required String tag,
    required String server,
    String outletRegion = '',
  }) {
    // 1. 出口地区若是合法两字母代码，直接用。
    final outlet = outletRegion.trim().toLowerCase();
    if (outlet.length == 2 && _isKnownCode(outlet)) {
      return outlet;
    }
    if (outlet.isNotEmpty) {
      final byName = _matchKeywords(outlet);
      if (byName != null) {
        return byName;
      }
    }

    final text = '$tag $server';
    // 2. 全文关键词匹配（FLAG_RULES 顺序）。
    final byKeyword = _matchKeywords(text);
    if (byKeyword != null) {
      return byKeyword;
    }
    // 3. 独立大写片段兜底（SG/HK/JP/US 等，单词边界匹配）。
    final byToken = _matchToken(text);
    if (byToken != null) {
      return byToken;
    }
    // 4. .us 域名兜底。
    final lowerServer = server.toLowerCase();
    if (lowerServer.endsWith('.us') || lowerServer.contains('.us.')) {
      return 'us';
    }
    return null;
  }

  static String? _matchKeywords(String text) {
    final lower = text.toLowerCase();
    for (final code in _regionCodes) {
      final keywords = _regionKeywords[code];
      if (keywords == null) {
        continue;
      }
      for (final keyword in keywords) {
        if (lower.contains(keyword.toLowerCase())) {
          return code;
        }
      }
    }
    return null;
  }

  static String? _matchToken(String text) {
    // 按 FLAG_RULES 顺序逐个代码检查单词边界，避免子串假命中。
    for (final code in _regionCodes) {
      final pattern = RegExp(
        '(^|[^a-zA-Z0-9])$code([^a-zA-Z0-9]|\$)',
        caseSensitive: false,
      );
      if (pattern.hasMatch(text)) {
        return code;
      }
    }
    // UK -> GB。
    for (final entry in _tokenToCode.entries) {
      final pattern = RegExp(
        '(^|[^a-zA-Z0-9])${entry.key}([^a-zA-Z0-9]|\$)',
        caseSensitive: false,
      );
      if (pattern.hasMatch(text)) {
        return entry.value;
      }
    }
    return null;
  }

  static bool _isKnownCode(String code) {
    return _regionCodes.contains(code);
  }

  /// 两字母代码 -> dash_flags 的 Country（处理 Dart 保留字前缀 c_）。
  /// 认不到返回 null（调用方显示地球图标）。
  static country_flags.Country? countryFromCode(String code) {
    final lower = code.toLowerCase();
    switch (lower) {
      case 'in':
        return country_flags.Country.c_in;
      case 'is':
        return country_flags.Country.c_is;
      case 'as':
        return country_flags.Country.c_as;
      case 'do':
        return country_flags.Country.c_do;
    }
    final c = country_flags.Country.fromCode(lower);
    if (c == country_flags.Country.xx) {
      return null;
    }
    return c;
  }

  /// 国旗 widget：有地区代码显示对应国旗，否则显示地球图标。
  /// [height] 为旗高（宽度按旗面比例自动算）。
  static Widget buildFlag({
    String? countryCode,
    required double height,
    Color? fallbackColor,
  }) {
    if (countryCode != null) {
      final c = countryFromCode(countryCode);
      if (c != null) {
        return country_flags.CountryFlag(country: c, height: height);
      }
    }
    return Icon(Icons.public, size: height, color: fallbackColor);
  }
}
