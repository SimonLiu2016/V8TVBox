import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';

/// 搜索页：内联暗色搜索框 + 搜索历史 + 海报结果网格（无重复 AppBar）。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  String _keyword = '';

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _doSearch(String kw) async {
    if (kw.trim().isEmpty) return;
    _focus.unfocus();
    setState(() => _keyword = kw.trim());
    await context.read<AppState>().search(kw.trim());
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
            // 内联搜索栏
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 14, 36, 12),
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
                          hintText: '搜索电影、剧集、综艺、演员…',
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        textInputAction: TextInputAction.search,
                        onSubmitted: _doSearch,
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
            '输入关键词开始搜索',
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

    if (state.searchLoading) {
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
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _doSearch(_keyword),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(36, 12, 36, 36),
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
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => DetailPage(item: v))),
        );
      },
    );
  }
}
