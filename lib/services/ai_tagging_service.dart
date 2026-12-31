import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

import 'adult_classifier.dart';
import 'catalog_db.dart';
import 'window_service.dart';

/// 通用 AI 服务供应源配置（OpenAI 兼容协议）。
class AiProvider {
  final String id;
  final String name;
  final String baseUrl;
  final String apiKey;
  final String model;

  /// 网络模式：`auto`（国内/IP 优先直连，海外优先代理，失败自动回退）| `direct` | `proxy`
  final String proxyMode;

  /// 最近一次从 `/v1/models` 拉取的模型列表缓存，便于下拉选择。
  final List<String> cachedModels;

  const AiProvider({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.apiKey = '',
    this.model = '',
    this.proxyMode = 'auto',
    this.cachedModels = const [],
  });

  bool get isValid => baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  AiProvider copyWith({
    String? name,
    String? baseUrl,
    String? apiKey,
    String? model,
    String? proxyMode,
    List<String>? cachedModels,
  }) => AiProvider(
    id: id,
    name: name ?? this.name,
    baseUrl: baseUrl ?? this.baseUrl,
    apiKey: apiKey ?? this.apiKey,
    model: model ?? this.model,
    proxyMode: proxyMode ?? this.proxyMode,
    cachedModels: cachedModels ?? this.cachedModels,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
    'proxyMode': proxyMode,
    'cachedModels': cachedModels,
  };

  factory AiProvider.fromJson(Map<String, dynamic> json) => AiProvider(
    id: (json['id'] as String?) ?? 'ai_default',
    name: (json['name'] as String?) ?? '自定义 AI',
    baseUrl: (json['baseUrl'] as String?) ?? '',
    apiKey: (json['apiKey'] as String?) ?? '',
    model: (json['model'] as String?) ?? '',
    proxyMode: (json['proxyMode'] as String?) ?? 'auto',
    cachedModels: (json['cachedModels'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList(),
  );
}

/// 全局 AI 能力配置（支持多个供应源，单选启用其一）。
class AiCapabilityConfig {
  final List<AiProvider> providers;
  final String? activeProviderId;
  final bool autoTagOnIdle;

  const AiCapabilityConfig({
    this.providers = const [],
    this.activeProviderId,
    this.autoTagOnIdle = false,
  });

  AiProvider? get activeProvider {
    if (providers.isEmpty || activeProviderId == null) return null;
    for (final p in providers) {
      if (p.id == activeProviderId) return p;
    }
    return null;
  }

  AiCapabilityConfig copyWith({
    List<AiProvider>? providers,
    String? activeProviderId,
    bool clearActive = false,
    bool? autoTagOnIdle,
  }) => AiCapabilityConfig(
    providers: providers ?? this.providers,
    activeProviderId: clearActive
        ? null
        : (activeProviderId ?? this.activeProviderId),
    autoTagOnIdle: autoTagOnIdle ?? this.autoTagOnIdle,
  );

  Map<String, dynamic> toJson() => {
    'providers': providers.map((e) => e.toJson()).toList(),
    'activeProviderId': activeProviderId,
    'autoTagOnIdle': autoTagOnIdle,
  };

  factory AiCapabilityConfig.fromJson(Map<String, dynamic> json) =>
      AiCapabilityConfig(
        providers: (json['providers'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(AiProvider.fromJson)
            .toList(),
        activeProviderId: json['activeProviderId'] as String?,
        autoTagOnIdle: json['autoTagOnIdle'] as bool? ?? false,
      );
}

/// 将用户填写的 Base URL 标准化为 OpenAI 兼容前缀（自动补全 `/v1`）。
///
/// 示例：
/// - `http://119.29.249.154:3356` -> `http://119.29.249.154:3356/v1`
/// - `https://api.deepseek.com/v1/` -> `https://api.deepseek.com/v1`
/// - `https://dashscope.aliyuncs.com/compatible-mode/v1` -> 保持原样
/// - `http://host/v1/chat/completions` -> `http://host/v1`
String normalizeAiApiBase(String rawBaseUrl) {
  var u = rawBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  if (u.isEmpty) return '';
  if (u.endsWith('/chat/completions')) {
    u = u.substring(0, u.length - '/chat/completions'.length);
  } else if (u.endsWith('/models')) {
    u = u.substring(0, u.length - '/models'.length);
  }
  final uri = Uri.tryParse(u);
  if (uri == null) return u;
  // 若无路径（仅 scheme://host[:port]），自动补 /v1
  if (uri.path.isEmpty || uri.path == '/') {
    return '$u/v1';
  }
  return u;
}

String normalizeAiChatEndpoint(String rawBaseUrl) {
  final base = normalizeAiApiBase(rawBaseUrl);
  return base.isEmpty ? '' : '$base/chat/completions';
}

String normalizeAiModelsEndpoint(String rawBaseUrl) {
  final base = normalizeAiApiBase(rawBaseUrl);
  return base.isEmpty ? '' : '$base/models';
}

/// 判断主机是否应优先直连（纯 IPv4/IPv6、localhost、常见国内直连域名）。
bool shouldPreferDirect(String baseUrl) {
  final host = (Uri.tryParse(baseUrl.trim())?.host ?? '').toLowerCase();
  if (host.isEmpty) return true;
  if (host == 'localhost' || host == '127.0.0.1' || host == '::1') return true;
  // 纯 IPv4 地址
  if (RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host)) return true;
  const domesticSuffixes = [
    '.cn',
    'deepseek.com',
    'aliyuncs.com',
    'bigmodel.cn',
    'moonshot.cn',
    'volces.com',
    'baidubce.com',
    'siliconflow.cn',
  ];
  return domesticSuffixes.any((s) => host == s || host.endsWith(s));
}

/// 判断 DioException 是否属于上游大模型内容安全审核拦截（如 HTTP 400 + inappropriate/security/content_filter/data_inspection_failed）。
bool isContentModerationError(DioException e) {
  final code = e.response?.statusCode;
  if (code != 400 && code != 422 && code != 451) return false;
  final raw = (e.response?.data?.toString() ?? '').toLowerCase();
  const hints = [
    'inappropriate',
    'security reasons',
    'content_filter',
    'content filter',
    'data_inspection_failed',
    'safety',
    'moderation',
    'sensitive',
    'policy',
    'violat',
    'unsafe',
    '审核',
    '敏感',
    '违规',
    '不适当',
  ];
  return hints.any(raw.contains);
}

/// 解析 AI 模型返回的 JSON 数组（容错剥离 Markdown ```json 代码块与前后说明文字）。
List<({String key, bool isAdult, List<String> tags})> parseAiTaggingResponse(
  String rawContent,
) {
  var cleaned = rawContent.trim();
  final fenceMatch = RegExp(
    r'```(?:json)?\s*([\s\S]*?)```',
    caseSensitive: false,
  ).firstMatch(cleaned);
  if (fenceMatch != null) {
    cleaned = fenceMatch.group(1)!.trim();
  }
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

/// 通用 AI 调用与批量视频标签管理服务。
class AiTaggingService extends ChangeNotifier {
  static const int batchSize = 25;

  final CatalogDb db;
  final AiCapabilityConfig Function() getConfig;
  final VoidCallback? onBatchApplied;

  bool _running = false;
  bool _paused = false;
  bool _disposed = false;
  int _totalCount = 0;
  int _taggedCount = 0;
  int _adultCount = 0;
  String _statusText = '未开始';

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
          : '已标注 $_taggedCount / $_totalCount 部';
    }
    if (!_disposed) notifyListeners();
  }

  void pause() {
    _paused = true;
    _statusText = '已暂停标注（$_taggedCount / $_totalCount）';
    if (!_disposed) notifyListeners();
  }

  Future<void> resetAll() async {
    _paused = true;
    await db.resetAiTags();
    await refreshStats();
    _paused = false;
    _statusText = '已重置标签（0 / $_totalCount）';
    if (!_disposed) notifyListeners();
  }

  /// 从 `/v1/models` 拉取可用模型列表，用于设置页下拉选择。
  Future<(bool, List<String>, String)> fetchModels(AiProvider provider) async {
    final endpoint = normalizeAiModelsEndpoint(provider.baseUrl);
    if (endpoint.isEmpty) {
      return (false, const <String>[], '请先填写 API Base URL');
    }
    try {
      final resp = await _requestWithSmartProxy<dynamic>(
        provider: provider,
        action: (dio) => dio.get<dynamic>(endpoint),
      );
      final data = resp.data;
      final List<dynamic> list;
      if (data is Map<String, dynamic> && data['data'] is List) {
        list = data['data'] as List<dynamic>;
      } else if (data is Map<String, dynamic> && data['models'] is List) {
        list = data['models'] as List<dynamic>;
      } else if (data is List) {
        list = data;
      } else {
        return (false, const <String>[], '接口未返回标准模型列表');
      }

      final models = <String>{};
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final id = (item['id'] ?? item['name'])?.toString().trim() ?? '';
          if (id.isNotEmpty) models.add(id);
        } else if (item is String && item.trim().isNotEmpty) {
          models.add(item.trim());
        }
      }
      final sorted = models.toList()..sort();
      if (sorted.isEmpty) {
        return (false, const <String>[], '未获取到可用模型');
      }
      return (true, sorted, '已获取 ${sorted.length} 个可用模型');
    } on DioException catch (e) {
      return (false, const <String>[], _friendlyDioError(e));
    } catch (e) {
      return (false, const <String>[], '获取模型失败：$e');
    }
  }

  /// 测试指定 AI 供应源连接是否可用。
  Future<(bool, String)> testConnection(AiProvider provider) async {
    if (!provider.isValid) {
      return (false, '请先填写 API Base URL 并选择模型名称');
    }
    final endpoint = normalizeAiChatEndpoint(provider.baseUrl);
    try {
      final sw = Stopwatch()..start();
      final resp = await _requestWithSmartProxy<Map<String, dynamic>>(
        provider: provider,
        action: (dio) => dio.post<Map<String, dynamic>>(
          endpoint,
          data: {
            'model': provider.model.trim(),
            'temperature': 0,
            'max_tokens': 16,
            'messages': [
              {'role': 'user', 'content': '只回复 OK'},
            ],
          },
        ),
      );
      sw.stop();
      final choices = resp.data?['choices'];
      if (choices is List && choices.isNotEmpty) {
        return (true, '连接成功 · ${sw.elapsedMilliseconds}ms（${provider.model}）');
      }
      return (false, '接口返回格式异常（缺少 choices）');
    } on DioException catch (e) {
      return (false, _friendlyDioError(e));
    } catch (e) {
      return (false, '测试失败：$e');
    }
  }

  /// 批量异步为本地未标注影片打标签。
  Future<void> startBatchTagging({bool onlyIfAutoEnabled = false}) async {
    if (_running || _disposed || !db.isOpen) return;
    final cfg = getConfig();
    final provider = cfg.activeProvider;
    if (provider == null || !provider.isValid) return;
    if (onlyIfAutoEnabled && !cfg.autoTagOnIdle) return;

    _running = true;
    _paused = false;
    _statusText = '正在启动批量打标签（${provider.name}）…';
    notifyListeners();

    try {
      // 先用本地规则跳过已知限制级影片，避免送入上游模型触发内容安全审核 400
      final skipped = await db.prefilterAdultUntagged();
      if (skipped > 0) {
        await refreshStats();
        onBatchApplied?.call();
      }

      final endpoint = normalizeAiChatEndpoint(provider.baseUrl);

      while (!_paused && !_disposed) {
        final batch = await db.queryUntaggedVideos(limit: batchSize);
        if (batch.isEmpty) {
          await refreshStats();
          _statusText = '全部 $_totalCount 部影片已完成标注';
          break;
        }

        _statusText = '正在标注（$_taggedCount / $_totalCount · 本批 ${batch.length} 部）…';
        notifyListeners();

        final combined = await _tagBatchWithSplit(
          provider: provider,
          endpoint: endpoint,
          batch: batch,
        );
        if (_paused || _disposed) break;

        await db.applyAiTagResults(combined);
        await refreshStats();
        onBatchApplied?.call();

        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    } on DioException catch (e) {
      _statusText = '标注已暂停：${_friendlyDioError(e)}';
    } catch (e) {
      _statusText = '标注已暂停：$e';
    } finally {
      _running = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// 对单批影片执行 AI 标注；若触发上游内容安全审核（HTTP 400），自动二分拆分隔离，
  /// 定位到具体触发审核的单部影片后将其标记为限制级并继续处理其余影片，不中断任务。
  Future<List<({String key, bool isAdult, List<String> tags})>>
  _tagBatchWithSplit({
    required AiProvider provider,
    required String endpoint,
    required List<Map<String, Object?>> batch,
  }) async {
    if (batch.isEmpty || _paused || _disposed) return const [];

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

    try {
      final resp = await _requestWithSmartProxy<Map<String, dynamic>>(
        provider: provider,
        action: (dio) => dio.post<Map<String, dynamic>>(
          endpoint,
          data: {
            'model': provider.model.trim(),
            'temperature': 0.1,
            'messages': [
              {
                'role': 'system',
                'content':
                    '你是影视分类与标签助手。对输入的每部影片判断是否为18+限制级/成人/伦理内容(is_adult: true/false)，并给出2到4个简短中文语义标签(tags，如"硬核科幻","悬疑烧脑","合家欢","古装仙侠")。严格只输出JSON数组，不要输出任何额外解释，格式：[{"key":"...","is_adult":false,"tags":["标签1","标签2"]}]。',
              },
              {'role': 'user', 'content': jsonEncode(compactInputs)},
            ],
          },
        ),
      );

      final choices = resp.data?['choices'] as List?;
      final msg = (choices != null && choices.isNotEmpty)
          ? (choices.first as Map<String, dynamic>)['message']
                as Map<String, dynamic>?
          : null;
      final content = (msg?['content'] as String?) ?? '';
      final parsed = parseAiTaggingResponse(content);
      final parsedKeys = parsed.map((e) => e.key).toSet();
      return [
        ...parsed.map(
          (e) => e.tags.isNotEmpty
              ? e
              : (
                  key: e.key,
                  isAdult: e.isAdult,
                  tags: e.isAdult ? const ['成人', '限制级'] : const ['影视'],
                ),
        ),
        for (final r in batch)
          if (!parsedKeys.contains(r['normalized_title'] as String))
            (
              key: r['normalized_title'] as String,
              isAdult: false,
              tags: AdultContentClassifier.generateLocalFallbackTags(
                typeName: (r['type_name'] as String?) ?? '',
                area: (r['area'] as String?) ?? '',
                year: (r['year'] as String?) ?? '',
              ),
            ),
      ];
    } on DioException catch (e) {
      if (!isContentModerationError(e)) rethrow;

      // 单部影片仍触发安全审核 → 直接视为限制级信号并生成本地标签，保证每部影片都有标签且不中断任务
      if (batch.length == 1) {
        final r = batch.first;
        final key = (r['normalized_title'] as String?) ?? '';
        final tags = AdultContentClassifier.generateLocalAdultTags(
          title: (r['title'] as String?) ?? '',
          typeName: (r['type_name'] as String?) ?? '',
          area: (r['area'] as String?) ?? '',
        );
        return [(key: key, isAdult: true, tags: tags)];
      }

      // 批次包含多部影片 → 二分拆分，仅隔离触发审核的影片，正常影片仍获取完整 AI 标签
      final mid = batch.length ~/ 2;
      _statusText =
          '检测到敏感条目，正在自动拆分隔离（$_taggedCount / $_totalCount · 子批 $mid+${batch.length - mid}）…';
      if (!_disposed) notifyListeners();

      final left = await _tagBatchWithSplit(
        provider: provider,
        endpoint: endpoint,
        batch: batch.sublist(0, mid),
      );
      final right = await _tagBatchWithSplit(
        provider: provider,
        endpoint: endpoint,
        batch: batch.sublist(mid),
      );
      return [...left, ...right];
    }
  }

  /// 智能直连/系统代理双通道请求：
  /// - `direct`：仅直连
  /// - `proxy`：仅走系统代理
  /// - `auto`：纯 IP/本地/国内域名优先直连，失败自动试代理；海外域名优先代理，失败自动试直连
  Future<Response<T>> _requestWithSmartProxy<T>({
    required AiProvider provider,
    required Future<Response<T>> Function(Dio dio) action,
  }) async {
    final sysProxy = await WindowService.getSystemProxy();
    final List<String?> candidates;
    if (provider.proxyMode == 'direct' || sysProxy == null) {
      candidates = [null];
    } else if (provider.proxyMode == 'proxy') {
      candidates = [sysProxy];
    } else {
      candidates = shouldPreferDirect(provider.baseUrl)
          ? [null, sysProxy]
          : [sysProxy, null];
    }

    DioException? lastErr;
    for (var i = 0; i < candidates.length; i++) {
      final dio = _buildDio(provider, proxy: candidates[i]);
      try {
        return await action(dio);
      } on DioException catch (e) {
        lastErr = e;
        // 若是 401/403/400 等业务认证错误，不重复切换通道
        final code = e.response?.statusCode;
        if (code != null && code >= 400 && code < 500 && code != 404) {
          rethrow;
        }
        if (i == candidates.length - 1) rethrow;
      }
    }
    throw lastErr!;
  }

  Dio _buildDio(AiProvider provider, {String? proxy}) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (provider.apiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${provider.apiKey.trim()}',
    };
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 60),
        headers: headers,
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

  String _friendlyDioError(DioException e) {
    final code = e.response?.statusCode;
    if (code != null) {
      String? detail;
      final data = e.response?.data;
      if (data is Map && data['error'] is Map) {
        detail = (data['error'] as Map)['message']?.toString().trim();
      } else if (data is Map && data['message'] != null) {
        detail = data['message']?.toString().trim();
      }
      if (detail != null && detail.isNotEmpty) {
        return 'HTTP $code：$detail';
      }
      return 'HTTP $code（请检查 API Key、URL 或模型名称）';
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return '连接超时（请检查网络或代理模式）';
      case DioExceptionType.connectionError:
        return '无法连接到服务器（请检查 URL 与网络）';
      default:
        return '请求失败：${e.message ?? e.type}';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _paused = true;
    super.dispose();
  }
}
