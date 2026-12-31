import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/catalog_db.dart';
import '../../services/player_window_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/poster_image.dart';

/// 离线下载管理页：查看下载队列、实时进度、一键本地播放、取消与删除释放空间。
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  String _fmtBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var val = bytes.toDouble();
    var idx = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024;
      idx++;
    }
    return '${val.toStringAsFixed(idx == 0 ? 0 : 1)} ${units[idx]}';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final tasks = state.downloads.tasks;

    return ColoredBox(
      color: TVBoxColors.background,
      child: Padding(
        padding: const EdgeInsets.only(top: 64),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 12, 36, 12),
              child: Row(
                children: [
                  const Text(
                    '离线下载',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    '共 ${tasks.length} 项 · 已下载视频点击播放将自动使用本地文件',
                    style: const TextStyle(
                      fontSize: 12,
                      color: TVBoxColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: tasks.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无下载任务，可在影片详情页的选集按钮右侧点击下载图标',
                        style: TextStyle(color: TVBoxColors.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(36, 8, 36, 36),
                      itemCount: tasks.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (ctx, i) => _buildCard(ctx, state, tasks[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    AppState state,
    DownloadTaskRecord t,
  ) {
    final statusLabel = switch (t.status) {
      'completed' => '已下载 · ${_fmtBytes(t.bytesDownloaded)}',
      'downloading' =>
        t.totalSegments > 0
            ? '下载中 ${(t.progress * 100).round()}% (${t.doneSegments}/${t.totalSegments} 分片 · ${_fmtBytes(t.bytesDownloaded)})'
            : '下载中 ${(t.progress * 100).round()}% (${_fmtBytes(t.bytesDownloaded)})',
      'canceled' => '已取消',
      'failed' => '失败：${t.error ?? "未知错误"}',
      _ => '排队中',
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: TVBoxColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: t.isCompleted
              ? const Color(0xFF1DB954).withValues(alpha: 0.45)
              : TVBoxColors.divider,
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 56,
              height: 80,
              child: V8PosterImage(imageUrl: t.poster, fallbackIconSize: 22),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${t.title} · ${t.epName}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 12,
                    color: t.isCompleted
                        ? const Color(0xFF4ADE80)
                        : t.status == 'failed'
                        ? Colors.redAccent
                        : TVBoxColors.textSecondary,
                  ),
                ),
                if (t.isActive) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: t.progress > 0 ? t.progress : null,
                    color: TVBoxColors.accent,
                    backgroundColor: TVBoxColors.surfaceHigh,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (t.isCompleted)
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('本地播放'),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
              ),
              onPressed: () => _playLocal(context, t),
            ),
          if (t.isActive)
            OutlinedButton(
              onPressed: () => state.downloads.cancelTask(t.id),
              child: const Text('取消'),
            ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: '删除本地文件与记录',
            icon: const Icon(
              Icons.delete_outline,
              color: TVBoxColors.textSecondary,
            ),
            onPressed: () => state.downloads.deleteTask(t.id),
          ),
        ],
      ),
    );
  }

  void _playLocal(BuildContext context, DownloadTaskRecord t) {
    final ep = Episode(name: t.epName, url: t.epUrl);
    final src = PlaySource(name: t.sourceName, episodes: [ep]);
    final detail = VideoDetail(
      id: t.vodId,
      title: t.title,
      subTitle: '',
      poster: t.poster,
      actor: '',
      director: '',
      blurb: '',
      remarks: '',
      year: '',
      area: '',
      lang: '',
      typeName: '',
      rating: '',
      playUrl: '',
      playFrom: t.sourceName,
      playNote: '',
      playSources: [src],
      sourceId: t.sourceId,
    );
    PlayerWindowService.open(
      context: context,
      detail: detail,
      source: src,
      episode: ep,
      allSources: [src],
      initialSourceIndex: 0,
      localPaths: {t.epUrl: t.localPath},
    );
  }
}
