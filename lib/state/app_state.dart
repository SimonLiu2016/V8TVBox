import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/maccms_client.dart';
import '../models/models.dart';
import '../services/adult_classifier.dart';
import '../services/ai_tagging_service.dart';
import '../services/catalog_crawler.dart';
import '../services/catalog_db.dart';
import '../services/config_service.dart';
import '../services/download_service.dart';
import '../services/poster_cache_service.dart';
import '../services/source_aggregator.dart';
import '../services/source_rating_service.dart';
import '../services/source_sync_service.dart';

/// 全局应用状态：源配置、本地 SQLite 索引、后台异步采集、收藏/追剧/隐藏、离线下载与流式检索。
class AppState extends ChangeNotifier {
  late ConfigService config;
  late SourceAggregator aggregator;
  final MaccmsClient client = MaccmsClient(
    timeout: const Duration(seconds: 6),
  );
  final CatalogDb catalogDb = CatalogDb();
  final PosterCacheService posterCache = PosterCacheService.instance;
  final SourceSyncService sourceSync = SourceSyncService();
  late CatalogCrawler crawler;
  late DownloadService downloads;
  late AiTaggingService aiTagging;

  List<Source> _sources = [];
  List<Source> get sources => _sources;
  List<Source> get enabledSources => _sources.where((s) => s.enabled).toList();

  // 儿童保护（默认开启）与通用 AI 能力配置
  bool _childProtectionEnabled = true;
  bool get childProtectionEnabled => _childProtectionEnabled;
  String _childPin = '';
  String get childPin => _childPin;
  AiCapabilityConfig _aiConfig = const AiCapabilityConfig();
  AiCapabilityConfig get aiConfig => _aiConfig;

  String _subscriptionUrl = SourceSyncService.defaultSubscriptionUrl;
  String get subscriptionUrl => _subscriptionUrl;
  String _localSourcesPath = '';
  String get localSourcesPath => _localSourcesPath;
  bool _syncingSources = false;
  bool get syncingSources => _syncingSources;

  // 视频源多维评分与测速状态
  Map<String, SourceScore> _sourceScores = {};
  Map<String, SourceScore> get sourceScores => _sourceScores;
  SourceScore scoreOf(String sourceId) =>
      _sourceScores[sourceId] ?? computeSourceScore(sourceId: sourceId);
  bool _benchmarkingSources = false;
  bool get benchmarkingSources => _benchmarkingSources;
  String _benchmarkProgressText = '';
  String get benchmarkProgressText => _benchmarkProgressText;

  // 首页状态（按大类预分片，彻底突破 30 条上限）
  List<VideoItem> _homeItems = [];
  List<VideoItem> get homeItems => _homeItems;
  List<VideoItem> _homeMovies = [];
  List<VideoItem> get homeMovies => _homeMovies;
  List<VideoItem> _homeDramas = [];
  List<VideoItem> get homeDramas => _homeDramas;
  List<VideoItem> _homeVariety = [];
  List<VideoItem> get homeVariety => _homeVariety;
  List<VideoItem> _homeAnime = [];
  List<VideoItem> get homeAnime => _homeAnime;

  bool _homeLoading = false;
  bool get homeLoading => _homeLoading;
  String? _homeError;
  String? get homeError => _homeError;
  int _homeSucceeded = 0;
  int _homeFailed = 0;
  int get homeSucceeded => _homeSucceeded;
  int get homeFailed => _homeFailed;

  // 分类状态
  List<Category> _categories = [];
  List<Category> get categories => _categories;
  List<Category> get topCategories =>
      _categories.where((c) => c.isTop).toList();
  List<Category> childrenOf(int parentId) =>
      _categories.where((c) => c.parentId == parentId).toList();

  // 搜索状态
  static const int _searchPageSize = 60;
  List<VideoItem> _searchResults = [];
  List<VideoItem> get searchResults => _searchResults;
  int _searchTotal = 0;
  int get searchTotal => _searchTotal;
  bool _searchHasMore = false;
  bool get searchHasMore => _searchHasMore;
  bool _searchLoadingMore = false;
  bool get searchLoadingMore => _searchLoadingMore;
  String _lastLocalSearchKw = '';
  SearchFilter _lastLocalSearchFilter = const SearchFilter();
  bool _searchLoading = false;
  bool get searchLoading => _searchLoading;
  bool _searchStreaming = false;
  bool get searchStreaming => _searchStreaming;
  String? _searchError;
  String? get searchError => _searchError;
  String _searchProgressText = '';
  String get searchProgressText => _searchProgressText;
  List<String> _searchHistory = [];
  List<String> get searchHistory => _searchHistory;
  StreamSubscription<AggregatedItems>? _searchSub;

  // 个人观影库：收藏、追剧（含更新检测）、隐藏剧
  List<VideoItem> _favorites = [];
  List<VideoItem> get favorites => _favorites;
  Set<String> _favoriteKeys = {};

  List<FollowingEntry> _following = [];
  List<FollowingEntry> get following => _following;
  Map<String, FollowingEntry> _followingMap = {};
  int get followingUpdateCount =>
      _following.where((e) => e.hasUpdate).length;

  List<VideoItem> _hiddenItems = [];
  List<VideoItem> get hiddenItems => _hiddenItems;
  Set<String> _hiddenKeys = {};
  Set<String> get hiddenKeys => _hiddenKeys;

  // 详情缓存（内存）
  final Map<String, VideoDetail> _detailCache = {};

  // 首页刷新节流
  Timer? _dbRefreshDebounce;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    config = ConfigService(prefs);
    _subscriptionUrl = config.loadSubscriptionUrl();
    _childProtectionEnabled = config.loadChildProtection();
    _childPin = config.loadChildPin();
    _aiConfig = config.loadAiCapabilityConfig();
    _searchHistory = config.loadSearchHistory();
    aggregator = SourceAggregator(client: client, concurrency: 8);

    // 三层源加载：内置 sources.json 资产 → 本机外置 V8TV/sources.json → 智能合并
    await _initSources();

    await catalogDb.init();
    await posterCache.init();
    posterCache.addListener(notifyListeners);
    downloads = DownloadService(db: catalogDb);
    await downloads.init();
    downloads.addListener(notifyListeners);

    crawler = CatalogCrawler(
      db: catalogDb,
      client: client,
      getSources: () => _sources,
      onDataUpdated: _onCrawlerUpdated,
    );
    crawler.addListener(notifyListeners);
    await crawler.refreshCount();

    aiTagging = AiTaggingService(
      db: catalogDb,
      getConfig: () => _aiConfig,
      onBatchApplied: () {
        unawaited(_loadHomeFromDb().then((_) => notifyListeners()));
      },
    );
    aiTagging.addListener(notifyListeners);
    await aiTagging.refreshStats();

    await _reloadUserLists();
    await refreshSourceScores(reloadPrefs: false);
    // 立即加载本地已缓存首页（秒开），若为空再走流式首屏
    await loadHome();
    // 启动 2 秒后空闲后台异步采集
    crawler.scheduleIdleStart();
    // 启动 3 秒后静默拉取远程订阅源（非阻塞，失败不影响本地使用）
    if (_subscriptionUrl.isNotEmpty) {
      Future<void>.delayed(const Duration(seconds: 3), () {
        unawaited(syncRemoteSubscription(silent: true));
      });
    }
    notifyListeners();
  }

  Future<void> _initSources() async {
    final bundled = await sourceSync.loadBundledSources();
    try {
      _localSourcesPath = await sourceSync.getLocalFilePath();
    } catch (_) {}

    final fromFile = await sourceSync.readLocalFile();
    if (fromFile != null && fromFile.isNotEmpty) {
      // 合并内置新源（保留本机文件里的用户开关和自建源）
      final merged = mergeSources(current: fromFile, incoming: bundled);
      _sources = merged.sources;
      if (merged.changed) {
        await saveSources(_sources);
      } else {
        await config.saveSources(_sources);
      }
      return;
    }

    // 首次启动还没有本机 sources.json：从旧偏好 + 内置 sources.json 智能合并并落盘
    final legacy = config.hasSavedSources() ? config.loadSources() : <Source>[];
    final merged = mergeSources(current: legacy, incoming: bundled);
    _sources = merged.sources;
    await saveSources(_sources);
  }

  void _onCrawlerUpdated() {
    _dbRefreshDebounce?.cancel();
    _dbRefreshDebounce = Timer(const Duration(milliseconds: 800), () async {
      await _loadHomeFromDb();
      await _reloadFollowing();
      await aiTagging.refreshStats();
      if (_aiConfig.activeProvider != null && _aiConfig.autoTagOnIdle) {
        unawaited(aiTagging.startBatchTagging(onlyIfAutoEnabled: true));
      }
      notifyListeners();
    });
  }

  // ---------- 首页 ----------

  Future<void> loadHome({bool forceRemote = false}) async {
    _homeError = null;
    // 1. 先读本地 SQLite 索引，秒开首屏
    if (!forceRemote && catalogDb.isOpen) {
      await _loadHomeFromDb();
      if (_homeItems.isNotEmpty) {
        _homeLoading = false;
        notifyListeners();
        return;
      }
    }

    // 2. 首次启动本地索引为空时：流式并发拉取，首个健康源返回即渲染
    _homeLoading = true;
    notifyListeners();

    try {
      await for (final agg in aggregator.streamList(
        sources: _sources,
        page: 1,
        hiddenKeys: _hiddenKeys,
      )) {
        if (agg.items.isNotEmpty) {
          await catalogDb.upsertVideos(agg.items);
          await catalogDb.detectFollowingUpdates(agg.items);
          await _loadHomeFromDb();
          _homeSucceeded = agg.succeededSources;
          _homeFailed = agg.failedSources;
          _homeLoading = false;
          notifyListeners();
        }
      }
      if (_homeItems.isEmpty) {
        _homeError = '暂无内容，请检查网络或视频源配置';
      }
    } catch (e) {
      _homeError = e.toString();
    } finally {
      _homeLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadHomeFromDb() async {
    if (!catalogDb.isOpen) return;
    try {
      final results = await Future.wait([
        catalogDb.queryVideos(
          excludeAdult: _childProtectionEnabled,
          limit: 40,
        ),
        catalogDb.queryVideos(
          categoryGroup: 'movie',
          excludeAdult: _childProtectionEnabled,
          limit: 30,
        ),
        catalogDb.queryVideos(
          categoryGroup: 'drama',
          excludeAdult: _childProtectionEnabled,
          limit: 30,
        ),
        catalogDb.queryVideos(
          categoryGroup: 'variety',
          excludeAdult: _childProtectionEnabled,
          limit: 30,
        ),
        catalogDb.queryVideos(
          categoryGroup: 'anime',
          excludeAdult: _childProtectionEnabled,
          limit: 30,
        ),
      ]);
      _homeItems = results[0];
      _homeMovies = results[1];
      _homeDramas = results[2];
      _homeVariety = results[3];
      _homeAnime = results[4];
      // 后台低速预热首屏海报缓存
      if (_homeItems.isNotEmpty) {
        unawaited(
          posterCache.prewarmPosters(
            _homeItems.take(40).map((e) => e.allPosters).toList(),
          ),
        );
      }
    } catch (_) {
      // 本地读取异常不阻断应用启动，后续自动回退远程加载
    }
  }

  // ---------- 分类 ----------

  Future<void> loadCategories() async {
    final enabled = enabledSources;
    if (enabled.isEmpty) return;
    for (final src in enabled.take(3)) {
      try {
        final cats = await client.getCategories(src);
        if (cats.isNotEmpty) {
          _categories = cats;
          notifyListeners();
          return;
        }
      } catch (_) {}
    }
  }

  /// 查询某大类下的本地索引列表（自动过滤隐藏剧与儿童保护成人内容），支持子分类名与分页。
  Future<List<VideoItem>> queryLocalCategory({
    required String categoryGroup,
    String? subTypeKeyword,
    int limit = 60,
    int offset = 0,
  }) async {
    return catalogDb.queryVideos(
      categoryGroup: categoryGroup,
      typeNameKeyword: subTypeKeyword,
      excludeAdult: _childProtectionEnabled,
      limit: limit,
      offset: offset,
    );
  }

  Future<List<String>> localSubTypes(String categoryGroup) {
    return catalogDb.distinctSubTypes(
      categoryGroup,
      excludeAdult: _childProtectionEnabled,
    );
  }

  /// 远程分页拉取并同步入本地索引（兜底或用户手动刷新时使用）。
  Future<AggregatedItems> fetchCategory(int categoryId, {int page = 1}) async {
    final agg = await aggregator.aggregateList(
      sources: _sources,
      page: page,
      categoryId: categoryId,
    );
    if (agg.items.isNotEmpty) {
      await catalogDb.upsertVideos(agg.items);
    }
    final filtered = agg.items.where((v) {
      if (_hiddenKeys.contains(normalizeTitle(v.title))) return false;
      if (_childProtectionEnabled && _isItemAdult(v)) return false;
      return true;
    }).toList();
    return AggregatedItems(
      items: filtered,
      succeededSources: agg.succeededSources,
      failedSources: agg.failedSources,
    );
  }

  bool _isItemAdult(VideoItem v) =>
      v.isAdult ||
      AdultContentClassifier.isAdult(
        title: v.title,
        typeName: v.typeName,
        remarks: v.remarks,
        aiTags: v.aiTags.join(','),
      );

  // ---------- 搜索（本地索引 / 远程流式） ----------

  Future<void> search(
    String keyword, {
    bool useLocalIndex = true,
    SearchFilter filter = const SearchFilter(),
  }) async {
    final kw = keyword.trim();
    if (kw.isEmpty && !filter.hasAny) return;
    await _searchSub?.cancel();
    _searchSub = null;

    _searchError = null;
    _searchProgressText = '';
    if (kw.isNotEmpty) {
      _addToHistory(kw);
    }

    if (useLocalIndex && catalogDb.isOpen) {
      _searchLoading = true;
      _searchStreaming = false;
      _searchTotal = 0;
      _searchHasMore = false;
      _searchLoadingMore = false;
      _lastLocalSearchKw = kw;
      _lastLocalSearchFilter = filter;
      notifyListeners();
      try {
        final sw = Stopwatch()..start();
        final (total, local) = await (
          catalogDb.countSearchLocal(
            kw,
            filter: filter,
            excludeAdult: _childProtectionEnabled,
          ),
          catalogDb.searchLocal(
            kw,
            filter: filter,
            excludeAdult: _childProtectionEnabled,
            limit: _searchPageSize,
            offset: 0,
          ),
        ).wait;
        sw.stop();
        _searchResults = local;
        _searchTotal = total;
        _searchHasMore = local.length < total;
        _searchProgressText = _searchHasMore
            ? '本地索引共命中 $total 条（已展示 ${local.length} / $total · 耗时 ${sw.elapsedMilliseconds}ms）'
            : '本地索引共命中 $total 条（耗时 ${sw.elapsedMilliseconds}ms）';
        if (local.isEmpty) {
          _searchError = kw.isNotEmpty
              ? '本地索引未找到「$kw」，可取消勾选「使用本地索引」或点击下方远程搜索'
              : '当前筛选条件下本地暂无匹配影片，可放宽条件或在设置中继续深采';
        }
      } catch (e) {
        _searchError = e.toString();
      } finally {
        _searchLoading = false;
        notifyListeners();
      }
      return;
    }

    _searchTotal = 0;
    _searchHasMore = false;
    _searchLoadingMore = false;

    // 远程流式检索需要关键词（MacCMS 远程搜索接口必须传 wd）
    if (kw.isEmpty) {
      _searchResults = [];
      _searchError = '远程检索需要输入关键词；不输关键词筛选请勾选「使用本地索引」';
      notifyListeners();
      return;
    }

    // 远程流式并发搜索：最快源先出，不死等慢源，并套用多维过滤条件
    _searchLoading = true;
    _searchStreaming = true;
    _searchResults = [];
    _searchProgressText = '正在流式检索 ${enabledSources.length} 个远程源…';
    notifyListeners();

    final completer = Completer<void>();
    _searchSub = aggregator
        .streamSearch(
          sources: _sources,
          keyword: kw,
          hiddenKeys: _hiddenKeys,
        )
        .listen(
          (agg) {
            var matched = filter.hasAny
                ? agg.items.where(filter.matches).toList()
                : agg.items;
            if (_childProtectionEnabled) {
              matched = matched.where((v) => !_isItemAdult(v)).toList();
            }
            _searchResults = matched;
            _searchLoading = false;
            final done = agg.succeededSources + agg.failedSources;
            _searchProgressText =
                '远程流式检索中（$done/${enabledSources.length} 源 · 匹配 ${matched.length} 条）';
            if (agg.items.isNotEmpty) {
              unawaited(catalogDb.upsertVideos(agg.items));
            }
            notifyListeners();
          },
          onError: (Object e) {
            _searchError = e.toString();
            _searchLoading = false;
            _searchStreaming = false;
            notifyListeners();
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            _searchLoading = false;
            _searchStreaming = false;
            if (_searchResults.isEmpty) {
              _searchError = '未找到与当前条件匹配的内容';
              _searchProgressText = '';
            } else {
              _searchProgressText = '远程检索完成 · 共找到 ${_searchResults.length} 条';
            }
            notifyListeners();
            if (!completer.isCompleted) completer.complete();
          },
        );
    await completer.future;
  }

  Future<void> _addToHistory(String kw) async {
    _searchHistory.remove(kw);
    _searchHistory.insert(0, kw);
    if (_searchHistory.length > 20) {
      _searchHistory = _searchHistory.take(20).toList();
    }
    await config.saveSearchHistory(_searchHistory);
    notifyListeners();
  }

  /// 滚动加载下一页本地索引检索结果（彻底解除 200 条上限）。
  Future<void> loadMoreSearchResults() async {
    if (_searchLoadingMore || !_searchHasMore || !catalogDb.isOpen) return;
    _searchLoadingMore = true;
    notifyListeners();
    try {
      final more = await catalogDb.searchLocal(
        _lastLocalSearchKw,
        filter: _lastLocalSearchFilter,
        excludeAdult: _childProtectionEnabled,
        limit: _searchPageSize,
        offset: _searchResults.length,
      );
      if (more.isEmpty) {
        _searchHasMore = false;
      } else {
        _searchResults = [..._searchResults, ...more];
        _searchHasMore = _searchResults.length < _searchTotal;
      }
      _searchProgressText = _searchHasMore
          ? '本地索引共命中 $_searchTotal 条（已展示 ${_searchResults.length} / $_searchTotal）'
          : '本地索引共命中 $_searchTotal 条（已全部展示）';
    } finally {
      _searchLoadingMore = false;
      notifyListeners();
    }
  }

  void clearSearch() {
    _searchSub?.cancel();
    _searchSub = null;
    _searchResults = [];
    _searchError = null;
    _searchProgressText = '';
    _searchLoading = false;
    _searchStreaming = false;
    notifyListeners();
  }

  // ---------- 收藏 / 追剧 / 隐藏剧 ----------

  Future<void> _reloadUserLists() async {
    _favorites = await catalogDb.getFavorites();
    _favoriteKeys = _favorites.map((v) => normalizeTitle(v.title)).toSet();
    await _reloadFollowing();
    _hiddenItems = await catalogDb.getHiddenItems();
    _hiddenKeys = _hiddenItems.map((v) => normalizeTitle(v.title)).toSet();
  }

  Future<void> _reloadFollowing() async {
    _following = await catalogDb.getFollowing();
    _followingMap = {for (final f in _following) f.normalizedTitle: f};
  }

  bool isFavorite(VideoItem item) =>
      _favoriteKeys.contains(normalizeTitle(item.title));

  bool isFavoriteTitle(String title) =>
      _favoriteKeys.contains(normalizeTitle(title));

  Future<void> toggleFavorite(VideoItem item) async {
    final key = normalizeTitle(item.title);
    if (_favoriteKeys.contains(key)) {
      await catalogDb.removeFavorite(key);
    } else {
      await catalogDb.addFavorite(item);
    }
    await _reloadUserLists();
    notifyListeners();
  }

  bool isFollowing(VideoItem item) =>
      _followingMap.containsKey(normalizeTitle(item.title));

  bool isFollowingTitle(String title) =>
      _followingMap.containsKey(normalizeTitle(title));

  bool hasUpdate(VideoItem item) =>
      _followingMap[normalizeTitle(item.title)]?.hasUpdate ?? false;

  Future<void> toggleFollow(VideoItem item) async {
    final key = normalizeTitle(item.title);
    if (_followingMap.containsKey(key)) {
      await catalogDb.removeFollowing(key);
    } else {
      await catalogDb.addFollowing(item);
    }
    await _reloadFollowing();
    notifyListeners();
  }

  Future<void> markFollowingRead(String title, {String? latestRemarks}) async {
    final key = normalizeTitle(title);
    if (!_followingMap.containsKey(key)) return;
    await catalogDb.markFollowingRead(key, latestRemarks: latestRemarks);
    await _reloadFollowing();
    notifyListeners();
  }

  bool isHidden(VideoItem item) =>
      _hiddenKeys.contains(normalizeTitle(item.title));

  Future<void> hideItem(VideoItem item) async {
    await catalogDb.hideItem(item);
    await _reloadUserLists();
    // 立即从内存当前列表移除
    final key = normalizeTitle(item.title);
    _homeItems.removeWhere((v) => normalizeTitle(v.title) == key);
    _homeMovies.removeWhere((v) => normalizeTitle(v.title) == key);
    _homeDramas.removeWhere((v) => normalizeTitle(v.title) == key);
    _homeVariety.removeWhere((v) => normalizeTitle(v.title) == key);
    _homeAnime.removeWhere((v) => normalizeTitle(v.title) == key);
    _searchResults.removeWhere((v) => normalizeTitle(v.title) == key);
    notifyListeners();
  }

  Future<void> unhideItem(String title) async {
    await catalogDb.unhideItem(normalizeTitle(title));
    await _reloadUserLists();
    await _loadHomeFromDb();
    notifyListeners();
  }

  // ---------- 详情 ----------

  Future<VideoDetail> fetchDetail(Source source, int vodId) async {
    final key = '${source.id}:$vodId';
    final cached = _detailCache[key];
    if (cached != null) return cached;
    final detail = await client.getDetail(source, vodId);
    _detailCache[key] = detail;
    return detail;
  }

  /// 详情页跨源并发聚合：按标准化片名从本地索引找出同片在所有已启用源中的 `(sourceId, vodId)`，
  /// 并发拉取并合并所有源的可播线路（自动过滤官采网页链接，并将 .m3u8/.mp4 直链置顶）。
  Future<VideoDetail> fetchAggregatedDetail(VideoItem item) async {
    final enabledMap = <String, Source>{
      for (final s in enabledSources) s.id: s,
    };
    final refs = <({Source source, int vodId})>[];
    final seenSourceIds = <String>{};

    // 1. 先从本地 SQLite 查出同片在各源的引用（按用户源优先级排序）
    final dbRefs = await catalogDb.findSourceRefsByTitle(item.title);
    final refMap = <String, int>{
      for (final r in dbRefs) r.sourceId: r.vodId,
    };
    if (item.sourceId.isNotEmpty && item.id > 0) {
      refMap.putIfAbsent(item.sourceId, () => item.id);
    }

    for (final s in enabledSources) {
      final vid = refMap[s.id];
      if (vid != null && seenSourceIds.add(s.id)) {
        refs.add((source: s, vodId: vid));
      }
    }
    if (refs.isEmpty && enabledMap.isNotEmpty && item.id > 0) {
      refs.add((source: enabledSources.first, vodId: item.id));
    }
    if (refs.isEmpty) {
      throw StateError('无可用视频源');
    }

    // 最多并发拉取前 6 个高优源，兼顾秒开与多源兜底
    final targets = refs.take(6).toList();
    final fetched = await Future.wait(
      targets.map((t) async {
        try {
          final raw = await fetchDetail(t.source, t.vodId);
          final parsed = parsePlaySources(
            playUrl: raw.playUrl,
            playFrom: raw.playFrom,
            playNote: raw.playNote,
          );
          return (source: t.source, detail: raw, lines: parsed);
        } catch (_) {
          return null;
        }
      }),
    );

    final valid = fetched.whereType<({Source source, VideoDetail detail, List<PlaySource> lines})>().toList();
    if (valid.isEmpty) {
      throw StateError('所有候选源均加载失败，请稍后重试');
    }

    // 选元数据最完整的一条作为详情展示主体（优先有简介、海报、导演/主演者）
    valid.sort((a, b) {
      int score(VideoDetail d, List<PlaySource> lines) =>
          (lines.any((l) => l.hasDirectEpisodes) ? 100 : 0) +
          (d.poster.isNotEmpty ? 20 : 0) +
          (d.blurb.isNotEmpty ? 15 : 0) +
          (d.actor.isNotEmpty ? 10 : 0) +
          (d.director.isNotEmpty ? 10 : 0);
      return score(b.detail, b.lines).compareTo(score(a.detail, a.lines));
    });
    final primary = valid.first.detail;

    // 合并所有源的可播线路（多源时附带源名称前缀，并按首集 URL 去重、直链置顶、保留 sourceId 供播放遥测归因）
    final multiSource = valid.where((v) => v.lines.isNotEmpty).length > 1;
    final seenFirstUrls = <String>{};
    final mergedLines = <PlaySource>[];
    for (final v in valid) {
      for (final line in v.lines) {
        final firstUrl = line.episodes.isNotEmpty ? line.episodes.first.url : '';
        if (firstUrl.isNotEmpty && !seenFirstUrls.add(firstUrl)) continue;
        final displayName = multiSource
            ? '${v.source.name} · ${line.name}'
            : line.name;
        mergedLines.add(
          PlaySource(
            name: displayName,
            episodes: line.episodes,
            sourceId: v.source.id,
          ),
        );
      }
    }

    final directLines = mergedLines.where((l) => l.hasDirectEpisodes).toList();
    final otherLines = mergedLines.where((l) => !l.hasDirectEpisodes).toList();
    return primary.copyWith(playSources: [...directLines, ...otherLines]);
  }

  // ---------- 视频源多维评分、测速与低分治理 ----------

  /// 刷新全量视频源评分（会先 reload 偏好设置，实时同步独立播放窗口记录的观影速度遥测）。
  Future<void> refreshSourceScores({bool reloadPrefs = true}) async {
    if (reloadPrefs) {
      try {
        await config.reload();
      } catch (_) {}
    }
    final manualMap = config.loadSourceManualRatings();
    final telemetryMap = config.loadSourceTelemetry();
    final videoStats = catalogDb.isOpen
        ? await catalogDb.getPerSourceVideoStats()
        : const <String, ({int videoCount, int hdCount})>{};
    final syncStates = catalogDb.isOpen
        ? await catalogDb.getAllSyncStates()
        : const <String, SourceSyncState>{};

    final next = <String, SourceScore>{};
    for (final s in _sources) {
      final vs = videoStats[s.id];
      final ss = syncStates[s.id];
      next[s.id] = computeSourceScore(
        sourceId: s.id,
        manual: manualMap[s.id] ?? const SourceManualRating(),
        telemetry: telemetryMap[s.id] ?? const SourcePlaybackTelemetry(),
        stats: SourceVideoStats(
          videoCount: vs?.videoCount ?? 0,
          hdCount: vs?.hdCount ?? 0,
          totalPages: ss?.totalPages ?? 0,
          avgLatencyMs: ss?.avgLatencyMs ?? 0,
          failCount: ss?.failCount ?? 0,
        ),
      );
    }
    _sourceScores = next;
    notifyListeners();
  }

  /// 设置或清除某视频源的人工星级（0–5）与置顶状态（优先级最高）。
  Future<void> setSourceManualRating(
    String sourceId, {
    int? stars,
    bool? pinned,
  }) async {
    final map = config.loadSourceManualRatings();
    final prev = map[sourceId] ?? const SourceManualRating();
    final updated = prev.copyWith(stars: stars, pinned: pinned);
    if (!updated.isManual) {
      map.remove(sourceId);
    } else {
      map[sourceId] = updated;
    }
    await config.saveSourceManualRatings(map);
    await refreshSourceScores(reloadPrefs: false);
  }

  /// 批量禁用低分源（自动跳过人工评过分/置顶的源），返回本次禁用数量。
  Future<int> disableLowScoreSources({
    required double threshold,
    bool onlyFailing = false,
  }) async {
    await refreshSourceScores();
    final targets = findLowScoreSources(
      sources: _sources,
      scores: _sourceScores,
      threshold: threshold,
      onlyFailing: onlyFailing,
    );
    if (targets.isEmpty) return 0;
    final targetIds = targets.map((s) => s.id).toSet();
    final next = _sources
        .map((s) => targetIds.contains(s.id) ? s.copyWith(enabled: false) : s)
        .toList();
    await saveSources(next);
    await catalogDb.deleteVideosBySourceIds(targetIds);
    await crawler.refreshCount();
    await _loadHomeFromDb();
    await refreshSourceScores(reloadPrefs: false);
    return targetIds.length;
  }

  /// 按当前综合评分（人工置顶/高分优先）同步重写视频源优先级，让播放选线与去重直接受益。
  Future<void> applyScoresToPriority() async {
    await refreshSourceScores();
    final sorted = List<Source>.from(_sources)
      ..sort(
        (a, b) => compareSourcesByMode(
          a,
          b,
          _sourceScores,
          SourceSortMode.composite,
        ),
      );
    final reindexed = [
      for (var i = 0; i < sorted.length; i++) sorted[i].copyWith(priority: i),
    ];
    await saveSources(reindexed);
    await refreshSourceScores(reloadPrefs: false);
  }

  /// 并发探测全部视频源接口速度与可用性，实时更新本地 `source_sync_state` 与综合评分。
  Future<void> benchmarkAllSources() async {
    if (_benchmarkingSources || _sources.isEmpty) return;
    _benchmarkingSources = true;
    final total = _sources.length;
    var done = 0;
    _benchmarkProgressText = '测速中 0 / $total…';
    notifyListeners();

    try {
      final existingStates = catalogDb.isOpen
          ? await catalogDb.getAllSyncStates()
          : const <String, SourceSyncState>{};
      final queue = List<Source>.from(_sources);

      Future<void> worker() async {
        while (queue.isNotEmpty) {
          final s = queue.removeAt(0);
          final prev = existingStates[s.id];
          final sw = Stopwatch()..start();
          try {
            final res = await client.getList(s, page: 1);
            sw.stop();
            final apiMs = sw.elapsedMilliseconds;
            var streamOk = true;
            var streamMs = 0;
            if (!res.hasError &&
                res.hasPlayableUrls &&
                res.samplePlayUrl.isNotEmpty) {
              final probe = await client.probeStreamUrl(res.samplePlayUrl);
              streamOk = probe.ok;
              streamMs = probe.latencyMs;
            }
            if (res.hasError ||
                (res.items.isNotEmpty && !res.hasPlayableUrls) ||
                !streamOk) {
              if (catalogDb.isOpen) {
                await catalogDb.upsertSyncState(
                  SourceSyncState(
                    sourceId: s.id,
                    lastPage: prev?.lastPage ?? 0,
                    totalPages: prev?.totalPages ?? 0,
                    lastSyncAt: DateTime.now().millisecondsSinceEpoch,
                    avgLatencyMs: prev?.avgLatencyMs ?? 0,
                    failCount: (prev?.failCount ?? 0) + 3,
                  ),
                );
              }
            } else {
              final latency = streamMs > 0 ? ((apiMs + streamMs) ~/ 2) : apiMs;
              final nextAvg = (prev != null && prev.avgLatencyMs > 0)
                  ? ((prev.avgLatencyMs + latency) ~/ 2)
                  : latency;
              if (catalogDb.isOpen) {
                await catalogDb.upsertSyncState(
                  SourceSyncState(
                    sourceId: s.id,
                    lastPage: prev?.lastPage ?? 1,
                    totalPages: res.pageCount > 0
                        ? res.pageCount
                        : (prev?.totalPages ?? 0),
                    lastSyncAt: DateTime.now().millisecondsSinceEpoch,
                    avgLatencyMs: nextAvg,
                    failCount: 0,
                  ),
                );
              }
            }
          } catch (_) {
            sw.stop();
            if (catalogDb.isOpen) {
              await catalogDb.upsertSyncState(
                SourceSyncState(
                  sourceId: s.id,
                  lastPage: prev?.lastPage ?? 0,
                  totalPages: prev?.totalPages ?? 0,
                  lastSyncAt: DateTime.now().millisecondsSinceEpoch,
                  avgLatencyMs: prev?.avgLatencyMs ?? 0,
                  failCount: (prev?.failCount ?? 0) + 1,
                ),
              );
            }
          }
          done++;
          _benchmarkProgressText = '测速中 $done / $total…';
          if (done % 4 == 0 || done == total) {
            await refreshSourceScores(reloadPrefs: false);
          }
        }
      }

      await Future.wait(List.generate(8, (_) => worker()));
      await refreshSourceScores(reloadPrefs: false);
    } finally {
      _benchmarkingSources = false;
      _benchmarkProgressText = '';
      notifyListeners();
    }
  }

  // ---------- 儿童保护与 AI 打标 ----------

  Future<void> setChildProtection(bool enabled) async {
    _childProtectionEnabled = enabled;
    await config.saveChildProtection(enabled);
    if (enabled) {
      _searchResults.removeWhere(_isItemAdult);
    }
    await _loadHomeFromDb();
    notifyListeners();
  }

  Future<void> setChildPin(String pin) async {
    _childPin = pin.trim();
    await config.saveChildPin(_childPin);
    notifyListeners();
  }

  /// 人工编辑单部影片的标签与成人状态（跨源同步并锁定不被覆盖），实时联动儿童保护过滤。
  Future<void> updateManualVideoTags({
    required String title,
    required List<String> tags,
    required bool isAdult,
  }) async {
    await catalogDb.updateManualVideoTags(
      title: title,
      tags: tags,
      isAdult: isAdult,
    );
    await aiTagging.refreshStats();
    final norm = normalizeTitle(title);
    if (isAdult && _childProtectionEnabled) {
      _searchResults.removeWhere((v) => normalizeTitle(v.title) == norm);
    } else {
      final cleaned = normalizeManualTagList(tags);
      _searchResults = _searchResults
          .map(
            (v) => normalizeTitle(v.title) == norm
                ? VideoItem(
                    id: v.id,
                    title: v.title,
                    typeId: v.typeId,
                    typeName: v.typeName,
                    poster: v.poster,
                    fallbackPosters: v.fallbackPosters,
                    slidePoster: v.slidePoster,
                    remarks: v.remarks,
                    year: v.year,
                    area: v.area,
                    rating: v.rating,
                    sourceId: v.sourceId,
                    vodTime: v.vodTime,
                    actor: v.actor,
                    director: v.director,
                    lang: v.lang,
                    isAdult: isAdult,
                    aiTags: cleaned,
                  )
                : v,
          )
          .toList();
    }
    await _loadHomeFromDb();
    notifyListeners();
  }

  Future<void> saveAiCapabilityConfig(AiCapabilityConfig cfg) async {
    _aiConfig = cfg;
    await config.saveAiCapabilityConfig(cfg);
    notifyListeners();
  }

  Future<void> upsertAiProvider(AiProvider provider, {bool activate = false}) async {
    final list = List<AiProvider>.from(_aiConfig.providers);
    final idx = list.indexWhere((p) => p.id == provider.id);
    if (idx >= 0) {
      list[idx] = provider;
    } else {
      list.add(provider);
    }
    final nextActive = activate || _aiConfig.activeProviderId == null
        ? provider.id
        : _aiConfig.activeProviderId;
    await saveAiCapabilityConfig(
      _aiConfig.copyWith(providers: list, activeProviderId: nextActive),
    );
  }

  Future<void> removeAiProvider(String id) async {
    final list = _aiConfig.providers.where((p) => p.id != id).toList();
    final removedActive = _aiConfig.activeProviderId == id;
    await saveAiCapabilityConfig(
      _aiConfig.copyWith(
        providers: list,
        activeProviderId: removedActive
            ? (list.isNotEmpty ? list.first.id : null)
            : _aiConfig.activeProviderId,
        clearActive: removedActive && list.isEmpty,
      ),
    );
  }

  Future<void> setActiveAiProvider(String? id) async {
    await saveAiCapabilityConfig(
      _aiConfig.copyWith(
        activeProviderId: id,
        clearActive: id == null,
      ),
    );
  }

  Future<void> setAiAutoTagOnIdle(bool enabled) async {
    await saveAiCapabilityConfig(_aiConfig.copyWith(autoTagOnIdle: enabled));
  }

  // ---------- 源管理与外置热更新 ----------

  Future<void> saveSources(List<Source> sources) async {
    _sources = sources;
    await config.saveSources(sources);
    try {
      await sourceSync.writeLocalFile(sources);
    } catch (_) {
      // 测试环境无 path_provider 时静默忽略
    }
    notifyListeners();
  }

  Future<void> updateSubscriptionUrl(String url) async {
    _subscriptionUrl = url.trim();
    await config.saveSubscriptionUrl(_subscriptionUrl);
    notifyListeners();
  }

  /// 重新加载本机外置 `V8TV/sources.json`（助理 Bot 直写后点此即可免编译生效）。
  Future<(bool, String)> reloadLocalSourcesFile() async {
    final fromFile = await sourceSync.readLocalFile();
    if (fromFile == null || fromFile.isEmpty) {
      return (false, '读取本机 sources.json 失败或文件为空，已保留当前配置');
    }
    _sources = fromFile;
    await config.saveSources(_sources);
    notifyListeners();
    return (true, '已重新加载本机配置（共 ${_sources.length} 个源，启用 ${enabledSources.length} 个）');
  }

  /// 从远程订阅 URL 拉取最新源并执行智能合并（保留用户禁用开关与私有源）。
  Future<(bool, String)> syncRemoteSubscription({bool silent = false}) async {
    if (_subscriptionUrl.isEmpty) {
      return (false, '未配置远程订阅 URL');
    }
    if (_syncingSources) return (false, '正在同步中…');
    _syncingSources = true;
    if (!silent) notifyListeners();
    try {
      final incoming = await sourceSync.fetchRemoteSources(_subscriptionUrl);
      if (incoming.isEmpty) {
        return (false, '远程订阅清单为空');
      }
      final merged = mergeSources(current: _sources, incoming: incoming);
      if (merged.changed) {
        await saveSources(merged.sources);
        if (!crawler.running && !crawler.paused) {
          unawaited(crawler.startSync());
        }
        return (
          true,
          '同步成功：新增 ${merged.addedCount} 个源，更新 ${merged.updatedCount} 个源（共 ${_sources.length} 个）',
        );
      }
      return (true, '已是最新（共 ${_sources.length} 个源，无新增或变更）');
    } catch (e) {
      return (false, '同步失败：$e');
    } finally {
      _syncingSources = false;
      notifyListeners();
    }
  }

  Future<void> toggleSource(String id) async {
    final idx = _sources.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final nextEnabled = !_sources[idx].enabled;
    _sources[idx] = _sources[idx].copyWith(enabled: nextEnabled);
    await saveSources(_sources);
    if (!nextEnabled) {
      await catalogDb.deleteVideosBySourceIds([id]);
      await crawler.refreshCount();
      await _loadHomeFromDb();
      notifyListeners();
    }
  }

  Future<void> addSource(Source source) async {
    _sources.add(source);
    await saveSources(_sources);
  }

  Future<void> removeSource(String id) async {
    _sources.removeWhere((s) => s.id == id);
    await saveSources(_sources);
    await catalogDb.deleteVideosBySourceIds([id]);
    await crawler.refreshCount();
    await _loadHomeFromDb();
    notifyListeners();
  }

  Future<void> moveSource(String id, int delta) async {
    final idx = _sources.indexWhere((s) => s.id == id);
    final target = idx + delta;
    if (idx < 0 || target < 0 || target >= _sources.length) return;
    final tmp = _sources[idx];
    _sources[idx] = _sources[target];
    _sources[target] = tmp;
    await saveSources(_sources);
  }

  /// 测试源有效性（含列表接口 + 真实 `.m3u8` 视频流抽样探活），返回 (是否成功, 描述)。
  Future<(bool, String)> testSource(Source source) async {
    try {
      final sw = Stopwatch()..start();
      final result = await client.getList(source, page: 1);
      sw.stop();
      if (result.error != null) {
        return (false, result.error!.friendly);
      }
      if (result.items.isNotEmpty && !result.hasPlayableUrls) {
        return (false, '不可播（仅含私有加密串或官采网页）');
      }
      if (result.samplePlayUrl.isNotEmpty) {
        final probe = await client.probeStreamUrl(result.samplePlayUrl);
        if (!probe.ok) {
          return (false, '列表通但视频流已失效（${probe.reason}）');
        }
        return (
          true,
          '可用 · 接口 ${sw.elapsedMilliseconds}ms · 视频流 ${probe.latencyMs}ms · ${result.total} 条',
        );
      }
      return (true, '可用 · ${sw.elapsedMilliseconds}ms · ${result.total} 条');
    } catch (e) {
      return (false, e.toString());
    }
  }

  @override
  void dispose() {
    _dbRefreshDebounce?.cancel();
    _searchSub?.cancel();
    crawler.dispose();
    downloads.dispose();
    aiTagging.dispose();
    posterCache.removeListener(notifyListeners);
    super.dispose();
  }
}
