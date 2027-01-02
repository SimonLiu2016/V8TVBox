import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/models.dart';
import 'tvbox_error.dart';

/// 单个源的分页列表结果。
class SourceListResult {
  final List<VideoItem> items;
  final int page;
  final int pageCount;
  final int total;
  final List<Category> categories;
  final bool hasPlayableUrls;
  final TvBoxError? error;

  const SourceListResult({
    required this.items,
    required this.page,
    required this.pageCount,
    required this.total,
    required this.categories,
    this.hasPlayableUrls = true,
    this.error,
  });

  bool get hasError => error != null;
}

/// Maccms（采集站）协议客户端。
///
/// 负责与单个源通信：`?ac=list`（分类/分页）、`?ac=detail&ids=`（详情）、
/// `?ac=videolist&wd=`（搜索）。编码容错：优先 UTF-8，失败回退 latin1。
class MaccmsClient {
  final Dio _dio;
  final Duration timeout;

  MaccmsClient({Duration? timeout, Dio? dio, String? userAgent})
    : timeout = timeout ?? const Duration(seconds: 10),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: timeout ?? const Duration(seconds: 10),
              receiveTimeout: timeout ?? const Duration(seconds: 10),
              sendTimeout: timeout ?? const Duration(seconds: 10),
              headers: {
                'User-Agent':
                    userAgent ??
                    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
                        'AppleWebKit/537.36 (KHTML, like Gecko) '
                        'Chrome/126.0 Safari/537.36',
                'Accept': '*/*',
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
              },
              responseType: ResponseType.bytes,
              validateStatus: (s) => s != null && s >= 200 && s < 300,
            ),
          );

  /// 请求并解析 JSON，带编码容错。
  Future<Map<String, dynamic>> _getJson(
    Source source,
    Map<String, String> query,
  ) async {
    try {
      final resp = await _dio.get<List<int>>(
        source.api,
        queryParameters: query,
        options: Options(responseType: ResponseType.bytes),
      );
      final text = _decode(resp.data ?? const []);
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        throw const TvBoxError(TvBoxErrorType.parse, '响应不是 JSON 对象');
      }
      return decoded;
    } on TvBoxError {
      rethrow;
    } catch (e) {
      throw normalizeError(e, sourceId: source.id);
    }
  }

  /// 编码容错：尝试 UTF-8，失败则回退 latin1（兼容 GBK 等单字节源）。
  String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// 获取分类列表（顶层 + 子分类树）。
  Future<List<Category>> getCategories(Source source) async {
    final json = await _getJson(source, {'ac': 'list', 'pg': '1'});
    final raw = json['class'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(Category.fromJson)
        .toList();
  }

  /// 获取分页列表。
  ///
  /// [categoryId] 对应 Maccms 的 `t=` 参数（分类 type_id）。
  /// 使用 `ac=videolist` 以获取完整海报（`vod_pic`）与年份/地区/评分元数据。
  Future<SourceListResult> getList(
    Source source, {
    int page = 1,
    int? categoryId,
  }) async {
    final query = <String, String>{'ac': 'videolist', 'pg': '$page'};
    if (categoryId != null && categoryId > 0) {
      query['t'] = '$categoryId';
    }
    try {
      final json = await _getJson(source, query);
      final items = _parseVideoList(json, sourceId: source.id);
      final raw = json['class'];
      final categories = raw is List
          ? raw
                .whereType<Map<String, dynamic>>()
                .map(Category.fromJson)
                .toList()
          : const <Category>[];
      return SourceListResult(
        items: items,
        page: _asInt(json['page']) ?? page,
        pageCount: _asInt(json['pagecount']) ?? 1,
        total: _asInt(json['total']) ?? items.length,
        categories: categories,
        hasPlayableUrls: _detectPlayableUrls(json),
      );
    } on TvBoxError catch (e) {
      return SourceListResult(
        items: const [],
        page: page,
        pageCount: 1,
        total: 0,
        categories: const [],
        error: e,
      );
    }
  }

  /// 获取详情（含完整元数据）。
  Future<VideoDetail> getDetail(Source source, int vodId) async {
    final json = await _getJson(source, {'ac': 'detail', 'ids': '$vodId'});
    final list = json['list'];
    if (list is! List || list.isEmpty) {
      throw TvBoxError(TvBoxErrorType.empty, '详情为空', sourceId: source.id);
    }
    final item = list.first;
    if (item is! Map<String, dynamic>) {
      throw const TvBoxError(TvBoxErrorType.parse, '详情项不是对象');
    }
    return VideoDetail.fromDetailJson(item, sourceId: source.id);
  }

  /// 搜索。
  Future<SourceListResult> search(
    Source source,
    String keyword, {
    int page = 1,
  }) async {
    final query = <String, String>{
      'ac': 'videolist',
      'wd': keyword,
      'pg': '$page',
    };
    try {
      final json = await _getJson(source, query);
      final items = _parseVideoList(json, sourceId: source.id);
      return SourceListResult(
        items: items,
        page: _asInt(json['page']) ?? page,
        pageCount: _asInt(json['pagecount']) ?? 1,
        total: _asInt(json['total']) ?? items.length,
        categories: const [],
      );
    } on TvBoxError catch (e) {
      return SourceListResult(
        items: const [],
        page: page,
        pageCount: 1,
        total: 0,
        categories: const [],
        error: e,
      );
    }
  }

  /// 容错整数解析：Maccms 各源可能返回数字或字符串（如 "1"）。
  int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  /// 检查列表样本的 `vod_play_url` 是否包含可播 HTTP 流（拦截整源都是私有加密串或官采网页的假源）。
  bool _detectPlayableUrls(Map<String, dynamic> json) {
    final raw = json['list'];
    if (raw is! List || raw.isEmpty) return true;
    var checkedWithUrl = 0;
    for (final item in raw.whereType<Map<String, dynamic>>().take(6)) {
      final pu = (item['vod_play_url'] ?? '').toString().trim();
      if (pu.isEmpty) continue;
      checkedWithUrl++;
      final pf = (item['vod_play_from'] ?? '').toString();
      final lines = parsePlaySources(playUrl: pu, playFrom: pf, playNote: '');
      if (lines.isNotEmpty) return true;
    }
    return checkedWithUrl == 0;
  }

  List<VideoItem> _parseVideoList(
    Map<String, dynamic> json, {
    String sourceId = '',
  }) {
    final raw = json['list'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map((e) => VideoItem.fromListJson(e, sourceId: sourceId))
        .where((v) => v.title.isNotEmpty)
        .toList();
  }
}

/// 解析 `vod_play_url`：线路以 `$$$` 分隔，分集以 `#` 分隔，`名称$URL`。
///
/// 返回每个线路及其分集。
List<PlaySource> parsePlaySources({
  required String playUrl,
  required String playFrom,
  required String playNote,
}) {
  final groups = playUrl.split('\$\$\$');
  final froms = playFrom.split('\$\$\$');
  final result = <PlaySource>[];
  for (var i = 0; i < groups.length; i++) {
    final group = groups[i].trim();
    if (group.isEmpty) continue;
    final eps = group
        .split('#')
        .where((e) => e.trim().isNotEmpty)
        .map((e) {
          final idx = e.indexOf('\$');
          if (idx > 0) {
            return Episode(
              name: e.substring(0, idx).trim(),
              url: e.substring(idx + 1).trim(),
            );
          }
          return Episode(name: '第${result.isEmpty ? 1 : 1}集', url: e.trim());
        })
        .where((e) => e.url.isNotEmpty)
        .toList();
    if (eps.isEmpty) continue;
    final fromName = i < froms.length ? froms[i].trim() : '';
    final note = i < playNote.split('\$\$\$').length
        ? playNote.split('\$\$\$')[i]
        : '';
    final ps = PlaySource(
      name: fromName.isEmpty ? note : fromName,
      episodes: eps,
    );
    // 自动过滤不可播线路（非 HTTP 私有加密串如 NSYS/PAN1/JP，或 qq/youku/bilibili/qiyi 官采网页）
    if (ps.isUnplayableLine) continue;
    result.add(ps);
  }
  // 稳定排序：将包含 .m3u8 / .mp4 等直链的线路排在最前，非直链分享页排在后
  final directLines = result.where((p) => p.hasDirectEpisodes).toList();
  final otherLines = result.where((p) => !p.hasDirectEpisodes).toList();
  return [...directLines, ...otherLines];
}
