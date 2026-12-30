import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/default_sources.dart';
import '../models/models.dart';

/// 源配置持久化：默认源清单 + 用户修改。
class ConfigService {
  static const _key = 'tvbox.sources.v1';
  static const _searchHistoryKey = 'tvbox.searchHistory.v1';
  static const _recentPlayKey = 'tvbox.recentPlay.v1';

  final SharedPreferences _prefs;

  ConfigService(this._prefs);

  /// 读取源配置。无用户配置时返回内置默认。
  List<Source> loadSources() {
    final raw = _prefs.getString(_key);
    if (raw == null) {
      return DefaultSources.all;
    }
    try {
      final list = jsonDecode(raw) as List;
      final sources = list
          .whereType<Map<String, dynamic>>()
          .map(Source.fromJson)
          .toList();
      return sources.isNotEmpty ? sources : DefaultSources.all;
    } catch (_) {
      return DefaultSources.all;
    }
  }

  Future<void> saveSources(List<Source> sources) async {
    await _prefs.setString(
      _key,
      jsonEncode(sources.map((s) => s.toJson()).toList()),
    );
  }

  /// 搜索历史（最近在前，最多 20 条）。
  List<String> loadSearchHistory() {
    return _prefs.getStringList(_searchHistoryKey) ?? const [];
  }

  Future<void> saveSearchHistory(List<String> history) async {
    await _prefs.setStringList(_searchHistoryKey, history.take(20).toList());
  }

  /// 最近播放记录（用于详情页「继续播放」提示）。
  Map<String, double> loadProgress() {
    final raw = _prefs.getString(_recentPlayKey);
    if (raw == null) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return m.map((k, v) => MapEntry(k, (v as num).toDouble()));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveProgress(Map<String, double> progress) async {
    await _prefs.setString(_recentPlayKey, jsonEncode(progress));
  }
}
