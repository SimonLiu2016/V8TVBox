import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Netflix 风格横向滑动行：标题 + 海报卡片列表 + 鼠标悬停显现的左右翻页箭头。
class SectionRow extends StatefulWidget {
  final String title;
  final List<Widget> children;
  final VoidCallback? onRetry;
  final bool loading;
  final String? error;

  const SectionRow({
    super.key,
    required this.title,
    required this.children,
    this.onRetry,
    this.loading = false,
    this.error,
  });

  @override
  State<SectionRow> createState() => _SectionRowState();
}

class _SectionRowState extends State<SectionRow> {
  final _scrollCtrl = ScrollController();
  bool _hovered = false;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scrollCtrl.hasClients) return;
    final target = (_scrollCtrl.offset + delta).clamp(
      0.0,
      _scrollCtrl.position.maxScrollExtent,
    );
    _scrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(36, 18, 36, 10),
            child: Text(
              widget.title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
              ),
            ),
          ),
          SizedBox(height: 256, child: _content()),
        ],
      ),
    );
  }

  Widget _content() {
    if (widget.loading) {
      return const Center(
        child: CircularProgressIndicator(color: TVBoxColors.accent),
      );
    }
    if (widget.error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.error!,
              style: const TextStyle(color: TVBoxColors.textSecondary),
            ),
            if (widget.onRetry != null)
              TextButton(onPressed: widget.onRetry, child: const Text('重试')),
          ],
        ),
      );
    }
    if (widget.children.isEmpty) {
      return const Center(
        child: Text('暂无内容', style: TextStyle(color: TVBoxColors.textSecondary)),
      );
    }
    return Stack(
      children: [
        ListView.separated(
          controller: _scrollCtrl,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 10),
          itemCount: widget.children.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, i) => widget.children[i],
        ),
        // 左侧翻页箭头
        Positioned(
          left: 0,
          top: 10,
          bottom: 10,
          child: _arrowButton(
            icon: Icons.chevron_left_rounded,
            onTap: () => _scrollBy(-560),
          ),
        ),
        // 右侧翻页箭头
        Positioned(
          right: 0,
          top: 10,
          bottom: 10,
          child: _arrowButton(
            icon: Icons.chevron_right_rounded,
            onTap: () => _scrollBy(560),
          ),
        ),
      ],
    );
  }

  Widget _arrowButton({required IconData icon, required VoidCallback onTap}) {
    return AnimatedOpacity(
      opacity: _hovered ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 160),
      child: IgnorePointer(
        ignoring: !_hovered,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 40,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.62),
            ),
            child: Icon(icon, color: Colors.white, size: 32),
          ),
        ),
      ),
    );
  }
}
