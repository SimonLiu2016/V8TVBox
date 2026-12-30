import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/maccms_client.dart';
import '../../models/models.dart';
import '../../services/player_window_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../main_shell.dart';
import '../widgets/cards.dart';
import '../widgets/poster_image.dart';
import '../widgets/section_row.dart';

/// 首页：Netflix 风格全幅 Hero 轮播 + 多分类横向海报 Rail。
class HomePage extends StatefulWidget {
  final ValueChanged<double>? onScrollOffset;

  const HomePage({super.key, this.onScrollOffset});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _scrollCtrl = ScrollController();
  final _pageCtrl = PageController();
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(() {
      if (_scrollCtrl.hasClients) {
        widget.onScrollOffset?.call(_scrollCtrl.offset);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (state.homeItems.isEmpty) {
        state.loadHome();
      }
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final items = state.homeItems;

    if (state.homeLoading && items.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: TVBoxColors.accent),
      );
    }

    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              state.homeError ?? '暂无内容',
              style: const TextStyle(color: TVBoxColors.textSecondary),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: state.loadHome, child: const Text('重试')),
          ],
        ),
      );
    }

    // 优先挑选带海报的条目展示在 Hero 区
    final withPoster = items.where((v) => v.poster.isNotEmpty).toList();
    final heroItems = (withPoster.isNotEmpty ? withPoster : items)
        .take(6)
        .toList();

    final movieItems = items
        .where((v) => v.typeName.contains('片') || v.typeName.contains('电影'))
        .take(20)
        .toList();
    final dramaItems = items
        .where((v) => v.typeName.contains('剧'))
        .take(20)
        .toList();
    final animeVarietyItems = items
        .where(
          (v) =>
              v.typeName.contains('动漫') ||
              v.typeName.contains('动画') ||
              v.typeName.contains('综艺'),
        )
        .take(20)
        .toList();

    final viewportHeight = MediaQuery.sizeOf(context).height;
    final heroHeight = (viewportHeight * 0.64).clamp(440.0, 620.0);

    return ListView(
      controller: _scrollCtrl,
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        // 全幅 Netflix Hero 轮播（顶栏透明悬浮于其上方）
        SizedBox(
          height: heroHeight,
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageCtrl,
                itemCount: heroItems.length,
                onPageChanged: (i) => setState(() => _current = i),
                itemBuilder: (_, i) => _HeroCard(item: heroItems[i]),
              ),
              // 左右切换按钮
              if (heroItems.length > 1) ...[
                Positioned(
                  left: 12,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: IconButton(
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        size: 36,
                        color: Colors.white70,
                      ),
                      onPressed: () {
                        final prev =
                            (_current - 1 + heroItems.length) %
                            heroItems.length;
                        _pageCtrl.animateToPage(
                          prev,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                        );
                      },
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: IconButton(
                      icon: const Icon(
                        Icons.chevron_right_rounded,
                        size: 36,
                        color: Colors.white70,
                      ),
                      onPressed: () {
                        final next = (_current + 1) % heroItems.length;
                        _pageCtrl.animateToPage(
                          next,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                        );
                      },
                    ),
                  ),
                ),
              ],
              // 轮播指示点
              Positioned(
                bottom: 20,
                right: 48,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(heroItems.length, (i) {
                    final active = i == _current;
                    return GestureDetector(
                      onTap: () => _pageCtrl.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOut,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: active ? 22 : 8,
                        height: 4,
                        decoration: BoxDecoration(
                          color: active
                              ? TVBoxColors.accent
                              : Colors.white.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
        // 多分类横向 Rail
        _buildRow('热门推荐', items.take(20).toList()),
        if (movieItems.isNotEmpty) _buildRow('热门电影', movieItems),
        if (dramaItems.isNotEmpty) _buildRow('热播剧集', dramaItems),
        if (animeVarietyItems.isNotEmpty) _buildRow('动漫与综艺', animeVarietyItems),
        _buildRow('近期更新', items.skip(20).take(20).toList()),
      ],
    );
  }

  Widget _buildRow(String title, List<VideoItem> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SectionRow(
      title: title,
      loading: false,
      children: items
          .map((v) => VideoCard(item: v, onTap: () => _openDetail(v)))
          .toList(),
    );
  }
}

void _openDetail(VideoItem item) {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => DetailPage(item: item)));
}

/// Hero 卡片：大背景海报 + 左侧暗角 & 底部无缝背景渐变 + 立即播放/更多信息双按钮。
class _HeroCard extends StatefulWidget {
  final VideoItem item;

  const _HeroCard({required this.item});

  @override
  State<_HeroCard> createState() => _HeroCardState();
}

class _HeroCardState extends State<_HeroCard> {
  bool _launching = false;

  Future<void> _quickPlay() async {
    if (_launching) return;
    setState(() => _launching = true);
    try {
      final state = context.read<AppState>();
      var src = state.sources
          .where((s) => s.id == widget.item.sourceId)
          .cast<Source?>()
          .firstWhere((s) => s != null && s.enabled, orElse: () => null);
      src ??= state.enabledSources.firstOrNull;
      if (src == null) {
        _openDetail(widget.item);
        return;
      }
      final raw = await state.fetchDetail(src, widget.item.id);
      final sources = parsePlaySources(
        playUrl: raw.playUrl,
        playFrom: raw.playFrom,
        playNote: raw.playNote,
      );
      if (!mounted) return;
      if (sources.isEmpty || sources.first.episodes.isEmpty) {
        _openDetail(widget.item);
        return;
      }
      final detail = raw.copyWith(playSources: sources);
      await PlayerWindowService.open(
        context: context,
        detail: detail,
        source: sources.first,
        episode: sources.first.episodes.first,
        allSources: sources,
        initialSourceIndex: 0,
      );
    } catch (_) {
      if (mounted) _openDetail(widget.item);
    } finally {
      if (mounted) setState(() => _launching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Stack(
      fit: StackFit.expand,
      children: [
        V8PosterImage(
          imageUrl: item.poster,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.25),
          showFallbackIcon: false,
        ),
        // 左侧电影感暗角渐变
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              stops: const [0.0, 0.55, 1.0],
              colors: [
                TVBoxColors.background.withValues(alpha: 0.92),
                TVBoxColors.background.withValues(alpha: 0.42),
                Colors.transparent,
              ],
            ),
          ),
        ),
        // 底部无缝融入页面背景
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.55, 1.0],
              colors: [
                Colors.black.withValues(alpha: 0.35),
                Colors.transparent,
                TVBoxColors.background,
              ],
            ),
          ),
        ),
        // 左下角标题、元数据与双操作按钮
        Positioned(
          left: 48,
          right: 48,
          bottom: 48,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    shadows: [Shadow(blurRadius: 14, color: Colors.black)],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (item.rating.isNotEmpty && item.rating != '0.0')
                      _tag('★ ${item.rating}', highlight: true),
                    if (item.year.isNotEmpty) _tag(item.year),
                    if (item.area.isNotEmpty) _tag(item.area),
                    if (item.typeName.isNotEmpty) _tag(item.typeName),
                    if (item.remarks.isNotEmpty) _tag(item.remarks),
                  ],
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    FilledButton.icon(
                      icon: _launching
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : const Icon(Icons.play_arrow_rounded, size: 24),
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
                          horizontal: 26,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      onPressed: _quickPlay,
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      icon: const Icon(Icons.info_outline_rounded, size: 20),
                      label: const Text(
                        '更多信息',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.22),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      onPressed: () => _openDetail(item),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tag(String text, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: highlight
            ? TVBoxColors.accent.withValues(alpha: 0.85)
            : Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          color: Colors.white,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
