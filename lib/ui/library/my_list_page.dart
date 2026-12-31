import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';
import '../widgets/poster_image.dart';

/// 我的片单：集中管理「追剧（带更新高亮）」「收藏」「已隐藏（支持取消隐藏恢复）」。
class MyListPage extends StatefulWidget {
  const MyListPage({super.key});

  @override
  State<MyListPage> createState() => _MyListPageState();
}

class _MyListPageState extends State<MyListPage> {
  int _tab = 0; // 0: 追剧, 1: 收藏, 2: 已隐藏

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final tabs = [
      ('追剧', state.following.length, state.followingUpdateCount),
      ('收藏', state.favorites.length, 0),
      ('已隐藏', state.hiddenItems.length, 0),
    ];

    return ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: const EdgeInsets.only(top: 64),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 12, 36, 12),
              child: Row(
                children: [
                  const Text(
                    '我的片单',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 28),
                  ...List.generate(tabs.length, (i) {
                    final (label, count, badge) = tabs[i];
                    final active = _tab == i;
                    return Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: ChoiceChip(
                        selected: active,
                        selectedColor: TVBoxColors.accent,
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('$label ($count)'),
                            if (badge > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? Colors.white
                                      : TVBoxColors.accent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$badge 更新',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: active
                                        ? TVBoxColors.accent
                                        : Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        labelStyle: TextStyle(
                          color: active
                              ? Colors.white
                              : TVBoxColors.textSecondary,
                        ),
                        onSelected: (_) => setState(() => _tab = i),
                      ),
                    );
                  }),
                ],
              ),
            ),
            Expanded(
              child: switch (_tab) {
                0 => _buildFollowing(state),
                1 => _buildFavorites(state),
                _ => _buildHidden(state),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFollowing(AppState state) {
    final list = state.following;
    if (list.isEmpty) {
      return const Center(
        child: Text(
          '还没有追剧记录，可在任意影片详情页点击「追剧」，有新集更新时将自动提醒',
          style: TextStyle(color: TVBoxColors.textSecondary),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(36, 8, 36, 36),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 176,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.66,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final entry = list[i];
        final displayItem = entry.latestRemarks.isNotEmpty
            ? VideoItem(
                id: entry.item.id,
                title: entry.item.title,
                typeId: entry.item.typeId,
                typeName: entry.item.typeName,
                poster: entry.item.poster,
                slidePoster: entry.item.slidePoster,
                remarks: entry.latestRemarks,
                year: entry.item.year,
                area: entry.item.area,
                rating: entry.item.rating,
                sourceId: entry.item.sourceId,
              )
            : entry.item;
        return PosterCard(
          item: displayItem,
          hasUpdate: entry.hasUpdate,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => DetailPage(item: displayItem)),
          ),
        );
      },
    );
  }

  Widget _buildFavorites(AppState state) {
    final list = state.favorites;
    if (list.isEmpty) {
      return const Center(
        child: Text(
          '还没有收藏影片，可在首页或详情页点击「收藏」加入我的片单',
          style: TextStyle(color: TVBoxColors.textSecondary),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(36, 8, 36, 36),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 176,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.66,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final v = list[i];
        return PosterCard(
          item: v,
          hasUpdate: state.hasUpdate(v),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => DetailPage(item: v))),
        );
      },
    );
  }

  Widget _buildHidden(AppState state) {
    final list = state.hiddenItems;
    if (list.isEmpty) {
      return const Center(
        child: Text(
          '隐藏列表为空；已看完或不想看到的剧可标记「隐藏」，将自动从首页、分类与搜索中过滤',
          style: TextStyle(color: TVBoxColors.textSecondary),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(36, 8, 36, 36),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final v = list[i];
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: TVBoxColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: TVBoxColors.divider),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 48,
                  height: 68,
                  child: V8PosterImage(
                    imageUrl: v.poster,
                    fallbackIconSize: 20,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (v.year.isNotEmpty) v.year,
                        if (v.typeName.isNotEmpty) v.typeName,
                        if (v.remarks.isNotEmpty) v.remarks,
                      ].join(' · '),
                      style: const TextStyle(
                        fontSize: 12,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.visibility_rounded, size: 16),
                label: const Text('取消隐藏'),
                onPressed: () => state.unhideItem(v.title),
              ),
            ],
          ),
        );
      },
    );
  }
}
