import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/default_sources.dart';
import '../models/models.dart';
import 'ai_tagging_service.dart';
import 'source_sync_service.dart';

/// 源配置持久化：默认源清单 + 用户修改 + 远程订阅地址 + 儿童保护 + AI 打标配置。
class ConfigService {
  static const _key = 'tvbox.sources.v1';
  static const _searchHistoryKey = 'tvbox.searchHistory.v1';
  static const _recentPlayKey = 'tvbox.recentPlay.v1';
  static const _subscriptionUrlKey = 'v8tv.subscriptionUrl.v1';
  static const _childProtectionKey = 'v8tv.childProtection.v1';
  static const _childPinKey = 'v8tv.childPin.v1';
  static const _aiTaggingKey = 'v8tv.aiTaggingConfig.v1';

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

  /// 是否已有历史用户源配置（用于首次迁移至外置 sources.json）。
  bool hasSavedSources() => _prefs.containsKey(_key);

  /// 远程订阅源 URL（未设置时默认指向仓库规范 `refs/heads/main/sources.json`；显式设为空字符串表示关闭）。
  String loadSubscriptionUrl() {
    if (!_prefs.containsKey(_subscriptionUrlKey)) {
      return SourceSyncService.defaultSubscriptionUrl;
    }
    final saved = _prefs.getString(_subscriptionUrlKey) ?? '';
    if (saved == SourceSyncService.legacyDefaultSubscriptionUrl) {
      return SourceSyncService.defaultSubscriptionUrl;
    }
    return saved;
  }

  Future<void> saveSubscriptionUrl(String url) async {
    await _prefs.setString(_subscriptionUrlKey, url.trim());
  }

  /// 儿童保护开关（默认开启 true）。
  bool loadChildProtection() {
    return _prefs.getBool(_childProtectionKey) ?? true;
  }

  Future<void> saveChildProtection(bool enabled) async {
    await _prefs.setBool(_childProtectionKey, enabled);
  }

  /// 可选 4 位儿童保护 PIN 码（空字符串表示未设置密码）。
  String loadChildPin() {
    return _prefs.getString(_childPinKey) ?? '';
  }

  Future<void> saveChildPin(String pin) async {
    await _prefs.setString(_childPinKey, pin.trim());
  }

  /// AI 给视频打标签配置。
  AiTaggingConfig loadAiTaggingConfig() {
    final raw = _prefs.getString(_aiTaggingKey);
    if (raw == null || raw.isEmpty) return const AiTaggingConfig();
    try {
      return AiTaggingConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AiTaggingConfig();
    }
  }

  Future<void> saveAiTaggingConfig(AiTaggingConfig cfg) async {
    await _prefs.setString(_aiTaggingKey, jsonEncode(cfg.toJson()));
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
