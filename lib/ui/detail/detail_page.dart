import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../services/catalog_db.dart';
import '../../services/player_window_service.dart';
import '../../services/window_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../category/search_page.dart';
import '../widgets/poster_image.dart';

/// 独立沉浸式详情页：无标题栏顶栏 + 电影感背景海报 + 收藏/追剧/隐藏操作 + 内联线路/选集与离线下载。
class DetailPage extends StatefulWidget {
  final VideoItem item;

  const DetailPage({super.key, required this.item});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  VideoDetail? _detail;
  bool _loading = true;
  String? _error;
  int _sourceIdx = 0;
  late List<String> _tags;
  late bool _isAdult;
  bool _isManualTag = false;

  @override
  void initState() {
    super.initState();
    _tags = List<String>.from(widget.item.aiTags);
    _isAdult = widget.item.isAdult;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final state = context.read<AppState>();
    // 打开详情页即自动清除追剧「有更新」未读标签
    await state.markFollowingRead(
      widget.item.title,
      latestRemarks: widget.item.remarks,
    );
    // 同步本地索引中的最新标签与成人状态（确保人工修改立即可见）
    final tagState = await state.catalogDb.getVideoTagState(widget.item.title);
    if (tagState != null && mounted) {
      setState(() {
        _tags = tagState.tags;
        _isAdult = tagState.isAdult;
        _isManualTag = tagState.isManual;
      });
    }

    try {
      final aggregated = await state.fetchAggregatedDetail(widget.item);
      if (!mounted) return;
      await state.markFollowingRead(
        aggregated.title.isNotEmpty ? aggregated.title : widget.item.title,
        latestRemarks: aggregated.remarks,
      );
      if (!mounted) return;
      setState(() {
        _detail = aggregated;
        _sourceIdx = 0;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final posterUrl = (_detail != null && _detail!.poster.isNotEmpty)
        ? _detail!.poster
        : item.poster;
    final leftInset = Platform.isMacOS ? 80.0 : 16.0;

    return Scaffold(
      backgroundColor: TVBoxColors.background,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 460,
            child: Stack(
              fit: StackFit.expand,
              children: [
                V8PosterImage(
                  imageUrl: posterUrl,
                  fallbackUrls: item.fallbackPosters,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -0.25),
                  showFallbackIcon: false,
                ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 0.55, 1.0],
                      colors: [
                        TVBoxColors.background.withValues(alpha: 0.55),
                        TVBoxColors.background.withValues(alpha: 0.78),
                        TVBoxColors.background,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned.fill(
            child: Column(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onPanStart: (_) => WindowService.startDrag(),
                  onDoubleTap: WindowService.toggleZoom,
                  child: Container(
                    height: 60,
                    padding: EdgeInsets.only(left: leftInset, right: 24),
                    child: Row(
                      children: [
                        TextButton.icon(
                          icon: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          label: const Text(
                            '返回',
                            style: TextStyle(color: Colors.white, fontSize: 14),
                          ),
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.1,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(child: _content(posterUrl)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(String posterUrl) {
    final state = context.watch<AppState>();
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: TVBoxColors.accent),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              style: const TextStyle(color: TVBoxColors.textSecondary),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final d = _detail!;
    final hasSources = d.playSources.isNotEmpty;
    final activeSource = hasSources
        ? d.playSources[_sourceIdx.clamp(0, d.playSources.length - 1)]
        : null;

    final itemSnapshot = VideoItem(
      id: d.id,
      title: d.title,
      typeId: widget.item.typeId,
      typeName: d.typeName.isNotEmpty ? d.typeName : widget.item.typeName,
      poster: posterUrl,
      slidePoster: widget.item.slidePoster,
      remarks: d.remarks.isNotEmpty ? d.remarks : widget.item.remarks,
      year: d.year,
      area: d.area,
      rating: d.rating,
      sourceId: d.sourceId.isNotEmpty ? d.sourceId : widget.item.sourceId,
    );

    final isFav = state.isFavorite(itemSnapshot);
    final isFollowing = state.isFollowing(itemSnapshot);
    final isHidden = state.isHidden(itemSnapshot);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(40, 16, 40, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 196,
                  height: 290,
                  child: V8PosterImage(
                    imageUrl: posterUrl,
                    fallbackUrls: widget.item.fallbackPosters,
                  ),
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.title,
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                    if (d.subTitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          d.subTitle,
                          style: const TextStyle(
                            fontSize: 14,
                            color: TVBoxColors.textSecondary,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (d.rating.isNotEmpty && d.rating != '0.0')
                          _meta('★ ${d.rating}', highlight: true),
                        _meta(d.year),
                        _meta(d.area),
                        _meta(d.lang),
                        _meta(d.typeName),
                        _meta(d.remarks),
                        if (_isAdult)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.redAccent.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: Colors.redAccent.withValues(alpha: 0.7),
                              ),
                            ),
                            child: const Text(
                              '18+ 成人',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFFFCA5A5),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        for (final tag in _tags)
                          InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => SearchPage(
                                  initialAiTag: tag,
                                  standalone: true,
                                ),
                              ),
                            ),
                            child: Tooltip(
                              message: '按标签「$tag」检索同类影片',
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: TVBoxColors.accent.withValues(
                                    alpha: 0.16,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: TVBoxColors.accent.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '# $tag',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        InkWell(
                          borderRadius: BorderRadius.circular(4),
                          onTap: () => _showEditTagsDialog(context, state, d),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isManualTag
                                      ? Icons.edit_rounded
                                      : Icons.add_rounded,
                                  size: 13,
                                  color: Colors.white70,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _isManualTag ? '编辑标签(已锁定)' : '编辑标签',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.play_arrow_rounded, size: 24),
                          label: Text(
                            hasSources ? '立即播放' : '暂无可播线路',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 26,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onPressed: hasSources ? _playFirst : null,
                        ),
                        // 快捷标记/取消成人内容按钮
                        OutlinedButton.icon(
                          icon: Icon(
                            _isAdult
                                ? Icons.no_adult_content_rounded
                                : Icons.shield_outlined,
                            size: 18,
                          ),
                          label: Text(_isAdult ? '取消成人标记' : '标记为成人'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _isAdult
                                ? const Color(0xFFFCA5A5)
                                : Colors.white70,
                            side: BorderSide(
                              color: _isAdult
                                  ? Colors.redAccent
                                  : Colors.white24,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                          ),
                          onPressed: () =>
                              _quickToggleAdult(context, state, d),
                        ),
                        // 收藏按钮
                        OutlinedButton.icon(
                          icon: Icon(
                            isFav
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            size: 18,
                          ),
                          label: Text(isFav ? '已收藏' : '收藏'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isFav
                                ? TVBoxColors.accent
                                : Colors.white,
                            side: BorderSide(
                              color: isFav
                                  ? TVBoxColors.accent
                                  : Colors.white24,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                          ),
                          onPressed: () => state.toggleFavorite(itemSnapshot),
                        ),
                        // 追剧按钮
                        OutlinedButton.icon(
                          icon: Icon(
                            isFollowing
                                ? Icons.notifications_active_rounded
                                : Icons.notifications_none_rounded,
                            size: 18,
                          ),
                          label: Text(isFollowing ? '追剧中' : '追剧'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isFollowing
                                ? const Color(0xFFFBBF24)
                                : Colors.white,
                            side: BorderSide(
                              color: isFollowing
                                  ? const Color(0xFFFBBF24)
                                  : Colors.white24,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                          ),
                          onPressed: () => state.toggleFollow(itemSnapshot),
                        ),
                        // 隐藏按钮
                        OutlinedButton.icon(
                          icon: Icon(
                            isHidden
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                          label: Text(isHidden ? '取消隐藏' : '隐藏此剧'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: TVBoxColors.textSecondary,
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                          ),
                          onPressed: () async {
                            if (isHidden) {
                              await state.unhideItem(itemSnapshot.title);
                            } else {
                              await state.hideItem(itemSnapshot);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('已加入隐藏列表，可在「我的片单 → 已隐藏」恢复'),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (d.blurb.isNotEmpty) ...[
                      Text(
                        d.blurb,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.6,
                          color: TVBoxColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (d.director.isNotEmpty) _info('导演', d.director),
                    if (d.actor.isNotEmpty) _info('主演', d.actor),
                  ],
                ),
              ),
            ],
          ),
          // 内联线路与选集网格（含单集下载按钮与本地已下载标识）
          if (!hasSources) ...[
            const SizedBox(height: 36),
            const Divider(color: TVBoxColors.divider),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: TVBoxColors.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: TVBoxColors.divider),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: TVBoxColors.textSecondary,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '该影片暂无可直链播放的线路（仅官采网页或私有加密线路已自动过滤）。',
                      style: TextStyle(
                        fontSize: 13,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (activeSource != null) ...[
            const SizedBox(height: 36),
            const Divider(color: TVBoxColors.divider),
            const SizedBox(height: 20),
            Row(
              children: [
                const Text(
                  '选集播放',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List.generate(d.playSources.length, (i) {
                        final active = i == _sourceIdx;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(d.playSources[i].name),
                            selected: active,
                            selectedColor: TVBoxColors.accent,
                            labelStyle: TextStyle(
                              color: active
                                  ? Colors.white
                                  : TVBoxColors.textSecondary,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                            onSelected: (_) => setState(() => _sourceIdx = i),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: List.generate(activeSource.episodes.length, (i) {
                final ep = activeSource.episodes[i];
                final dlTask = state.downloads.findTask(d.id, ep.name, ep.url);
                final downloaded = dlTask?.isCompleted ?? false;
                final downloading = dlTask?.isActive ?? false;

                return Container(
                  width: 148,
                  height: 42,
                  decoration: BoxDecoration(
                    color: TVBoxColors.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: downloaded
                          ? const Color(0xFF1DB954).withValues(alpha: 0.65)
                          : TVBoxColors.divider,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(6),
                          ),
                          onTap: () => _openPlayer(d, activeSource, ep),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                ep.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // 下载 / 进度 / 已下载标识
                      Tooltip(
                        message: downloaded
                            ? '已下载（点击左侧优先播放本地视频）'
                            : downloading
                            ? '下载中 ${(dlTask!.progress * 100).round()}%'
                            : '离线下载本集',
                        child: InkWell(
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(6),
                          ),
                          onTap: downloaded || downloading
                              ? null
                              : () {
                                  state.downloads.enqueue(
                                    detail: d,
                                    source: activeSource,
                                    episode: ep,
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('已开始下载：${d.title} ${ep.name}'),
                                    ),
                                  );
                                },
                          child: SizedBox(
                            width: 34,
                            height: 42,
                            child: Center(
                              child: downloaded
                                  ? const Icon(
                                      Icons.offline_pin_rounded,
                                      size: 16,
                                      color: Color(0xFF4ADE80),
                                    )
                                  : downloading
                                  ? SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        value: dlTask!.progress > 0
                                            ? dlTask.progress
                                            : null,
                                        strokeWidth: 2,
                                        color: TVBoxColors.accent,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.download_rounded,
                                      size: 16,
                                      color: TVBoxColors.textSecondary,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _meta(String text, {bool highlight = false}) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: highlight
            ? TVBoxColors.accent.withValues(alpha: 0.85)
            : TVBoxColors.surfaceHigh,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: Colors.white),
      ),
    );
  }

  Widget _info(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label：',
              style: const TextStyle(
                color: TVBoxColors.textSecondary,
                fontSize: 13,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  void _playFirst() {
    final d = _detail!;
    if (d.playSources.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('该视频暂无可用播放源')));
      return;
    }
    final src = d.playSources[_sourceIdx.clamp(0, d.playSources.length - 1)];
    if (src.episodes.isEmpty) return;
    _openPlayer(d, src, src.episodes.first);
  }

  Future<void> _quickToggleAdult(
    BuildContext context,
    AppState state,
    VideoDetail d,
  ) async {
    final nextAdult = !_isAdult;
    final nextTags = List<String>.from(_tags);
    if (nextAdult) {
      if (!nextTags.contains('成人')) nextTags.insert(0, '成人');
      if (!nextTags.contains('限制级')) nextTags.insert(1, '限制级');
    } else {
      nextTags.removeWhere((t) => t == '成人' || t == '限制级');
    }
    final title = d.title.isNotEmpty ? d.title : widget.item.title;
    await state.updateManualVideoTags(
      title: title,
      tags: nextTags,
      isAdult: nextAdult,
    );
    if (!context.mounted) return;
    setState(() {
      _isAdult = nextAdult;
      _tags = normalizeManualTagList(nextTags);
      _isManualTag = true;
    });
    if (nextAdult && state.childProtectionEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已标记为成人内容，儿童保护开启时已自动屏蔽')),
      );
      Navigator.of(context).maybePop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(nextAdult ? '已标记为成人内容（人工锁定）' : '已取消成人标记（人工锁定）'),
        ),
      );
    }
  }

  Future<void> _showEditTagsDialog(
    BuildContext context,
    AppState state,
    VideoDetail d,
  ) async {
    final inputCtrl = TextEditingController();
    var workingTags = List<String>.from(_tags);
    var workingAdult = _isAdult;
    const presetTags = [
      '成人',
      '限制级',
      '伦理',
      '悬疑',
      '科幻',
      '动作',
      '喜剧',
      '爱情',
      '古装',
      '甜宠',
      '犯罪',
      '治愈',
      '合家欢',
      '纪录',
      '热血',
    ];

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          void addFromInput() {
            final added = normalizeManualTagList([inputCtrl.text]);
            if (added.isEmpty) return;
            setDlgState(() {
              for (final t in added) {
                if (!workingTags.contains(t)) workingTags.add(t);
                if (t == '成人' || t == '限制级' || t == '伦理') {
                  workingAdult = true;
                }
              }
              inputCtrl.clear();
            });
          }

          return AlertDialog(
            backgroundColor: TVBoxColors.surface,
            title: Text('编辑标签 · ${d.title.isNotEmpty ? d.title : widget.item.title}'),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeTrackColor: Colors.redAccent,
                      title: const Text(
                        '成人 / 限制级内容',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        '开启后在「儿童保护」模式下将彻底隐藏，且人工锁定不会被 AI 或采集覆盖',
                        style: TextStyle(
                          fontSize: 11,
                          color: TVBoxColors.textSecondary,
                        ),
                      ),
                      value: workingAdult,
                      onChanged: (v) => setDlgState(() {
                        workingAdult = v;
                        if (v) {
                          if (!workingTags.contains('成人')) {
                            workingTags.insert(0, '成人');
                          }
                          if (!workingTags.contains('限制级')) {
                            workingTags.insert(1, '限制级');
                          }
                        } else {
                          workingTags.removeWhere(
                            (t) => t == '成人' || t == '限制级',
                          );
                        }
                      }),
                    ),
                    const Divider(),
                    const SizedBox(height: 6),
                    const Text(
                      '当前标签（点击 × 删除）：',
                      style: TextStyle(
                        fontSize: 12,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (workingTags.isEmpty)
                      const Text(
                        '暂无标签，可在下方输入或点选常用标签添加',
                        style: TextStyle(
                          fontSize: 12,
                          color: TVBoxColors.textSecondary,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: workingTags
                            .map(
                              (t) => InputChip(
                                label: Text(
                                  '# $t',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onDeleted: () => setDlgState(
                                  () => workingTags.remove(t),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: inputCtrl,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              labelText: '添加自定义标签（支持逗号/空格分隔多个）',
                              isDense: true,
                            ),
                            onSubmitted: (_) => addFromInput(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: addFromInput,
                          child: const Text('添加'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '常用快捷标签：',
                      style: TextStyle(
                        fontSize: 12,
                        color: TVBoxColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: presetTags
                          .map(
                            (t) => FilterChip(
                              label: Text(
                                t,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: workingTags.contains(t),
                              onSelected: (selected) => setDlgState(() {
                                if (selected) {
                                  if (!workingTags.contains(t)) {
                                    workingTags.add(t);
                                  }
                                  if (t == '成人' || t == '限制级' || t == '伦理') {
                                    workingAdult = true;
                                  }
                                } else {
                                  workingTags.remove(t);
                                }
                              }),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  if (inputCtrl.text.trim().isNotEmpty) {
                    addFromInput();
                  }
                  Navigator.pop(ctx, true);
                },
                child: const Text('保存并锁定'),
              ),
            ],
          );
        },
      ),
    );
    inputCtrl.dispose();
    if (saved != true || !context.mounted) return;

    final title = d.title.isNotEmpty ? d.title : widget.item.title;
    final cleaned = normalizeManualTagList(workingTags);
    await state.updateManualVideoTags(
      title: title,
      tags: cleaned,
      isAdult: workingAdult,
    );
    if (!context.mounted) return;
    setState(() {
      _tags = cleaned;
      _isAdult = workingAdult;
      _isManualTag = true;
    });
    if (workingAdult && state.childProtectionEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已标记为成人内容，儿童保护开启时已自动屏蔽')),
      );
      Navigator.of(context).maybePop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ 影片标签已保存并人工锁定')),
      );
    }
  }

  void _openPlayer(VideoDetail d, PlaySource src, Episode ep) {
    final srcIdx = d.playSources.indexOf(src);
    PlayerWindowService.open(
      context: context,
      detail: d,
      source: src,
      episode: ep,
      allSources: d.playSources,
      initialSourceIndex: srcIdx < 0 ? 0 : srcIdx,
    );
  }
}
