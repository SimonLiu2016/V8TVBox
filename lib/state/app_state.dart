import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/maccms_client.dart';
import '../models/models.dart';
import '../services/config_service.dart';
import '../services/source_aggregator.dart';

/// 全局应用状态：源配置、聚合结果、加载/错误。
class AppState extends ChangeNotifier {
  late ConfigService config;
  late SourceAggregator aggregator;
  final MaccmsClient client = MaccmsClient();

  List<Source> _sources = [];
  List<Source> get sources => _sources;
  List<Source> get enabledSources => _sources.where((s) => s.enabled).toList();

  // 首页状态
  List<VideoItem> _homeItems = [];
  List<VideoItem> get homeItems => _homeItems;
  bool _homeLoading = false;
  bool get homeLoading => _homeLoading;
  String? _homeError;
  String? get homeError => _homeError;
  int _homeSucceeded = 0;
  int _homeFailed = 0;
  int get homeSucceeded => _homeSucceeded;
  int get homeFailed => _homeFailed;

  // 分类状态
  int? _currentCategoryId;
  int? get currentCategoryId => _currentCategoryId;

  List<Category> _categories = [];
  List<Category> get categories => _categories;
  List<Category> get topCategories =>
      _categories.where((c) => c.isTop).toList();
  List<Category> childrenOf(int parentId) =>
      _categories.where((c) => c.parentId == parentId).toList();

  // 搜索状态
  List<VideoItem> _searchResults = [];
  List<VideoItem> get searchResults => _searchResults;
  bool _searchLoading = false;
  bool get searchLoading => _searchLoading;
  String? _searchError;
  String? get searchError => _searchError;
  List<String> _searchHistory = [];
  List<String> get searchHistory => _searchHistory;

  // 详情缓存（内存）
  final Map<String, VideoDetail> _detailCache = {};

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    config = ConfigService(prefs);
    _sources = config.loadSources();
    _searchHistory = config.loadSearchHistory();
    aggregator = SourceAggregator(client: client);
    notifyListeners();
  }

  // ---------- 首页 ----------

  Future<void> loadHome() async {
    _homeLoading = true;
    _homeError = null;
    notifyListeners();
    try {
      final agg = await aggregator.aggregateList(sources: _sources, page: 1);
      _homeItems = agg.items;
      _homeSucceeded = agg.succeededSources;
      _homeFailed = agg.failedSources;
      if (agg.items.isEmpty) {
        _homeError = '暂无内容';
      }
    } catch (e) {
      _homeError = e.toString();
    } finally {
      _homeLoading = false;
      notifyListeners();
    }
  }

  // ---------- 分类 ----------

  Future<void> loadCategories() async {
    // 用第一个可用源获取分类
    final enabled = enabledSources;
    if (enabled.isEmpty) return;
    for (final src in enabled.take(2)) {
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

  Future<AggregatedItems> fetchCategory(int categoryId, {int page = 1}) async {
    _currentCategoryId = categoryId;
    return aggregator.aggregateList(
      sources: _sources,
      page: page,
      categoryId: categoryId,
    );
  }

  // ---------- 搜索 ----------

  Future<void> search(String keyword) async {
    if (keyword.trim().isEmpty) return;
    _searchLoading = true;
    _searchError = null;
    _searchResults = [];
    notifyListeners();
    _addToHistory(keyword);
    try {
      final agg = await aggregator.aggregateSearch(
        sources: _sources,
        keyword: keyword.trim(),
      );
      _searchResults = agg.items;
      if (agg.items.isEmpty) {
        _searchError = '未找到相关内容';
      }
    } catch (e) {
      _searchError = e.toString();
    } finally {
      _searchLoading = false;
      notifyListeners();
    }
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

  void clearSearch() {
    _searchResults = [];
    _searchError = null;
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

  // ---------- 源管理 ----------

  Future<void> saveSources(List<Source> sources) async {
    _sources = sources;
    await config.saveSources(sources);
    notifyListeners();
  }

  Future<void> toggleSource(String id) async {
    final idx = _sources.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    _sources[idx] = _sources[idx].copyWith(enabled: !_sources[idx].enabled);
    await saveSources(_sources);
  }

  Future<void> addSource(Source source) async {
    _sources.add(source);
    await saveSources(_sources);
  }

  Future<void> removeSource(String id) async {
    _sources.removeWhere((s) => s.id == id);
    await saveSources(_sources);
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

  /// 测试源有效性，返回 (是否成功, 描述)。
  Future<(bool, String)> testSource(Source source) async {
    try {
      final sw = Stopwatch()..start();
      final result = await client.getList(source, page: 1);
      sw.stop();
      if (result.error != null) {
        return (false, result.error!.friendly);
      }
      return (true, '可用 · ${sw.elapsedMilliseconds}ms · ${result.total} 条');
    } catch (e) {
      return (false, e.toString());
    }
  }
}
