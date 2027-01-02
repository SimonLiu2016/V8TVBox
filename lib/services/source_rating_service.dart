import 'dart:math' as math;

import '../models/models.dart';

/// 人工指定评分（最高优先级：置顶与 1–5 星评级）。
class SourceManualRating {
  /// 0 表示未人工打分；1–5 表示人工星级（对应 20/40/60/80/100 分）。
  final int stars;

  /// 是否人工置顶（置顶源永远排在最前）。
  final bool pinned;

  const SourceManualRating({this.stars = 0, this.pinned = false});

  bool get isManual => pinned || stars > 0;

  SourceManualRating copyWith({int? stars, bool? pinned}) => SourceManualRating(
    stars: (stars ?? this.stars).clamp(0, 5),
    pinned: pinned ?? this.pinned,
  );

  Map<String, dynamic> toJson() => {'stars': stars, 'pinned': pinned};

  factory SourceManualRating.fromJson(Map<String, dynamic> json) =>
      SourceManualRating(
        stars: ((json['stars'] as num?) ?? 0).toInt().clamp(0, 5),
        pinned: json['pinned'] as bool? ?? false,
      );
}

/// 日常观影自动采集的真实播放速度与稳定性遥测数据。
class SourcePlaybackTelemetry {
  /// 真实首帧起播耗时均值（毫秒，EMA 平滑；0 表示暂无观影记录）。
  final int avgFirstFrameMs;
  final int playSuccessCount;
  final int playFailCount;
  final int bufferEvents;
  final int lastPlayedAt;

  const SourcePlaybackTelemetry({
    this.avgFirstFrameMs = 0,
    this.playSuccessCount = 0,
    this.playFailCount = 0,
    this.bufferEvents = 0,
    this.lastPlayedAt = 0,
  });

  int get totalAttempts => playSuccessCount + playFailCount;

  bool get hasData => totalAttempts > 0;

  double get successRate =>
      totalAttempts == 0 ? 1.0 : playSuccessCount / totalAttempts;

  SourcePlaybackTelemetry recordSuccess(int firstFrameMs) {
    final clamped = firstFrameMs.clamp(50, 30000);
    final nextAvg = avgFirstFrameMs <= 0
        ? clamped
        : ((avgFirstFrameMs * 0.65) + (clamped * 0.35)).round();
    return SourcePlaybackTelemetry(
      avgFirstFrameMs: nextAvg,
      playSuccessCount: playSuccessCount + 1,
      playFailCount: playFailCount,
      bufferEvents: bufferEvents,
      lastPlayedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  SourcePlaybackTelemetry recordFailure() => SourcePlaybackTelemetry(
    avgFirstFrameMs: avgFirstFrameMs,
    playSuccessCount: playSuccessCount,
    playFailCount: playFailCount + 1,
    bufferEvents: bufferEvents,
    lastPlayedAt: DateTime.now().millisecondsSinceEpoch,
  );

  SourcePlaybackTelemetry recordBuffer() => SourcePlaybackTelemetry(
    avgFirstFrameMs: avgFirstFrameMs,
    playSuccessCount: playSuccessCount,
    playFailCount: playFailCount,
    bufferEvents: bufferEvents + 1,
    lastPlayedAt: DateTime.now().millisecondsSinceEpoch,
  );

  Map<String, dynamic> toJson() => {
    'avgFirstFrameMs': avgFirstFrameMs,
    'playSuccessCount': playSuccessCount,
    'playFailCount': playFailCount,
    'bufferEvents': bufferEvents,
    'lastPlayedAt': lastPlayedAt,
  };

  factory SourcePlaybackTelemetry.fromJson(Map<String, dynamic> json) =>
      SourcePlaybackTelemetry(
        avgFirstFrameMs: ((json['avgFirstFrameMs'] as num?) ?? 0).toInt(),
        playSuccessCount: ((json['playSuccessCount'] as num?) ?? 0).toInt(),
        playFailCount: ((json['playFailCount'] as num?) ?? 0).toInt(),
        bufferEvents: ((json['bufferEvents'] as num?) ?? 0).toInt(),
        lastPlayedAt: ((json['lastPlayedAt'] as num?) ?? 0).toInt(),
      );
}

/// 来自本地索引与同步状态的单源客观统计。
class SourceVideoStats {
  final int videoCount;
  final int hdCount;
  final int totalPages;
  final int avgLatencyMs;
  final int failCount;

  const SourceVideoStats({
    this.videoCount = 0,
    this.hdCount = 0,
    this.totalPages = 0,
    this.avgLatencyMs = 0,
    this.failCount = 0,
  });

  double get hdRatio => videoCount <= 0 ? 0.0 : hdCount / videoCount;
}

/// 单个视频源的完整多维评分快照（0–100 分）。
class SourceScore {
  final String sourceId;
  final SourceManualRating manual;
  final SourcePlaybackTelemetry telemetry;
  final SourceVideoStats stats;
  final double speedScore;
  final double qualityScore;
  final double volumeScore;
  final double stabilityScore;
  final double autoScore;
  final double effectiveScore;

  const SourceScore({
    required this.sourceId,
    required this.manual,
    required this.telemetry,
    required this.stats,
    required this.speedScore,
    required this.qualityScore,
    required this.volumeScore,
    required this.stabilityScore,
    required this.autoScore,
    required this.effectiveScore,
  });

  /// 人工评过分或置顶的源，在「禁用低分源」时自动受保护。
  bool get isProtectedFromAutoDisable => manual.isManual;

  /// 是否已失效（连续采集失败 >= 3 且无近期成功播放，或全部播放失败）。
  bool get isFailing =>
      stats.failCount >= 3 ||
      (telemetry.totalAttempts >= 2 && telemetry.playSuccessCount == 0);
}

/// 视频源排序维度。
enum SourceSortMode {
  composite('综合评分'),
  manualFirst('人工优先'),
  playbackSpeed('播放速度'),
  apiSpeed('接口速度'),
  volume('视频数量'),
  quality('清晰度'),
  priority('原始顺序');

  final String label;
  const SourceSortMode(this.label);
}

double _latencyToScore(int ms, {bool isPlayback = false}) {
  if (ms <= 0) return 55.0; // 暂无测速数据时给中性分，避免冷启动误杀
  if (isPlayback) {
    // 真实视频起播首帧：<= 1200ms 满分，2500ms 80 分，4500ms 55 分，> 8000ms 15 分
    if (ms <= 1200) return 100.0;
    if (ms <= 2500) return 100.0 - (ms - 1200) / 1300 * 20.0;
    if (ms <= 5000) return 80.0 - (ms - 2500) / 2500 * 30.0;
    if (ms <= 10000) return 50.0 - (ms - 5000) / 5000 * 35.0;
    return 10.0;
  } else {
    // 接口响应速度：<= 300ms 满分，800ms 80 分，1500ms 55 分，> 3000ms 15 分
    if (ms <= 300) return 100.0;
    if (ms <= 800) return 100.0 - (ms - 300) / 500 * 20.0;
    if (ms <= 1800) return 80.0 - (ms - 800) / 1000 * 30.0;
    if (ms <= 3500) return 50.0 - (ms - 1800) / 1700 * 35.0;
    return 10.0;
  }
}

/// 计算单源多维评分（人工最高优先级 + 速度35% / 清晰度30% / 数量20% / 稳定性15%）。
SourceScore computeSourceScore({
  required String sourceId,
  SourceManualRating manual = const SourceManualRating(),
  SourcePlaybackTelemetry telemetry = const SourcePlaybackTelemetry(),
  SourceVideoStats stats = const SourceVideoStats(),
}) {
  // 1. 加载与播放速度（35%）：若有日常观影真实起播数据，以 70% 真实起播 + 30% 接口延迟融合
  final apiSpeed = stats.failCount >= 3 && stats.avgLatencyMs <= 0
      ? 10.0
      : _latencyToScore(stats.avgLatencyMs);
  double speedScore;
  if (telemetry.avgFirstFrameMs > 0) {
    var playSpeed = _latencyToScore(
      telemetry.avgFirstFrameMs,
      isPlayback: true,
    );
    // 播放中频繁卡顿扣分（平均每次播放卡顿 > 1 次开始扣分）
    final avgBuffers = telemetry.playSuccessCount > 0
        ? telemetry.bufferEvents / telemetry.playSuccessCount
        : 0.0;
    if (avgBuffers > 1.0) {
      playSpeed = (playSpeed - (avgBuffers - 1.0) * 10.0).clamp(10.0, 100.0);
    }
    speedScore = stats.avgLatencyMs > 0
        ? (playSpeed * 0.7 + apiSpeed * 0.3)
        : playSpeed;
  } else if (telemetry.playFailCount > 0 && telemetry.playSuccessCount == 0) {
    speedScore = 15.0;
  } else {
    speedScore = apiSpeed;
  }

  // 2. 视频清晰度（30%）：4K/蓝光/1080P/HD 占比，采用贝叶斯平滑避免小样本虚高
  final smoothedHd = (stats.hdCount + 2.0) / (stats.videoCount + 10.0);
  // 行业常见好源 HD 标注率在 30%~60% 即属优质，映射到 0~100
  final qualityScore = stats.videoCount == 0
      ? 50.0
      : (math.min(1.0, smoothedHd / 0.45) * 100.0).clamp(15.0, 100.0);

  // 3. 视频数量（20%）：综合本地已采数与远端 total_pages（对数平滑）
  final effectiveCatalogSize = math.max(
    stats.videoCount,
    stats.totalPages * 20,
  );
  final volumeScore = effectiveCatalogSize <= 0
      ? 30.0
      : (math.log(effectiveCatalogSize + 1) / math.log(20001) * 100.0)
            .clamp(20.0, 100.0);

  // 4. 稳定性（15%）：结合采集失败次数与真实播放成功率
  var stabilityScore = 100.0 - stats.failCount * 22.0;
  if (telemetry.hasData) {
    stabilityScore =
        stabilityScore * 0.4 + (telemetry.successRate * 100.0) * 0.6;
  }
  stabilityScore = stabilityScore.clamp(0.0, 100.0);

  final autoScore =
      (speedScore * 0.35 +
              qualityScore * 0.30 +
              volumeScore * 0.20 +
              stabilityScore * 0.15)
          .clamp(0.0, 100.0);

  final effectiveScore = manual.stars > 0
      ? (manual.stars * 20.0)
      : autoScore;

  return SourceScore(
    sourceId: sourceId,
    manual: manual,
    telemetry: telemetry,
    stats: stats,
    speedScore: speedScore,
    qualityScore: qualityScore,
    volumeScore: volumeScore,
    stabilityScore: stabilityScore,
    autoScore: autoScore,
    effectiveScore: effectiveScore,
  );
}

/// 按指定维度对两个视频源排序（人工置顶与人工星级在「综合评分」「人工优先」模式下永远优先）。
int compareSourcesByMode(
  Source a,
  Source b,
  Map<String, SourceScore> scores,
  SourceSortMode mode,
) {
  final sa = scores[a.id] ?? computeSourceScore(sourceId: a.id);
  final sb = scores[b.id] ?? computeSourceScore(sourceId: b.id);

  if (mode == SourceSortMode.priority) {
    return a.priority.compareTo(b.priority);
  }

  // 综合评分与人工优先模式下：置顶 > 人工打分 > 自动分
  if (mode == SourceSortMode.composite || mode == SourceSortMode.manualFirst) {
    if (sa.manual.pinned != sb.manual.pinned) {
      return sa.manual.pinned ? -1 : 1;
    }
    if (mode == SourceSortMode.manualFirst &&
        (sa.manual.stars > 0) != (sb.manual.stars > 0)) {
      return sa.manual.stars > 0 ? -1 : 1;
    }
    final scoreCmp = sb.effectiveScore.compareTo(sa.effectiveScore);
    if (scoreCmp != 0) return scoreCmp;
    return sb.autoScore.compareTo(sa.autoScore);
  }

  switch (mode) {
    case SourceSortMode.playbackSpeed:
      // 有真实起播数据者优先，起播越快越靠前
      final aHas = sa.telemetry.avgFirstFrameMs > 0;
      final bHas = sb.telemetry.avgFirstFrameMs > 0;
      if (aHas != bHas) return aHas ? -1 : 1;
      if (aHas && bHas) {
        final cmp = sa.telemetry.avgFirstFrameMs.compareTo(
          sb.telemetry.avgFirstFrameMs,
        );
        if (cmp != 0) return cmp;
      }
      return sb.speedScore.compareTo(sa.speedScore);
    case SourceSortMode.apiSpeed:
      final aMs = sa.stats.avgLatencyMs;
      final bMs = sb.stats.avgLatencyMs;
      if ((aMs > 0) != (bMs > 0)) return aMs > 0 ? -1 : 1;
      if (aMs > 0 && bMs > 0) {
        final cmp = aMs.compareTo(bMs);
        if (cmp != 0) return cmp;
      }
      return sb.speedScore.compareTo(sa.speedScore);
    case SourceSortMode.volume:
      final cmp = sb.stats.videoCount.compareTo(sa.stats.videoCount);
      if (cmp != 0) return cmp;
      return sb.stats.totalPages.compareTo(sa.stats.totalPages);
    case SourceSortMode.quality:
      final cmp = sb.qualityScore.compareTo(sa.qualityScore);
      if (cmp != 0) return cmp;
      return sb.stats.hdCount.compareTo(sa.stats.hdCount);
    case SourceSortMode.composite:
    case SourceSortMode.manualFirst:
    case SourceSortMode.priority:
      return a.priority.compareTo(b.priority);
  }
}

/// 筛选出应被「禁用低分源」命中的源 ID 列表（自动跳过已禁用源及人工评过分/置顶的源）。
List<Source> findLowScoreSources({
  required List<Source> sources,
  required Map<String, SourceScore> scores,
  required double threshold,
  bool onlyFailing = false,
}) {
  return sources.where((s) {
    if (!s.enabled) return false;
    final sc = scores[s.id] ?? computeSourceScore(sourceId: s.id);
    if (sc.isProtectedFromAutoDisable) return false;
    if (onlyFailing) return sc.isFailing;
    return sc.effectiveScore < threshold;
  }).toList();
}
