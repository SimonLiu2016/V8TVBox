import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/ai_tagging_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../category/search_page.dart';
import '../widgets/about_help_dialog.dart';

/// 设置页：儿童保护 + AI 能力配置 + 视频标签管理 + 本地索引与后台异步采集控制 + 外置源与远程订阅 + 视频源管理。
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
            // 儿童保护卡片（默认开启）
            _buildChildProtectionCard(context, state),
            const SizedBox(height: 16),
            // 一、AI 能力配置（全软件通用，多源管理单选启用）
            _buildAiCapabilityCard(context, state),
            const SizedBox(height: 16),
            // 二、视频标签管理
            _buildVideoTagManagementCard(context, state),
            const SizedBox(height: 16),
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

  Widget _buildChildProtectionCard(BuildContext context, AppState state) {
    final enabled = state.childProtectionEnabled;
    final hasPin = state.childPin.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: TVBoxColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: enabled
              ? const Color(0xFF1DB954).withValues(alpha: 0.45)
              : TVBoxColors.divider,
        ),
      ),
      child: Row(
        children: [
          Icon(
            enabled ? Icons.verified_user_rounded : Icons.shield_outlined,
            color: enabled ? const Color(0xFF4ADE80) : TVBoxColors.textSecondary,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '儿童保护',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: enabled
                            ? const Color(0xFF1DB954).withValues(alpha: 0.18)
                            : Colors.white10,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        enabled ? '已开启（默认）' : '已关闭',
                        style: TextStyle(
                          fontSize: 11,
                          color: enabled
                              ? const Color(0xFF4ADE80)
                              : TVBoxColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '开启后将自动过滤全部成人/伦理内容（首页、分类、本地与远程搜索均不展示，已拦截 ${state.aiTagging.adultCount} 部）。',
                  style: const TextStyle(
                    fontSize: 12,
                    color: TVBoxColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            icon: Icon(
              hasPin ? Icons.lock_rounded : Icons.lock_open_rounded,
              size: 15,
            ),
            label: Text(hasPin ? '修改/清除 PIN' : '设置 PIN 锁'),
            onPressed: () => _editChildPin(context, state),
          ),
          const SizedBox(width: 10),
          Switch(
            value: enabled,
            activeTrackColor: const Color(0xFF1DB954),
            onChanged: (next) => _toggleChildProtection(context, state, next),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleChildProtection(
    BuildContext context,
    AppState state,
    bool next,
  ) async {
    if (next) {
      await state.setChildProtection(true);
      return;
    }
    final pin = state.childPin;
    final pinCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TVBoxColors.surface,
        title: const Text('关闭儿童保护？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '关闭后，成人/伦理类内容将允许在列表与搜索中展示。请确认当前使用环境适合。',
              style: TextStyle(fontSize: 13, color: TVBoxColors.textSecondary),
            ),
            if (pin.isNotEmpty) ...[
              const SizedBox(height: 12),
              TextField(
                controller: pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '请输入 4 位 PIN 码验证',
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (pin.isNotEmpty && pinCtrl.text.trim() != pin) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('❌ PIN 码不正确')),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('确认关闭'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await state.setChildProtection(false);
    }
  }

  Future<void> _editChildPin(BuildContext context, AppState state) async {
    final ctrl = TextEditingController(text: state.childPin);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TVBoxColors.surface,
        title: const Text('儿童保护 PIN 码'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          maxLength: 4,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '输入 4 位数字（留空表示清除密码）',
          ),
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
    if (ok == true) {
      await state.setChildPin(ctrl.text);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ctrl.text.trim().isEmpty ? '已清除儿童保护 PIN 码' : '已保存儿童保护 PIN 码',
            ),
          ),
        );
      }
    }
  }

  Widget _buildAiCapabilityCard(BuildContext context, AppState state) {
    final cfg = state.aiConfig;
    final providers = cfg.providers;

    String proxyLabel(String mode) => switch (mode) {
      'direct' => '直连',
      'proxy' => '系统代理',
      _ => '智能路由',
    };

    return Container(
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
                Icons.hub_outlined,
                color: TVBoxColors.accent,
                size: 22,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI 能力配置',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '全软件通用 AI 底座，支持配置多个服务源并单选启用其一',
                      style: TextStyle(
                        fontSize: 12,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('添加 AI 源'),
                onPressed: () => _showAiProviderDialog(context, state),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (providers.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: TVBoxColors.background,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: TVBoxColors.divider),
              ),
              child: const Text(
                '暂未配置 AI 服务源，点击右上角「添加 AI 源」即可接入 OpenAI / DeepSeek / Ollama 或自建网关。',
                style: TextStyle(
                  fontSize: 12,
                  color: TVBoxColors.textSecondary,
                ),
              ),
            )
          else
            ...providers.map((p) {
              final isActive = cfg.activeProviderId == p.id;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: TVBoxColors.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isActive
                        ? TVBoxColors.accent.withValues(alpha: 0.7)
                        : TVBoxColors.divider,
                  ),
                ),
                child: ListTile(
                  onTap: () => state.setActiveAiProvider(p.id),
                  leading: Icon(
                    isActive
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: isActive
                        ? TVBoxColors.accent
                        : TVBoxColors.textSecondary,
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          p.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: TVBoxColors.accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            '当前启用',
                            style: TextStyle(
                              fontSize: 10,
                              color: TVBoxColors.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          proxyLabel(p.proxyMode),
                          style: const TextStyle(
                            fontSize: 10,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '${p.baseUrl}  ·  模型：${p.model.isEmpty ? "未选择" : p.model}',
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
                      TextButton.icon(
                        icon: const Icon(
                          Icons.wifi_tethering_rounded,
                          size: 15,
                        ),
                        label: const Text('测试连接', style: TextStyle(fontSize: 12)),
                        onPressed: () => _testAiProvider(context, state, p),
                      ),
                      IconButton(
                        tooltip: '编辑',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () =>
                            _showAiProviderDialog(context, state, existing: p),
                      ),
                      IconButton(
                        tooltip: '删除',
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () => state.removeAiProvider(p.id),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _testAiProvider(
    BuildContext context,
    AppState state,
    AiProvider provider,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text('正在测试「${provider.name}」连接…')),
    );
    final (ok, msg) = await state.aiTagging.testConnection(provider);
    if (!context.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(ok ? '✅ $msg' : '❌ $msg')));
  }

  Future<void> _showAiProviderDialog(
    BuildContext context,
    AppState state, {
    AiProvider? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final baseUrlCtrl = TextEditingController(text: existing?.baseUrl ?? '');
    final apiKeyCtrl = TextEditingController(text: existing?.apiKey ?? '');
    final modelCtrl = TextEditingController(text: existing?.model ?? '');
    var proxyMode = existing?.proxyMode ?? 'auto';
    var obscureKey = true;
    var models = List<String>.from(existing?.cachedModels ?? const []);
    var selectedModel = existing?.model ?? '';
    if (selectedModel.isNotEmpty &&
        models.isNotEmpty &&
        !models.contains(selectedModel)) {
      models.insert(0, selectedModel);
    }
    var manualModel = models.isEmpty;
    var fetchingModels = false;
    var testing = false;
    String? statusMsg;
    var statusOk = true;

    AiProvider buildDraft() {
      final finalModel = manualModel ? modelCtrl.text.trim() : selectedModel;
      final url = baseUrlCtrl.text.trim();
      final fallbackName = Uri.tryParse(url)?.host ?? '自定义 AI';
      return AiProvider(
        id: existing?.id ?? 'ai_${DateTime.now().millisecondsSinceEpoch}',
        name: nameCtrl.text.trim().isEmpty
            ? (fallbackName.isEmpty ? '自定义 AI' : fallbackName)
            : nameCtrl.text.trim(),
        baseUrl: url,
        apiKey: apiKeyCtrl.text.trim(),
        model: finalModel,
        proxyMode: proxyMode,
        cachedModels: models,
      );
    }

    final saved = await showDialog<AiProvider>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          void applyPreset(
            String presetName,
            String baseUrl,
            String defaultModel,
            String mode,
          ) {
            setDlgState(() {
              if (nameCtrl.text.trim().isEmpty) nameCtrl.text = presetName;
              baseUrlCtrl.text = baseUrl;
              modelCtrl.text = defaultModel;
              selectedModel = defaultModel;
              proxyMode = mode;
              statusMsg = null;
            });
          }

          Future<void> doFetchModels() async {
            setDlgState(() {
              fetchingModels = true;
              statusMsg = '正在从 /v1/models 获取模型列表…';
              statusOk = true;
            });
            final (ok, fetched, msg) = await state.aiTagging.fetchModels(
              buildDraft(),
            );
            if (!ctx.mounted) return;
            setDlgState(() {
              fetchingModels = false;
              statusOk = ok;
              statusMsg = msg;
              if (ok && fetched.isNotEmpty) {
                models = List<String>.from(fetched);
                manualModel = false;
                if (selectedModel.isEmpty || !models.contains(selectedModel)) {
                  selectedModel = models.first;
                  modelCtrl.text = selectedModel;
                }
              }
            });
          }

          Future<void> doTest() async {
            setDlgState(() {
              testing = true;
              statusMsg = '正在测试对话接口连接…';
              statusOk = true;
            });
            final (ok, msg) = await state.aiTagging.testConnection(
              buildDraft(),
            );
            if (!ctx.mounted) return;
            setDlgState(() {
              testing = false;
              statusOk = ok;
              statusMsg = msg;
            });
          }

          return AlertDialog(
            backgroundColor: TVBoxColors.surface,
            title: Text(existing == null ? '添加 AI 源' : '编辑 AI 源'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          label: const Text(
                            'Ollama 本地',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () => applyPreset(
                            'Ollama 本地',
                            'http://127.0.0.1:11434/v1',
                            'qwen2.5:7b',
                            'direct',
                          ),
                        ),
                        ActionChip(
                          label: const Text(
                            'DeepSeek',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () => applyPreset(
                            'DeepSeek',
                            'https://api.deepseek.com/v1',
                            'deepseek-chat',
                            'auto',
                          ),
                        ),
                        ActionChip(
                          label: const Text(
                            'OpenAI',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () => applyPreset(
                            'OpenAI',
                            'https://api.openai.com/v1',
                            'gpt-4o-mini',
                            'auto',
                          ),
                        ),
                        ActionChip(
                          label: const Text(
                            '通义千问',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: () => applyPreset(
                            '通义千问',
                            'https://dashscope.aliyuncs.com/compatible-mode/v1',
                            'qwen-turbo',
                            'auto',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: '名称（如 自建网关 / DeepSeek）',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: baseUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'API Base URL',
                        hintText: 'http://host:port 或 https://api.deepseek.com/v1',
                        helperText: '仅填主机与端口时将自动补全 /v1',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: apiKeyCtrl,
                      obscureText: obscureKey,
                      decoration: InputDecoration(
                        labelText: 'API Key（本地 Ollama 可留空）',
                        isDense: true,
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                          onPressed: () =>
                              setDlgState(() => obscureKey = !obscureKey),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Text(
                          '网络模式：',
                          style: TextStyle(
                            fontSize: 12,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        for (final item in const [
                          ('auto', '智能路由'),
                          ('direct', '直连'),
                          ('proxy', '系统代理'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(
                                item.$2,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: proxyMode == item.$1,
                              onSelected: (_) =>
                                  setDlgState(() => proxyMode = item.$1),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Text(
                          '模型选择',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        if (models.isNotEmpty)
                          TextButton(
                            onPressed: () => setDlgState(() {
                              manualModel = !manualModel;
                              if (manualModel) {
                                modelCtrl.text = selectedModel;
                              } else if (models.contains(modelCtrl.text.trim())) {
                                selectedModel = modelCtrl.text.trim();
                              }
                            }),
                            child: Text(
                              manualModel ? '切换下拉选择' : '手动输入',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        OutlinedButton.icon(
                          icon: fetchingModels
                              ? const SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded, size: 15),
                          label: const Text(
                            '获取模型',
                            style: TextStyle(fontSize: 12),
                          ),
                          onPressed: fetchingModels ? null : doFetchModels,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (!manualModel && models.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: models.contains(selectedModel)
                            ? selectedModel
                            : models.first,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: '从服务端选择模型',
                          isDense: true,
                        ),
                        items: models
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(
                                  m,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setDlgState(() {
                            selectedModel = v;
                            modelCtrl.text = v;
                          });
                        },
                      )
                    else
                      TextField(
                        controller: modelCtrl,
                        decoration: const InputDecoration(
                          labelText: '模型名称',
                          hintText: '点击上方「获取模型」下拉选择，或手动输入',
                          isDense: true,
                        ),
                        onChanged: (v) => selectedModel = v.trim(),
                      ),
                    if (statusMsg != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: (statusOk
                                  ? const Color(0xFF1DB954)
                                  : Colors.redAccent)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          statusMsg!,
                          style: TextStyle(
                            fontSize: 12,
                            color: statusOk
                                ? const Color(0xFF4ADE80)
                                : Colors.redAccent.shade100,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton.icon(
                icon: testing
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering_rounded, size: 15),
                label: const Text('测试连接'),
                onPressed: testing ? null : doTest,
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final draft = buildDraft();
                  if (draft.baseUrl.isEmpty) {
                    setDlgState(() {
                      statusOk = false;
                      statusMsg = '请填写 API Base URL';
                    });
                    return;
                  }
                  Navigator.pop(ctx, draft);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );

    if (saved != null) {
      await state.upsertAiProvider(saved, activate: existing == null);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已保存 AI 源「${saved.name}」')),
        );
      }
    }
  }

  Widget _buildVideoTagManagementCard(BuildContext context, AppState state) {
    final cfg = state.aiConfig;
    final active = cfg.activeProvider;
    final svc = state.aiTagging;

    return Container(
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
                Icons.label_outline_rounded,
                color: TVBoxColors.accent,
                size: 22,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  '视频标签管理',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              if (svc.running)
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
          const SizedBox(height: 6),
          Text(
            active != null
                ? '当前使用 AI 源：${active.name}（${active.model.isEmpty ? "未选模型" : active.model}）'
                : '请先在上方「AI 能力配置」中添加并启用一个 AI 源',
            style: const TextStyle(
              fontSize: 12,
              color: TVBoxColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '状态：${svc.statusText}',
            style: const TextStyle(
              fontSize: 12,
              color: TVBoxColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                icon: Icon(
                  svc.running ? Icons.pause_rounded : Icons.auto_awesome_rounded,
                  size: 16,
                ),
                label: Text(svc.running ? '暂停标注' : '开始批量打标签'),
                onPressed: (active == null && !svc.running)
                    ? null
                    : () {
                        if (svc.running) {
                          svc.pause();
                        } else {
                          svc.startBatchTagging();
                        }
                      },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.local_offer_outlined, size: 16),
                label: const Text('查看标签分布'),
                onPressed: () => _showTagDistributionDialog(context, state),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('重置标签'),
                onPressed: svc.running ? null : svc.resetAll,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: cfg.autoTagOnIdle,
                    activeColor: TVBoxColors.accent,
                    onChanged: (v) => state.setAiAutoTagOnIdle(v ?? false),
                  ),
                  const Text('新入库空闲自动打标', style: TextStyle(fontSize: 12)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showTagDistributionDialog(
    BuildContext context,
    AppState state,
  ) async {
    final excludeAdult = state.childProtectionEnabled;
    final tags = await state.catalogDb.topAiTags(
      excludeAdult: excludeAdult,
      limit: 60,
    );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TVBoxColors.surface,
        title: Row(
          children: [
            const Icon(
              Icons.local_offer_outlined,
              color: TVBoxColors.accent,
              size: 20,
            ),
            const SizedBox(width: 8),
            const Text('影片标签分布（点击即可检索）'),
          ],
        ),
        content: SizedBox(
          width: 560,
          height: 360,
          child: tags.isEmpty
              ? const Center(
                  child: Text(
                    '暂无已生成的标签，请先点击「开始批量打标签」。',
                    style: TextStyle(color: TVBoxColors.textSecondary),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      excludeAdult
                          ? '当前已开启儿童保护，仅展示常规标签（Top ${tags.length}）；关闭儿童保护后可查看全部标签。'
                          : '当前展示全库高频标签（Top ${tags.length}），点击任意标签直达检索结果。',
                      style: const TextStyle(
                        fontSize: 12,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: tags
                              .map(
                                (t) => ActionChip(
                                  label: Text(
                                    '${t.tag} (${t.count})',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  backgroundColor: TVBoxColors.background,
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => SearchPage(
                                          initialAiTag: t.tag,
                                          standalone: true,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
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
