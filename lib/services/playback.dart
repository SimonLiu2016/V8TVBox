import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/tvbox_error.dart';
import '../models/models.dart';

/// 解析后的可播放地址。
class ResolvedPlayable {
  final String url;
  final bool wasResolved; // 是否需要解析才能得到该地址
  final String? error;

  const ResolvedPlayable({
    required this.url,
    this.wasResolved = false,
    this.error,
  });

  bool get ok => error == null && url.isNotEmpty;
}

/// 播放地址解析器：直链直接播放；非直链做 HTTP 探测/提取 m3u8。
class PlayUrlResolver {
  final Dio _dio;

  PlayUrlResolver({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
              headers: {
                'User-Agent':
                    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
                    'AppleWebKit/537.36 (KHTML, like Gecko) '
                    'Chrome/126.0 Safari/537.36',
                'Accept': '*/*',
              },
              responseType: ResponseType.plain,
            ),
          );

  /// 解析一个分集地址为可播放地址。
  Future<ResolvedPlayable> resolve(Episode episode) async {
    if (episode.isDirect) {
      return ResolvedPlayable(url: episode.url);
    }
    if (!episode.isHttpUrl) {
      return const ResolvedPlayable(
        url: '',
        error: '该线路为私有加密格式，无法直接播放，请切换其他线路',
      );
    }
    if (episode.isOfficialWebPage) {
      return const ResolvedPlayable(
        url: '',
        error: '该线路为视频网站官采网页，无法直接播放，请切换其他线路',
      );
    }
    try {
      final url = await _probe(episode.url);
      if (url != null) {
        return ResolvedPlayable(url: url, wasResolved: true);
      }
      return ResolvedPlayable(url: '', error: '无法解析该播放地址（可能需要解密或非标准协议）');
    } catch (e) {
      return ResolvedPlayable(url: '', error: normalizeError(e).friendly);
    }
  }

  /// 探测非直链地址：抓取页面/文本，尝试提取 .m3u8 或 .mp4 地址。
  ///
  /// 兼容常见播放页写法：
  /// - 绝对地址：`https://host/path/index.m3u8?sign=...`
  /// - 相对地址：`const url = "/20241031/xxx/index.m3u8?sign=..."`（如 ffzy 分享页）
  /// - 页面里 `const vid = '.../index.m3u8'`（如 kuktxu / gsuus / huyall 的 /play/ 页）
  Future<String?> _probe(String url) async {
    try {
      final resp = await _dio.get<String>(url);
      final body = resp.data ?? '';
      // 直接就是 m3u8 文本内容
      final trimmed = body.trim();
      if (trimmed.startsWith('#EXTM3U')) {
        final m = RegExp(
          r'^[^#\n\r].*?\.(?:m3u8|mp4)(?:[?#][^\s]*)?',
          multiLine: true,
        ).firstMatch(trimmed);
        if (m != null) {
          return _absolutize(url, m.group(0)!);
        }
      }
      // 在页面 HTML/JS 中找 m3u8 或 mp4 地址。
      final patterns = [
        RegExp(r'''https?://[^\s"\'<>]+?\.m3u8[^\s"\'<>]*'''),
        RegExp(r'''https?://[^\s"\'<>]+?\.mp4[^\s"\'<>]*'''),
        RegExp(
          r'''["']((?:/|\./|\.\./)[^"'\s<>]+?\.(?:m3u8|mp4)(?:\?[^"'\s<>]*)?)["']''',
        ),
        RegExp(r'''["']([^"'\s<>:/]+?\.(?:m3u8|mp4)(?:\?[^"'\s<>]*)?)["']'''),
      ];
      for (final p in patterns) {
        final m = p.firstMatch(body);
        if (m == null) continue;
        final raw = m.groupCount >= 1 && m.group(1) != null
            ? m.group(1)!
            : m.group(0)!;
        final cleaned = _absolutize(
          url,
          raw.replaceAll(r'\', '').replaceAll('"', '').replaceAll("'", ''),
        );
        if (cleaned.contains('.m3u8') || cleaned.contains('.mp4')) {
          return cleaned;
        }
      }
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        // WAF 拦截，无法解析
        return null;
      }
      rethrow;
    }
  }

  String _absolutize(String base, String ref) {
    if (ref.startsWith('http://') || ref.startsWith('https://')) return ref;
    final uri = Uri.parse(base);
    return uri.resolve(ref).toString();
  }
}

/// 播放控制接口：便于快捷键等 UI 层与具体播放器解耦（也便于测试）。
abstract interface class PlaybackControls {
  Future<void> togglePlay();
  Future<void> stop();
  Future<void> seek(Duration d);
  Future<void> seekBy(Duration d);
  Future<void> setVolume(double v);
  Future<void> setRate(double r);
}

/// 播放器控制器封装：Player + VideoController（内建 libmpv 大内存缓冲与网络断流自动重连）。
class PlayerController implements PlaybackControls {
  final Player player;
  late final VideoController controller;

  PlayerController()
    : player = Player(
        configuration: const PlayerConfiguration(
          bufferSize: 128 * 1024 * 1024, // 128MB 内存解码缓冲
        ),
      ) {
    controller = VideoController(player);
    _configureMpvBuffering();
  }

  /// 为 libmpv 配置大缓冲与 FFmpeg HTTP 断流自动重连，降低第三方源抖动卡顿。
  void _configureMpvBuffering() {
    final p = player.platform;
    if (p is! NativePlayer) return;
    const props = <String, String>{
      'cache': 'yes',
      'cache-secs': '120',
      'demuxer-max-bytes': '150MiB',
      'demuxer-max-back-bytes': '50MiB',
      'demuxer-readahead-secs': '60',
      'network-timeout': '15',
      'demuxer-lavf-o':
          'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=5',
      'user-agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/126.0 Safari/537.36',
    };
    for (final entry in props.entries) {
      unawaited(p.setProperty(entry.key, entry.value).catchError((_) {}));
    }
  }

  Future<void> play(
    String url, {
    bool resume = false,
    double position = 0,
  }) async {
    final start = resume && position > 0
        ? Duration(milliseconds: (position * 1000).round())
        : null;
    await player.open(Media(url, start: start));
  }

  Stream<Duration> get positionStream => player.stream.position;

  Stream<Duration> get durationStream => player.stream.duration;

  Stream<bool> get playingStream => player.stream.playing;

  Stream<double> get volumeStream => player.stream.volume;

  Stream<bool> get bufferingStream => player.stream.buffering;

  Stream<bool> get completedStream => player.stream.completed;

  Stream<String> get errorStream => player.stream.error;

  @override
  Future<void> togglePlay() => player.playOrPause();

  @override
  Future<void> stop() => player.stop();

  @override
  Future<void> seek(Duration d) => player.seek(d);

  @override
  Future<void> seekBy(Duration d) async {
    final pos = player.state.position;
    await player.seek(pos + d);
  }

  @override
  Future<void> setVolume(double v) => player.setVolume(v);

  @override
  Future<void> setRate(double r) => player.setRate(r);

  /// 保持窗口置顶（伪画中画）：通过 libmpv 的 keep-open 属性实现，
  /// 需要访问底层 NativePlayer 的 setProperty。
  Future<void> setKeepOpen(bool keep) async {
    final p = player.platform;
    if (p is! NativePlayer) return;
    await p.setProperty('keep-open', keep ? 'yes' : 'no');
  }

  Future<void> dispose() => player.dispose();

  /// 从 m3u8 文本直接加载（若解析得到的是 m3u8 内容而非 URL，可考虑内存加载）。
  Future<void> playContent(String content) async {
    // 简化：将 m3u8 文本暂存为本地临时文件后播放
    final tmp = File(
      '${Directory.systemTemp.path}/tvbox_${DateTime.now().millisecondsSinceEpoch}.m3u8',
    );
    await tmp.writeAsString(content);
    await player.open(Media(tmp.path));
  }
}

/// 便捷：URL 是否可能是 m3u8 内容（用于内存加载）。
bool looksLikeM3u8Content(String text) => text.trim().startsWith('#EXTM3U');
