import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

import 'catalog_db.dart';
import 'window_service.dart';

/// AI 视频打标签配置（OpenAI 兼容 `/v1/chat/completions` 协议）。
class AiTaggingConfig {
  final bool enabled;
  final bool autoTagOnIdle;
  final String baseUrl;
  final String apiKey;
  final String model;

  const AiTaggingConfig({
    this.enabled = false,
    this.autoTagOnIdle = false,
    this.baseUrl = 'http://127.0.0.1:11434/v1',
    this.apiKey = '',
    this.model = 'qwen2.5:7b',
  });

  bool get isConfigured => baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  AiTaggingConfig copyWith({
    bool? enabled,
    bool? autoTagOnIdle,
    String? baseUrl,
    String? apiKey,
    String? model,
  }) => AiTaggingConfig(
    enabled: enabled ?? this.enabled,
    autoTagOnIdle: autoTagOnIdle ?? this.autoTagOnIdle,
    baseUrl: baseUrl ?? this.baseUrl,
    apiKey: apiKey ?? this.apiKey,
    model: model ?? this.model,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'autoTagOnIdle': autoTagOnIdle,
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
  };

  factory AiTaggingConfig.fromJson(Map<String, dynamic> json) =>
      AiTaggingConfig(
        enabled: json['enabled'] as bool? ?? false,
        autoTagOnIdle: json['autoTagOnIdle'] as bool? ?? false,
        baseUrl: (json['baseUrl'] as String?) ?? 'http://127.0.0.1:11434/v1',
        apiKey: (json['apiKey'] as String?) ?? '',
        model: (json['model'] as String?) ?? 'qwen2.5:7b',
      );
}

/// 解析 AI 模型返回的 JSON 数组（容错剥离 Markdown ```json 代码块与前后说明文字）。
List<({String key, bool isAdult, List<String> tags})> parseAiTaggingResponse(
  String rawContent,
) {
  var cleaned = rawContent.trim();
  // 剥离 ```json ... ``` 代码块
  final fenceMatch = RegExp(
    r'```(?:json)?\s*([\s\S]*?)```',
    caseSensitive: false,
  ).firstMatch(cleaned);
  if (fenceMatch != null) {
    cleaned = fenceMatch.group(1)!.trim();
  }
  // 提取最外层 JSON 数组 [...]
  final start = cleaned.indexOf('[');
  final end = cleaned.lastIndexOf(']');
  if (start < 0 || end <= start) {
    throw const FormatException('AI 返回内容中未找到 JSON 数组');
  }
  final decoded = jsonDecode(cleaned.substring(start, end + 1));
  if (decoded is! List) {
    throw const FormatException('AI 返回的不是 JSON 数组');
  }

  final out = <({String key, bool isAdult, List<String> tags})>[];
  for (final item in decoded) {
    if (item is! Map<String, dynamic>) continue;
    final key = (item['key'] as String? ?? '').trim();
    if (key.isEmpty) continue;
    final rawAdult = item['is_adult'];
    final isAdult = rawAdult is bool
        ? rawAdult
        : (rawAdult is num ? rawAdult != 0 : rawAdult.toString() == 'true');
    final rawTags = item['tags'];
    final tags = rawTags is List
        ? rawTags
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .take(5)
              .toList()
        : <String>[];
    out.add((key: key, isAdult: isAdult, tags: tags));
  }
  return out;
}

/// AI 批量视频打标签与成人二次识别服务。
class AiTaggingService extends ChangeNotifier {
  static const int batchSize = 25;

  final CatalogDb db;
  final AiTaggingConfig Function() getConfig;
  final VoidCallback? onBatchApplied;

  bool _running = false;
  bool _paused = false;
  bool _disposed = false;
  int _totalCount = 0;
  int _taggedCount = 0;
  int _adultCount = 0;
  String _statusText = '未启动';

  bool get running => _running;
  bool get paused => _paused;
  int get totalCount => _totalCount;
  int get taggedCount => _taggedCount;
  int get adultCount => _adultCount;
  String get statusText => _statusText;

  AiTaggingService({
    required this.db,
    required this.getConfig,
    this.onBatchApplied,
  });

  Future<void> refreshStats() async {
    final s = await db.countTaggingStats();
    _totalCount = s.total;
    _taggedCount = s.tagged;
    _adultCount = s.adultCount;
    if (!_running) {
      _statusText = _totalCount == 0
          ? '本地暂无影片'
          : '已 AI 标注 $_taggedCount / $_totalCount 部（成人内容 $_adultCount 部）';
    }
    if (!_disposed) notifyListeners();
  }

  void pause() {
    _paused = true;
    _statusText = '已暂停 AI 打标';
    if (!_disposed) notifyListeners();
  }

  Future<void> resetAll() async {
    _paused = true;
    await db.resetAiTags();
    await refreshStats();
    _paused = false;
    _statusText = '已重置 AI 标注状态';
    if (!_disposed) notifyListeners();
  }

  /// 测试当前配置的 OpenAI 兼容接口是否可用。
  Future<(bool, String)> testConnection(AiTaggingConfig cfg) async {
    if (!cfg.isConfigured) {
      return (false, '请先填写 API Base URL 与模型名称');
    }
    try {
      final dio = await _buildDio(cfg);
      final endpoint = _chatEndpoint(cfg.baseUrl);
      final sw = Stopwatch()..start();
      final resp = await dio.post<Map<String, dynamic>>(
        endpoint,
        data: {
          'model': cfg.model.trim(),
          'temperature': 0,
          'max_tokens': 16,
          'messages': [
            {'role': 'user', 'content': '只回复 OK'},
          ],
        },
      );
      sw.stop();
      final choices = resp.data?['choices'];
      if (choices is List && choices.isNotEmpty) {
        return (true, '连接成功 · ${sw.elapsedMilliseconds}ms（${cfg.model}）');
      }
      return (false, '接口返回格式异常（缺少 choices）');
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != null) return (false, 'HTTP $code：请检查 Key / 模型名');
      return (false, '连接失败：${e.message ?? e.type}');
    } catch (e) {
      return (false, '测试失败：$e');
    }
  }

  /// 批量异步为本地未标注影片打标签与识别成人内容。
  Future<void> startBatchTagging({bool onlyIfAutoEnabled = false}) async {
    if (_running || _disposed || !db.isOpen) return;
    final cfg = getConfig();
    if (!cfg.enabled || !cfg.isConfigured) return;
    if (onlyIfAutoEnabled && !cfg.autoTagOnIdle) return;

    _running = true;
    _paused = false;
    _statusText = '正在启动 AI 批量打标签…';
    notifyListeners();

    try {
      final dio = await _buildDio(cfg);
      final endpoint = _chatEndpoint(cfg.baseUrl);

      while (!_paused && !_disposed) {
        final batch = await db.queryUntaggedVideos(limit: batchSize);
        if (batch.isEmpty) {
          await refreshStats();
          _statusText = '全部 $_totalCount 部影片已完成 AI 打标（成人 $_adultCount 部）';
          break;
        }

        _statusText =
            'AI 打标中（已标注 $_taggedCount / $_totalCount · 本批 ${batch.length} 部）…';
        notifyListeners();

        final compactInputs = batch
            .map(
              (r) => {
                'key': r['normalized_title'],
                'title': r['title'],
                'type': r['type_name'],
                'area': r['area'],
                'year': r['year'],
                'remarks': r['remarks'],
              },
            )
            .toList();

        final resp = await dio.post<Map<String, dynamic>>(
          endpoint,
          data: {
            'model': cfg.model.trim(),
            'temperature': 0.1,
            'messages': [
              {
                'role': 'system',
                'content':
                    '你是影视内容审核与标签助手。对输入的每部影片判断是否为成人/情色/伦理/限制级内容(is_adult: true/false)，并给出2到4个简短中文语义标签(tags，如"硬核科幻","悬疑烧脑","合家欢","古装仙侠","成人伦理")。严格只输出JSON数组，不要输出任何额外解释，格式：[{"key":"...","is_adult":false,"tags":["标签1","标签2"]}]。',
              },
              {'role': 'user', 'content': jsonEncode(compactInputs)},
            ],
          },
        );

        final choices = resp.data?['choices'] as List?;
        final msg = (choices != null && choices.isNotEmpty)
            ? (choices.first as Map<String, dynamic>)['message']
                  as Map<String, dynamic>?
            : null;
        final content = (msg?['content'] as String?) ?? '';
        final parsed = parseAiTaggingResponse(content);

        // 对未在返回中提及的条目也标记 ai_tagged=1 避免死循环
        final parsedKeys = parsed.map((e) => e.key).toSet();
        final combined = [
          ...parsed,
          for (final r in batch)
            if (!parsedKeys.contains(r['normalized_title'] as String))
              (
                key: r['normalized_title'] as String,
                isAdult: false,
                tags: const <String>[],
              ),
        ];

        await db.applyAiTagResults(combined);
        await refreshStats();
        onBatchApplied?.call();

        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    } catch (e) {
      _statusText = 'AI 打标暂停：$e';
    } finally {
      _running = false;
      if (!_disposed) notifyListeners();
    }
  }

  String _chatEndpoint(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) return trimmed;
    return '$trimmed/chat/completions';
  }

  Future<Dio> _buildDio(AiTaggingConfig cfg) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (cfg.apiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${cfg.apiKey.trim()}',
    };
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
        headers: headers,
      ),
    );
    final isLocal =
        cfg.baseUrl.contains('127.0.0.1') || cfg.baseUrl.contains('localhost');
    if (!isLocal) {
      final proxy = await WindowService.getSystemProxy();
      if (proxy != null && proxy.isNotEmpty) {
        dio.httpClientAdapter = IOHttpClientAdapter(
          createHttpClient: () {
            final client = HttpClient();
            client.findProxy = (_) => 'PROXY $proxy; DIRECT';
            return client;
          },
        );
      }
    }
    return dio;
  }

  @override
  void dispose() {
    _disposed = true;
    _paused = true;
    super.dispose();
  }
}
