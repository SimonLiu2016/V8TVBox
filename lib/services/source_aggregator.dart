import 'dart:async';

import '../data/maccms_client.dart';
import '../data/tvbox_error.dart';
import '../models/models.dart';

/// 聚合结果：视频条目 + 来源状态。
class AggregatedItems {
  final List<VideoItem> items;
  final int succeededSources;
  final int failedSources;
  final bool partial; // 部分源失败

  const AggregatedItems({
    required this.items,
    required this.succeededSources,
    required this.failedSources,
  }) : partial = failedSources > 0;

  bool get allFailed => succeededSources == 0 && failedSources > 0;
}

/// 多源聚合器：并发请求多个已启用源，合并、去重、容错。
class SourceAggregator {
  final MaccmsClient client;
  final int concurrency;
  final int? maxResults;

  SourceAggregator({
    required this.client,
    this.concurrency = 4,
    this.maxResults,
  });

  /// 聚合分类列表。
  Future<AggregatedItems> aggregateList({
    required List<Source> sources,
    int page = 1,
    int? categoryId,
  }) async {
    return _aggregate(
      (s) => client.getList(s, page: page, categoryId: categoryId),
      sources,
    );
  }

  /// 聚合搜索。
  Future<AggregatedItems> aggregateSearch({
    required List<Source> sources,
    required String keyword,
    int page = 1,
  }) async {
    return _aggregate((s) => client.search(s, keyword, page: page), sources);
  }

  /// 流式增量聚合列表：最快响应的源先返回结果，后续源陆续合并去重，不死等慢源。
  Stream<AggregatedItems> streamList({
    required List<Source> sources,
    int page = 1,
    int? categoryId,
    Set<String> hiddenKeys = const {},
  }) {
    return _streamAggregate(
      (s) => client.getList(s, page: page, categoryId: categoryId),
      sources,
      hiddenKeys: hiddenKeys,
    );
  }

  /// 流式增量聚合搜索：首个健康源响应即推送首批结果，避免长时间转圈。
  Stream<AggregatedItems> streamSearch({
    required List<Source> sources,
    required String keyword,
    int page = 1,
    Set<String> hiddenKeys = const {},
  }) {
    return _streamAggregate(
      (s) => client.search(s, keyword, page: page),
      sources,
      hiddenKeys: hiddenKeys,
    );
  }

  Stream<AggregatedItems> _streamAggregate(
    Future<SourceListResult> Function(Source) fetch,
    List<Source> sources, {
    Set<String> hiddenKeys = const {},
  }) async* {
    final enabled = sources.where((s) => s.enabled).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    if (enabled.isEmpty) {
      yield const AggregatedItems(
        items: [],
        succeededSources: 0,
        failedSources: 0,
      );
      return;
    }

    final controller = StreamController<AggregatedItems>();
    final merged = <String, VideoItem>{};
    var succeeded = 0;
    var failed = 0;
    final queue = List<Source>.from(enabled);
    final workerCount = (concurrency < 8 ? 8 : concurrency).clamp(
      1,
      enabled.length,
    );

    void emitSnapshot() {
      if (controller.isClosed) return;
      var items = merged.values.toList();
      if (maxResults != null && items.length > maxResults!) {
        items = items.take(maxResults!).toList();
      }
      controller.add(
        AggregatedItems(
          items: items,
          succeededSources: succeeded,
          failedSources: failed,
        ),
      );
    }

    final workers = List.generate(workerCount, (_) async {
      while (queue.isNotEmpty && !controller.isClosed) {
        final src = queue.removeAt(0);
        try {
          final r = await fetch(src).timeout(const Duration(seconds: 6));
          if (r.hasError) {
            failed++;
          } else {
            succeeded++;
            var changed = false;
            for (final item in r.items) {
              final key = normalizeTitle(item.title);
              if (key.isEmpty || hiddenKeys.contains(key)) continue;
              final existing = merged[key];
              if (existing == null ||
                  completeness(item) > completeness(existing)) {
                merged[key] = item;
                changed = true;
              }
            }
            if (changed || succeeded == 1) {
              emitSnapshot();
            }
          }
        } catch (_) {
          failed++;
        }
      }
    });

    Future.wait(workers).whenComplete(() {
      emitSnapshot();
      if (!controller.isClosed) {
        controller.close();
      }
    });

    yield* controller.stream;
  }

  Future<AggregatedItems> _aggregate(
    Future<SourceListResult> Function(Source) fetch,
    List<Source> sources,
  ) async {
    final enabled = sources.where((s) => s.enabled).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    if (enabled.isEmpty) {
      return const AggregatedItems(
        items: [],
        succeededSources: 0,
        failedSources: 0,
      );
    }

    final results = <SourceListResult>[];
    final failed = <TvBoxError>[];

    // 用简单的并发窗口控制
    final queue = List<Source>.from(enabled);
    final workers = List.generate(concurrency.clamp(1, enabled.length), (
      _,
    ) async {
      while (queue.isNotEmpty) {
        final src = queue.removeAt(0);
        try {
          final r = await fetch(src);
          if (r.hasError) {
            failed.add(r.error!);
          } else {
            results.add(r);
          }
        } catch (e) {
          failed.add(normalizeError(e, sourceId: src.id));
        }
      }
    });
    await Future.wait(workers);

    // 合并 + 去重
    final merged = <String, VideoItem>{};
    for (final r in results) {
      for (final item in r.items) {
        final key = normalizeTitle(item.title);
        final existing = merged[key];
        if (existing == null) {
          merged[key] = item;
        } else {
          // 保留字段更全者（有海报 + 有年份/评分的优先）
          if (completeness(item) > completeness(existing)) {
            merged[key] = item;
          }
        }
      }
    }

    var items = merged.values.toList();
    if (maxResults != null && items.length > maxResults!) {
      items = items.take(maxResults!).toList();
    }

    return AggregatedItems(
      items: items,
      succeededSources: results.length,
      failedSources: failed.length,
    );
  }

  int completeness(VideoItem v) {
    var score = 0;
    if (v.poster.isNotEmpty) score += 2;
    if (v.year.isNotEmpty) score += 1;
    if (v.rating.isNotEmpty && v.rating != '0.0') score += 1;
    if (v.remarks.isNotEmpty) score += 1;
    return score;
  }
}

/// 标题归一化：去空白、大小写、常见后缀，用于跨源去重。
String normalizeTitle(String title) {
  var t = title.trim().toLowerCase();
  t = t.replaceAll(RegExp(r'\s+'), '');
  t = t.replaceAll(RegExp(r'[·．.\-—_]+$'), ''); // 尾部标点
  // 常见季/部后缀：「第一季」「第2季」「2季」「第1部」等
  t = t.replaceAll(RegExp(r'第[0-9一二三四五六七八九十百]+[季部]'), '');
  t = t.replaceAll(RegExp(r'[0-9一二三四五六七八九十]+[季部]$'), '');
  t = t.replaceAll(RegExp(r'[（(](?:国语|粤语|高清|hd|中字|内嵌)[)）]'), '');
  return t;
}
