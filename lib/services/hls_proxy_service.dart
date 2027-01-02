import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'download_service.dart';

/// 单个被代理加速的 HLS 流会话。
class _ProxiedHlsStream {
  final String id;
  final String originalUrl;
  final String rewrittenM3u8;
  final List<String> segmentUrls;
  final List<String> keyUrls;

  const _ProxiedHlsStream({
    required this.id,
    required this.originalUrl,
    required this.rewrittenM3u8,
    required this.segmentUrls,
    required this.keyUrls,
  });
}

/// 纯函数：将远程 m3u8 文本中的分片与 `#EXT-X-KEY` URI 重写为本机代理路径。
({String rewrittenM3u8, List<String> segmentUrls, List<String> keyUrls})
rewriteM3u8ForLocalProxy({
  required String m3u8Text,
  required String baseUrl,
  required String streamId,
  required int port,
}) {
  final baseUri = Uri.parse(baseUrl);
  final segUrls = <String>[];
  final keyUrls = <String>[];
  final out = StringBuffer();

  final keyUriRegex = RegExp(r'URI="([^"]+)"');
  for (final rawLine in m3u8Text.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXT-X-KEY') && line.contains('URI="')) {
      final rewritten = line.replaceAllMapped(keyUriRegex, (m) {
        final abs = baseUri.resolve(m.group(1)!).toString();
        final idx = keyUrls.length;
        keyUrls.add(abs);
        return 'URI="http://127.0.0.1:$port/k/$streamId/$idx"';
      });
      out.writeln(rewritten);
      continue;
    }
    if (line.startsWith('#')) {
      out.writeln(line);
      continue;
    }
    final abs = baseUri.resolve(line).toString();
    final idx = segUrls.length;
    segUrls.add(abs);
    out.writeln('http://127.0.0.1:$port/s/$streamId/$idx');
  }
  return (
    rewrittenM3u8: out.toString(),
    segmentUrls: segUrls,
    keyUrls: keyUrls,
  );
}

/// 本机 `127.0.0.1` 并发 HLS 预取代理：
/// - 将 `libmpv` 单线程顺序拉取 `.ts` 升级为 5 并发 Lookahead（提前预拉后续 6 片）
/// - 单片超时/5xx 自动重试 2 次
/// - 96MB 有界内存 LRU 环状缓存（快进/回拖 0ms 命中，关窗彻底释放，不占硬盘）
/// - 支持下一集预热（`prefetchUrl` 预先缓存播放列表 + 前 3 分片）
class HlsProxyService {
  static const int lookaheadSegments = 6;
  static const int maxConcurrentFetches = 5;
  static const int maxCacheBytes = 96 * 1024 * 1024; // 96 MB 内存上限

  final Dio _dio;
  HttpServer? _server;
  int _port = 0;
  bool _disposed = false;
  int _streamSeq = 0;

  final Map<String, _ProxiedHlsStream> _streamsById = {};
  final Map<String, _ProxiedHlsStream> _streamsByUrl = {};
  final LinkedHashMap<String, Uint8List> _lruCache = LinkedHashMap();
  int _cachedBytes = 0;
  final Map<String, Future<Uint8List?>> _inflight = {};
  int _activeWorkers = 0;
  final Queue<Completer<void>> _workerWaiters = Queue();

  HlsProxyService({Dio? dio}) : _dio = dio ?? _createDefaultDio();

  static Dio _createDefaultDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 15),
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/126.0 Safari/537.36',
          'Accept': '*/*',
        },
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.badCertificateCallback = (_, __, ___) => true;
        return client;
      },
    );
    return dio;
  }

  int get port => _port;

  Future<void> _ensureStarted() async {
    if (_server != null || _disposed) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _port = _server!.port;
    _server!.listen(_handleRequest, onError: (_) {});
  }

  /// 判断 URL 是否适合走本机 HLS 代理（仅远程 HTTP/HTTPS `.m3u8` 流）。
  bool shouldProxy(String url) {
    final lower = url.trim().toLowerCase();
    return (lower.startsWith('http://') || lower.startsWith('https://')) &&
        lower.contains('.m3u8');
  }

  /// 将远程 `.m3u8` 包装为本机并发预取代理 URL；非 `.m3u8` 或拉取失败时自动透明回退原 URL。
  Future<String> wrapUrl(String rawUrl) async {
    if (_disposed || !shouldProxy(rawUrl)) return rawUrl;
    try {
      await _ensureStarted();
      if (_disposed || _port == 0) return rawUrl;

      final existing = _streamsByUrl[rawUrl];
      if (existing != null) {
        _prefetchRange(existing, 0, 3);
        return 'http://127.0.0.1:$_port/p/${existing.id}/index.m3u8';
      }

      final stream = await _prepareStream(rawUrl);
      if (stream == null) return rawUrl;
      _streamsById[stream.id] = stream;
      _streamsByUrl[rawUrl] = stream;
      // 控制同时驻留的流元信息数量（保留最近 4 条，含下一集预热）
      while (_streamsById.length > 4) {
        final oldestId = _streamsById.keys.first;
        final removed = _streamsById.remove(oldestId);
        if (removed != null) _streamsByUrl.remove(removed.originalUrl);
      }
      // 立刻并发预拉前 4 个分片，加快首帧起播
      _prefetchRange(stream, 0, 4);
      return 'http://127.0.0.1:$_port/p/${stream.id}/index.m3u8';
    } catch (_) {
      return rawUrl;
    }
  }

  /// 后台预热下一集：提前拉取并重写 m3u8，并发预缓存前 3 个分片进内存 LRU。
  Future<void> prefetchUrl(String rawUrl) async {
    if (_disposed || !shouldProxy(rawUrl)) return;
    if (_streamsByUrl.containsKey(rawUrl)) return;
    try {
      await _ensureStarted();
      if (_disposed || _port == 0) return;
      final stream = await _prepareStream(rawUrl);
      if (stream == null) return;
      _streamsById[stream.id] = stream;
      _streamsByUrl[rawUrl] = stream;
      _prefetchRange(stream, 0, 3);
    } catch (_) {
      // 预热失败静默忽略，不影响当前播放
    }
  }

  Future<_ProxiedHlsStream?> _prepareStream(String rawUrl) async {
    var activeUrl = rawUrl;
    var text = await _fetchTextWithRetry(activeUrl);
    if (text == null || !text.contains('#EXTM3U')) return null;

    // 若是 Master Playlist，自动选择最高码率子流
    final variant = extractBestVariantUrl(text, activeUrl);
    if (variant != null && variant != activeUrl) {
      final subText = await _fetchTextWithRetry(variant);
      if (subText != null && subText.contains('#EXTM3U')) {
        activeUrl = variant;
        text = subText;
      }
    }

    final streamId = 's${++_streamSeq}';
    final rewritten = rewriteM3u8ForLocalProxy(
      m3u8Text: text,
      baseUrl: activeUrl,
      streamId: streamId,
      port: _port,
    );
    if (rewritten.segmentUrls.isEmpty) return null;

    return _ProxiedHlsStream(
      id: streamId,
      originalUrl: rawUrl,
      rewrittenM3u8: rewritten.rewrittenM3u8,
      segmentUrls: rewritten.segmentUrls,
      keyUrls: rewritten.keyUrls,
    );
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final segs = req.uri.pathSegments;
      if (segs.length >= 3 && segs[0] == 'p') {
        final stream = _streamsById[segs[1]];
        if (stream == null) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        req.response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
          charset: 'utf-8',
        );
        req.response.write(stream.rewrittenM3u8);
        await req.response.close();
        return;
      }

      if (segs.length == 3 && (segs[0] == 's' || segs[0] == 'k')) {
        final stream = _streamsById[segs[1]];
        final idx = int.tryParse(segs[2]);
        if (stream == null || idx == null || idx < 0) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final isKey = segs[0] == 'k';
        final list = isKey ? stream.keyUrls : stream.segmentUrls;
        if (idx >= list.length) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }

        // 命中播放请求时，立刻触发后续 6 片的并发 Lookahead 预取
        if (!isKey) {
          _prefetchRange(stream, idx + 1, lookaheadSegments);
        }

        final cacheKey = '${stream.id}:${segs[0]}:$idx';
        final bytes = await _getOrFetchBytes(cacheKey, list[idx]);
        if (bytes == null) {
          req.response.statusCode = HttpStatus.badGateway;
          await req.response.close();
          return;
        }
        req.response.headers.contentType = isKey
            ? ContentType.binary
            : ContentType('video', 'mp2t');
        req.response.headers.contentLength = bytes.length;
        req.response.add(bytes);
        await req.response.close();
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  void _prefetchRange(_ProxiedHlsStream stream, int startIdx, int count) {
    if (_disposed) return;
    final end = (startIdx + count).clamp(0, stream.segmentUrls.length);
    for (var i = startIdx; i < end; i++) {
      final cacheKey = '${stream.id}:s:$i';
      if (_lruCache.containsKey(cacheKey) || _inflight.containsKey(cacheKey)) {
        continue;
      }
      unawaited(_getOrFetchBytes(cacheKey, stream.segmentUrls[i]));
    }
  }

  Future<Uint8List?> _getOrFetchBytes(String cacheKey, String url) async {
    final hit = _lruCache.remove(cacheKey);
    if (hit != null) {
      // 刷新 LRU 位置
      _lruCache[cacheKey] = hit;
      return hit;
    }
    final existing = _inflight[cacheKey];
    if (existing != null) return existing;

    final future = _fetchBytesWithLimit(cacheKey, url);
    _inflight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(cacheKey);
    }
  }

  Future<Uint8List?> _fetchBytesWithLimit(String cacheKey, String url) async {
    if (_activeWorkers >= maxConcurrentFetches) {
      final waiter = Completer<void>();
      _workerWaiters.addLast(waiter);
      await waiter.future;
    }
    if (_disposed) return null;
    _activeWorkers++;
    try {
      final bytes = await _fetchBytesWithRetry(url);
      if (bytes != null && !_disposed) {
        _putLru(cacheKey, bytes);
      }
      return bytes;
    } finally {
      _activeWorkers--;
      if (_workerWaiters.isNotEmpty) {
        _workerWaiters.removeFirst().complete();
      }
    }
  }

  void _putLru(String key, Uint8List bytes) {
    final old = _lruCache.remove(key);
    if (old != null) _cachedBytes -= old.length;
    _lruCache[key] = bytes;
    _cachedBytes += bytes.length;
    while (_cachedBytes > maxCacheBytes && _lruCache.length > 1) {
      final oldestKey = _lruCache.keys.first;
      final removed = _lruCache.remove(oldestKey);
      if (removed != null) _cachedBytes -= removed.length;
    }
  }

  Future<String?> _fetchTextWithRetry(String url) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (_disposed) return null;
      try {
        final resp = await _dio.get<String>(
          url,
          options: Options(responseType: ResponseType.plain),
        );
        if (resp.data != null && resp.data!.isNotEmpty) return resp.data;
      } catch (_) {
        if (attempt == 1) return null;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    return null;
  }

  Future<Uint8List?> _fetchBytesWithRetry(String url) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_disposed) return null;
      try {
        final resp = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final data = resp.data;
        if (data != null && data.isNotEmpty) {
          return data is Uint8List ? data : Uint8List.fromList(data);
        }
      } catch (_) {
        if (attempt == 2) return null;
        await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
      }
    }
    return null;
  }

  /// 释放本地监听端口与全部内存缓存。
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    while (_workerWaiters.isNotEmpty) {
      _workerWaiters.removeFirst().complete();
    }
    _lruCache.clear();
    _cachedBytes = 0;
    _streamsById.clear();
    _streamsByUrl.clear();
    _inflight.clear();
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    _dio.close(force: true);
  }
}
