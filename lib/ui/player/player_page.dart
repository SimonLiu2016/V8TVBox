import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/playback.dart';
import '../../state/playback_store.dart';
import '../../theme/app_theme.dart';

/// 切换原生窗口全屏（macOS 走 media_kit_video 的 MethodChannel；其他桌面/移动端保持空实现）。
Future<void> _setNativeFullscreen(bool fullscreen) async {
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

/// 播放页：全屏覆盖层。
class PlayerPage extends StatefulWidget {
  final VideoDetail detail;
  final PlaySource source;
  final Episode episode;
  final Source? src;

  /// 全部可用线路（用于在播放页内切换线路）；未提供时只使用 [source]。
  final List<PlaySource>? allSources;

  /// [source] 在 [allSources] 中的下标。
  final int initialSourceIndex;

  const PlayerPage({
    super.key,
    required this.detail,
    required this.source,
    required this.episode,
    this.src,
    this.allSources,
    this.initialSourceIndex = 0,
  });

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlayerController _pc;
  final PlayUrlResolver _resolver = PlayUrlResolver();

  bool _controlsVisible = true;
  bool _loading = true;
  String? _error;
  double _position = 0;
  double _duration = 0;
  bool _playing = false;
  double _volume = 1.0;
  double _rate = 1.0;
  bool _showDrawer = false;
  late int _sourceIndex;
  int _currentEpIndex = 0;
  bool _resumePromptShown = false;
  bool _isFullscreen = false;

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
    _sourceIndex = widget.initialSourceIndex.clamp(0, _sources.length - 1);
    final eps = _currentSource.episodes;
    _currentEpIndex = eps.indexWhere((e) => e.url == widget.episode.url);
    if (_currentEpIndex < 0) _currentEpIndex = 0;
    _subscribe();
    _start();
  }

  void _subscribe() {
    _pc.positionStream.listen((d) {
      if (!mounted) return;
      setState(() => _position = d.inMilliseconds / 1000);
      context.read<PlaybackStore>().update(_progressKey, _position, _duration);
    });
    _pc.durationStream.listen((d) {
      if (!mounted) return;
      setState(() => _duration = d.inMilliseconds / 1000);
    });
    _pc.playingStream.listen((p) {
      if (!mounted) return;
      setState(() => _playing = p);
    });
    _pc.completedStream.listen((c) async {
      if (c && mounted) {
        await context.read<PlaybackStore>().clear(_progressKey);
      }
    });
  }

  Future<void> _start() async {
    final store = context.read<PlaybackStore>();
    final resume = store.resumePosition(_progressKey) ?? 0;
    if (resume > 5 && !_resumePromptShown) {
      _resumePromptShown = true;
      final ok = await _showResumeDialog(resume);
      if (!mounted) return;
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
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('继续播放'),
          ),
        ],
      ),
    );
  }

  Future<void> _doPlay({bool resume = false, double position = 0}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final resolved = await _resolver.resolve(_currentEp);
    if (!mounted) return;
    if (!resolved.ok) {
      setState(() {
        _loading = false;
        _error = resolved.error;
      });
      return;
    }
    await _pc.play(resolved.url, resume: resume, position: position);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _playing = true;
    });
  }

  String _fmt(double s) {
    final d = Duration(seconds: s.round());
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  void dispose() {
    final store = context.read<PlaybackStore>();
    store.flush(_progressKey, _position);
    _pc.dispose();
    super.dispose();
  }

  Future<void> _toggleFullscreen() async {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    await _setNativeFullscreen(next);
  }

  Future<void> _onBack() async {
    if (_isFullscreen) {
      setState(() => _isFullscreen = false);
      await _setNativeFullscreen(false);
      return;
    }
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
        body: Stack(
          children: [
            // 视频层
            Center(
              child: Video(
                controller: _pc.controller,
                controls: NoVideoControls,
              ),
            ),
            // 加载指示
            if (_loading) const Center(child: CircularProgressIndicator()),
            // 错误
            if (_error != null) _buildError(),
            // 控制层
            if (_controlsVisible) _buildControls(),
            // 选集抽屉
            if (_showDrawer) _buildDrawer(),
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    final hasOtherLines = _sources.length > 1;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Colors.white, size: 48),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 16),
          if (hasOtherLines || _currentSource.episodes.length > 1)
            FilledButton(
              onPressed: () => setState(() => _showDrawer = true),
              child: Text(hasOtherLines ? '切换其他线路' : '选择其他分集'),
            ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => setState(() => _controlsVisible = false),
        child: Container(
          color: Colors.black.withValues(alpha: 0.4),
          child: Column(
            children: [
              // 顶部栏
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    onPressed: _onBack,
                  ),
                  Expanded(
                    child: Text(
                      widget.detail.title,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${_currentSource.name} · ${_currentEp.name}',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(width: 16),
                ],
              ),
              const Spacer(),
              // 进度条
              Slider(
                value: _duration > 0 ? _position.clamp(0, _duration) : 0,
                max: _duration > 0 ? _duration : 1,
                onChanged: (v) {
                  setState(() => _position = v);
                  _pc.seek(Duration(seconds: v.round()));
                },
                activeColor: TVBoxColors.accent,
              ),
              // 底部控件
              Row(
                children: [
                  IconButton(
                    icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                    color: Colors.white,
                    onPressed: _pc.togglePlay,
                  ),
                  Text(
                    '${_fmt(_position)} / ${_fmt(_duration)}',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const Spacer(),
                  _iconBtn(Icons.speed, '${_rate}x', _toggleRate),
                  _iconBtn(
                    _volume > 0 ? Icons.volume_up : Icons.volume_off,
                    null,
                    _toggleMute,
                  ),
                  _iconBtn(Icons.picture_in_picture, null, () {
                    _pc.setKeepOpen(true);
                  }),
                  _iconBtn(
                    Icons.playlist_play,
                    null,
                    () => setState(() => _showDrawer = true),
                  ),
                  _iconBtn(
                    _isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    null,
                    _toggleFullscreen,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconBtn(IconData icon, String? label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white),
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(label, style: const TextStyle(color: Colors.white)),
              ),
          ],
        ),
      ),
    );
  }

  void _toggleRate() {
    _rate = _rate >= 2.0 ? 0.5 : _rate + 0.25;
    _pc.setRate(_rate);
    setState(() {});
  }

  void _toggleMute() {
    _volume = _volume > 0 ? 0 : 1;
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
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_sources.length > 1) ...[
                      const Text(
                        '线路',
                        style: TextStyle(color: Colors.white, fontSize: 16),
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
                      const SizedBox(height: 12),
                      const Divider(),
                    ],
                    Text(
                      '选集 · ${_currentSource.name}',
                      style: const TextStyle(color: Colors.white, fontSize: 16),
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
                                  selectedColor: TVBoxColors.accent,
                                  title: Text(
                                    ep.name,
                                    style: const TextStyle(color: Colors.white),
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

/// 播放器快捷键：空格播放/暂停、左右 ±10s、F 全屏、Esc 退出全屏/返回。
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
