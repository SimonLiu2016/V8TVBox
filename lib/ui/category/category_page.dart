import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';

/// 分类浏览页：内联子分类筛选条 + 竖向海报网格 + 无限滚动（无重复 AppBar）。
class CategoryPage extends StatefulWidget {
  final int parentId;
  final String title;

  const CategoryPage({super.key, required this.parentId, required this.title});

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  final _scroll = ScrollController();
  List<VideoItem> _items = [];
  int _page = 1;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;
  int? _subCategoryId;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (state.categories.isEmpty) state.loadCategories();
      _load();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _items = [];
      _page = 1;
      _hasMore = true;
    });
    await _fetch();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    await _fetch();
  }

  Future<void> _fetch() async {
    final state = context.read<AppState>();
    final categoryId = _subCategoryId ?? widget.parentId;
    final result = await state.fetchCategory(categoryId, page: _page);
    if (!mounted) return;
    setState(() {
      _items = [..._items, ...result.items];
      _page++;
      _hasMore = result.items.length >= 20;
      _loading = false;
      if (result.items.isEmpty && _items.isEmpty) {
        _error = result.allFailed ? '所有源均不可用' : '暂无内容';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final children = state.childrenOf(widget.parentId);
    final subs = children.where((c) => c.id != widget.parentId).toList();

    return ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: const EdgeInsets.only(top: 64),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 内联标题与子分类筛选条
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 12, 36, 8),
              child: Row(
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 24),
                  if (subs.isNotEmpty)
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: subs.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final active =
                                (i == 0 && _subCategoryId == null) ||
                                (i > 0 && _subCategoryId == subs[i - 1].id);
                            return ChoiceChip(
                              label: Text(i == 0 ? '全部' : subs[i - 1].name),
                              selected: active,
                              selectedColor: TVBoxColors.accent,
                              labelStyle: TextStyle(
                                fontSize: 12,
                                color: active
                                    ? Colors.white
                                    : TVBoxColors.textSecondary,
                              ),
                              onSelected: (_) {
                                setState(() {
                                  _subCategoryId = i == 0
                                      ? null
                                      : subs[i - 1].id;
                                });
                                _load();
                              },
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: TVBoxColors.accent),
      );
    }
    if (_error != null && _items.isEmpty) {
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
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(36, 12, 36, 36),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 176,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.66,
      ),
      itemCount: _items.length + (_hasMore ? 4 : 0),
      itemBuilder: (_, i) {
        if (i >= _items.length) {
          return const Center(
            child: CircularProgressIndicator(color: TVBoxColors.accent),
          );
        }
        final v = _items[i];
        return PosterCard(
          item: v,
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => DetailPage(item: v))),
        );
      },
    );
  }
}
