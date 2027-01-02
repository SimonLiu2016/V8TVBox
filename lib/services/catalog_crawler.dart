import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/maccms_client.dart';
import '../models/models.dart';
import 'catalog_db.dart';

/// 后台异步采集与本地索引维护器：
/// - 启动空闲 2 秒后低优先级运行，不阻塞前台 UI
/// - 第一阶段（快速增量轮）：按健康度拉取各源前 3 页最新更新，联动追剧更新检测
/// - 第二阶段（空闲回填轮）：按断点 `last_page` 温和限速继续回填至每源上限页数
class CatalogCrawler extends ChangeNotifier {
  final CatalogDb db;
  final MaccmsClient client;
  final List<Source> Function() getSources;
  final VoidCallback? onDataUpdated;

  bool _running = false;
  bool _paused = false;
  bool _disposed = false;
  int _indexedCount = 0;
  String _statusText = '等待空闲同步';
  DateTime? _lastSyncAt;
  int _maxBackfillPages = 12;

  bool get running => _running;
  bool get paused => _paused;
  int get indexedCount => _indexedCount;
  String get statusText => _statusText;
  DateTime? get lastSyncAt => _lastSyncAt;
  int get maxBackfillPages => _maxBackfillPages;

  CatalogCrawler({
    required this.db,
    required this.client,
    required this.getSources,
    this.onDataUpdated,
  });

  /// 启动后延迟 2 秒进入后台空闲采集。
  void scheduleIdleStart() {
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!_disposed && !_paused) {
        startSync();
      }
    });
  }

  void pause() {
    _paused = true;
    _statusText = '已暂停后台采集';
    notifyListeners();
  }

  void resume() {
    _paused = false;
    startSync();
  }

  /// 手动向后深采更多页（每源增加 10 页回填深度）。
  void crawlMorePages() {
    _maxBackfillPages += 10;
    _paused = false;
    startSync();
  }

  /// 清空本地索引并重新采集。
  Future<void> rebuild() async {
    _paused = true;
    await db.clearCatalog();
    _indexedCount = 0;
    _maxBackfillPages = 12;
    _paused = false;
    _statusText = '正在重建本地索引…';
    notifyListeners();
    onDataUpdated?.call();
    unawaited(startSync());
  }

  Future<void> refreshCount() async {
    _indexedCount = await db.countDistinctVideos();
    notifyListeners();
  }

  Future<void> startSync() async {
    if (_running || _paused || _disposed || !db.isOpen) return;
    _running = true;
    _statusText = '后台增量同步中…';
    notifyListeners();

    try {
      final enabled = getSources().where((s) => s.enabled).toList();
      if (enabled.isEmpty) {
        _statusText = '无可用视频源';
        return;
      }

      final syncStates = await db.getAllSyncStates();
      // 按健康度与响应速度排序：失败次数少优先、延迟低优先、原始优先级兜底
      enabled.sort((a, b) {
        final sa = syncStates[a.id];
        final sb = syncStates[b.id];
        final failCmp = (sa?.failCount ?? 0).compareTo(sb?.failCount ?? 0);
        if (failCmp != 0) return failCmp;
        final latA = sa?.avgLatencyMs ?? 1500;
        final latB = sb?.avgLatencyMs ?? 1500;
        if (latA != latB) return latA.compareTo(latB);
        return a.priority.compareTo(b.priority);
      });

      // 阶段 1：快速增量轮（每源拉取第 1-2 页最新更新）
      await _runPool(
        sources: enabled,
        concurrency: 3,
        task: (src) => _crawlSourcePages(
          src,
          syncStates[src.id],
          startPage: 1,
          endPage: 2,
          delayMs: 180,
        ),
      );

      if (_paused || _disposed) return;

      // 阶段 2：空闲断点回填轮（温和限速，按 last_page 继续往后采）
      _statusText = '空闲后台回填索引…';
      notifyListeners();
      final latestStates = await db.getAllSyncStates();
      await _runPool(
        sources: enabled,
        concurrency: 2,
        task: (src) async {
          final st = latestStates[src.id];
          if ((st?.failCount ?? 0) >= 3) return; // 跳过连续异常源
          final nextStart = ((st?.lastPage ?? 2) + 1).clamp(3, _maxBackfillPages);
          if (nextStart > _maxBackfillPages) return;
          final totalPages = st?.totalPages ?? _maxBackfillPages;
          final targetEnd = totalPages > 0
              ? _maxBackfillPages.clamp(nextStart, totalPages)
              : _maxBackfillPages;
          await _crawlSourcePages(
            src,
            st,
            startPage: nextStart,
            endPage: targetEnd,
            delayMs: 380,
          );
        },
      );

      _lastSyncAt = DateTime.now();
      _indexedCount = await db.countDistinctVideos();
      _statusText = _paused ? '已暂停' : '本地索引已就绪（$_indexedCount 部）';
    } finally {
      _running = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _crawlSourcePages(
    Source src,
    SourceSyncState? prev, {
    required int startPage,
    required int endPage,
    required int delayMs,
  }) async {
    var lastPage = prev?.lastPage ?? 0;
    var totalPages = prev?.totalPages ?? 0;
    var failCount = prev?.failCount ?? 0;
    var avgLatency = prev?.avgLatencyMs ?? 0;

    for (var pg = startPage; pg <= endPage; pg++) {
      if (_paused || _disposed) return;
      final sw = Stopwatch()..start();
      final res = await client.getList(src, page: pg);
      sw.stop();

      if (res.hasError || res.items.isEmpty || !res.hasPlayableUrls) {
        failCount = !res.hasPlayableUrls ? (failCount + 3) : (failCount + 1);
        await db.upsertSyncState(
          SourceSyncState(
            sourceId: src.id,
            lastPage: lastPage,
            totalPages: totalPages,
            lastSyncAt: DateTime.now().millisecondsSinceEpoch,
            avgLatencyMs: avgLatency == 0 ? 6000 : avgLatency,
            failCount: failCount,
          ),
        );
        return; // 本源异常则停止本轮后续页
      }

      failCount = 0;
      avgLatency = avgLatency == 0
          ? sw.elapsedMilliseconds
          : ((avgLatency * 0.7) + (sw.elapsedMilliseconds * 0.3)).round();
      if (pg > lastPage) lastPage = pg;
      if (res.pageCount > 0) totalPages = res.pageCount;

      await db.upsertVideos(res.items);
      await db.detectFollowingUpdates(res.items);
      await db.upsertSyncState(
        SourceSyncState(
          sourceId: src.id,
          lastPage: lastPage,
          totalPages: totalPages,
          lastSyncAt: DateTime.now().millisecondsSinceEpoch,
          avgLatencyMs: avgLatency,
          failCount: failCount,
        ),
      );

      _indexedCount = await db.countDistinctVideos();
      _statusText = '后台同步 ${src.name} (第 $pg 页) · 已索引 $_indexedCount 部';
      if (!_disposed) {
        notifyListeners();
        onDataUpdated?.call();
      }

      if (pg >= totalPages && totalPages > 0) break;
      await Future<void>.delayed(Duration(milliseconds: delayMs));
    }
  }

  Future<void> _runPool({
    required List<Source> sources,
    required int concurrency,
    required Future<void> Function(Source) task,
  }) async {
    final queue = List<Source>.from(sources);
    final workers = List.generate(concurrency.clamp(1, sources.length), (
      _,
    ) async {
      while (queue.isNotEmpty && !_paused && !_disposed) {
        final s = queue.removeAt(0);
        try {
          await task(s);
        } catch (_) {}
      }
    });
    await Future.wait(workers);
  }

  @override
  void dispose() {
    _disposed = true;
    _paused = true;
    super.dispose();
  }
}
