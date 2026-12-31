import 'dart:ui';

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

/// 首页：电影感清晰 Hero 轮播（柔焦背景 + 原比例高清海报）+ 多分类海量横向 Rail。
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
      if (state.homeItems.isEmpty && !state.homeLoading) {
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: TVBoxColors.accent),
            SizedBox(height: 14),
            Text(
              '正在快速加载首批片源…',
              style: TextStyle(color: TVBoxColors.textSecondary, fontSize: 13),
            ),
          ],
        ),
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
            FilledButton(
              onPressed: () => state.loadHome(forceRemote: true),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    final withPoster = items.where((v) => v.poster.isNotEmpty).toList();
    final heroItems = (withPoster.isNotEmpty ? withPoster : items)
        .take(6)
        .toList();

    final viewportHeight = MediaQuery.sizeOf(context).height;
    final heroHeight = (viewportHeight * 0.58).clamp(420.0, 540.0);

    // 追剧列表中有更新的优先展示在顶部 Rail
    final updatedFollowing = state.following
        .where((e) => e.hasUpdate)
        .map((e) => e.item)
        .toList();

    return ListView(
      controller: _scrollCtrl,
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        // 电影感清晰 Hero 轮播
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
        // 追剧有更新优先提示行
        if (updatedFollowing.isNotEmpty)
          _buildRow(state, '追剧有更新', updatedFollowing),
        // 多分类横向 Rail（来自本地 SQLite 索引 + 后台增量刷新）
        _buildRow(state, '热门推荐', items.take(24).toList()),
        if (state.homeMovies.isNotEmpty)
          _buildRow(state, '热门电影', state.homeMovies),
        if (state.homeDramas.isNotEmpty)
          _buildRow(state, '热播剧集', state.homeDramas),
        if (state.homeVariety.isNotEmpty)
          _buildRow(state, '精选综艺', state.homeVariety),
        if (state.homeAnime.isNotEmpty)
          _buildRow(state, '人气动漫', state.homeAnime),
      ],
    );
  }

  Widget _buildRow(AppState state, String title, List<VideoItem> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SectionRow(
      title: title,
      loading: false,
      children: items
          .map(
            (v) => VideoCard(
              item: v,
              hasUpdate: state.hasUpdate(v),
              onTap: () => _openDetail(v),
              onHide: () => state.hideItem(v),
            ),
          )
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

/// 清晰电影感 Hero 卡片：
/// - 若源提供横版 `slidePoster` 则全幅清晰展示；
/// - 否则底层采用 `ImageFilter.blur` 柔焦氛围背景 + 右侧原比例高清 2:3 实体海报卡，
///   彻底避免低分辨率竖图强行拉伸导致的模糊。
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
    final state = context.watch<AppState>();
    final item = widget.item;
    final hasSlide = item.slidePoster.trim().startsWith('http');
    final isFav = state.isFavorite(item);

    return Stack(
      fit: StackFit.expand,
      children: [
        // 底层背景：有横版 slidePoster 用清晰全幅；否则用柔焦氛围模糊背景
        if (hasSlide)
          V8PosterImage(
            imageUrl: item.slidePoster,
            fit: BoxFit.cover,
            showFallbackIcon: false,
          )
        else
          ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Transform.scale(
                scale: 1.15,
                child: V8PosterImage(
                  imageUrl: item.poster,
                  fallbackUrls: item.fallbackPosters,
                  fit: BoxFit.cover,
                  showFallbackIcon: false,
                ),
              ),
            ),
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
                TVBoxColors.background.withValues(alpha: 0.52),
                TVBoxColors.background.withValues(alpha: 0.25),
              ],
            ),
          ),
        ),
        // 顶部/底部渐变无缝融入背景
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.5, 1.0],
              colors: [
                Colors.black.withValues(alpha: 0.45),
                Colors.transparent,
                TVBoxColors.background,
              ],
            ),
          ),
        ),
        // 主体内容：左侧信息与按钮 + 右侧清晰原比例实体海报
        Padding(
          padding: const EdgeInsets.fromLTRB(56, 76, 72, 42),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 38,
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
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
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
                              horizontal: 24,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onPressed: _quickPlay,
                        ),
                        FilledButton.icon(
                          icon: const Icon(
                            Icons.info_outline_rounded,
                            size: 20,
                          ),
                          label: const Text(
                            '更多信息',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.22,
                            ),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onPressed: () => _openDetail(item),
                        ),
                        FilledButton.icon(
                          icon: Icon(
                            isFav ? Icons.check_rounded : Icons.add_rounded,
                            size: 20,
                          ),
                          label: Text(
                            isFav ? '已收藏' : '我的片单',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: isFav
                                ? TVBoxColors.accent.withValues(alpha: 0.85)
                                : Colors.white.withValues(alpha: 0.16),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onPressed: () => state.toggleFavorite(item),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // 右侧原比例高清 2:3 实体海报卡（仅在无横版 slidePoster 时展示）
              if (!hasSlide && item.poster.isNotEmpty) ...[
                const SizedBox(width: 40),
                GestureDetector(
                  onTap: () => _openDetail(item),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Container(
                      width: 210,
                      height: 315,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.72),
                            blurRadius: 32,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10.5),
                        child: V8PosterImage(
                          imageUrl: item.poster,
                          fallbackUrls: item.fallbackPosters,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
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
