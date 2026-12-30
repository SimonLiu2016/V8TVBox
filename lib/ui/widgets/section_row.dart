import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 横向滑动行：标题 + 视频卡片列表。
class SectionRow extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(height: 170, child: _content()),
      ],
    );
  }

  Widget _content() {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error!,
              style: const TextStyle(color: TVBoxColors.textSecondary),
            ),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      );
    }
    if (children.isEmpty) {
      return const Center(
        child: Text('暂无内容', style: TextStyle(color: TVBoxColors.textSecondary)),
      );
    }
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      itemCount: children.length,
      separatorBuilder: (_, __) => const SizedBox(width: 12),
      itemBuilder: (_, i) => children[i],
    );
  }
}
