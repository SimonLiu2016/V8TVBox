import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';

/// 搜索页：支持「使用本地索引」（默认勾选）+ 类型/国家地区/上映年份多维度标签检索与过滤。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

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

  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  String _keyword = '';
  bool _useLocalIndex = true;
  SearchFilter _filter = const SearchFilter();
  bool _showFilters = true;

  bool get _hasActiveQuery => _keyword.isNotEmpty || _filter.hasAny;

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

    return ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: const EdgeInsets.only(top: 64),
        child: Column(
          children: [
            // 顶部搜索栏 + 使用本地索引开关 + 筛选展开按钮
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
                                hintText: '搜索片名、演员，或直接点下方标签组合筛选…',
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
                  // 筛选面板展开/折叠按钮
                  Tooltip(
                    message: _showFilters ? '收起筛选标签' : '展开类型/地区/年份筛选',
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
                              '筛选',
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
                    onTap: () {
                      final next = !_useLocalIndex;
                      _doSearch(overrideLocal: next);
                    },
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
                            onChanged: (v) {
                              _doSearch(overrideLocal: v ?? true);
                            },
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
            // 多维度筛选标签区（类型 / 国家地区 / 上映年份）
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
                      label: '类型',
                      options: _categoryOptions,
                      selected: _filter.categoryGroup,
                      onPick: (val) =>
                          _updateFilter(_filter.copyWith(categoryGroup: val)),
                      trailing: _filter.hasAny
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
          width: 42,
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
            '输入关键词开始搜索，或直接点击上方「类型 / 地区 / 年份」组合筛选',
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
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(36, 8, 36, 36),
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
    );
  }
}
