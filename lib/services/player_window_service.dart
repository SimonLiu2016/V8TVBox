import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../ui/player/player_page.dart';

/// 主窗口与独立原生播放窗口之间传递的播放任务载荷。
class PlayerLaunchPayload {
  final VideoDetail detail;
  final List<PlaySource> allSources;
  final int sourceIndex;
  final int episodeIndex;

  /// 已下载剧集的本地文件路径映射（ep.url -> 本地绝对路径），实现本地优先播放。
  final Map<String, String> localPaths;

  const PlayerLaunchPayload({
    required this.detail,
    required this.allSources,
    required this.sourceIndex,
    required this.episodeIndex,
    this.localPaths = const {},
  });

  PlaySource get currentSource {
    if (allSources.isEmpty) {
      return const PlaySource(name: '', episodes: []);
    }
    return allSources[sourceIndex.clamp(0, allSources.length - 1)];
  }

  Episode get currentEpisode {
    final eps = currentSource.episodes;
    if (eps.isEmpty) {
      return const Episode(name: '', url: '');
    }
    return eps[episodeIndex.clamp(0, eps.length - 1)];
  }

  Map<String, dynamic> toJson() => {
    'detail': {
      'id': detail.id,
      'title': detail.title,
      'subTitle': detail.subTitle,
      'poster': detail.poster,
      'actor': detail.actor,
      'director': detail.director,
      'blurb': detail.blurb,
      'remarks': detail.remarks,
      'year': detail.year,
      'area': detail.area,
      'lang': detail.lang,
      'typeName': detail.typeName,
      'rating': detail.rating,
      'playUrl': detail.playUrl,
      'playFrom': detail.playFrom,
      'playNote': detail.playNote,
      'sourceId': detail.sourceId,
    },
    'allSources': allSources
        .map(
          (s) => {
            'name': s.name,
            'sourceId': s.sourceId,
            'episodes': s.episodes
                .map((e) => {'name': e.name, 'url': e.url})
                .toList(),
          },
        )
        .toList(),
    'sourceIndex': sourceIndex,
    'episodeIndex': episodeIndex,
    'localPaths': localPaths,
  };

  factory PlayerLaunchPayload.fromJson(Map<String, dynamic> json) {
    final d = json['detail'] as Map<String, dynamic>;
    final rawSources = (json['allSources'] as List<dynamic>? ?? const []);
    final sources = rawSources.map((s) {
      final sm = s as Map<String, dynamic>;
      final eps = (sm['episodes'] as List<dynamic>? ?? const []).map((e) {
        final em = e as Map<String, dynamic>;
        return Episode(
          name: em['name'] as String? ?? '',
          url: em['url'] as String? ?? '',
        );
      }).toList();
      return PlaySource(
        name: sm['name'] as String? ?? '',
        episodes: eps,
        sourceId: sm['sourceId'] as String? ?? '',
      );
    }).toList();

    final detail = VideoDetail(
      id: (d['id'] as num?)?.toInt() ?? 0,
      title: d['title'] as String? ?? '',
      subTitle: d['subTitle'] as String? ?? '',
      poster: d['poster'] as String? ?? '',
      actor: d['actor'] as String? ?? '',
      director: d['director'] as String? ?? '',
      blurb: d['blurb'] as String? ?? '',
      remarks: d['remarks'] as String? ?? '',
      year: d['year'] as String? ?? '',
      area: d['area'] as String? ?? '',
      lang: d['lang'] as String? ?? '',
      typeName: d['typeName'] as String? ?? '',
      rating: d['rating'] as String? ?? '',
      playUrl: d['playUrl'] as String? ?? '',
      playFrom: d['playFrom'] as String? ?? '',
      playNote: d['playNote'] as String? ?? '',
      playSources: sources,
      sourceId: d['sourceId'] as String? ?? '',
    );

    final rawLocal = json['localPaths'] as Map<String, dynamic>?;
    final localPaths = rawLocal == null
        ? const <String, String>{}
        : rawLocal.map((k, v) => MapEntry(k, v.toString()));

    return PlayerLaunchPayload(
      detail: detail,
      allSources: sources,
      sourceIndex: (json['sourceIndex'] as num?)?.toInt() ?? 0,
      episodeIndex: (json['episodeIndex'] as num?)?.toInt() ?? 0,
      localPaths: localPaths,
    );
  }

  String encode() => jsonEncode(toJson());

  static PlayerLaunchPayload decode(String raw) =>
      PlayerLaunchPayload.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

/// 独立原生播放窗口服务：
/// - macOS 上通过 `PlayerWindowManager` 打开/复用独立 `NSWindow`，主窗口保持自由浏览。
/// - 非 macOS 或测试环境通道不可用时，优雅降级为路由打开 `PlayerPage`。
class PlayerWindowService {
  static const MethodChannel _mainChannel = MethodChannel(
    'com.v8en.tv/player_window',
  );
  static const MethodChannel controlChannel = MethodChannel(
    'com.v8en.tv/player_window_control',
  );

  /// 打开或复用独立原生播放窗口。
  static Future<void> open({
    required BuildContext context,
    required VideoDetail detail,
    required PlaySource source,
    required Episode episode,
    List<PlaySource>? allSources,
    int initialSourceIndex = 0,
    Map<String, String>? localPaths,
  }) async {
    final sources = allSources != null && allSources.isNotEmpty
        ? allSources
        : [source];
    final safeSrcIdx = initialSourceIndex.clamp(0, sources.length - 1);
    final eps = sources[safeSrcIdx].episodes;
    var epIdx = eps.indexWhere((e) => e.url == episode.url);
    if (epIdx < 0) epIdx = 0;

    // 自动检查本地已下载文件（本地优先播放）
    final resolvedLocalPaths = <String, String>{...?localPaths};
    try {
      final appState = context.read<AppState>();
      for (final s in sources) {
        for (final ep in s.episodes) {
          if (resolvedLocalPaths.containsKey(ep.url)) continue;
          final path = await appState.downloads.findLocalPlayable(
            detail.id,
            ep.name,
            ep.url,
          );
          if (path != null) {
            resolvedLocalPaths[ep.url] = path;
          }
        }
      }
    } catch (_) {
      // 无 Provider 环境（如单测）静默跳过
    }

    if (Platform.isMacOS) {
      try {
        final payload = PlayerLaunchPayload(
          detail: detail,
          allSources: sources,
          sourceIndex: safeSrcIdx,
          episodeIndex: epIdx,
          localPaths: resolvedLocalPaths,
        );
        final opened = await _mainChannel.invokeMethod<bool>(
          'openPlayer',
          payload.encode(),
        );
        if (opened == true) return;
      } on MissingPluginException {
        // 测试环境或未注册通道时走降级
      } catch (_) {
        // 原生通道异常时回退到页内播放
      }
    }

    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PlayerPage(
          detail: detail,
          source: source,
          episode: episode,
          allSources: sources,
          initialSourceIndex: safeSrcIdx,
          localPaths: resolvedLocalPaths,
        ),
      ),
    );
  }

  static Future<void> notifyReady() async {
    if (!Platform.isMacOS) return;
    try {
      await controlChannel.invokeMethod<void>('ready');
    } catch (_) {}
  }

  static Future<void> closeWindow() async {
    if (!Platform.isMacOS) return;
    try {
      await controlChannel.invokeMethod<void>('closeWindow');
    } catch (_) {}
  }

  static Future<void> setAlwaysOnTop(bool enabled) async {
    if (!Platform.isMacOS) return;
    try {
      await controlChannel.invokeMethod<void>('setAlwaysOnTop', enabled);
    } catch (_) {}
  }

  static Future<void> toggleFullscreen() async {
    if (!Platform.isMacOS) return;
    try {
      await controlChannel.invokeMethod<void>('toggleFullscreen');
    } catch (_) {}
  }

  static Future<void> setTitle(String title) async {
    if (!Platform.isMacOS) return;
    try {
      await controlChannel.invokeMethod<void>('setTitle', title);
    } catch (_) {}
  }

  static Future<void> startDrag() async {
    if (!Platform.isMacOS) return;
    try {
      await controlChannel.invokeMethod<void>('startDrag');
    } catch (_) {}
  }

  static Future<void> toggleZoom() async {
    if (!Platform.isMacOS) return;
    try {
      await controlChannel.invokeMethod<void>('toggleZoom');
    } catch (_) {}
  }
}
