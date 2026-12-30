import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'category/category_page.dart';
import 'category/search_page.dart';
import 'home/home_page.dart';
import 'settings/settings_page.dart';

/// 全局 Navigator 的 GlobalKey，供非 context 跳转使用。
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// 主入口：顶部导航 + 页面切换。
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _TopNav(index: _index, onSelect: (i) => setState(() => _index = i)),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: const [
                HomePage(),
                CategoryPage(parentId: 1, title: '电影'),
                CategoryPage(parentId: 2, title: '剧集'),
                SearchPage(),
                SettingsPage(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 顶部导航栏：Logo + 首页/电影/剧集/搜索/设置。
class _TopNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;

  const _TopNav({required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    const items = ['首页', '电影', '剧集', '搜索', '设置'];
    return Container(
      height: 56,
      color: TVBoxColors.background,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          const Text(
            '冬瓜TV',
            style: TextStyle(
              color: TVBoxColors.accent,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(width: 32),
          ...List.generate(items.length, (i) {
            final active = i == index;
            return InkWell(
              onTap: () => onSelect(i),
              child: Container(
                margin: const EdgeInsets.only(right: 20),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: active ? TVBoxColors.accent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  items[i],
                  style: TextStyle(
                    color: active
                        ? TVBoxColors.textPrimary
                        : TVBoxColors.textSecondary,
                    fontWeight: active ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            );
          }),
          const Spacer(),
          const Text(
            'macOS',
            style: TextStyle(fontSize: 11, color: TVBoxColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
