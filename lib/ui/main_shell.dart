import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/window_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'category/category_page.dart';
import 'category/search_page.dart';
import 'home/home_page.dart';
import 'library/downloads_page.dart';
import 'library/my_list_page.dart';
import 'settings/settings_page.dart';
import 'widgets/about_help_dialog.dart';

/// 全局 Navigator 的 GlobalKey，供非 context 跳转使用。
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// 主入口：Netflix 风格无标题栏单层悬浮顶栏 + 多分类与个人库页面切换。
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  double _homeScrollOffset = 0;

  @override
  Widget build(BuildContext context) {
    final double navOpacity = _index == 0
        ? (_homeScrollOffset / 120.0).clamp(0.0, 0.96)
        : 0.98;

    return Scaffold(
      backgroundColor: TVBoxColors.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: IndexedStack(
              index: _index,
              children: [
                HomePage(
                  onScrollOffset: (offset) {
                    if ((offset - _homeScrollOffset).abs() > 2) {
                      setState(() => _homeScrollOffset = offset);
                    }
                  },
                ),
                const CategoryPage(
                  parentId: 1,
                  categoryGroup: 'movie',
                  title: '电影',
                ),
                const CategoryPage(
                  parentId: 2,
                  categoryGroup: 'drama',
                  title: '剧集',
                ),
                const CategoryPage(
                  parentId: 3,
                  categoryGroup: 'variety',
                  title: '综艺',
                ),
                const CategoryPage(
                  parentId: 4,
                  categoryGroup: 'anime',
                  title: '动漫',
                ),
                const MyListPage(),
                const SearchPage(),
                const DownloadsPage(),
                const SettingsPage(),
              ],
            ),
          ),
          // 顶部悬浮单层导航栏
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _TopNav(
              index: _index,
              opacity: navOpacity,
              onSelect: (i) => setState(() => _index = i),
            ),
          ),
        ],
      ),
    );
  }
}

/// Netflix 风格单层悬浮顶栏：交通灯安全区 + V8TV 字标 + 多分类导航 + 搜索/下载/设置入口。
class _TopNav extends StatelessWidget {
  static const double height = 60;

  final int index;
  final double opacity;
  final ValueChanged<int> onSelect;

  const _TopNav({
    required this.index,
    required this.opacity,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final updateCount = state.followingUpdateCount;
    final activeDownloads = state.downloads.activeCount;
    const primaryItems = ['首页', '电影', '剧集', '综艺', '动漫', '我的片单'];
    final leftInset = Platform.isMacOS ? 80.0 : 24.0;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => WindowService.startDrag(),
      onDoubleTap: WindowService.toggleZoom,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: height,
        padding: EdgeInsets.only(left: leftInset, right: 24),
        decoration: BoxDecoration(
          color: TVBoxColors.background.withValues(alpha: opacity),
          gradient: opacity < 0.5
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.78),
                    Colors.transparent,
                  ],
                )
              : null,
          border: opacity > 0.7
              ? Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                )
              : null,
        ),
        child: Row(
          children: [
            // V8TV 品牌字标
            GestureDetector(
              onTap: () => onSelect(0),
              child: const MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'V8',
                      style: TextStyle(
                        color: TVBoxColors.accent,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      '视听',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 32),
            // 主导航项
            ...List.generate(primaryItems.length, (i) {
              final active = i == index;
              final showDot = i == 5 && updateCount > 0;
              return Padding(
                padding: const EdgeInsets.only(right: 20),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => onSelect(i),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 140),
                          style: TextStyle(
                            fontSize: 14,
                            color: active
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.68),
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                          child: Text(primaryItems[i]),
                        ),
                        if (showDot)
                          Container(
                            margin: const EdgeInsets.only(left: 5),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: TVBoxColors.accent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$updateCount',
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
            const Spacer(),
            // 搜索入口
            _NavIconButton(
              icon: Icons.search_rounded,
              tooltip: '搜索（本地索引 / 远程）',
              active: index == 6,
              onTap: () => onSelect(6),
            ),
            const SizedBox(width: 6),
            // 下载管理入口
            _NavIconButton(
              icon: Icons.download_rounded,
              tooltip: '离线下载管理',
              active: index == 7,
              badgeCount: activeDownloads,
              onTap: () => onSelect(7),
            ),
            const SizedBox(width: 6),
            // 设置入口
            _NavIconButton(
              icon: Icons.settings_outlined,
              tooltip: '本地索引与视频源设置',
              active: index == 8,
              onTap: () => onSelect(8),
            ),
            const SizedBox(width: 6),
            // 帮助与关于入口
            _NavIconButton(
              icon: Icons.help_outline_rounded,
              tooltip: '关于 V8 视听与使用帮助',
              active: false,
              onTap: () => showAboutHelpDialog(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final int badgeCount;
  final VoidCallback onTap;

  const _NavIconButton({
    required this.icon,
    required this.tooltip,
    required this.active,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: active
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 20,
                color: active
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.8),
              ),
            ),
            if (badgeCount > 0)
              Positioned(
                right: 2,
                top: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: TVBoxColors.accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: const TextStyle(
                      fontSize: 9,
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
