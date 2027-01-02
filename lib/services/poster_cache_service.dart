import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'window_service.dart';

/// 本地海报持久化缓存与多源 Fallback 调度服务：
/// - 将加载成功的海报落盘至 `ApplicationSupport/V8TV/posters/`，二次展示 0ms 秒出图
/// - 默认上限 300 MB，超限时按最久未访问（LRU）自动淘汰至 80% 水位（240 MB）
/// - 运行期动态记录失败图床域名，多候选 URL 时自动将健康图床排在前面并顺序 Fallback
class PosterCacheService extends ChangeNotifier {
  static final PosterCacheService instance = PosterCacheService._();

  static const int maxBytes = 300 * 1024 * 1024; // 300 MB
  static const int targetBytes = 240 * 1024 * 1024; // 240 MB

  final Dio _dio;
  final bool _customDio;
  Dio? _proxyDio;
  String? _cachedSystemProxy;
  bool _proxyChecked = false;
  Directory? _cacheDir;
  final Map<String, Future<File?>> _inFlight = {};
  final Map<String, int> _hostFailures = {};
  final Set<String> _proxyPreferredHosts = {};
  int _writesSincePrune = 0;

  int _cachedCount = 0;
  int _cachedBytes = 0;
  bool _prewarming = false;

  int get cachedCount => _cachedCount;
  int get cachedBytes => _cachedBytes;
  bool get prewarming => _prewarming;

  static Dio _createPosterDio({String? proxy}) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 8),
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/126.0 Safari/537.36',
          'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
        },
        responseType: ResponseType.bytes,
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.badCertificateCallback = (_, __, ___) => true;
        if (proxy != null && proxy.isNotEmpty) {
          client.findProxy = (_) => 'PROXY $proxy; DIRECT';
        }
        return client;
      },
    );
    return dio;
  }

  PosterCacheService._({Dio? dio})
    : _customDio = dio != null,
      _dio = dio ?? _createPosterDio();

  /// 仅供单元测试构造独立实例。
  @visibleForTesting
  PosterCacheService.forTest({Dio? dio, Directory? cacheDir})
    : _customDio = true,
      _cacheDir = cacheDir,
      _dio = dio ?? Dio();

  Future<Dio?> _getProxyDio() async {
    if (_customDio) return null;
    if (_proxyDio != null) return _proxyDio;
    if (!_proxyChecked) {
      _proxyChecked = true;
      try {
        _cachedSystemProxy = await WindowService.getSystemProxy();
      } catch (_) {
        _cachedSystemProxy = null;
      }
    }
    final pxy = _cachedSystemProxy;
    if (pxy == null || pxy.isEmpty) return null;
    _proxyDio = _createPosterDio(proxy: pxy);
    return _proxyDio;
  }

  Future<void> init({Directory? customDir}) async {
    if (_cacheDir != null) return;
    if (customDir != null) {
      _cacheDir = customDir;
    } else {
      final base = await getApplicationSupportDirectory();
      _cacheDir = Directory(p.join(base.path, 'V8TV', 'posters'));
    }
    if (!_cacheDir!.existsSync()) {
      _cacheDir!.createSync(recursive: true);
    }
    await refreshStats();
    unawaited(pruneIfNeeded());
  }

  /// 对候选海报 URL 列表按图床健康度排序（失败次数少的域名优先，稳定保持原序）。
  List<String> prioritizeUrls(List<String> urls) {
    final cleaned = <String>[];
    final seen = <String>{};
    for (final raw in urls) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      final normalized = t.startsWith('//') ? 'https:$t' : t;
      if (!normalized.startsWith('http://') &&
          !normalized.startsWith('https://')) {
        continue;
      }
      if (seen.add(normalized)) {
        cleaned.add(normalized);
      }
    }
    if (cleaned.length <= 1) return cleaned;

    final indexed = cleaned.asMap().entries.toList();
    indexed.sort((a, b) {
      final fa = hostFailureCount(a.value);
      final fb = hostFailureCount(b.value);
      if (fa != fb) return fa.compareTo(fb);
      return a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  int hostFailureCount(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return _hostFailures[host] ?? 0;
  }

  void recordHostFailure(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return;
    _hostFailures[host] = (_hostFailures[host] ?? 0) + 1;
  }

  void recordHostSuccess(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return;
    _hostFailures.remove(host);
  }

  String _fileNameForUrl(String url) {
    // 64-bit FNV-1a 双段哈希，避免引入额外 crypto 依赖
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final code in url.codeUnits) {
      h1 ^= code;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (code + 31);
      h2 = (h2 * 0x85ebca6b) & 0xffffffff;
    }
    final hex =
        '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
    final lower = url.toLowerCase();
    final ext = lower.contains('.png')
        ? '.png'
        : lower.contains('.webp')
        ? '.webp'
        : '.jpg';
    return '$hex$ext';
  }

  /// 同步检查某个 URL 是否已命中本地缓存文件。
  File? getCachedFileSync(String url) {
    final dir = _cacheDir;
    if (dir == null) return null;
    final file = File(p.join(dir.path, _fileNameForUrl(url)));
    if (file.existsSync() && file.lengthSync() > 256) {
      return file;
    }
    return null;
  }

  /// 从候选列表中同步查找第一个已命中的本地缓存文件。
  File? findAnyCachedSync(List<String> urls) {
    for (final u in prioritizeUrls(urls)) {
      final f = getCachedFileSync(u);
      if (f != null) return f;
    }
    return null;
  }

  /// 顺次尝试多源候选 URL，返回第一个成功下载并缓存到本地的图像文件。
  Future<File?> resolveFromCandidates(List<String> urls) async {
    final ordered = prioritizeUrls(urls);
    if (ordered.isEmpty) return null;

    // 1. 先检查任一候选是否已在本地
    for (final u in ordered) {
      final cached = getCachedFileSync(u);
      if (cached != null) return cached;
    }

    // 2. 顺次网络拉取并落盘，遇坏图床自动 Fallback 下一候选
    for (final u in ordered) {
      final file = await _fetchAndCacheSingle(u);
      if (file != null) return file;
    }
    return null;
  }

  Future<File?> _fetchAndCacheSingle(String url) {
    final existing = _inFlight[url];
    if (existing != null) return existing;

    final future = _downloadSingle(url).whenComplete(() {
      _inFlight.remove(url);
    });
    _inFlight[url] = future;
    return future;
  }

  Future<List<int>?> _fetchImageBytes(Dio client, String url) async {
    try {
      final resp = await client.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = resp.data;
      if (bytes == null || bytes.length < 256) return null;
      // 简单校验不是 HTML 错误页
      if (bytes.length > 10 &&
          bytes[0] == 0x3C &&
          (bytes[1] == 0x21 || bytes[1] == 0x68 || bytes[1] == 0x48)) {
        return null;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _downloadSingle(String url) async {
    final dir = _cacheDir;
    if (dir == null) return null;

    final host = Uri.tryParse(url)?.host ?? '';
    final preferProxy = host.isNotEmpty && _proxyPreferredHosts.contains(host);
    final proxyDio = await _getProxyDio();

    List<int>? bytes;
    if (preferProxy && proxyDio != null) {
      bytes = await _fetchImageBytes(proxyDio, url);
      bytes ??= await _fetchImageBytes(_dio, url);
    } else {
      bytes = await _fetchImageBytes(_dio, url);
      if (bytes == null && proxyDio != null) {
        bytes = await _fetchImageBytes(proxyDio, url);
        if (bytes != null && host.isNotEmpty) {
          // 记住该图床需要走系统代理，后续同域名数百张海报直接走代理秒出图
          _proxyPreferredHosts.add(host);
        }
      }
    }

    if (bytes == null) {
      recordHostFailure(url);
      return null;
    }

    try {
      final target = File(p.join(dir.path, _fileNameForUrl(url)));
      final tmp = File('${target.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(target.path);

      recordHostSuccess(url);
      _cachedCount++;
      _cachedBytes += bytes.length;
      _writesSincePrune++;
      if (_writesSincePrune >= 80) {
        _writesSincePrune = 0;
        unawaited(pruneIfNeeded());
      }
      return target;
    } catch (_) {
      recordHostFailure(url);
      return null;
    }
  }

  /// 后台低速预缓存一批影片的海报（并发 2，温和不抢前台带宽）。
  Future<void> prewarmPosters(List<List<String>> candidateLists) async {
    if (_prewarming || _cacheDir == null || candidateLists.isEmpty) return;
    _prewarming = true;
    notifyListeners();
    try {
      final queue = List<List<String>>.from(candidateLists);
      final workers = List.generate(2, (_) async {
        while (queue.isNotEmpty) {
          final urls = queue.removeAt(0);
          if (findAnyCachedSync(urls) != null) continue;
          await resolveFromCandidates(urls);
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
      });
      await Future.wait(workers);
      await refreshStats();
    } finally {
      _prewarming = false;
      notifyListeners();
    }
  }

  /// 统计本地海报缓存张数与总字节数。
  Future<void> refreshStats() async {
    final dir = _cacheDir;
    if (dir == null || !dir.existsSync()) {
      _cachedCount = 0;
      _cachedBytes = 0;
      notifyListeners();
      return;
    }
    var count = 0;
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && !entity.path.endsWith('.tmp')) {
        try {
          total += entity.lengthSync();
          count++;
        } catch (_) {}
      }
    }
    _cachedCount = count;
    _cachedBytes = total;
    notifyListeners();
  }

  /// 若超过 300 MB 上限，按最久未修改/访问顺序清理至 240 MB。
  Future<void> pruneIfNeeded() async {
    final dir = _cacheDir;
    if (dir == null || !dir.existsSync()) return;
    final files = <(File, int, DateTime)>[];
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && !entity.path.endsWith('.tmp')) {
        try {
          final stat = entity.statSync();
          total += stat.size;
          files.add((entity, stat.size, stat.accessed));
        } catch (_) {}
      }
    }
    if (total <= maxBytes) {
      _cachedCount = files.length;
      _cachedBytes = total;
      notifyListeners();
      return;
    }

    files.sort((a, b) => a.$3.compareTo(b.$3)); // 最久未访问在前
    var remaining = total;
    var count = files.length;
    for (final (f, size, _) in files) {
      if (remaining <= targetBytes) break;
      try {
        await f.delete();
        remaining -= size;
        count--;
      } catch (_) {}
    }
    _cachedCount = count;
    _cachedBytes = remaining;
    notifyListeners();
  }

  /// 一键清空本地海报缓存。
  Future<void> clearCache() async {
    final dir = _cacheDir;
    if (dir != null && dir.existsSync()) {
      await for (final entity in dir.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
    _hostFailures.clear();
    _cachedCount = 0;
    _cachedBytes = 0;
    notifyListeners();
  }
}
