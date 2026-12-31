import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../config/default_sources.dart';
import '../models/models.dart';
import 'window_service.dart';

/// 源合并结果。
class SourceMergeResult {
  final List<Source> sources;
  final int addedCount;
  final int updatedCount;

  const SourceMergeResult({
    required this.sources,
    required this.addedCount,
    required this.updatedCount,
  });

  bool get changed => addedCount > 0 || updatedCount > 0;
}

/// 解析外置 `sources.json`（同时兼容 `{ "sources": [...] }` 与纯数组 `[...]` 两种格式）。
List<Source> parseSourcesJson(String raw) {
  final decoded = jsonDecode(raw);
  final List<dynamic> list;
  if (decoded is List) {
    list = decoded;
  } else if (decoded is Map<String, dynamic> && decoded['sources'] is List) {
    list = decoded['sources'] as List<dynamic>;
  } else {
    throw const FormatException('sources.json 需为数组或包含 sources 字段的对象');
  }

  final out = <Source>[];
  var fallbackPriority = 1;
  for (final item in list) {
    if (item is! Map<String, dynamic>) continue;
    final api = (item['api'] as String? ?? '').trim();
    final name = (item['name'] as String? ?? '').trim();
    if (api.isEmpty || name.isEmpty) continue;
    final id = (item['id'] as String? ?? '').trim();
    final normalizedId = id.isNotEmpty
        ? id
        : 'src_${api.hashCode.abs().toRadixString(36)}';
    out.add(
      Source(
        id: normalizedId,
        name: name,
        api: api,
        enabled: item['enabled'] as bool? ?? true,
        priority: (item['priority'] as num?)?.toInt() ?? fallbackPriority,
        remark: item['remark'] as String?,
      ),
    );
    fallbackPriority++;
  }
  return out;
}

String _normalizeApi(String api) =>
    api.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');

/// 智能合并源清单：
/// - 匹配 `id` 或归一化 `api`：仅更新 `name`/`api`/`remark`，严格保留用户手动设置的 `enabled` 开关与顺序；
/// - 未出现的新源：追加至列表末尾；
/// - 用户自建的私有源（不在 `incoming` 中）：完整保留不被删除。
SourceMergeResult mergeSources({
  required List<Source> current,
  required List<Source> incoming,
}) {
  final result = List<Source>.from(current);
  final indexById = <String, int>{};
  final indexByApi = <String, int>{};
  var maxPriority = 0;

  for (var i = 0; i < result.length; i++) {
    indexById[result[i].id] = i;
    indexByApi[_normalizeApi(result[i].api)] = i;
    if (result[i].priority > maxPriority) {
      maxPriority = result[i].priority;
    }
  }

  var added = 0;
  var updated = 0;

  for (final inc in incoming) {
    final existingIdx = indexById[inc.id] ?? indexByApi[_normalizeApi(inc.api)];
    if (existingIdx != null) {
      final old = result[existingIdx];
      final next = old.copyWith(
        name: inc.name,
        api: inc.api,
        remark: inc.remark ?? old.remark,
      );
      if (next.name != old.name ||
          next.api != old.api ||
          next.remark != old.remark) {
        result[existingIdx] = next;
        updated++;
      }
    } else {
      maxPriority++;
      final appended = inc.copyWith(priority: maxPriority);
      final newIdx = result.length;
      result.add(appended);
      indexById[appended.id] = newIdx;
      indexByApi[_normalizeApi(appended.api)] = newIdx;
      added++;
    }
  }

  return SourceMergeResult(
    sources: result,
    addedCount: added,
    updatedCount: updated,
  );
}

/// 外置视频源配置与远程订阅服务：
/// - 支持内置 `sources.json` asset 兜底
/// - 本机 `ApplicationSupport/.../V8TV/sources.json` 持久化与热加载（Bot 直写即可免编译生效）
/// - 远程订阅 URL 自动/手动同步与智能合并
class SourceSyncService {
  static const String legacyDefaultSubscriptionUrl =
      'https://raw.githubusercontent.com/SimonLiu2016/V8TVBox/main/sources.json';
  static const String defaultSubscriptionUrl =
      'https://raw.githubusercontent.com/SimonLiu2016/V8TVBox/refs/heads/main/sources.json';

  final Dio? _injectedDio;
  String? _cachedLocalPath;

  SourceSyncService({Dio? dio}) : _injectedDio = dio;

  /// 获取本机外置 `sources.json` 路径（位于应用沙盒 V8TV 数据目录）。
  Future<String> getLocalFilePath() async {
    if (_cachedLocalPath != null) return _cachedLocalPath!;
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'V8TV'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    _cachedLocalPath = p.join(dir.path, 'sources.json');
    return _cachedLocalPath!;
  }

  /// 读取打包内置的 `sources.json` 资产，失败回退 `DefaultSources.all`。
  Future<List<Source>> loadBundledSources() async {
    try {
      final raw = await rootBundle.loadString('sources.json');
      final parsed = parseSourcesJson(raw);
      if (parsed.isNotEmpty) return parsed;
    } catch (_) {}
    return List<Source>.from(DefaultSources.all);
  }

  /// 从本机 `V8TV/sources.json` 读取源列表（不存在或损坏时返回 null）。
  Future<List<Source>?> readLocalFile({String? customPath}) async {
    try {
      final path = customPath ?? await getLocalFilePath();
      final file = File(path);
      if (!file.existsSync()) return null;
      final raw = await file.readAsString();
      final parsed = parseSourcesJson(raw);
      return parsed.isNotEmpty ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  /// 将源列表以可读的 2 空格缩进 JSON 原子写入本机 `V8TV/sources.json`。
  Future<void> writeLocalFile(
    List<Source> sources, {
    String? customPath,
  }) async {
    final path = customPath ?? await getLocalFilePath();
    final file = File(path);
    if (!file.parent.existsSync()) {
      file.parent.createSync(recursive: true);
    }
    final payload = {
      'version': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'sources': sources.map((s) => s.toJson()).toList(),
    };
    const encoder = JsonEncoder.withIndent('  ');
    final tmp = File('$path.tmp');
    await tmp.writeAsString('${encoder.convert(payload)}\n', flush: true);
    await tmp.rename(path);
  }

  /// 从远程订阅 URL 拉取最新源列表（macOS 自动感知系统 HTTP/HTTPS 代理，失败自动回退直连）。
  Future<List<Source>> fetchRemoteSources(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return const [];

    final dio = _injectedDio ?? await _buildProxyAwareDio();
    try {
      final resp = await dio.get<String>(trimmed);
      final raw = resp.data ?? '';
      return parseSourcesJson(raw);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != null) {
        throw Exception('HTTP $code（请检查订阅地址是否正确）');
      }
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          throw Exception('连接超时（请检查网络或代理状态）');
        case DioExceptionType.connectionError:
          throw Exception('网络连接失败（请检查网络或系统代理）');
        default:
          throw Exception(e.message ?? '网络请求失败');
      }
    }
  }

  Future<Dio> _buildProxyAwareDio() async {
    final proxy = await WindowService.getSystemProxy();
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        responseType: ResponseType.plain,
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
              'AppleWebKit/537.36 (KHTML, like Gecko) '
              'Chrome/126.0 Safari/537.36',
          'Accept': 'application/json, text/plain, */*',
        },
      ),
    );
    if (proxy != null && proxy.isNotEmpty) {
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () {
          final client = HttpClient();
          client.findProxy = (_) => 'PROXY $proxy; DIRECT';
          return client;
        },
      );
    }
    return dio;
  }
}
