import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../detail/detail_page.dart';
import '../widgets/cards.dart';

/// 搜索页：输入框 + 历史 + 结果网格。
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

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _ctrl,
          focusNode: _focus,
          autofocus: true,
          decoration: InputDecoration(
            hintText: '搜索电影、剧集、综艺…',
            border: InputBorder.none,
            suffixIcon: IconButton(
              icon: const Icon(Icons.search),
              onPressed: () => _doSearch(_ctrl.text),
            ),
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: _doSearch,
        ),
        backgroundColor: TVBoxColors.background,
      ),
      body: _body(state),
    );
  }

  Widget _body(AppState state) {
    // 有关键词 → 结果；无关键词 → 历史
    if (_keyword.isEmpty) {
      if (state.searchHistory.isEmpty) {
        return const Center(
          child: Text(
            '输入关键词开始搜索',
            style: TextStyle(color: TVBoxColors.textSecondary),
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            '搜索历史',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...state.searchHistory.map(
            (kw) => ListTile(
              leading: const Icon(Icons.history, size: 18),
              title: Text(kw),
              onTap: () {
                _ctrl.text = kw;
                _doSearch(kw);
              },
            ),
          ),
        ],
      );
    }

    if (state.searchLoading) {
      return const Center(child: CircularProgressIndicator());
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
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 160,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.62,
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
