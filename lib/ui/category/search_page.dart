import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';

/// 搜索页：支持「使用本地索引」（默认勾选，毫秒级搜索）与取消勾选后的流式远程检索。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  String _keyword = '';
  bool _useLocalIndex = true;

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _doSearch(String kw, {bool? overrideLocal}) async {
    final trimmed = kw.trim();
    if (trimmed.isEmpty) return;
    _focus.unfocus();
    final useLocal = overrideLocal ?? _useLocalIndex;
    setState(() {
      _keyword = trimmed;
      _useLocalIndex = useLocal;
    });
    await context.read<AppState>().search(trimmed, useLocalIndex: useLocal);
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
            // 内联搜索栏 + 「使用本地索引」选项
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
                                hintText: '搜索电影、剧集、综艺、动漫…',
                                border: InputBorder.none,
                                isDense: true,
                              ),
                              textInputAction: TextInputAction.search,
                              onSubmitted: (v) => _doSearch(v),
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
                                setState(() => _keyword = '');
                                context.read<AppState>().clearSearch();
                              },
                            ),
                          FilledButton(
                            onPressed: () => _doSearch(_ctrl.text),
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
                  const SizedBox(width: 14),
                  // 使用本地索引勾选框（默认勾选）
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      setState(() => _useLocalIndex = !_useLocalIndex);
                      if (_keyword.isNotEmpty) {
                        _doSearch(_keyword, overrideLocal: _useLocalIndex);
                      }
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
                              final next = v ?? true;
                              setState(() => _useLocalIndex = next);
                              if (_keyword.isNotEmpty) {
                                _doSearch(_keyword, overrideLocal: next);
                              }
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
                        onPressed: () =>
                            _doSearch(_keyword, overrideLocal: false),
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

  Widget _body(AppState state) {
    if (_keyword.isEmpty) {
      if (state.searchHistory.isEmpty) {
        return const Center(
          child: Text(
            '输入关键词开始搜索（默认启用本地索引毫秒级检索）',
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
                        _doSearch(kw);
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
                if (_useLocalIndex)
                  FilledButton.icon(
                    icon: const Icon(Icons.cloud_outlined, size: 18),
                    label: const Text('从远程源搜索'),
                    onPressed: () => _doSearch(_keyword, overrideLocal: false),
                  )
                else
                  FilledButton(
                    onPressed: () => _doSearch(_keyword),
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
