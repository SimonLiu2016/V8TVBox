import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/models.dart';
import '../../services/config_service.dart';
import '../../services/dlna_cast_service.dart';
import '../../services/hls_proxy_service.dart';
import '../../services/playback.dart';
import '../../services/player_window_service.dart';
import '../../state/playback_store.dart';
import '../../theme/app_theme.dart';

/// 切换非独立窗口模式下的原生全屏。
Future<void> _setFallbackNativeFullscreen(bool fullscreen) async {
  try {
    if (Platform.isMacOS) {
      await const MethodChannel(
        'com.alexmercerind/media_kit_video',
      ).invokeMethod(
        fullscreen
            ? 'Utils.EnterNativeFullscreen'
            : 'Utils.ExitNativeFullscreen',
      );
    } else if (Platform.isAndroid) {
      await SystemChrome.setEnabledSystemUIMode(
        fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.manual,
        overlays: fullscreen ? const [] : SystemUiOverlay.values,
      );
    }
  } catch (_) {
    // 平台不支持时静默忽略
  }
}

/// 播放页：支持独立原生播放窗口（macOS 默认）以及路由降级模式。
class PlayerPage extends StatefulWidget {
  final VideoDetail detail;
  final PlaySource source;
  final Episode episode;
  final Source? src;

  /// 全部可用线路（用于在播放页内切换线路）；未提供时只使用 [source]。
  final List<PlaySource>? allSources;

  /// [source] 在 [allSources] 中的下标。
  final int initialSourceIndex;

  /// 是否运行在独立原生播放窗口中。
  final bool standaloneWindow;

  /// 独立窗口复用切片版本号：每次变化时原地切换播放内容，无需重建窗口或播放器。
  final int loadRevision;

  /// 已下载剧集本地路径映射（ep.url -> 本地绝对路径），命中时跳过网络直接本地播放。
  final Map<String, String> localPaths;

  const PlayerPage({
    super.key,
    required this.detail,
    required this.source,
    required this.episode,
    this.src,
    this.allSources,
    this.initialSourceIndex = 0,
    this.standaloneWindow = false,
    this.loadRevision = 0,
    this.localPaths = const {},
  });

  @override
  State<PlayerPage> createState() => PlayerPageState();
}

class PlayerPageState extends State<PlayerPage> {
  late final PlayerController _pc;
  final PlayUrlResolver _resolver = PlayUrlResolver();
  final HlsProxyService _hlsProxy = HlsProxyService();
  final DlnaCastService _dlna = DlnaCastService();
  final List<StreamSubscription<dynamic>> _subs = [];

  PlaybackStore? _playbackStore;
  Timer? _hideTimer;
  Timer? _startupWatchdog;
  Timer? _castPollTimer;
  DlnaDevice? _castDevice;
  bool _castPlaying = false;
  String? _lastResolvedDirectUrl;
  final Set<int> _triedSourceIndices = {};
  bool _nextEpPrefetched = false;

  bool _controlsVisible = true;
  bool _loading = true;
  String? _error;
  double _position = 0;
  double _duration = 0;
  bool _playing = false;
  double _volume = 100.0;
  double _rate = 1.0;
  bool _showDrawer = false;
  late int _sourceIndex;
  int _currentEpIndex = 0;
  bool _resumePromptShown = false;
  bool _isFullscreen = false;
  bool _alwaysOnTop = false;
  bool _playingLocal = false;
  bool _shuttingDown = false;
  int _playGeneration = 0;
  int _playStartMs = 0;
  bool _firstFrameRecorded = false;
  bool _playFailureRecorded = false;
  int _lastBufferRecordMs = 0;

  String get _telemetrySourceId => _currentSource.sourceId.isNotEmpty
      ? _currentSource.sourceId
      : (widget.src?.id ?? widget.detail.sourceId);

  Future<void> _recordTelemetry({
    int? firstFrameMs,
    bool failed = false,
    bool buffered = false,
  }) async {
    if (_playingLocal) return;
    final sid = _telemetrySourceId.trim();
    if (sid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cfg = ConfigService(prefs);
      await cfg.updateSourceTelemetry(sid, (prev) {
        if (firstFrameMs != null) return prev.recordSuccess(firstFrameMs);
        if (failed) return prev.recordFailure();
        if (buffered) return prev.recordBuffer();
        return prev;
      });
    } catch (_) {
      // 遥测写入失败不影响正常观影
    }
  }

  List<PlaySource> get _sources =>
      widget.allSources != null && widget.allSources!.isNotEmpty
      ? widget.allSources!
      : [widget.source];

  PlaySource get _currentSource => _sources[_sourceIndex];

  Episode get _currentEp {
    final eps = _currentSource.episodes;
    if (eps.isEmpty) return widget.episode;
    final i = _currentEpIndex.clamp(0, eps.length - 1);
    return eps[i];
  }

  String get _progressKey =>
      '${widget.detail.id}:${_currentSource.name}:${_currentEp.url}';

  @override
  void initState() {
    super.initState();
    _pc = PlayerController();
    _syncSelectionFromWidget();
    _subscribe();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_shuttingDown) {
        _start();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playbackStore = context.read<PlaybackStore>();
  }

  @override
  void didUpdateWidget(covariant PlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loadRevision != oldWidget.loadRevision ||
        widget.detail.id != oldWidget.detail.id ||
        widget.episode.url != oldWidget.episode.url) {
      // 单窗复用：先落盘旧片进度并停止旧流，再原地切换新片
      final oldKey =
          '${oldWidget.detail.id}:${_currentSource.name}:${_currentEp.url}';
      _playbackStore?.flush(oldKey, _position);
      _syncSelectionFromWidget();
      _triedSourceIndices.clear();
      _nextEpPrefetched = false;
      _resumePromptShown = false;
      _position = 0;
      _duration = 0;
      _showDrawer = false;
      _showControlsTemporarily();
      _switchToNewMedia();
    }
  }

  void _syncSelectionFromWidget() {
    _sourceIndex = widget.initialSourceIndex.clamp(0, _sources.length - 1);
    final eps = _currentSource.episodes;
    _currentEpIndex = eps.indexWhere((e) => e.url == widget.episode.url);
    if (_currentEpIndex < 0) _currentEpIndex = 0;
  }

  Future<void> _switchToNewMedia() async {
    if (_shuttingDown) return;
    await _pc.stop();
    if (!mounted || _shuttingDown) return;
    await _start();
  }

  void _subscribe() {
    _subs.add(
      _pc.positionStream.listen((d) {
        if (!mounted || _shuttingDown) return;
        final pos = d.inMilliseconds / 1000;
        if (!_playingLocal && !_firstFrameRecorded && d.inMilliseconds > 0) {
          _firstFrameRecorded = true;
          _startupWatchdog?.cancel();
          final elapsed = _playStartMs > 0
              ? DateTime.now().millisecondsSinceEpoch - _playStartMs
              : 0;
          if (elapsed > 0) {
            _recordTelemetry(firstFrameMs: elapsed);
          }
        }
        // 第 4 层：播放进度 >= 80% 时后台静默预热下一集播放列表与前 3 个分片
        if (!_playingLocal &&
            !_nextEpPrefetched &&
            _duration > 60 &&
            pos / _duration >= 0.80) {
          _nextEpPrefetched = true;
          unawaited(_prefetchNextEpisode());
        }
        setState(() => _position = pos);
        _playbackStore?.update(_progressKey, pos, _duration);
      }),
    );
    _subs.add(
      _pc.bufferingStream.listen((b) {
        if (!mounted || _shuttingDown || _playingLocal) return;
        if (b && _firstFrameRecorded) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - _lastBufferRecordMs > 5000) {
            _lastBufferRecordMs = now;
            _recordTelemetry(buffered: true);
          }
        }
      }),
    );
    _subs.add(
      _pc.errorStream.listen((err) {
        if (!mounted || _shuttingDown || _playingLocal) return;
        if (err.trim().isNotEmpty &&
            !_firstFrameRecorded &&
            !_playFailureRecorded) {
          _playFailureRecorded = true;
          _startupWatchdog?.cancel();
          _recordTelemetry(failed: true);
          unawaited(_tryAutoFailover('当前线路播放失败'));
        }
      }),
    );
    _subs.add(
      _pc.durationStream.listen((d) {
        if (!mounted || _shuttingDown) return;
        setState(() => _duration = d.inMilliseconds / 1000);
      }),
    );
    _subs.add(
      _pc.playingStream.listen((p) {
        if (!mounted || _shuttingDown) return;
        setState(() => _playing = p);
        if (p) {
          _scheduleAutoHide();
        } else {
          _hideTimer?.cancel();
        }
      }),
    );
    _subs.add(
      _pc.completedStream.listen((c) async {
        if (c && mounted && !_shuttingDown) {
          await _playbackStore?.clear(_progressKey);
        }
      }),
    );
  }

  void _showControlsTemporarily() {
    if (!mounted) return;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleAutoHide();
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!_playing || _showDrawer) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _playing && !_showDrawer) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  Future<void> _start() async {
    final store = _playbackStore;
    final resume = store?.resumePosition(_progressKey) ?? 0;
    if (resume > 5 && !_resumePromptShown) {
      _resumePromptShown = true;
      final ok = await _showResumeDialog(resume);
      if (!mounted || _shuttingDown) return;
      if (ok == true) {
        await _doPlay(resume: true, position: resume);
      } else {
        await _doPlay();
      }
      return;
    }
    await _doPlay();
  }

  Future<bool?> _showResumeDialog(double resume) async {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TVBoxColors.surface,
        title: const Text('继续播放？'),
        content: Text('上次播放到 ${_fmt(resume)}，是否继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('从头播放'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('继续播放'),
          ),
        ],
      ),
    );
  }

  Future<void> _doPlay({bool resume = false, double position = 0}) async {
    final gen = ++_playGeneration;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    if (widget.standaloneWindow) {
      PlayerWindowService.setTitle(
        '${widget.detail.title} · ${_currentEp.name}',
      );
    }

    // 本地优先播放：若该集已下载且本地文件存在，直接跳过网络解析
    final localPath = widget.localPaths[_currentEp.url];
    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      if (mounted) setState(() => _playingLocal = true);
      _lastResolvedDirectUrl = null;
      if (_castDevice != null) {
        await _castCurrentToDevice(
          _castDevice!,
          startSeconds: resume ? position.round() : 0,
        );
        return;
      }
      await _pc.play(localPath, resume: resume, position: position);
      if (!mounted || _shuttingDown || gen != _playGeneration) return;
      setState(() {
        _loading = false;
        _playing = true;
      });
      _scheduleAutoHide();
      return;
    }

    if (mounted) setState(() => _playingLocal = false);
    _startupWatchdog?.cancel();
    _triedSourceIndices.add(_sourceIndex);
    _nextEpPrefetched = false;
    _playStartMs = DateTime.now().millisecondsSinceEpoch;
    _firstFrameRecorded = false;
    _playFailureRecorded = false;
    final resolved = await _resolver.resolve(_currentEp);
    if (!mounted || _shuttingDown || gen != _playGeneration) return;
    if (!resolved.ok) {
      _playFailureRecorded = true;
      _recordTelemetry(failed: true);
      final switched = await _tryAutoFailover(
        '线路「${_currentSource.name}」解析失败',
        resumePos: resume ? position : _position,
      );
      if (switched) return;
      if (!mounted || _shuttingDown || gen != _playGeneration) return;
      setState(() {
        _loading = false;
        _error = resolved.error;
      });
      return;
    }
    _lastResolvedDirectUrl = resolved.url;

    // 若当前处于电视投屏模式，直接将新剧集推送到电视
    if (_castDevice != null) {
      await _castCurrentToDevice(
        _castDevice!,
        startSeconds: resume ? position.round() : 0,
      );
      return;
    }

    // 第 2 层：远程 .m3u8 经本机 127.0.0.1 并发预取代理加速（失败自动透明回退原直链）
    final playUrl = await _hlsProxy.wrapUrl(resolved.url);
    if (!mounted || _shuttingDown || gen != _playGeneration) return;

    // 第 3 层：12 秒起播看门狗——超时未出首帧则自动切至下一条候选线路
    _startupWatchdog = Timer(const Duration(seconds: 12), () {
      if (!mounted || _shuttingDown || gen != _playGeneration) return;
      if (_firstFrameRecorded || _playingLocal) return;
      if (!_playFailureRecorded) {
        _playFailureRecorded = true;
        _recordTelemetry(failed: true);
      }
      unawaited(
        _tryAutoFailover(
          '线路「${_currentSource.name}」起播超时',
          resumePos: resume ? position : _position,
        ),
      );
    });

    await _pc.play(playUrl, resume: resume, position: position);
    if (!mounted || _shuttingDown || gen != _playGeneration) return;
    setState(() {
      _loading = false;
      _playing = true;
    });
    _scheduleAutoHide();
  }

  /// 第 3 层：查找下一条未尝试的候选线路并无缝续播当前位置。
  Future<bool> _tryAutoFailover(String reason, {double resumePos = 0}) async {
    if (!mounted || _shuttingDown || _sources.length <= 1) return false;
    int? nextIdx;
    for (var i = 0; i < _sources.length; i++) {
      if (!_triedSourceIndices.contains(i) && _sources[i].episodes.isNotEmpty) {
        nextIdx = i;
        break;
      }
    }
    if (nextIdx == null) return false;

    final nextSource = _sources[nextIdx];
    final targetEpIdx = _currentEpIndex.clamp(
      0,
      nextSource.episodes.length - 1,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text('$reason，已自动切换至「${nextSource.name}」…'),
        ),
      );
      setState(() {
        _sourceIndex = nextIdx!;
        _currentEpIndex = targetEpIdx;
        _error = null;
        _loading = true;
      });
    }
    await _pc.stop();
    if (!mounted || _shuttingDown) return true;
    await _doPlay(resume: resumePos > 3, position: resumePos);
    return true;
  }

  /// 第 4 层：后台预热下一集的播放列表与前 3 个分片进内存 LRU。
  Future<void> _prefetchNextEpisode() async {
    final eps = _currentSource.episodes;
    final nextIdx = _currentEpIndex + 1;
    if (nextIdx >= eps.length) return;
    final nextEp = eps[nextIdx];
    if (widget.localPaths[nextEp.url] != null) return;
    try {
      final resolved = await _resolver.resolve(nextEp);
      if (resolved.ok && !_shuttingDown) {
        await _hlsProxy.prefetchUrl(resolved.url);
      }
    } catch (_) {
      // 预热失败静默忽略
    }
  }

  /// 幂等彻底关闭播放器：取消全部订阅 → 停止解码与发声 → 落盘进度 → 释放本地代理与 libmpv。
  Future<void> _shutdownPlayer() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    _playGeneration++;
    _hideTimer?.cancel();
    _startupWatchdog?.cancel();
    _castPollTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();

    try {
      await _pc.stop();
    } catch (_) {}

    final store = _playbackStore;
    if (store != null && _position > 0) {
      try {
        await store.flush(_progressKey, _position);
      } catch (_) {}
    }

    try {
      await _hlsProxy.dispose();
    } catch (_) {}

    try {
      await _dlna.dispose();
    } catch (_) {}

    try {
      await _pc.dispose();
    } catch (_) {}
  }

  /// 供原生窗口关闭回调或页内关闭按钮调用。
  Future<void> shutdownAndClose({bool notifyNativeClose = false}) async {
    await _shutdownPlayer();
    if (widget.standaloneWindow && notifyNativeClose) {
      await PlayerWindowService.closeWindow();
    }
  }

  /// 同步原生窗口全屏状态变化。
  void onNativeFullscreenChanged(bool fullscreen) {
    if (!mounted) return;
    setState(() => _isFullscreen = fullscreen);
  }

  String _fmt(double s) {
    final d = Duration(seconds: s.round());
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  void dispose() {
    // 绝不在此处调用 context.read()，所有释放均使用提前缓存的引用。
    unawaited(_shutdownPlayer());
    super.dispose();
  }

  Future<void> _toggleFullscreen() async {
    if (widget.standaloneWindow) {
      await PlayerWindowService.toggleFullscreen();
      return;
    }
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    await _setFallbackNativeFullscreen(next);
  }

  Future<void> _toggleAlwaysOnTop() async {
    final next = !_alwaysOnTop;
    setState(() => _alwaysOnTop = next);
    if (widget.standaloneWindow) {
      await PlayerWindowService.setAlwaysOnTop(next);
    }
  }

  Future<void> _onBack() async {
    if (_isFullscreen) {
      if (widget.standaloneWindow) {
        await PlayerWindowService.toggleFullscreen();
      } else {
        setState(() => _isFullscreen = false);
        await _setFallbackNativeFullscreen(false);
      }
      return;
    }
    if (widget.standaloneWindow) {
      await shutdownAndClose(notifyNativeClose: true);
      return;
    }
    await _shutdownPlayer();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return PlayerShortcuts(
      controller: _pc,
      onToggleFullscreen: _toggleFullscreen,
      onBack: _onBack,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onHover: (_) => _showControlsTemporarily(),
          child: Stack(
            children: [
              // 视频层
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (_controlsVisible) {
                      setState(() => _controlsVisible = false);
                    } else {
                      _showControlsTemporarily();
                    }
                  },
                  onDoubleTap: _toggleFullscreen,
                  child: Center(
                    child: Video(
                      controller: _pc.controller,
                      controls: NoVideoControls,
                    ),
                  ),
                ),
              ),
              // 加载指示
              if (_loading)
                const Center(
                  child: CircularProgressIndicator(color: TVBoxColors.accent),
                ),
              // 错误
              if (_error != null) _buildError(),
              // 控制层（投屏模式下内置遥控面板，避免透明手势层遮挡点击）
              if (_controlsVisible || _castDevice != null) _buildControls(),
              // 选集抽屉
              if (_showDrawer) _buildDrawer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCastingOverlay() {
    final dev = _castDevice!;
    final hasNextEp = _currentEpIndex + 1 < _currentSource.episodes.length;
    return Container(
      color: Colors.black.withValues(alpha: 0.88),
      child: Center(
        child: Container(
            width: 440,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: TVBoxColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: TVBoxColors.accent.withValues(alpha: 0.55),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cast_connected_rounded,
                  color: TVBoxColors.accent,
                  size: 42,
                ),
                const SizedBox(height: 12),
                Text(
                  '正在投屏至：${dev.name}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  '${widget.detail.title} · ${_currentEp.name}（${dev.host}）',
                  style: const TextStyle(
                    color: TVBoxColors.textSecondary,
                    fontSize: 12,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: '快退 15 秒',
                      icon: const Icon(Icons.replay_10_rounded, size: 28),
                      color: Colors.white,
                      onPressed: () => _seekCastBy(-15),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      icon: Icon(
                        _castPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 22,
                      ),
                      label: Text(_castPlaying ? '暂停电视' : '继续播放'),
                      onPressed: _toggleCastPlayPause,
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      tooltip: '快进 15 秒',
                      icon: const Icon(Icons.forward_10_rounded, size: 28),
                      color: Colors.white,
                      onPressed: () => _seekCastBy(15),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (hasNextEp)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.skip_next_rounded, size: 17),
                        label: const Text('投下一集'),
                        onPressed: () {
                          setState(() => _currentEpIndex++);
                          _doPlay();
                        },
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.tv_rounded, size: 16),
                      label: const Text('切换设备'),
                      onPressed: _showCastDialog,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('退出投屏'),
                      onPressed: _exitCasting,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
  }

  Future<void> _showCastDialog() async {
    _hideTimer?.cancel();
    var scanning = true;
    var devices = <DlnaDevice>[];
    String? errMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          Future<void> doScan() async {
            setDlgState(() {
              scanning = true;
              errMsg = null;
            });
            try {
              final found = await _dlna.discover();
              if (!ctx.mounted) return;
              setDlgState(() {
                devices = found;
                scanning = false;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setDlgState(() {
                scanning = false;
                errMsg = '扫描失败：$e';
              });
            }
          }

          if (scanning && devices.isEmpty && errMsg == null) {
            // 首次打开弹窗自动触发一次局域网扫描
            Future<void>.microtask(doScan);
          }

          return AlertDialog(
            backgroundColor: TVBoxColors.surface,
            title: Row(
              children: [
                const Icon(
                  Icons.cast_rounded,
                  color: TVBoxColors.accent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('投屏到电视（DLNA）')),
                TextButton.icon(
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('重新扫描', style: TextStyle(fontSize: 12)),
                  onPressed: scanning ? null : doScan,
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '请确保 Mac 与小米电视、华为智慧屏或安卓投影仪连接在同一 Wi-Fi 局域网下。',
                    style: TextStyle(
                      fontSize: 12,
                      color: TVBoxColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_castDevice != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: TVBoxColors.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '当前投屏：${_castDevice!.name}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _exitCasting();
                            },
                            child: const Text('退出投屏'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (scanning)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: TVBoxColors.accent,
                            ),
                            SizedBox(height: 12),
                            Text(
                              '正在搜索局域网电视设备（约 3 秒）…',
                              style: TextStyle(
                                fontSize: 12,
                                color: TVBoxColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (errMsg != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        errMsg!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    )
                  else if (devices.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        '暂未发现 DLNA 电视设备。\n'
                        '• 请检查电视已开机且与 Mac 在同一局域网\n'
                        '• 首次使用请在 macOS 弹窗中允许「本地网络」权限\n'
                        '• 部分投影仪需先打开内置的「无线投屏 / 乐播投屏」App',
                        style: TextStyle(
                          fontSize: 12,
                          color: TVBoxColors.textSecondary,
                          height: 1.6,
                        ),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: devices.length,
                        itemBuilder: (_, i) {
                          final d = devices[i];
                          final active = _castDevice == d;
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              Icons.tv_rounded,
                              color: active
                                  ? TVBoxColors.accent
                                  : Colors.white70,
                            ),
                            title: Text(d.name),
                            subtitle: Text(
                              d.host,
                              style: const TextStyle(
                                fontSize: 11,
                                color: TVBoxColors.textSecondary,
                              ),
                            ),
                            trailing: active
                                ? const Text(
                                    '投屏中',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: TVBoxColors.accent,
                                    ),
                                  )
                                : const Icon(Icons.chevron_right_rounded),
                            onTap: () {
                              Navigator.pop(ctx);
                              _castCurrentToDevice(
                                d,
                                startSeconds: _position.round(),
                              );
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _castCurrentToDevice(
    DlnaDevice device, {
    int startSeconds = 0,
  }) async {
    if (!mounted || _shuttingDown) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    String? mediaUrl;
    final localPath = widget.localPaths[_currentEp.url];
    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      mediaUrl = await _dlna.exposeLocalFileForLan(localPath);
      if (mediaUrl == null) {
        if (mounted) {
          setState(() => _loading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('❌ 无法获取本机局域网 IP，离线视频投屏失败')),
          );
        }
        return;
      }
    } else {
      if (_lastResolvedDirectUrl != null &&
          _lastResolvedDirectUrl!.startsWith('http')) {
        mediaUrl = _lastResolvedDirectUrl;
      } else {
        final resolved = await _resolver.resolve(_currentEp);
        if (resolved.ok) {
          mediaUrl = resolved.url;
          _lastResolvedDirectUrl = resolved.url;
        }
      }
    }

    if (mediaUrl == null || mediaUrl.isEmpty) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('❌ 当前线路无可投屏的直链地址，请先切换线路')),
        );
      }
      return;
    }

    try {
      await _dlna.castMedia(
        device,
        uri: mediaUrl,
        title: '${widget.detail.title} ${_currentEp.name}',
        startSeconds: startSeconds,
      );
      // 投屏成功后暂停 Mac 本机播放，避免两边同时出声
      if (_playing) {
        await _pc.togglePlay();
      }
      _startupWatchdog?.cancel();
      if (!mounted || _shuttingDown) return;
      setState(() {
        _castDevice = device;
        _castPlaying = true;
        _loading = false;
        _controlsVisible = true;
      });
      _startCastPolling();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('✅ 已投屏至「${device.name}」')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('❌ 投屏失败（请确认电视在线）：$e')),
      );
    }
  }

  void _startCastPolling() {
    _castPollTimer?.cancel();
    _castPollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final dev = _castDevice;
      if (dev == null || !mounted || _shuttingDown) return;
      final info = await _dlna.getPositionInfo(dev);
      if (info == null || !mounted) return;
      setState(() {
        if (info.position.inSeconds > 0) {
          _position = info.position.inSeconds.toDouble();
        }
        if (info.duration.inSeconds > 0) {
          _duration = info.duration.inSeconds.toDouble();
        }
      });
    });
  }

  Future<void> _toggleCastPlayPause() async {
    final dev = _castDevice;
    if (dev == null) return;
    try {
      if (_castPlaying) {
        await _dlna.pause(dev);
        if (mounted) setState(() => _castPlaying = false);
      } else {
        await _dlna.play(dev);
        if (mounted) setState(() => _castPlaying = true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('电视端未响应播放/暂停指令：$e')),
        );
      }
    }
  }

  Future<void> _seekCastBy(int deltaSeconds) async {
    final dev = _castDevice;
    if (dev == null) return;
    final next = (_position + deltaSeconds).clamp(
      0.0,
      _duration > 0 ? _duration : double.infinity,
    );
    setState(() => _position = next);
    try {
      await _dlna.seek(dev, Duration(seconds: next.round()));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('电视端不支持当前进度跳转：$e')),
        );
      }
    }
  }

  Future<void> _exitCasting() async {
    final dev = _castDevice;
    _castPollTimer?.cancel();
    setState(() {
      _castDevice = null;
      _castPlaying = false;
    });
    if (dev != null) {
      try {
        await _dlna.stop(dev);
      } catch (_) {}
    }
    if (!mounted || _shuttingDown) return;
    // 退出投屏后恢复 Mac 本机在当前秒数继续播放
    await _doPlay(resume: _position > 3, position: _position);
  }

  Widget _buildError() {
    final hasOtherLines = _sources.length > 1;
    return Center(
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 48),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: _doPlay,
                  child: const Text('重试'),
                ),
                if (hasOtherLines || _currentSource.episodes.length > 1) ...[
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () => setState(() => _showDrawer = true),
                    child: Text(hasOtherLines ? '切换其他线路' : '选择其他分集'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    // 独立窗口非全屏时，左上角为 macOS 红黄绿交通灯留出 76px 安全区
    final trafficLightInset =
        (Platform.isMacOS && widget.standaloneWindow && !_isFullscreen)
        ? 76.0
        : 8.0;

    return Positioned.fill(
      child: Column(
        children: [
          // 顶部栏（支持拖拽移动窗口 & 双击缩放）
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanStart: widget.standaloneWindow
                ? (_) => PlayerWindowService.startDrag()
                : null,
            onDoubleTap: widget.standaloneWindow
                ? PlayerWindowService.toggleZoom
                : null,
            child: Container(
              height: 56,
              padding: EdgeInsets.only(left: trafficLightInset, right: 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.78),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Row(
                children: [
                  // 独立原生窗口已有系统红黄绿关闭按钮，不显示多余返回箭头
                  if (!widget.standaloneWindow) ...[
                    IconButton(
                      tooltip: '返回',
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: _onBack,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      widget.detail.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_playingLocal) ...[
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1DB954).withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: const Color(0xFF1DB954).withValues(alpha: 0.6),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.offline_pin_rounded,
                            size: 13,
                            color: Color(0xFF4ADE80),
                          ),
                          SizedBox(width: 4),
                          Text(
                            '本地已下载',
                            style: TextStyle(
                              color: Color(0xFF4ADE80),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${_currentSource.name} · ${_currentEp.name}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 中间区域：投屏时直接承载可交互的遥控面板，常规播放时用于点击隐藏控制层/双击全屏
          Expanded(
            child: _castDevice != null
                ? _buildCastingOverlay()
                : GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => setState(() => _controlsVisible = false),
                    onDoubleTap: _toggleFullscreen,
                    child: const SizedBox.expand(),
                  ),
          ),
          // 底部控制条
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.85),
                ],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.5,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                  ),
                  child: Slider(
                    value: _duration > 0 ? _position.clamp(0, _duration) : 0,
                    max: _duration > 0 ? _duration : 1,
                    onChanged: (v) {
                      setState(() => _position = v);
                      if (_castDevice != null) {
                        unawaited(
                          _dlna
                              .seek(_castDevice!, Duration(seconds: v.round()))
                              .catchError((_) {}),
                        );
                      } else {
                        _pc.seek(Duration(seconds: v.round()));
                      }
                      _showControlsTemporarily();
                    },
                    activeColor: TVBoxColors.accent,
                    inactiveColor: Colors.white24,
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        (_castDevice != null ? _castPlaying : _playing)
                            ? Icons.pause
                            : Icons.play_arrow,
                      ),
                      color: Colors.white,
                      iconSize: 26,
                      onPressed: () {
                        if (_castDevice != null) {
                          unawaited(_toggleCastPlayPause());
                        } else {
                          _pc.togglePlay();
                        }
                        _showControlsTemporarily();
                      },
                    ),
                    Text(
                      '${_fmt(_position)} / ${_fmt(_duration)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    _iconBtn(
                      _castDevice != null
                          ? Icons.cast_connected_rounded
                          : Icons.cast_rounded,
                      _castDevice != null ? '投屏中' : '投屏',
                      _showCastDialog,
                      active: _castDevice != null,
                      tooltip: '投屏到电视（小米/华为/安卓投影仪 DLNA）',
                    ),
                    _iconBtn(
                      Icons.speed,
                      '${_rate}x',
                      _toggleRate,
                      tooltip: '倍速切换',
                    ),
                    _iconBtn(
                      _volume > 0 ? Icons.volume_up : Icons.volume_off,
                      null,
                      _toggleMute,
                      tooltip: _volume > 0 ? '静音' : '取消静音',
                    ),
                    if (widget.standaloneWindow)
                      _iconBtn(
                        _alwaysOnTop
                            ? Icons.push_pin
                            : Icons.push_pin_outlined,
                        _alwaysOnTop ? '已置顶' : '置顶',
                        _toggleAlwaysOnTop,
                        active: _alwaysOnTop,
                        tooltip: '窗口悬浮置顶',
                      ),
                    _iconBtn(
                      Icons.playlist_play,
                      '选集',
                      () {
                        _hideTimer?.cancel();
                        setState(() => _showDrawer = true);
                      },
                      tooltip: '线路与选集',
                    ),
                    _iconBtn(
                      _isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                      null,
                      _toggleFullscreen,
                      tooltip: _isFullscreen ? '退出全屏' : '全屏',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconBtn(
    IconData icon,
    String? label,
    VoidCallback onTap, {
    bool active = false,
    String? tooltip,
  }) {
    final color = active ? TVBoxColors.accent : Colors.white;
    final btn = InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 20),
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  label,
                  style: TextStyle(color: color, fontSize: 13),
                ),
              ),
          ],
        ),
      ),
    );
    if (tooltip != null) {
      return Tooltip(message: tooltip, child: btn);
    }
    return btn;
  }

  void _toggleRate() {
    _rate = _rate >= 2.0 ? 0.5 : _rate + 0.25;
    _pc.setRate(_rate);
    setState(() {});
  }

  void _toggleMute() {
    _volume = _volume > 0 ? 0 : 100;
    _pc.setVolume(_volume);
    setState(() {});
  }

  void _selectEpisode(int sourceIdx, int epIdx) {
    final eps = _sources[sourceIdx].episodes;
    if (eps.isEmpty) return;
    setState(() {
      _sourceIndex = sourceIdx;
      _currentEpIndex = epIdx.clamp(0, eps.length - 1);
      _showDrawer = false;
      _position = 0;
      _duration = 0;
      _resumePromptShown = false;
    });
    _doPlay();
  }

  /// 切换线路：尽量保持当前分集下标，若该线路没有对应分集则回到第一集。
  void _selectLine(int sourceIdx) {
    final eps = _sources[sourceIdx].episodes;
    if (eps.isEmpty) return;
    _selectEpisode(sourceIdx, _currentEpIndex);
  }

  Widget _buildDrawer() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _showDrawer = false),
        child: Container(
          color: Colors.black.withValues(alpha: 0.6),
          child: Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: () {},
              child: Container(
                width: 380,
                color: TVBoxColors.surface,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '线路与选集',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white70),
                          onPressed: () => setState(() => _showDrawer = false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_sources.length > 1) ...[
                      const Text(
                        '线路',
                        style: TextStyle(
                          color: TVBoxColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: List.generate(_sources.length, (i) {
                          return ChoiceChip(
                            label: Text(_sources[i].name),
                            selected: i == _sourceIndex,
                            onSelected: (_) => _selectLine(i),
                          );
                        }),
                      ),
                      const SizedBox(height: 14),
                      const Divider(),
                    ],
                    Text(
                      '选集 · ${_currentSource.name}',
                      style: const TextStyle(
                        color: TVBoxColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _currentSource.episodes.isEmpty
                          ? const Center(
                              child: Text(
                                '该线路暂无播放源',
                                style: TextStyle(
                                  color: TVBoxColors.textSecondary,
                                ),
                              ),
                            )
                          : ListView.builder(
                              itemCount: _currentSource.episodes.length,
                              itemBuilder: (ctx, i) {
                                final ep = _currentSource.episodes[i];
                                final active = i == _currentEpIndex;
                                return ListTile(
                                  dense: true,
                                  selected: active,
                                  selectedTileColor: TVBoxColors.accent
                                      .withValues(alpha: 0.16),
                                  selectedColor: TVBoxColors.accent,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  title: Text(
                                    ep.name,
                                    style: TextStyle(
                                      color: active
                                          ? TVBoxColors.accent
                                          : Colors.white,
                                      fontWeight: active
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                    ),
                                  ),
                                  onTap: () => _selectEpisode(_sourceIndex, i),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 播放器快捷键：空格播放/暂停、左右 ±10s、F 全屏、Esc 退出全屏/关闭窗口。
class PlayerShortcuts extends StatefulWidget {
  final Widget child;
  final PlaybackControls controller;
  final VoidCallback onBack;
  final VoidCallback? onToggleFullscreen;

  const PlayerShortcuts({
    super.key,
    required this.child,
    required this.controller,
    required this.onBack,
    this.onToggleFullscreen,
  });

  @override
  State<PlayerShortcuts> createState() => _PlayerShortcutsState();
}

class _PlayerShortcutsState extends State<PlayerShortcuts> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        switch (event.logicalKey) {
          case LogicalKeyboardKey.space:
            widget.controller.togglePlay();
            return KeyEventResult.handled;
          case LogicalKeyboardKey.arrowLeft:
            widget.controller.seekBy(const Duration(seconds: -10));
            return KeyEventResult.handled;
          case LogicalKeyboardKey.arrowRight:
            widget.controller.seekBy(const Duration(seconds: 10));
            return KeyEventResult.handled;
          case LogicalKeyboardKey.keyF:
            widget.onToggleFullscreen?.call();
            return KeyEventResult.handled;
          case LogicalKeyboardKey.escape:
            widget.onBack();
            return KeyEventResult.handled;
          default:
            return KeyEventResult.ignored;
        }
      },
      child: widget.child,
    );
  }
}
