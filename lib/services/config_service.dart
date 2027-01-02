import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/default_sources.dart';
import '../models/models.dart';
import 'ai_tagging_service.dart';
import 'source_rating_service.dart';
import 'source_sync_service.dart';

/// 源配置持久化：默认源清单 + 用户修改 + 远程订阅地址 + 儿童保护 + AI 打标配置 + 视频源评分与播放遥测。
class ConfigService {
  static const _key = 'tvbox.sources.v1';
  static const _searchHistoryKey = 'tvbox.searchHistory.v1';
  static const _recentPlayKey = 'tvbox.recentPlay.v1';
  static const _subscriptionUrlKey = 'v8tv.subscriptionUrl.v1';
  static const _childProtectionKey = 'v8tv.childProtection.v1';
  static const _childPinKey = 'v8tv.childPin.v1';
  static const _legacyAiTaggingKey = 'v8tv.aiTaggingConfig.v1';
  static const _aiCapabilityKey = 'v8tv.aiCapabilityConfig.v1';
  static const _sourceManualRatingsKey = 'v8tv.sourceManualRatings.v1';
  static const _sourceTelemetryKey = 'v8tv.sourcePlaybackTelemetry.v1';

  final SharedPreferences _prefs;

  ConfigService(this._prefs);

  /// 从磁盘重新加载偏好设置（用于主窗口读取独立播放窗口写入的最新观影遥测）。
  Future<void> reload() => _prefs.reload();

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

  /// 通用 AI 能力配置（多源列表 + 单选启用），自动无损迁移旧版单源配置。
  AiCapabilityConfig loadAiCapabilityConfig() {
    final raw = _prefs.getString(_aiCapabilityKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        return AiCapabilityConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    // 兼容迁移旧版单源配置（保留用户已填写的 URL / Key / Model）
    final legacyRaw = _prefs.getString(_legacyAiTaggingKey);
    if (legacyRaw != null && legacyRaw.isNotEmpty) {
      try {
        final m = jsonDecode(legacyRaw) as Map<String, dynamic>;
        final url = (m['baseUrl'] as String? ?? '').trim();
        final model = (m['model'] as String? ?? '').trim();
        final key = (m['apiKey'] as String? ?? '').trim();
        final autoIdle = m['autoTagOnIdle'] as bool? ?? false;
        if (url.isNotEmpty) {
          final host = Uri.tryParse(url)?.host ?? '自定义 AI';
          final migrated = AiProvider(
            id: 'migrated_1',
            name: host.isNotEmpty ? host : '自定义 AI',
            baseUrl: url,
            apiKey: key,
            model: model,
            cachedModels: model.isNotEmpty ? [model] : const [],
          );
          return AiCapabilityConfig(
            providers: [migrated],
            activeProviderId: migrated.id,
            autoTagOnIdle: autoIdle,
          );
        }
      } catch (_) {}
    }
    return const AiCapabilityConfig();
  }

  Future<void> saveAiCapabilityConfig(AiCapabilityConfig cfg) async {
    await _prefs.setString(_aiCapabilityKey, jsonEncode(cfg.toJson()));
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

  /// 视频源人工评分与置顶标记。
  Map<String, SourceManualRating> loadSourceManualRatings() {
    final raw = _prefs.getString(_sourceManualRatingsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return m.map(
        (k, v) => MapEntry(
          k,
          SourceManualRating.fromJson(v as Map<String, dynamic>),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveSourceManualRatings(
    Map<String, SourceManualRating> ratings,
  ) async {
    final encoded = ratings.map((k, v) => MapEntry(k, v.toJson()));
    await _prefs.setString(_sourceManualRatingsKey, jsonEncode(encoded));
  }

  /// 日常观影自动采集的各源播放速度与稳定性遥测。
  Map<String, SourcePlaybackTelemetry> loadSourceTelemetry() {
    final raw = _prefs.getString(_sourceTelemetryKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return m.map(
        (k, v) => MapEntry(
          k,
          SourcePlaybackTelemetry.fromJson(v as Map<String, dynamic>),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveSourceTelemetry(
    Map<String, SourcePlaybackTelemetry> telemetry,
  ) async {
    final encoded = telemetry.map((k, v) => MapEntry(k, v.toJson()));
    await _prefs.setString(_sourceTelemetryKey, jsonEncode(encoded));
  }

  /// 记录单次观影遥测（可安全从独立播放窗口调用）。
  Future<void> updateSourceTelemetry(
    String sourceId,
    SourcePlaybackTelemetry Function(SourcePlaybackTelemetry prev) updater,
  ) async {
    final sid = sourceId.trim();
    if (sid.isEmpty) return;
    await _prefs.reload();
    final map = loadSourceTelemetry();
    final prev = map[sid] ?? const SourcePlaybackTelemetry();
    map[sid] = updater(prev);
    await saveSourceTelemetry(map);
  }
}
