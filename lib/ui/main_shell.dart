import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../services/window_service.dart';
import '../theme/app_theme.dart';
import 'category/category_page.dart';
import 'category/search_page.dart';
import 'home/home_page.dart';
import 'settings/settings_page.dart';

/// 全局 Navigator 的 GlobalKey，供非 context 跳转使用。
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// 主入口：Netflix 风格无标题栏单层悬浮顶栏 + 页面切换。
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
    // 首页在顶部时透明渐变悬浮，向下滚动平滑过渡到不透明深黑；其他页面始终深黑底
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
                const CategoryPage(parentId: 1, title: '电影'),
                const CategoryPage(parentId: 2, title: '剧集'),
                const SearchPage(),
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

/// Netflix 风格单层悬浮顶栏：macOS 交通灯安全区 + V8TV 字标 + 分类导航 + 搜索/设置入口 + 拖拽热区。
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
    const primaryItems = ['首页', '电影', '剧集'];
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
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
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
                      'TV',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 36),
            // 主导航项
            ...List.generate(primaryItems.length, (i) {
              final active = i == index;
              return Padding(
                padding: const EdgeInsets.only(right: 22),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => onSelect(i),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 140),
                      style: TextStyle(
                        fontSize: 14,
                        color: active
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.68),
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                      child: Text(primaryItems[i]),
                    ),
                  ),
                ),
              );
            }),
            const Spacer(),
            // 搜索入口
            _NavIconButton(
              icon: Icons.search_rounded,
              tooltip: '搜索',
              active: index == 3,
              onTap: () => onSelect(3),
            ),
            const SizedBox(width: 8),
            // 设置入口
            _NavIconButton(
              icon: Icons.settings_outlined,
              tooltip: '视频源与设置',
              active: index == 4,
              onTap: () => onSelect(4),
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
  final VoidCallback onTap;

  const _NavIconButton({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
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
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.8),
          ),
        ),
      ),
    );
  }
}
