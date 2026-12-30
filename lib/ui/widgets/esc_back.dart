import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 全局 Esc 返回：挂在 MaterialApp.builder 上，位于所有路由与弹窗之上。
///
/// PageRoute 默认 `barrierDismissible = false`，WidgetsApp 默认的
/// Escape→DismissIntent 对普通页面不生效，因此这里统一处理：
/// 当前顶层路由可弹出时（页面 / 对话框 / 底部弹窗）弹出。
///
/// 播放页用自己的 PlayerShortcuts 先处理 Escape（退出全屏优先），
/// 事件已被其消费，不会到达这里。
class EscBackScope extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  const EscBackScope({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  void _onEscape() {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    if (nav.canPop()) {
      nav.maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _onEscape,
      },
      child: child,
    );
  }
}
