import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/about_help_dialog.dart';

/// 设置页：本地索引与后台异步采集控制 + 外置源与远程订阅 + 视频源管理。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _subUrlCtrl = TextEditingController();
  bool _subUrlInitialized = false;

  @override
  void dispose() {
    _subUrlCtrl.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final crawler = state.crawler;
    if (!_subUrlInitialized) {
      _subUrlCtrl.text = state.subscriptionUrl;
      _subUrlInitialized = true;
    }

    return ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: const EdgeInsets.only(top: 64),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(36, 16, 36, 40),
          children: [
            // 本地索引与后台异步采集控制卡片
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: TVBoxColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: TVBoxColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.storage_rounded,
                        color: TVBoxColors.accent,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          '本地影片索引与后台异步采集',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (crawler.running)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: TVBoxColors.accent,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '已缓存 ${crawler.indexedCount} 部去重影片（仅存文本元数据，不占大图/视频空间）· 当前深度：每源 ${crawler.maxBackfillPages} 页',
                    style: const TextStyle(
                      fontSize: 13,
                      color: TVBoxColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '状态：${crawler.statusText}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: TVBoxColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        icon: Icon(
                          crawler.paused
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                          size: 18,
                        ),
                        label: Text(crawler.paused ? '恢复采集' : '暂停采集'),
                        onPressed: () {
                          if (crawler.paused) {
                            crawler.resume();
                          } else {
                            crawler.pause();
                          }
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.sync_rounded, size: 17),
                        label: const Text('立即增量同步'),
                        onPressed: crawler.running ? null : crawler.startSync,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.layers_outlined, size: 17),
                        label: const Text('继续深采 +10 页'),
                        onPressed: crawler.crawlMorePages,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                        label: const Text('清空重建索引'),
                        onPressed: crawler.rebuild,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // 本地海报缓存管理卡片（300 MB LRU 上限）
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: TVBoxColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: TVBoxColors.divider),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.photo_library_outlined,
                    color: TVBoxColors.accent,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '本地海报缓存（上限 300 MB · 自动多源容错）',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '已缓存 ${state.posterCache.cachedCount} 张海报 · '
                          '占用 ${(state.posterCache.cachedBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                          '${state.posterCache.prewarming ? " · 后台预热中…" : ""}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.cleaning_services_outlined, size: 16),
                    label: const Text('清理海报缓存'),
                    onPressed: () async {
                      await state.posterCache.clearCache();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('本地海报缓存已清空')),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // 关于 V8 视听与帮助卡片
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: TVBoxColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: TVBoxColors.divider),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: TVBoxColors.accent,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '关于 V8 视听与使用帮助',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '作者：Simon · Copyright © 2026 Simon. All rights reserved.',
                          style: TextStyle(
                            fontSize: 12,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.help_outline_rounded, size: 16),
                    label: const Text('查看帮助与版本'),
                    onPressed: () => showAboutHelpDialog(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            // 外置源配置与远程订阅卡片（免编译热更新）
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: TVBoxColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: TVBoxColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.cloud_sync_outlined,
                        color: TVBoxColors.accent,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          '外置源配置与远程订阅（免编译热更新）',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (state.syncingSources)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: TVBoxColors.accent,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '助理 Bot 可直接更新仓库 sources.json 并推送，或直接修改下方本机 sources.json 文件，无需重新编译应用。同步时自动保留你的启用开关与自建源。',
                    style: TextStyle(
                      fontSize: 12,
                      color: TVBoxColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _subUrlCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            labelText: '远程订阅 URL（留空则关闭自动拉取）',
                            isDense: true,
                            filled: true,
                            fillColor: TVBoxColors.background,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                              borderSide: const BorderSide(
                                color: TVBoxColors.divider,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: () async {
                          await state.updateSubscriptionUrl(_subUrlCtrl.text);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已保存远程订阅地址')),
                            );
                          }
                        },
                        child: const Text('保存'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        icon: const Icon(Icons.sync_rounded, size: 16),
                        label: const Text('立即同步订阅源'),
                        onPressed: state.syncingSources
                            ? null
                            : () async {
                                await state.updateSubscriptionUrl(
                                  _subUrlCtrl.text,
                                );
                                final (ok, msg) = await state
                                    .syncRemoteSubscription();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(ok ? '✅ $msg' : '❌ $msg'),
                                    ),
                                  );
                                }
                              },
                      ),
                    ],
                  ),
                  if (state.localSourcesPath.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            '本机配置文件：${state.localSourcesPath}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: TVBoxColors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          icon: const Icon(Icons.copy_rounded, size: 14),
                          label: const Text('复制路径', style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: state.localSourcesPath),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('已复制本机 sources.json 路径'),
                                ),
                              );
                            }
                          },
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.refresh_rounded, size: 15),
                          label: const Text(
                            '重载本地文件',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () async {
                            final (ok, msg) = await state
                                .reloadLocalSourcesFile();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(ok ? '✅ $msg' : '❌ $msg'),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '视频源管理',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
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
