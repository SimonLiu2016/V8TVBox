import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// 设置页：源管理（启用/排序/增删/测试），无重复 AppBar。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: const EdgeInsets.only(top: 64),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(36, 16, 36, 40),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '视频源管理',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('添加源'),
                  onPressed: _addSource,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '启用 ${state.enabledSources.length} / ${state.sources.length} 个源 · '
              '优先级越小越靠前',
              style: const TextStyle(
                fontSize: 12,
                color: TVBoxColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ...state.sources.asMap().entries.map((entry) {
              final i = entry.key;
              final s = entry.value;
              return Card(
                color: TVBoxColors.surface,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Switch(
                    value: s.enabled,
                    onChanged: (_) => state.toggleSource(s.id),
                  ),
                  title: Text(s.name),
                  subtitle: Text(
                    s.api,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: TVBoxColors.textSecondary,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_upward, size: 18),
                        onPressed: i > 0
                            ? () => state.moveSource(s.id, -1)
                            : null,
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_downward, size: 18),
                        onPressed: i < state.sources.length - 1
                            ? () => state.moveSource(s.id, 1)
                            : null,
                      ),
                      IconButton(
                        icon: const Icon(Icons.play_circle_outline, size: 18),
                        onPressed: () => _testSource(s),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () => state.removeSource(s.id),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Future<void> _addSource() async {
    final state = context.read<AppState>();
    final nameCtrl = TextEditingController();
    final apiCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TVBoxColors.surface,
        title: const Text('添加源'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            TextField(
              controller: apiCtrl,
              decoration: const InputDecoration(labelText: '接口地址'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.isNotEmpty && apiCtrl.text.isNotEmpty) {
      final id = DateTime.now().millisecondsSinceEpoch.toString();
      await state.addSource(
        Source(
          id: id,
          name: nameCtrl.text.trim(),
          api: apiCtrl.text.trim(),
          priority: state.sources.length,
        ),
      );
    }
  }

  Future<void> _testSource(Source s) async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('测试中…')));
    final (ok, desc) = await state.testSource(s);
    messenger.showSnackBar(SnackBar(content: Text(ok ? '✅ $desc' : '❌ $desc')));
  }
}
