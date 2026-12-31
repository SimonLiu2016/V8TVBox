import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';
import 'catalog_db.dart';
import 'playback.dart';
import 'source_aggregator.dart';

/// 重写 HLS m3u8 文本中的分片与密钥 URI，生成可离线播放的本地 `index.m3u8`。
///
/// 返回 `(rewrittenM3u8, segmentUrls, keyUrl)`。
({String m3u8Text, List<String> segmentUrls, String? keyUrl})
parseAndRewriteM3u8(String content, String baseUrl) {
  final baseUri = Uri.parse(baseUrl);
  final lines = content.split(RegExp(r'\r?\n'));
  final out = <String>[];
  final segments = <String>[];
  String? keyUrl;
  var segIdx = 0;

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXT-X-KEY:')) {
      final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
      if (uriMatch != null) {
        keyUrl = baseUri.resolve(uriMatch.group(1)!).toString();
        out.add(line.replaceFirst(uriMatch.group(0)!, 'URI="enc.key"'));
      } else {
        out.add(line);
      }
      continue;
    }

    if (line.startsWith('#')) {
      out.add(line);
      continue;
    }

    // 媒体分片行（.ts / .m4s / 无后缀切片）
    final absUrl = baseUri.resolve(line).toString();
    segments.add(absUrl);
    final fileName = 'seg_${segIdx.toString().padLeft(5, '0')}.ts';
    segIdx++;
    out.add(fileName);
  }

  return (
    m3u8Text: '${out.join('\n')}\n',
    segmentUrls: segments,
    keyUrl: keyUrl,
  );
}

/// 若 m3u8 为 Master Playlist（含 `#EXT-X-STREAM-INF`），提取最高码率子流 URL。
String? extractBestVariantUrl(String content, String baseUrl) {
  if (!content.contains('#EXT-X-STREAM-INF')) return null;
  final baseUri = Uri.parse(baseUrl);
  final lines = content.split(RegExp(r'\r?\n'));
  String? bestUrl;
  int bestBandwidth = -1;
  int pendingBandwidth = 0;
  bool expectUrl = false;

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXT-X-STREAM-INF')) {
      final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
      pendingBandwidth = bwMatch != null
          ? (int.tryParse(bwMatch.group(1)!) ?? 0)
          : 0;
      expectUrl = true;
    } else if (expectUrl && !line.startsWith('#')) {
      final abs = baseUri.resolve(line).toString();
      if (pendingBandwidth >= bestBandwidth) {
        bestBandwidth = pendingBandwidth;
        bestUrl = abs;
      }
      expectUrl = false;
    }
  }
  return bestUrl;
}

/// 纯 Dart 原生离线下载服务（零 ffmpeg 依赖）：
/// - 支持 `.mp4` 直链流式下载与 HLS `.m3u8` 分片并发下载 + 本地播放列表重写
/// - 提供本地优先播放查询：点击播放时若已下载且本地文件完整存在，直接返回本地路径
class DownloadService extends ChangeNotifier {
  final CatalogDb db;
  final PlayUrlResolver _resolver;
  final Dio _dio;

  List<DownloadTaskRecord> _tasks = [];
  final Map<String, CancelToken> _cancelTokens = {};

  List<DownloadTaskRecord> get tasks => List.unmodifiable(_tasks);
  int get activeCount => _tasks.where((t) => t.isActive).length;

  DownloadService({
    required this.db,
    PlayUrlResolver? resolver,
    Dio? dio,
  }) : _resolver = resolver ?? PlayUrlResolver(),
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 25),
               headers: {
                 'User-Agent':
                     'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
                     'AppleWebKit/537.36 (KHTML, like Gecko) '
                     'Chrome/126.0 Safari/537.36',
               },
             ),
           );

  Future<void> init() async {
    _tasks = await db.getDownloads();
    // 启动时若存在上次异常中断的 downloading 状态，标为 failed 供用户重试
    for (var i = 0; i < _tasks.length; i++) {
      if (_tasks[i].isActive) {
        _tasks[i] = _tasks[i].copyWith(status: 'failed', error: '上次下载未完成，可重试');
        await db.upsertDownload(_tasks[i]);
      }
    }
    notifyListeners();
  }

  /// 为单个分集生成稳定任务 ID。
  static String taskIdFor(int vodId, String epName, String epUrl) {
    final hash = epUrl.hashCode.abs().toRadixString(36);
    final safeEp = epName.replaceAll(RegExp(r'[^\w\u4e00-\u9fa5]'), '_');
    return '${vodId}_${safeEp}_$hash';
  }

  DownloadTaskRecord? findTask(int vodId, String epName, String epUrl) {
    final id = taskIdFor(vodId, epName, epUrl);
    for (final t in _tasks) {
      if (t.id == id || (t.vodId == vodId && t.epUrl == epUrl)) {
        return t;
      }
    }
    return null;
  }

  /// 查询某集是否已下载且本地文件完整存在；若文件被外部删除则自动清理记录返回 null。
  Future<String?> findLocalPlayable(
    int vodId,
    String epName,
    String epUrl,
  ) async {
    final task = findTask(vodId, epName, epUrl);
    if (task == null || !task.isCompleted || task.localPath.isEmpty) {
      return null;
    }
    final file = File(task.localPath);
    if (file.existsSync() && file.lengthSync() > 0) {
      return task.localPath;
    }
    // 文件被外部删除：清理脏记录并回退在线播放
    await deleteTask(task.id);
    return null;
  }

  /// 发起或重试单集离线下载。
  Future<void> enqueue({
    required VideoDetail detail,
    required PlaySource source,
    required Episode episode,
  }) async {
    final id = taskIdFor(detail.id, episode.name, episode.url);
    final existing = findTask(detail.id, episode.name, episode.url);
    if (existing != null && (existing.isActive || existing.isCompleted)) {
      return;
    }

    final record = DownloadTaskRecord(
      id: id,
      vodId: detail.id,
      sourceId: detail.sourceId,
      normalizedTitle: normalizeTitle(detail.title),
      title: detail.title,
      poster: detail.poster,
      sourceName: source.name,
      epName: episode.name,
      epUrl: episode.url,
      localPath: '',
      status: 'downloading',
      progress: 0,
      totalSegments: 0,
      doneSegments: 0,
      bytesDownloaded: 0,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    await _saveTask(record);
    unawaited(_runDownload(record));
  }

  Future<void> cancelTask(String id) async {
    _cancelTokens[id]?.cancel('user canceled');
    _cancelTokens.remove(id);
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final updated = _tasks[idx].copyWith(status: 'canceled', error: '已取消');
    await _saveTask(updated);
    await _removeTaskDir(id);
  }

  Future<void> deleteTask(String id) async {
    _cancelTokens[id]?.cancel('user deleted');
    _cancelTokens.remove(id);
    _tasks.removeWhere((t) => t.id == id);
    await db.deleteDownload(id);
    await _removeTaskDir(id);
    notifyListeners();
  }

  Future<Directory> _taskDir(String id) async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'V8TV', 'downloads', id));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<void> _removeTaskDir(String id) async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'V8TV', 'downloads', id));
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> _runDownload(DownloadTaskRecord initial) async {
    final token = CancelToken();
    _cancelTokens[initial.id] = token;
    var current = initial;

    try {
      final resolved = await _resolver.resolve(
        Episode(name: current.epName, url: current.epUrl),
      );
      if (token.isCancelled) return;
      if (!resolved.ok) {
        await _saveTask(
          current.copyWith(
            status: 'failed',
            error: resolved.error ?? '无法解析下载地址',
          ),
        );
        return;
      }

      final url = resolved.url;
      final dir = await _taskDir(current.id);

      if (url.toLowerCase().contains('.m3u8')) {
        await _downloadHls(current, url, dir, token);
      } else {
        await _downloadDirectFile(current, url, dir, token);
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || token.isCancelled) return;
      await _saveTask(
        current.copyWith(status: 'failed', error: '网络错误：${e.message ?? e.type}'),
      );
    } catch (e) {
      if (token.isCancelled) return;
      await _saveTask(current.copyWith(status: 'failed', error: e.toString()));
    } finally {
      _cancelTokens.remove(initial.id);
    }
  }

  Future<void> _downloadDirectFile(
    DownloadTaskRecord task,
    String url,
    Directory dir,
    CancelToken token,
  ) async {
    final outPath = p.join(dir.path, 'video.mp4');
    var lastNotify = DateTime.now();
    await _dio.download(
      url,
      outPath,
      cancelToken: token,
      onReceiveProgress: (received, total) {
        final now = DateTime.now();
        if (now.difference(lastNotify).inMilliseconds < 250 &&
            received != total) {
          return;
        }
        lastNotify = now;
        final prog = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
        _updateInMemory(
          task.copyWith(
            progress: prog,
            bytesDownloaded: received,
            status: 'downloading',
          ),
        );
      },
    );
    if (token.isCancelled) return;
    final len = File(outPath).lengthSync();
    await _saveTask(
      task.copyWith(
        localPath: outPath,
        status: 'completed',
        progress: 1.0,
        bytesDownloaded: len,
      ),
    );
  }

  Future<void> _downloadHls(
    DownloadTaskRecord task,
    String m3u8Url,
    Directory dir,
    CancelToken token,
  ) async {
    var targetUrl = m3u8Url;
    var resp = await _dio.get<String>(
      targetUrl,
      cancelToken: token,
      options: Options(responseType: ResponseType.plain),
    );
    var body = resp.data ?? '';

    // 处理 Master Playlist
    final variantUrl = extractBestVariantUrl(body, targetUrl);
    if (variantUrl != null) {
      targetUrl = variantUrl;
      resp = await _dio.get<String>(
        targetUrl,
        cancelToken: token,
        options: Options(responseType: ResponseType.plain),
      );
      body = resp.data ?? '';
    }

    final parsed = parseAndRewriteM3u8(body, targetUrl);
    if (parsed.segmentUrls.isEmpty) {
      await _saveTask(
        task.copyWith(status: 'failed', error: 'm3u8 中未找到有效媒体分片'),
      );
      return;
    }

    // 若含 AES-128 Key，先下载密钥
    if (parsed.keyUrl != null) {
      await _dio.download(
        parsed.keyUrl!,
        p.join(dir.path, 'enc.key'),
        cancelToken: token,
      );
    }

    final total = parsed.segmentUrls.length;
    var done = 0;
    var bytes = 0;
    var current = task.copyWith(totalSegments: total, doneSegments: 0);
    await _saveTask(current);

    final indices = List<int>.generate(total, (i) => i);
    var lastPersist = DateTime.now();

    // 4 并发下载分片
    final workers = List.generate(4.clamp(1, total), (_) async {
      while (indices.isNotEmpty && !token.isCancelled) {
        final idx = indices.removeAt(0);
        final segUrl = parsed.segmentUrls[idx];
        final segFile = p.join(
          dir.path,
          'seg_${idx.toString().padLeft(5, '0')}.ts',
        );
        await _downloadSegmentWithRetry(segUrl, segFile, token);
        if (token.isCancelled) return;

        done++;
        try {
          bytes += File(segFile).lengthSync();
        } catch (_) {}

        final now = DateTime.now();
        if (now.difference(lastPersist).inMilliseconds >= 300 || done == total) {
          lastPersist = now;
          current = current.copyWith(
            doneSegments: done,
            progress: (done / total).clamp(0.0, 1.0),
            bytesDownloaded: bytes,
            status: 'downloading',
          );
          _updateInMemory(current);
        }
      }
    });
    await Future.wait(workers);

    if (token.isCancelled) return;

    final indexPath = p.join(dir.path, 'index.m3u8');
    await File(indexPath).writeAsString(parsed.m3u8Text);

    await _saveTask(
      current.copyWith(
        localPath: indexPath,
        status: 'completed',
        progress: 1.0,
        doneSegments: total,
        bytesDownloaded: bytes,
      ),
    );
  }

  Future<void> _downloadSegmentWithRetry(
    String url,
    String savePath,
    CancelToken token,
  ) async {
    Object? lastErr;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (token.isCancelled) return;
      try {
        await _dio.download(url, savePath, cancelToken: token);
        return;
      } catch (e) {
        lastErr = e;
        if (token.isCancelled) return;
        await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
      }
    }
    throw lastErr ?? Exception('分片下载失败');
  }

  void _updateInMemory(DownloadTaskRecord updated) {
    final idx = _tasks.indexWhere((t) => t.id == updated.id);
    if (idx >= 0) {
      _tasks[idx] = updated;
    } else {
      _tasks.insert(0, updated);
    }
    notifyListeners();
  }

  Future<void> _saveTask(DownloadTaskRecord record) async {
    _updateInMemory(record);
    await db.upsertDownload(record);
  }
}
