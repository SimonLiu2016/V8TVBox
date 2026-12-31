import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/adult_classifier.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';

/// 分类浏览页：优先从本地 SQLite 索引海量分页展示（自动过滤隐藏剧），并支持子分类筛选与远程补拉。
class CategoryPage extends StatefulWidget {
  final int parentId;
  final String categoryGroup;
  final String title;

  const CategoryPage({
    super.key,
    required this.parentId,
    required this.categoryGroup,
    required this.title,
  });

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  static const int _pageSize = 60;

  final _scroll = ScrollController();
  List<VideoItem> _items = [];
  List<String> _subTypes = [];
  String? _selectedSubType;
  int _offset = 0;
  int _remotePage = 1;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitial());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 360) {
      _loadMore();
    }
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
      _items = [];
      _offset = 0;
      _remotePage = 1;
      _hasMore = true;
    });
    final state = context.read<AppState>();
    final subs = await state.localSubTypes(widget.categoryGroup);
    if (!mounted) return;
    setState(() => _subTypes = subs);
    await _fetchNextPage();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    await _fetchNextPage();
  }

  Future<void> _fetchNextPage() async {
    final state = context.read<AppState>();
    // 1. 先查本地 SQLite 索引（毫秒级，已自动排除隐藏剧）
    final localBatch = await state.queryLocalCategory(
      categoryGroup: widget.categoryGroup,
      subTypeKeyword: _selectedSubType,
      limit: _pageSize,
      offset: _offset,
    );
    if (!mounted) return;

    if (localBatch.isNotEmpty) {
      setState(() {
        _items = [..._items, ...localBatch];
        _offset += localBatch.length;
        _hasMore = localBatch.length >= _pageSize;
        _loading = false;
      });
      return;
    }

    // 2. 若本地该分类暂无更多数据，回退远程拉取并回写本地索引
    final remote = await state.fetchCategory(
      widget.parentId,
      page: _remotePage,
    );
    if (!mounted) return;
    final filtered = remote.items.where((v) {
      if (_selectedSubType != null && !v.typeName.contains(_selectedSubType!)) {
        return false;
      }
      return v.categoryGroup == widget.categoryGroup ||
          widget.categoryGroup == 'other';
    }).toList();

    setState(() {
      final existingIds = _items.map((e) => '${e.sourceId}:${e.id}').toSet();
      final added = filtered
          .where((v) => !existingIds.contains('${v.sourceId}:${v.id}'))
          .toList();
      _items = [..._items, ...added];
      _remotePage++;
      _hasMore = remote.succeededSources > 0 && added.isNotEmpty;
      _loading = false;
      if (_items.isEmpty) {
        _error = remote.allFailed ? '所有源均不可用' : '暂无内容（后台正在持续采集索引）';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // 过滤内存里刚被隐藏的条目及开启儿童保护后的成人内容
    final visibleItems = _items.where((v) {
      if (state.isHidden(v)) return false;
      if (state.childProtectionEnabled &&
          (v.isAdult ||
              AdultContentClassifier.isAdult(
                title: v.title,
                typeName: v.typeName,
                remarks: v.remarks,
                aiTags: v.aiTags.join(','),
              ))) {
        return false;
      }
      return true;
    }).toList();

    return ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: const EdgeInsets.only(top: 64),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 内联标题、数量与子分类筛选条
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
                  const SizedBox(width: 12),
                  Text(
                    '已展示 ${visibleItems.length} 部',
                    style: const TextStyle(
                      fontSize: 12,
                      color: TVBoxColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 20),
                  if (_subTypes.isNotEmpty)
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _subTypes.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final active =
                                (i == 0 && _selectedSubType == null) ||
                                (i > 0 && _selectedSubType == _subTypes[i - 1]);
                            return ChoiceChip(
                              label: Text(i == 0 ? '全部' : _subTypes[i - 1]),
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
                                  _selectedSubType = i == 0
                                      ? null
                                      : _subTypes[i - 1];
                                });
                                _loadInitial();
                              },
                            );
                          },
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  IconButton(
                    tooltip: '刷新分类列表',
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 20,
                      color: TVBoxColors.textSecondary,
                    ),
                    onPressed: _loadInitial,
                  ),
                ],
              ),
            ),
            Expanded(child: _body(state, visibleItems)),
          ],
        ),
      ),
    );
  }

  Widget _body(AppState state, List<VideoItem> visibleItems) {
    if (_loading && visibleItems.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: TVBoxColors.accent),
      );
    }
    if (_error != null && visibleItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              style: const TextStyle(color: TVBoxColors.textSecondary),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _loadInitial, child: const Text('重试')),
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
      itemCount: visibleItems.length + (_hasMore && _loading ? 4 : 0),
      itemBuilder: (_, i) {
        if (i >= visibleItems.length) {
          return const Center(
            child: CircularProgressIndicator(color: TVBoxColors.accent),
          );
        }
        final v = visibleItems[i];
        return PosterCard(
          item: v,
          hasUpdate: state.hasUpdate(v),
          onHide: () => state.hideItem(v),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => DetailPage(item: v))),
        );
      },
    );
  }
}
