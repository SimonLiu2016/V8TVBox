import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../theme/app_theme.dart';

/// 显示「关于 V8 视听与使用帮助」弹窗。
Future<void> showAboutHelpDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _AboutHelpDialog(),
  );
}

class _AboutHelpDialog extends StatefulWidget {
  const _AboutHelpDialog();

  @override
  State<_AboutHelpDialog> createState() => _AboutHelpDialogState();
}

class _AboutHelpDialogState extends State<_AboutHelpDialog> {
  String _versionText = 'v1.0.3';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final build = info.buildNumber.isNotEmpty ? ' (${info.buildNumber})' : '';
      setState(() => _versionText = 'v${info.version}$build');
    } catch (_) {
      // 测试环境或非原生平台保留默认展示
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: TVBoxColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: TVBoxColors.divider),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 顶部品牌名片区
            Container(
              padding: const EdgeInsets.fromLTRB(24, 22, 16, 18),
              decoration: BoxDecoration(
                color: TVBoxColors.background,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                border: const Border(
                  bottom: BorderSide(color: TVBoxColors.divider),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: const Color(0xFF141418),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: TVBoxColors.accent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'V8',
                          style: TextStyle(
                            color: TVBoxColors.accent,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                          ),
                        ),
                        Text(
                          '视听',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'V8 视听',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: TVBoxColors.accent.withValues(
                                  alpha: 0.18,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: TVBoxColors.accent.withValues(
                                    alpha: 0.5,
                                  ),
                                ),
                              ),
                              child: Text(
                                _versionText,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: TVBoxColors.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '作者：Simon  ·  Copyright © 2026 Simon. All rights reserved.',
                          style: TextStyle(
                            fontSize: 12,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            // 帮助内容区
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionTitle('播放窗口快捷键'),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: const [
                        _ShortcutChip('Space', '播放 / 暂停'),
                        _ShortcutChip('← / →', '快退 / 快进 10 秒'),
                        _ShortcutChip('F', '原生全屏切换'),
                        _ShortcutChip('Esc', '退出全屏 / 关闭播放窗'),
                        _ShortcutChip('双击画面', '切换全屏'),
                        _ShortcutChip('拖动顶栏', '移动无边框窗口'),
                      ],
                    ),
                    const SizedBox(height: 22),
                    _sectionTitle('核心功能使用指南'),
                    const SizedBox(height: 10),
                    const _HelpRow(
                      icon: Icons.open_in_new_rounded,
                      title: '独立原生播放窗口（边看边逛）',
                      desc:
                          '点击播放后弹出独立暗色播放窗，主窗口可随时继续逛片、搜索；支持窗口置顶悬浮与单窗复用切集。',
                    ),
                    const _HelpRow(
                      icon: Icons.storage_rounded,
                      title: '本地 SQLite 索引与多维筛选',
                      desc:
                          '启动空闲后后台低速采集各源文本元数据（不占大图/视频空间）。搜索默认勾选「使用本地索引」，支持按频道、题材、地区、年份、状态、评分与排序毫秒级检索。',
                    ),
                    const _HelpRow(
                      icon: Icons.notifications_active_outlined,
                      title: '收藏、追剧提醒与隐藏剧集',
                      desc:
                          '详情页可一键收藏、追剧或隐藏已看剧集；追剧有新集时自动亮起「有更新」标签，隐藏剧将自动从首页、分类与搜索中跨源过滤。',
                    ),
                    const _HelpRow(
                      icon: Icons.offline_pin_outlined,
                      title: '离线下载与本地优先播放',
                      desc:
                          '详情页选集右侧可直接下载（支持 m3u8/mp4，无需 ffmpeg）；已下载剧集点击播放时自动直连本地文件离线播放。',
                    ),
                    const SizedBox(height: 14),
                    const Divider(color: TVBoxColors.divider),
                    const SizedBox(height: 10),
                    const Text(
                      '免责声明：V8 视听仅作为本地多源媒体聚合与播放客户端，不存储或提供任何影视内容；全部视频元数据与播放流均来源于用户自行配置的第三方公开接口。',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    );
  }
}

class _ShortcutChip extends StatelessWidget {
  final String keyLabel;
  final String action;

  const _ShortcutChip(this.keyLabel, this.action);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: TVBoxColors.background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: TVBoxColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: TVBoxColors.surfaceHigh,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              keyLabel,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            action,
            style: const TextStyle(
              fontSize: 12,
              color: TVBoxColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _HelpRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String desc;

  const _HelpRow({
    required this.icon,
    required this.title,
    required this.desc,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: TVBoxColors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: TVBoxColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
