import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../main_shell.dart';
import '../widgets/cards.dart';
import '../widgets/section_row.dart';

/// 首页：Hero 轮播 + 横向行。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _pageCtrl = PageController();
  int _current = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (state.homeItems.isEmpty) {
        state.loadHome();
      }
    });
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final items = state.homeItems;

    if (state.homeLoading && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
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

    final heroItems = items.take(8).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        // Hero 轮播
        SizedBox(
          height: 360,
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageCtrl,
                itemCount: heroItems.length,
                onPageChanged: (i) => setState(() => _current = i),
                itemBuilder: (_, i) => _HeroCard(item: heroItems[i]),
              ),
              // 轮播指示点
              Positioned(
                bottom: 12,
                left: 0,
                right: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(heroItems.length, (i) {
                    final active = i == _current;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: active ? 20 : 8,
                      height: 6,
                      decoration: BoxDecoration(
                        color: active
                            ? TVBoxColors.accent
                            : Colors.white.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 横向行
        _buildRow('热门推荐', items.take(20).toList()),
        _buildRow('近期更新', items.skip(20).take(20).toList()),
      ],
    );
  }

  Widget _buildRow(String title, List<VideoItem> items) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }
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
  // 通过全局 context 跳转
  final context = navigatorKey.currentContext!;
  Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => DetailPage(item: item)));
}

/// Hero 卡片：大背景海报 + 渐变遮罩 + 标题/播放按钮。
class _HeroCard extends StatelessWidget {
  final VideoItem item;

  const _HeroCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        CachedNetworkImage(
          imageUrl: item.poster,
          fit: BoxFit.cover,
          placeholder: (_, __) => Container(color: TVBoxColors.surfaceHigh),
          errorWidget: (_, __, ___) =>
              Container(color: TVBoxColors.surfaceHigh),
        ),
        // 渐变遮罩
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.2),
                Colors.black.withValues(alpha: 0.8),
              ],
            ),
          ),
        ),
        Positioned(
          left: 48,
          right: 48,
          bottom: 48,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (item.year.isNotEmpty) _tag(item.year),
                  if (item.area.isNotEmpty) _tag(item.area),
                  if (item.typeName.isNotEmpty) _tag(item.typeName),
                  if (item.remarks.isNotEmpty) _tag(item.remarks),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: const Text('立即播放'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
                onPressed: () => _openDetail(item),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tag(String text) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }
}
