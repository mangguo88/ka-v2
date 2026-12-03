// 原文件未公开，按调用方接口补的最小实现。
// 调用方: lib/screens/group_helper.dart 经 GroupItemPushOptions(name: tcontext.meta.records)
// 传入 dbPath(统计数据库文件路径) 与 currentDB(是否为当前正在使用的库)。
// 最小实现只展示记录列表(目前为空状态);原实现读取 dbPath 的 sqlite
// 统计库并列出记录,待原文件恢复后替换为真实查询。

import 'package:flutter/material.dart';
import 'package:karing/i18n/strings.g.dart';
import 'package:karing/screens/widgets/framework.dart';

class StatisticsRecordsScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "StatisticsRecordsScreen");
  }

  /// 统计数据库文件路径。
  final String dbPath;

  /// dbPath 是否为当前正在使用的统计库。
  final bool currentDB;

  const StatisticsRecordsScreen({
    super.key,
    required this.dbPath,
    required this.currentDB,
  });

  @override
  State<StatisticsRecordsScreen> createState() =>
      _StatisticsRecordsScreenState();
}

class _StatisticsRecordsScreenState
    extends LasyRenderingState<StatisticsRecordsScreen> {
  // 最小实现:暂不解析统计数据库,记录列表为空。
  final List<String> _records = [];

  @override
  Widget build(BuildContext context) {
    final tcontext = Translations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tcontext.meta.records)),
      body: SafeArea(
        child: _records.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.inbox_outlined, size: 48),
                    const SizedBox(height: 12),
                    Text(tcontext.meta.none),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        widget.dbPath,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              )
            : ListView.builder(
                itemCount: _records.length,
                itemBuilder: (context, index) {
                  return ListTile(title: Text(_records[index]));
                },
              ),
      ),
    );
  }
}
