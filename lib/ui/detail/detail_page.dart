import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/maccms_client.dart';
import '../../models/models.dart';
import '../../services/player_window_service.dart';
import '../../services/window_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/poster_image.dart';

/// 独立沉浸式详情页：无标题栏顶栏 + 电影感背景海报 + 完整元数据 + 内联线路/选集网格。
class DetailPage extends StatefulWidget {
  final VideoItem item;

  const DetailPage({super.key, required this.item});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  VideoDetail? _detail;
  bool _loading = true;
  String? _error;
  int _sourceIdx = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final state = context.read<AppState>();
    var src = state.sources
        .where((s) => s.id == widget.item.sourceId)
        .cast<Source?>()
        .firstWhere((s) => s != null && s.enabled, orElse: () => null);
    src ??= state.enabledSources.firstOrNull;
    if (src == null) {
      setState(() {
        _loading = false;
        _error = '无可用源';
      });
      return;
    }
    try {
      final raw = await state.fetchDetail(src, widget.item.id);
      final sources = parsePlaySources(
        playUrl: raw.playUrl,
        playFrom: raw.playFrom,
        playNote: raw.playNote,
      );
      if (!mounted) return;
      setState(() {
        _detail = raw.copyWith(playSources: sources);
        _sourceIdx = 0;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final posterUrl = (_detail != null && _detail!.poster.isNotEmpty)
        ? _detail!.poster
        : item.poster;
    final leftInset = Platform.isMacOS ? 80.0 : 16.0;

    return Scaffold(
      backgroundColor: TVBoxColors.background,
      body: Stack(
        children: [
          // 顶部沉浸式背景海报
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 460,
            child: Stack(
              fit: StackFit.expand,
              children: [
                V8PosterImage(
                  imageUrl: posterUrl,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -0.25),
                  showFallbackIcon: false,
                ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 0.55, 1.0],
                      colors: [
                        TVBoxColors.background.withValues(alpha: 0.55),
                        TVBoxColors.background.withValues(alpha: 0.78),
                        TVBoxColors.background,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 正文内容
          Positioned.fill(
            child: Column(
              children: [
                // 无标题栏顶栏（含红黄绿交通灯安全区 + 窗口拖拽）
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onPanStart: (_) => WindowService.startDrag(),
                  onDoubleTap: WindowService.toggleZoom,
                  child: Container(
                    height: 60,
                    padding: EdgeInsets.only(left: leftInset, right: 24),
                    child: Row(
                      children: [
                        TextButton.icon(
                          icon: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          label: const Text(
                            '返回',
                            style: TextStyle(color: Colors.white, fontSize: 14),
                          ),
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.1,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(child: _content(posterUrl)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(String posterUrl) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: TVBoxColors.accent),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              style: const TextStyle(color: TVBoxColors.textSecondary),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final d = _detail!;
    final hasSources = d.playSources.isNotEmpty;
    final activeSource = hasSources
        ? d.playSources[_sourceIdx.clamp(0, d.playSources.length - 1)]
        : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(40, 16, 40, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 头部：海报 + 核心元数据 + 播放操作
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 196,
                  height: 290,
                  child: V8PosterImage(imageUrl: posterUrl),
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.title,
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                    if (d.subTitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          d.subTitle,
                          style: const TextStyle(
                            fontSize: 14,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (d.rating.isNotEmpty && d.rating != '0.0')
                          _meta('★ ${d.rating}', highlight: true),
                        _meta(d.year),
                        _meta(d.area),
                        _meta(d.lang),
                        _meta(d.typeName),
                        _meta(d.remarks),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.play_arrow_rounded, size: 24),
                          label: const Text(
                            '立即播放',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 28,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onPressed: _playFirst,
                        ),
                        const SizedBox(width: 12),
                        if (hasSources)
                          Text(
                            '共 ${d.playSources.length} 条线路 · 独立窗口播放',
                            style: const TextStyle(
                              fontSize: 12,
                              color: TVBoxColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (d.blurb.isNotEmpty) ...[
                      Text(
                        d.blurb,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.6,
                          color: TVBoxColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (d.director.isNotEmpty) _info('导演', d.director),
                    if (d.actor.isNotEmpty) _info('主演', d.actor),
                  ],
                ),
              ),
            ],
          ),
          // 内联线路与选集网格
          if (hasSources && activeSource != null) ...[
            const SizedBox(height: 36),
            const Divider(color: TVBoxColors.divider),
            const SizedBox(height: 20),
            Row(
              children: [
                const Text(
                  '选集播放',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List.generate(d.playSources.length, (i) {
                        final active = i == _sourceIdx;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(d.playSources[i].name),
                            selected: active,
                            selectedColor: TVBoxColors.accent,
                            labelStyle: TextStyle(
                              color: active
                                  ? Colors.white
                                  : TVBoxColors.textSecondary,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                            onSelected: (_) => setState(() => _sourceIdx = i),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: List.generate(activeSource.episodes.length, (i) {
                final ep = activeSource.episodes[i];
                return SizedBox(
                  width: 112,
                  height: 40,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: TVBoxColors.surface,
                      side: const BorderSide(color: TVBoxColors.divider),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    onPressed: () => _openPlayer(d, activeSource, ep),
                    child: Text(
                      ep.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                );
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _meta(String text, {bool highlight = false}) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: highlight
            ? TVBoxColors.accent.withValues(alpha: 0.85)
            : TVBoxColors.surfaceHigh,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: Colors.white),
      ),
    );
  }

  Widget _info(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label：',
              style: const TextStyle(
                color: TVBoxColors.textSecondary,
                fontSize: 13,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  void _playFirst() {
    final d = _detail!;
    if (d.playSources.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('该视频暂无可用播放源')));
      return;
    }
    final src = d.playSources[_sourceIdx.clamp(0, d.playSources.length - 1)];
    if (src.episodes.isEmpty) return;
    _openPlayer(d, src, src.episodes.first);
  }

  void _openPlayer(VideoDetail d, PlaySource src, Episode ep) {
    final srcIdx = d.playSources.indexOf(src);
    PlayerWindowService.open(
      context: context,
      detail: d,
      source: src,
      episode: ep,
      allSources: d.playSources,
      initialSourceIndex: srcIdx < 0 ? 0 : srcIdx,
    );
  }
}
