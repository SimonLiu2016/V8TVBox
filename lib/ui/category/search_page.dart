import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';

/// 搜索页：支持「使用本地索引」（默认勾选）+ 7 维标签（频道/题材含伦理与成人/AI 标签/地区/年份/状态/评分）+ 排序。
class SearchPage extends StatefulWidget {
  final String? initialAiTag;
  final bool standalone;

  const SearchPage({super.key, this.initialAiTag, this.standalone = false});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const _categoryOptions = [
    ('', '全部'),
    ('movie', '电影'),
    ('drama', '剧集'),
    ('variety', '综艺'),
    ('anime', '动漫'),
    ('short', '短剧'),
    ('doc', '纪录片'),
    ('sports', '体育'),
  ];

  static const _genreOptions = [
    ('', '全部'),
    ('剧情', '剧情'),
    ('动作', '动作'),
    ('喜剧', '喜剧'),
    ('爱情', '爱情'),
    ('科幻', '科幻'),
    ('悬疑', '悬疑'),
    ('恐怖', '恐怖'),
    ('古装', '古装'),
    ('都市', '都市'),
    ('战争', '战争'),
    ('伦理', '伦理'),
    ('成人', '成人'),
  ];

  static const _areaOptions = [
    ('', '全部'),
    ('中国大陆', '中国大陆'),
    ('中国香港', '中国香港'),
    ('中国台湾', '中国台湾'),
    ('美国', '美国'),
    ('日本', '日本'),
    ('韩国', '韩国'),
    ('英国', '英国'),
    ('泰国', '泰国'),
    ('法国', '法国'),
    ('其他', '其他'),
  ];

  static const _yearOptions = [
    ('', '全部'),
    ('2026', '2026'),
    ('2025', '2025'),
    ('2024', '2024'),
    ('2023', '2023'),
    ('2022', '2022'),
    ('2020s', '2020年代'),
    ('2010s', '2010年代'),
    ('earlier', '更早'),
  ];

  static const _statusOptions = [
    ('', '全部'),
    ('completed', '已完结/全集'),
    ('ongoing', '连载更新中'),
    ('hd', '高清 HD/4K'),
    ('cn', '中字/国语'),
  ];

  static const _ratingOptions = [
    ('0', '全部'),
    ('9.0', '9.0+'),
    ('8.0', '8.0+'),
    ('7.0', '7.0+'),
  ];

  static const _sortOptions = [
    ('latest', '最新更新'),
    ('rating', '评分最高'),
    ('year', '上映年份'),
  ];

  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  String _keyword = '';
  bool _useLocalIndex = true;
  SearchFilter _filter = const SearchFilter();
  bool _showFilters = true;
  List<({String tag, int count})> _topTags = const [];
  bool? _lastChildProtected;
  int _lastTaggedCount = -1;

  bool get _hasActiveQuery => _keyword.isNotEmpty || _filter.hasAny;

  @override
  void initState() {
    super.initState();
    final initTag = widget.initialAiTag?.trim() ?? '';
    if (initTag.isNotEmpty) {
      _filter = SearchFilter(aiTag: initTag);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _doSearch(overrideLocal: true, overrideFilter: _filter);
      });
    }
  }

  Future<void> _loadTopTags(AppState state) async {
    final excludeAdult = state.childProtectionEnabled;
    final tags = await state.catalogDb.topAiTags(
      excludeAdult: excludeAdult,
      limit: 28,
    );
    if (!mounted) return;
    setState(() => _topTags = tags);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _doSearch({
    String? keyword,
    bool? overrideLocal,
    SearchFilter? overrideFilter,
  }) async {
    final kw = (keyword ?? _ctrl.text).trim();
    final useLocal = overrideLocal ?? _useLocalIndex;
    final filter = overrideFilter ?? _filter;
    if (kw.isEmpty && !filter.hasAny) {
      setState(() {
        _keyword = '';
        _useLocalIndex = useLocal;
        _filter = filter;
      });
      context.read<AppState>().clearSearch();
      return;
    }
    _focus.unfocus();
    setState(() {
      _keyword = kw;
      _useLocalIndex = useLocal;
      _filter = filter;
    });
    await context.read<AppState>().search(
      kw,
      useLocalIndex: useLocal,
      filter: filter,
    );
  }

  void _updateFilter(SearchFilter next) {
    _doSearch(overrideFilter: next);
  }

  void _resetFilters() {
    _doSearch(overrideFilter: const SearchFilter());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final childProtected = state.childProtectionEnabled;
    final taggedCount = state.aiTagging.taggedCount;
    if (_lastChildProtected != childProtected ||
        _lastTaggedCount != taggedCount) {
      _lastChildProtected = childProtected;
      _lastTaggedCount = taggedCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadTopTags(state);
      });
    }

    final visibleGenreOptions = childProtected
        ? _genreOptions
              .where((opt) => opt.$1 != '伦理' && opt.$1 != '成人')
              .toList()
        : _genreOptions;
    // 若儿童保护刚被重新开启，自动清除已选的伦理/成人题材或限制级 AI 标签
    const restrictedAiTags = {'成人', '限制级', '伦理', '里番', '福利', '情色', '三级'};
    if (childProtected &&
        (_filter.genre == '伦理' ||
            _filter.genre == '成人' ||
            restrictedAiTags.contains(_filter.aiTag))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _updateFilter(
            _filter.copyWith(
              genre: (_filter.genre == '伦理' || _filter.genre == '成人')
                  ? ''
                  : _filter.genre,
              aiTag: restrictedAiTags.contains(_filter.aiTag)
                  ? ''
                  : _filter.aiTag,
            ),
          );
        }
      });
    }
    final activeCount = _filter.activeCount;

    final aiTagOptions = <(String, String)>[
      ('', '全部'),
      if (_filter.aiTag.isNotEmpty &&
          !_topTags.any((t) => t.tag == _filter.aiTag))
        (_filter.aiTag, '# ${_filter.aiTag}'),
      ..._topTags.map((t) => (t.tag, '${t.tag} (${t.count})')),
    ];

    final content = ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: EdgeInsets.only(top: widget.standalone ? 36 : 64),
        child: Column(
          children: [
            if (widget.standalone)
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 36, 4),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                      tooltip: '返回',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _filter.aiTag.isNotEmpty
                          ? '标签检索 · # ${_filter.aiTag}'
                          : '影片检索',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            // 顶部搜索栏 + 筛选折叠按钮 + 使用本地索引开关
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 14, 36, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: TVBoxColors.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: TVBoxColors.divider),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            color: TVBoxColors.textSecondary,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _ctrl,
                              focusNode: _focus,
                              style: const TextStyle(fontSize: 15),
                              decoration: const InputDecoration(
                                hintText: '搜索片名、主演、导演、类型，或直接点下方标签筛选…',
                                border: InputBorder.none,
                                isDense: true,
                              ),
                              textInputAction: TextInputAction.search,
                              onSubmitted: (v) => _doSearch(keyword: v),
                            ),
                          ),
                          if (_ctrl.text.isNotEmpty || _keyword.isNotEmpty)
                            IconButton(
                              icon: const Icon(
                                Icons.close,
                                size: 18,
                                color: TVBoxColors.textSecondary,
                              ),
                              onPressed: () {
                                _ctrl.clear();
                                _doSearch(keyword: '');
                              },
                            ),
                          FilledButton(
                            onPressed: () => _doSearch(keyword: _ctrl.text),
                            style: FilledButton.styleFrom(
                              backgroundColor: TVBoxColors.accent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 8,
                              ),
                            ),
                            child: const Text('搜索'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // 筛选面板展开/折叠按钮（带激活数徽章）
                  Tooltip(
                    message: _showFilters ? '收起筛选标签' : '展开 6 维筛选面板',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _showFilters = !_showFilters),
                      child: Container(
                        height: 46,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: _filter.hasAny
                              ? TVBoxColors.accent.withValues(alpha: 0.18)
                              : TVBoxColors.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _filter.hasAny
                                ? TVBoxColors.accent
                                : TVBoxColors.divider,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: _filter.hasAny
                                  ? TVBoxColors.accent
                                  : Colors.white70,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              activeCount > 0 ? '筛选 ($activeCount)' : '筛选',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _filter.hasAny
                                    ? TVBoxColors.accent
                                    : Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // 使用本地索引勾选框（默认勾选）
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _doSearch(overrideLocal: !_useLocalIndex),
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: TVBoxColors.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _useLocalIndex
                              ? TVBoxColors.accent.withValues(alpha: 0.6)
                              : TVBoxColors.divider,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: _useLocalIndex,
                            activeColor: TVBoxColors.accent,
                            onChanged: (v) =>
                                _doSearch(overrideLocal: v ?? true),
                          ),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '使用本地索引',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '已索引 ${state.crawler.indexedCount} 部',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: TVBoxColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // 6 维筛选标签区 + 排序
            if (_showFilters)
              Container(
                margin: const EdgeInsets.fromLTRB(36, 0, 36, 8),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  color: TVBoxColors.surface.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: TVBoxColors.divider),
                ),
                child: Column(
                  children: [
                    _filterRow(
                      label: '频道',
                      options: _categoryOptions,
                      selected: _filter.categoryGroup,
                      onPick: (val) =>
                          _updateFilter(_filter.copyWith(categoryGroup: val)),
                      trailing: (_filter.hasAny || _filter.sortBy != 'latest')
                          ? TextButton.icon(
                              icon: const Icon(Icons.refresh_rounded, size: 14),
                              label: const Text(
                                '重置筛选',
                                style: TextStyle(fontSize: 12),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: _resetFilters,
                            )
                          : null,
                    ),
                    const SizedBox(height: 6),
                    _filterRow(
                      label: '题材',
                      options: visibleGenreOptions,
                      selected: _filter.genre,
                      onPick: (val) =>
                          _updateFilter(_filter.copyWith(genre: val)),
                    ),
                    if (aiTagOptions.length > 1) ...[
                      const SizedBox(height: 6),
                      _filterRow(
                        label: 'AI标签',
                        options: aiTagOptions,
                        selected: _filter.aiTag,
                        onPick: (val) => _doSearch(
                          overrideLocal: true,
                          overrideFilter: _filter.copyWith(aiTag: val),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    _filterRow(
                      label: '地区',
                      options: _areaOptions,
                      selected: _filter.area,
                      onPick: (val) =>
                          _updateFilter(_filter.copyWith(area: val)),
                    ),
                    const SizedBox(height: 6),
                    _filterRow(
                      label: '年份',
                      options: _yearOptions,
                      selected: _filter.year,
                      onPick: (val) =>
                          _updateFilter(_filter.copyWith(year: val)),
                    ),
                    const SizedBox(height: 6),
                    _filterRow(
                      label: '状态',
                      options: _statusOptions,
                      selected: _filter.status,
                      onPick: (val) =>
                          _updateFilter(_filter.copyWith(status: val)),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _filterRow(
                            label: '评分',
                            options: _ratingOptions,
                            selected: _filter.minRating == 0
                                ? '0'
                                : _filter.minRating.toStringAsFixed(1),
                            onPick: (val) => _updateFilter(
                              _filter.copyWith(
                                minRating: double.tryParse(val) ?? 0,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        const Text(
                          '排序',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ..._sortOptions.map((opt) {
                          final (val, label) = opt;
                          final active = _filter.sortBy == val;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () =>
                                  _updateFilter(_filter.copyWith(sortBy: val)),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? Colors.white.withValues(alpha: 0.2)
                                      : Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(14),
                                  border: active
                                      ? Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.45,
                                          ),
                                        )
                                      : null,
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: active
                                        ? Colors.white
                                        : TVBoxColors.textSecondary,
                                    fontWeight: active
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ],
                ),
              ),
            // 检索状态条（非阻塞）
            if (state.searchProgressText.isNotEmpty || state.searchStreaming)
              Padding(
                padding: const EdgeInsets.fromLTRB(36, 0, 36, 6),
                child: Row(
                  children: [
                    if (state.searchStreaming) ...[
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: TVBoxColors.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      state.searchProgressText,
                      style: const TextStyle(
                        fontSize: 12,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    if (_useLocalIndex && _keyword.isNotEmpty)
                      TextButton.icon(
                        icon: const Icon(Icons.cloud_outlined, size: 15),
                        label: const Text(
                          '改从远程源实时检索',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () => _doSearch(overrideLocal: false),
                      ),
                  ],
                ),
              ),
            Expanded(child: _body(state)),
          ],
        ),
      ),
    );
    return widget.standalone
        ? Scaffold(backgroundColor: TVBoxColors.background, body: content)
        : content;
  }

  Widget _filterRow({
    required String label,
    required List<(String, String)> options,
    required String selected,
    required ValueChanged<String> onPick,
    Widget? trailing,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: TVBoxColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: options.map((opt) {
                final (value, text) = opt;
                final active = selected == value;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onPick(value),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? TVBoxColors.accent
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        text,
                        style: TextStyle(
                          fontSize: 12,
                          color: active
                              ? Colors.white
                              : TVBoxColors.textSecondary,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _body(AppState state) {
    if (!_hasActiveQuery) {
      if (state.searchHistory.isEmpty) {
        return const Center(
          child: Text(
            '输入片名/主演/导演搜索，或直接点击上方「频道 / 题材 / 地区 / 年份 / 状态 / 评分」组合筛选',
            style: TextStyle(color: TVBoxColors.textSecondary),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(36, 12, 36, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '搜索历史',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: state.searchHistory
                  .map(
                    (kw) => ActionChip(
                      avatar: const Icon(Icons.history, size: 16),
                      label: Text(kw),
                      backgroundColor: TVBoxColors.surface,
                      onPressed: () {
                        _ctrl.text = kw;
                        _doSearch(keyword: kw);
                      },
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      );
    }

    if (state.searchLoading && state.searchResults.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: TVBoxColors.accent),
      );
    }
    if (state.searchError != null && state.searchResults.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              state.searchError!,
              style: const TextStyle(color: TVBoxColors.textSecondary),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_useLocalIndex && _keyword.isNotEmpty)
                  FilledButton.icon(
                    icon: const Icon(Icons.cloud_outlined, size: 18),
                    label: const Text('从远程源搜索'),
                    onPressed: () => _doSearch(overrideLocal: false),
                  )
                else if (_filter.hasAny)
                  OutlinedButton(
                    onPressed: _resetFilters,
                    child: const Text('重置筛选条件'),
                  )
                else
                  FilledButton(
                    onPressed: () => _doSearch(),
                    child: const Text('重试'),
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (state.searchHasMore &&
                  !state.searchLoadingMore &&
                  n.metrics.extentAfter < 360) {
                state.loadMoreSearchResults();
              }
              return false;
            },
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(36, 8, 36, 16),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 176,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 0.66,
              ),
              itemCount: state.searchResults.length,
              itemBuilder: (_, i) {
                final v = state.searchResults[i];
                return PosterCard(
                  item: v,
                  hasUpdate: state.hasUpdate(v),
                  onHide: () => state.hideItem(v),
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute(builder: (_) => DetailPage(item: v))),
                );
              },
            ),
          ),
        ),
        if (state.searchHasMore || state.searchLoadingMore)
          Padding(
            padding: const EdgeInsets.only(bottom: 12, top: 4),
            child: state.searchLoadingMore
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: TVBoxColors.accent,
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        '正在加载更多…',
                        style: TextStyle(
                          fontSize: 12,
                          color: TVBoxColors.textSecondary,
                        ),
                      ),
                    ],
                  )
                : OutlinedButton.icon(
                    icon: const Icon(Icons.expand_more_rounded, size: 16),
                    label: Text(
                      '加载更多（剩余 ${state.searchTotal - state.searchResults.length} 条）',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: state.loadMoreSearchResults,
                  ),
          ),
      ],
    );
  }
}
