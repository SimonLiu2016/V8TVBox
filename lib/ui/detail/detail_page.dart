import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/maccms_client.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../player/player_page.dart';

/// 沉浸式详情页：背景海报 + 元数据 + 线路/选集 + 播放。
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final state = context.read<AppState>();
    // 用条目来源优先，其次第一个启用源
    var src = state.sources
        .where((s) => s.id == widget.item.sourceId)
        .cast<Source?>()
        .firstWhere((s) => s != null && s.enabled, orElse: () => null);
    src ??= state.enabledSources.firstOrNull;
    if (src == null) {
      setState(() {
        _loading = false;
        _error = '无可用源';
      });
      return;
    }
    try {
      final raw = await state.fetchDetail(src, widget.item.id);
      final sources = parsePlaySources(
        playUrl: raw.playUrl,
        playFrom: raw.playFrom,
        playNote: raw.playNote,
      );
      setState(() {
        _detail = raw.copyWith(playSources: sources);
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final item = widget.item;

    return Scaffold(
      backgroundColor: TVBoxColors.background,
      body: Stack(
        children: [
          // 背景海报
          if (_detail != null)
            Positioned.fill(
              child: CachedNetworkImage(
                imageUrl: _detail!.poster.isNotEmpty
                    ? _detail!.poster
                    : item.poster,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) =>
                    Container(color: TVBoxColors.surface),
              ),
            ),
          // 背景模糊层
          Container(color: TVBoxColors.background.withValues(alpha: 0.75)),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 顶部返回
                IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.pop(context),
                ),
                Expanded(child: _content(state)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(AppState state) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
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
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            d.title,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          if (d.subTitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                d.subTitle,
                style: const TextStyle(
                  fontSize: 13,
                  color: TVBoxColors.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              _meta(d.year),
              _meta(d.area),
              _meta(d.lang),
              _meta(d.typeName),
              if (d.rating.isNotEmpty && d.rating != '0.0')
                _meta('★ ${d.rating}'),
              _meta(d.remarks),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: const Text('立即播放'),
                onPressed: _playFirst,
              ),
              const SizedBox(width: 12),
              if (d.playSources.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.playlist_play),
                  label: Text('选集 · ${d.playSources.length} 线路'),
                  onPressed: () {
                    _showEpisodes(d);
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (d.blurb.isNotEmpty) ...[
            const Text(
              '简介',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              d.blurb,
              style: const TextStyle(
                fontSize: 13,
                color: TVBoxColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (d.actor.isNotEmpty) _info('主演', d.actor),
          if (d.director.isNotEmpty) _info('导演', d.director),
        ],
      ),
    );
  }

  Widget _meta(String text) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: TVBoxColors.surfaceHigh,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }

  Widget _info(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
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
            TextSpan(text: value, style: const TextStyle(fontSize: 13)),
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
    _openPlayer(d, d.playSources[0], d.playSources[0].episodes.first);
  }

  void _showEpisodes(VideoDetail d) {
    showModalBottomSheet(
      context: context,
      backgroundColor: TVBoxColors.surface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SizedBox(
          height: 400,
          child: Column(
            children: [
              // 线路选择
              SizedBox(
                height: 48,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: d.playSources.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final active = i == _sourceIdx;
                    return ChoiceChip(
                      label: Text(d.playSources[i].name),
                      selected: active,
                      onSelected: (_) {
                        setSheetState(() => _sourceIdx = i);
                      },
                    );
                  },
                ),
              ),
              const Divider(),
              // 选集
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 100,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2,
                  ),
                  itemCount: d.playSources[_sourceIdx].episodes.length,
                  itemBuilder: (_, i) {
                    final ep = d.playSources[_sourceIdx].episodes[i];
                    return OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openPlayer(d, d.playSources[_sourceIdx], ep);
                      },
                      child: Text(
                        ep.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPlayer(VideoDetail d, PlaySource src, Episode ep) {
    final appState = context.read<AppState>();
    final source = appState.sources
        .where((s) => s.id == (d.sourceId.isNotEmpty ? d.sourceId : ''))
        .firstOrNull;
    final srcIdx = d.playSources.indexOf(src);
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PlayerPage(
          detail: d,
          source: src,
          episode: ep,
          src: source,
          allSources: d.playSources,
          initialSourceIndex: srcIdx < 0 ? 0 : srcIdx,
        ),
      ),
    );
  }
}
