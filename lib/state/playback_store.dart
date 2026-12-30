import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/config_service.dart';

/// 播放进度存储：定期写入（节流 5s），支持「继续播放」与播完清除。
class PlaybackStore extends ChangeNotifier {
  final ConfigService config;

  PlaybackStore(this.config);

  Timer? _debounce;
  String? _currentKey;
  double _lastSaved = 0;

  /// 记录某集进度（节流写盘）。
  void update(String key, double positionSeconds, double durationSeconds) {
    if (durationSeconds <= 0) return;
    _currentKey = key;
    _lastSaved = positionSeconds;
    // 节流：每 5 秒写一次
    if (_debounce?.isActive ?? false) return;
    _debounce = Timer(const Duration(seconds: 5), () {
      final progress = config.loadProgress();
      if (_currentKey != null) {
        progress[_currentKey!] = _lastSaved;
        config.saveProgress(progress);
        notifyListeners();
      }
    });
  }

  /// 立即保存（页面退出时）。
  Future<void> flush(String key, double positionSeconds) async {
    if (positionSeconds <= 0) return;
    final progress = config.loadProgress();
    progress[key] = positionSeconds;
    await config.saveProgress(progress);
    _currentKey = null;
    notifyListeners();
  }

  /// 查询某集上次播放位置。
  double? resumePosition(String key) {
    return config.loadProgress()[key];
  }

  /// 播放完成时清除。
  Future<void> clear(String key) async {
    final progress = config.loadProgress();
    progress.remove(key);
    await config.saveProgress(progress);
    notifyListeners();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}
