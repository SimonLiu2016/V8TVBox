import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvbox/data/maccms_client.dart';
import 'package:tvbox/models/models.dart';
import 'package:tvbox/services/adult_classifier.dart';
import 'package:tvbox/services/ai_tagging_service.dart';
import 'package:tvbox/services/catalog_db.dart';
import 'package:tvbox/services/config_service.dart';
import 'package:tvbox/services/dlna_cast_service.dart';
import 'package:tvbox/services/download_service.dart';
import 'package:tvbox/services/hls_proxy_service.dart';
import 'package:tvbox/services/player_window_service.dart';
import 'package:tvbox/services/poster_cache_service.dart';
import 'package:tvbox/services/source_aggregator.dart';
import 'package:tvbox/services/source_rating_service.dart';
import 'package:tvbox/services/source_sync_service.dart';
import 'package:tvbox/state/playback_store.dart';

/// 路由式假 HTTP 适配器：按 URL 返回 JSON 或抛异常。
class _FakeAdapter implements HttpClientAdapter {
  final Map<String, List<int>> responses;
  final Set<String> failingHosts;
  final List<Uri> requestedUris = [];

  _FakeAdapter(this.responses, this.failingHosts);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    requestedUris.add(uri);
    if (failingHosts.contains(uri.host)) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionTimeout,
      );
    }
    final body = responses[uri.host];
    if (body == null) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.unknown,
      );
    }
    return ResponseBody.fromBytes(body, 200);
  }

  @override
  void close({bool force = false}) {}
}

List<int> _listJson(List<Map<String, dynamic>> items) {
  return utf8.encode(
    jsonEncode({
      'code': 1,
      'page': '1',
      'pagecount': 10,
      'total': items.length,
      'class': [
        {'type_id': 1, 'type_pid': 0, 'type_name': '电影'},
      ],
      'list': items,
    }),
  );
}

void main() {
  group('多源聚合容错', () {
    test('单源失败不崩溃，使用成功源结果并标记 partial', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter(
        {
          'good.example': _listJson([
            {'vod_id': 1, 'vod_name': '流浪地球', 'vod_pic': 'https://p/1.jpg'},
          ]),
        },
        {'bad.example'},
      );
      final client = MaccmsClient(dio: dio);
      final agg = SourceAggregator(client: client, concurrency: 4);
      final result = await agg.aggregateList(
        sources: const [
          Source(
            id: 'good',
            name: '好源',
            api: 'https://good.example/api',
            priority: 1,
          ),
          Source(
            id: 'bad',
            name: '坏源',
            api: 'https://bad.example/api',
            priority: 2,
          ),
        ],
      );
      expect(result.items.length, 1);
      expect(result.items.single.title, '流浪地球');
      expect(result.succeededSources, 1);
      expect(result.failedSources, 1);
      expect(result.partial, isTrue);
      expect(result.allFailed, isFalse);
    });

    test('禁用主源后自动使用备源', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter({
        'main.example': _listJson([
          {'vod_id': 1, 'vod_name': '主源独有影片'},
        ]),
        'backup.example': _listJson([
          {'vod_id': 2, 'vod_name': '备源影片'},
        ]),
      }, {});
      final client = MaccmsClient(dio: dio);
      final agg = SourceAggregator(client: client);
      final result = await agg.aggregateList(
        sources: const [
          Source(
            id: 'main',
            name: '主源',
            api: 'https://main.example/api',
            priority: 1,
            enabled: false,
          ),
          Source(
            id: 'backup',
            name: '备源',
            api: 'https://backup.example/api',
            priority: 2,
          ),
        ],
      );
      expect(result.items.single.title, '备源影片');
      expect(result.succeededSources, 1);
      expect(result.failedSources, 0);
    });

    test('全部失败返回 allFailed', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter({}, {'down.example'});
      final client = MaccmsClient(dio: dio);
      final agg = SourceAggregator(client: client);
      final result = await agg.aggregateList(
        sources: const [
          Source(id: 'down', name: '挂了', api: 'https://down.example/api'),
        ],
      );
      expect(result.items, isEmpty);
      expect(result.allFailed, isTrue);
    });

    test('标题去重保留字段更全者', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter({
        'a.example': _listJson([
          {'vod_id': 1, 'vod_name': '三体'},
        ]),
        'b.example': _listJson([
          {
            'vod_id': 9,
            'vod_name': '三体',
            'vod_pic': 'https://p/9.jpg',
            'vod_year': '2024',
          },
        ]),
      }, {});
      final client = MaccmsClient(dio: dio);
      final agg = SourceAggregator(client: client);
      final result = await agg.aggregateList(
        sources: const [
          Source(id: 'a', name: 'A', api: 'https://a.example/api', priority: 1),
          Source(id: 'b', name: 'B', api: 'https://b.example/api', priority: 2),
        ],
      );
      expect(result.items.length, 1);
      expect(result.items.single.poster, 'https://p/9.jpg');
    });

    test('字符串型 page/total 可解析', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter({
        's.example': utf8.encode(
          jsonEncode({
            'code': 1,
            'page': '1',
            'pagecount': '5',
            'total': '100',
            'class': [],
            'list': [
              {'vod_id': '7', 'vod_name': '测试'},
            ],
          }),
        ),
      }, {});
      final client = MaccmsClient(dio: dio);
      final r = await client.getList(
        const Source(id: 's', name: 'S', api: 'https://s.example/api'),
      );
      expect(r.total, 100);
      expect(r.pageCount, 5);
      expect(r.items.single.id, 7);
    });
  });

  group('PlaybackStore 进度记忆', () {
    test('flush 后可查询恢复位置，clear 清除', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = PlaybackStore(ConfigService(prefs));
      const key = '1:feifan:https://a/1.m3u8';
      expect(store.resumePosition(key), isNull);
      await store.flush(key, 123.5);
      expect(store.resumePosition(key), 123.5);
      await store.clear(key);
      expect(store.resumePosition(key), isNull);
    });

    test('4 秒内进度不写入（节流 5s），flush 时立即写入', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = PlaybackStore(ConfigService(prefs));
      const key = '2:ffm3u8:https://a/2.m3u8';
      store.update(key, 10, 100);
      store.update(key, 40, 100);
      expect(store.resumePosition(key), isNull);
      await store.flush(key, 40);
      expect(store.resumePosition(key), 40);
    });
  });

  group('V8TV 协议与独立播放窗口载荷', () {
    test('getList 使用 ac=videolist 获取海报，getCategories 保持 ac=list', () async {
      final dio = Dio();
      final adapter = _FakeAdapter({
        'v8.example': _listJson([
          {
            'vod_id': 42,
            'vod_name': '盗梦空间',
            'vod_pic': 'https://img.example/inception.jpg',
            'vod_year': '2010',
          },
        ]),
      }, {});
      dio.httpClientAdapter = adapter;
      final client = MaccmsClient(dio: dio);
      const src = Source(id: 'v8', name: 'V8', api: 'https://v8.example/api');

      final listResult = await client.getList(src, page: 1);
      expect(adapter.requestedUris.last.queryParameters['ac'], 'videolist');
      expect(
        listResult.items.single.poster,
        'https://img.example/inception.jpg',
      );

      final cats = await client.getCategories(src);
      expect(adapter.requestedUris.last.queryParameters['ac'], 'list');
      expect(cats.single.name, '电影');
    });

    test('PlayerLaunchPayload 跨窗口 JSON 编解码往返一致', () {
      const detail = VideoDetail(
        id: 99,
        title: '星际穿越',
        subTitle: 'Interstellar',
        poster: 'https://img.example/interstellar.jpg',
        actor: '马修·麦康纳',
        director: '克里斯托弗·诺兰',
        blurb: '穿越虫洞',
        remarks: 'HD',
        year: '2014',
        area: '美国',
        lang: '英语',
        typeName: '科幻片',
        rating: '9.4',
        playUrl: '',
        playFrom: '',
        playNote: '',
        playSources: [],
        sourceId: 'ffzy',
      );
      const sources = [
        PlaySource(
          name: 'ffm3u8',
          episodes: [
            Episode(name: 'HD', url: 'https://play.example/1.m3u8'),
            Episode(name: '4K', url: 'https://play.example/2.m3u8'),
          ],
        ),
      ];
      const payload = PlayerLaunchPayload(
        detail: detail,
        allSources: sources,
        sourceIndex: 0,
        episodeIndex: 1,
        localPaths: {
          'https://play.example/2.m3u8': '/tmp/v8tv/downloads/index.m3u8',
        },
      );
      final decoded = PlayerLaunchPayload.decode(payload.encode());
      expect(decoded.detail.id, 99);
      expect(decoded.detail.title, '星际穿越');
      expect(decoded.sourceIndex, 0);
      expect(decoded.episodeIndex, 1);
      expect(decoded.currentEpisode.name, '4K');
      expect(decoded.currentEpisode.url, 'https://play.example/2.m3u8');
      expect(
        decoded.localPaths['https://play.example/2.m3u8'],
        '/tmp/v8tv/downloads/index.m3u8',
      );
    });

    test('classifyCategoryGroup 准确归一化电影/剧集/综艺/动漫', () {
      expect(classifyCategoryGroup('动作片'), 'movie');
      expect(classifyCategoryGroup('欧美剧'), 'drama');
      expect(classifyCategoryGroup('大陆综艺'), 'variety');
      expect(classifyCategoryGroup('日韩动漫'), 'anime');
    });

    test('streamSearch 支持隐藏剧过滤与增量返回', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter({
        's1.example': _listJson([
          {'vod_id': 1, 'vod_name': '三体'},
          {'vod_id': 2, 'vod_name': '流浪地球'},
        ]),
      }, {});
      final agg = SourceAggregator(client: MaccmsClient(dio: dio));
      AggregatedItems? last;
      await for (final snap in agg.streamSearch(
        sources: const [
          Source(id: 's1', name: 'S1', api: 'https://s1.example/api'),
        ],
        keyword: '三',
        hiddenKeys: {normalizeTitle('三体')},
      )) {
        last = snap;
      }
      expect(last, isNotNull);
      expect(last!.items.map((e) => e.title), ['流浪地球']);
    });

    test('HLS m3u8 重写为本地分片与密钥路径', () {
      const sample = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-KEY:METHOD=AES-128,URI="key/secret.key"
#EXTINF:5.0,
seg1.ts
#EXTINF:5.0,
/abs/seg2.ts
#EXT-X-ENDLIST
''';
      final parsed = parseAndRewriteM3u8(
        sample,
        'https://cdn.example/live/index.m3u8',
      );
      expect(parsed.keyUrl, 'https://cdn.example/live/key/secret.key');
      expect(parsed.segmentUrls, [
        'https://cdn.example/live/seg1.ts',
        'https://cdn.example/abs/seg2.ts',
      ]);
      expect(parsed.m3u8Text, contains('URI="enc.key"'));
      expect(parsed.m3u8Text, contains('seg_00000.ts'));
      expect(parsed.m3u8Text, contains('seg_00001.ts'));
    });

    test('Master Playlist 自动挑选最高码率子流', () {
      const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000
low/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=3200000
high/index.m3u8
''';
      expect(
        extractBestVariantUrl(master, 'https://cdn.example/v/master.m3u8'),
        'https://cdn.example/v/high/index.m3u8',
      );
    });

    test('SearchFilter 支持地区别名、年份区间与短剧类型匹配', () {
      const cnShort = VideoItem(
        id: 1,
        title: '逆袭短剧',
        typeId: 10,
        typeName: '爽文短剧',
        poster: '',
        remarks: '全集',
        year: '2026',
        area: '大陆',
        rating: '',
        sourceId: 'ffzy',
      );
      const oldUsMovie = VideoItem(
        id: 2,
        title: '黑客帝国',
        typeId: 1,
        typeName: '科幻片',
        poster: '',
        remarks: 'HD',
        year: '1999',
        area: '美国',
        rating: '9.1',
        sourceId: 'ffzy',
      );
      expect(
        const SearchFilter(
          categoryGroup: 'short',
          area: '中国大陆',
          year: '2026',
        ).matches(cnShort),
        isTrue,
      );
      expect(
        const SearchFilter(
          categoryGroup: 'movie',
          area: '美国',
          year: 'earlier',
        ).matches(oldUsMovie),
        isTrue,
      );
      expect(const SearchFilter(year: '2010s').matches(oldUsMovie), isFalse);
    });

    test('PosterCacheService 坏图床降权与多源候选排序', () {
      final cache = PosterCacheService.forTest();
      const badUrl = 'https://www.imgzy360.com:7788/p/1.jpg';
      const goodUrl = 'https://web.feifeiacc.vip/p/1.jpg';

      expect(cache.prioritizeUrls([badUrl, goodUrl]), [badUrl, goodUrl]);
      cache.recordHostFailure(badUrl);
      expect(cache.prioritizeUrls([badUrl, goodUrl]), [goodUrl, badUrl]);
    });

    test('CatalogDb SQL 禁止使用 SQLite 不支持的双参数 GROUP_CONCAT(DISTINCT ...)', () {
      final src = File('lib/services/catalog_db.dart').readAsStringSync();
      expect(
        RegExp(r'GROUP_CONCAT\s*\(\s*DISTINCT\s+[^,)]+,').hasMatch(src),
        isFalse,
      );
    });

    test('SearchFilter 扩充维度：题材（含伦理/成人）、状态、评分与体育/纪录片频道', () {
      const ethicalMovie = VideoItem(
        id: 10,
        title: '测试伦理片',
        typeId: 20,
        typeName: '伦理片',
        poster: '',
        remarks: 'HD中字',
        year: '2025',
        area: '日本',
        rating: '8.2',
        sourceId: 'ffzy',
      );
      const sportsItem = VideoItem(
        id: 11,
        title: 'NBA 总决赛',
        typeId: 30,
        typeName: '篮球',
        poster: '',
        remarks: '更新至第5场',
        year: '2026',
        area: '美国',
        rating: '9.1',
        sourceId: 'ffzy',
      );
      expect(const SearchFilter(genre: '伦理').matches(ethicalMovie), isTrue);
      expect(const SearchFilter(genre: '成人').matches(ethicalMovie), isTrue);
      expect(
        const SearchFilter(status: 'hd', minRating: 8.0).matches(ethicalMovie),
        isTrue,
      );
      expect(const SearchFilter(status: 'cn').matches(ethicalMovie), isTrue);
      expect(classifyCategoryGroup('篮球'), 'sports');
      expect(classifyCategoryGroup('纪录片'), 'doc');
      expect(
        const SearchFilter(
          categoryGroup: 'sports',
          status: 'ongoing',
          minRating: 9.0,
        ).matches(sportsItem),
        isTrue,
      );
    });

    test('parseSourcesJson 兼容对象/数组格式并可解析仓库根 sources.json', () {
      final repoRaw = File('sources.json').readAsStringSync();
      final repoSources = parseSourcesJson(repoRaw);
      expect(repoSources.length, greaterThanOrEqualTo(40));
      expect(repoSources.any((s) => s.id == 'sony'), isTrue);

      final fromArray = parseSourcesJson(
        '[{"name":"测试源","api":"https://t.example/api"}]',
      );
      expect(fromArray.length, 1);
      expect(fromArray.single.name, '测试源');
      expect(fromArray.single.id, isNotEmpty);
    });

    test('mergeSources 智能合并保留用户禁用状态与自建私有源，并追加新源', () {
      const current = [
        Source(
          id: 'ffzy',
          name: '非凡旧名',
          api: 'https://api.ffzyapi.com/api.php/provide/vod',
          priority: 1,
          enabled: false, // 用户手动禁用
        ),
        Source(
          id: 'my_private',
          name: '我的私有源',
          api: 'https://private.example/vod',
          priority: 2,
          enabled: true,
        ),
      ];
      const incoming = [
        Source(
          id: 'ffzy',
          name: '非凡资源',
          api: 'https://api.ffzyapi.com/api.php/provide/vod',
          priority: 1,
          enabled: true,
        ),
        Source(
          id: 'sony',
          name: '索尼资源',
          api: 'https://suoniapi.com/api.php/provide/vod',
          priority: 2,
          enabled: true,
        ),
      ];

      final res = mergeSources(current: current, incoming: incoming);
      expect(res.addedCount, 1);
      expect(res.updatedCount, 1);
      expect(res.sources.length, 3);
      // 源 ffzy 名字更新，但保留用户禁用状态
      final ffzy = res.sources.firstWhere((s) => s.id == 'ffzy');
      expect(ffzy.name, '非凡资源');
      expect(ffzy.enabled, isFalse);
      // 私有源完整保留
      expect(res.sources.any((s) => s.id == 'my_private'), isTrue);
      // 新源 sony 自动追加
      expect(res.sources.any((s) => s.id == 'sony'), isTrue);
    });

    test('AdultContentClassifier 准确识别成人内容且不误伤正常影片', () {
      expect(
        AdultContentClassifier.isAdult(title: '某片', typeName: '伦理片'),
        isTrue,
      );
      expect(
        AdultContentClassifier.isAdult(title: '某番', typeName: '里番动漫'),
        isTrue,
      );
      expect(
        AdultContentClassifier.isAdult(
          title: '普通片名',
          typeName: '剧情片',
          aiTags: '悬疑,成人',
        ),
        isTrue,
      );
      // 不误伤「成人礼」「成年人」等正常影片
      expect(
        AdultContentClassifier.isAdult(title: '十八岁成人礼', typeName: '剧情片'),
        isFalse,
      );
      expect(
        AdultContentClassifier.isAdult(title: '流浪地球', typeName: '科幻片'),
        isFalse,
      );
    });

    test('parseAiTaggingResponse 容错解析 Markdown 代码块与布尔值', () {
      const raw = '''
好的，以下是标注结果：
```json
[
  {"key": "三体", "is_adult": false, "tags": ["硬核科幻", "悬疑"]},
  {"key": "某伦理", "is_adult": true, "tags": ["成人", "伦理"]}
]
```
''';
      final parsed = parseAiTaggingResponse(raw);
      expect(parsed.length, 2);
      expect(parsed[0].key, '三体');
      expect(parsed[0].isAdult, isFalse);
      expect(parsed[0].tags, ['硬核科幻', '悬疑']);
      expect(parsed[1].isAdult, isTrue);
    });

    test('ConfigService 儿童保护默认开启', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cfg = ConfigService(prefs);
      expect(cfg.loadChildProtection(), isTrue);
      await cfg.saveChildProtection(false);
      expect(cfg.loadChildProtection(), isFalse);
    });

    test('AI 端点自动补全 /v1 与智能直连判断', () {
      expect(
        normalizeAiApiBase('http://119.29.249.154:3356'),
        'http://119.29.249.154:3356/v1',
      );
      expect(
        normalizeAiModelsEndpoint('http://119.29.249.154:3356/'),
        'http://119.29.249.154:3356/v1/models',
      );
      expect(
        normalizeAiChatEndpoint('https://api.deepseek.com/v1/'),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        normalizeAiApiBase(
          'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
        ),
        'https://dashscope.aliyuncs.com/compatible-mode/v1',
      );
      expect(shouldPreferDirect('http://119.29.249.154:3356'), isTrue);
      expect(shouldPreferDirect('http://127.0.0.1:11434/v1'), isTrue);
      expect(shouldPreferDirect('https://api.deepseek.com/v1'), isTrue);
      expect(shouldPreferDirect('https://api.openai.com/v1'), isFalse);
    });

    test('ConfigService 多 AI 源持久化与旧版单源无损迁移', () async {
      SharedPreferences.setMockInitialValues({
        'v8tv.aiTaggingConfig.v1': jsonEncode({
          'enabled': true,
          'autoTagOnIdle': true,
          'baseUrl': 'http://119.29.249.154:3356',
          'apiKey': 'test-key',
          'model': 'deepseek-flash',
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final cfg = ConfigService(prefs);
      final migrated = cfg.loadAiCapabilityConfig();
      expect(migrated.providers.length, 1);
      expect(migrated.activeProvider?.baseUrl, 'http://119.29.249.154:3356');
      expect(migrated.activeProvider?.model, 'deepseek-flash');
      expect(migrated.autoTagOnIdle, isTrue);

      final updated = migrated.copyWith(
        providers: [
          ...migrated.providers,
          const AiProvider(
            id: 'ai_2',
            name: 'OpenAI',
            baseUrl: 'https://api.openai.com/v1',
            model: 'gpt-4o-mini',
          ),
        ],
        activeProviderId: 'ai_2',
      );
      await cfg.saveAiCapabilityConfig(updated);
      final reloaded = cfg.loadAiCapabilityConfig();
      expect(reloaded.providers.length, 2);
      expect(reloaded.activeProvider?.id, 'ai_2');
      expect(reloaded.activeProvider?.name, 'OpenAI');
    });

    test('isContentModerationError 准确识别上游安全审核 400 并排除普通 401/500', () {
      final req = RequestOptions(path: '/v1/chat/completions');
      final safety400 = DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 400,
          data: {
            'error': {
              'message': 'Inappropriate input/output rejected for security reasons',
              'code': '18',
            },
          },
        ),
        type: DioExceptionType.badResponse,
      );
      final auth401 = DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 401,
          data: {'error': {'message': 'Invalid API key'}},
        ),
        type: DioExceptionType.badResponse,
      );
      expect(isContentModerationError(safety400), isTrue);
      expect(isContentModerationError(auth401), isFalse);
    });

    test('本地限制级与兜底标签生成确保每部影片都有非空标签', () {
      final adultTags = AdultContentClassifier.generateLocalAdultTags(
        title: '某片',
        typeName: '日本伦理',
        area: '日本',
      );
      expect(adultTags, containsAll(['成人', '限制级', '伦理', '日韩']));

      final fallbackTags = AdultContentClassifier.generateLocalFallbackTags(
        typeName: '动作片',
        area: '香港',
        year: '2025',
      );
      expect(fallbackTags, ['动作片', '香港', '2025年']);
    });

    test('SearchFilter 支持 aiTag 匹配且题材筛选同步命中 aiTags', () {
      const item = VideoItem(
        id: 101,
        title: '隐秘的角落',
        typeId: 2,
        typeName: '国产剧',
        poster: '',
        remarks: '全12集',
        year: '2020',
        area: '中国大陆',
        rating: '8.9',
        sourceId: 'ffzy',
        aiTags: ['悬疑烧脑', '犯罪', '家庭'],
      );
      expect(const SearchFilter(aiTag: '悬疑').matches(item), isTrue);
      expect(const SearchFilter(aiTag: '甜宠').matches(item), isFalse);
      // 原始 typeName 是「国产剧」，但 aiTags 含「悬疑烧脑」，题材选「悬疑」也应命中
      expect(const SearchFilter(genre: '悬疑').matches(item), isTrue);
    });

    test('aggregateAiTagCounts 按去重影片计数并降序返回 Top N', () {
      final top = aggregateAiTagCounts(
        const ['悬疑,犯罪,悬疑', '悬疑,家庭', '甜宠,都市', '犯罪,动作'],
        limit: 3,
      );
      expect(top.map((e) => e.tag).toList(), ['悬疑', '犯罪', '动作']);
      expect(top.first.count, 2);
    });

    test('parsePlaySources 自动过滤官采网页线路并将 .m3u8 直链置顶', () {
      final parsed = parsePlaySources(
        playUrl:
            '原声版\$https://v.qq.com/x/cover/abc.html'
            '\$\$\$HD\$https://share.example.com/share/12345'
            '\$\$\$HD\$https://v15.wsyzym3u8.com/video/index.m3u8'
            '\$\$\$正片\$https://www.iqiyi.com/v_12345.html',
        playFrom: 'qq\$\$\$feifan\$\$\$wsym3u8\$\$\$qiyi',
        playNote: '',
      );
      expect(parsed.map((p) => p.name).toList(), ['wsym3u8', 'feifan']);
      expect(parsed.first.hasDirectEpisodes, isTrue);

      // 非 HTTP 私有加密串线路（如 NSYS-... / PAN1-... / JP-...）自动过滤
      final encryptedOnly = parsePlaySources(
        playUrl:
            '1\$NSYS-H7B3rzX6==|fcfeac\$\$\$第1集\$PAN1-V2YvRmZRCVLy\$\$\$1\$JP-49919544',
        playFrom: 'NSYS\$\$\$PAN1\$\$\$JP',
        playNote: '',
      );
      expect(encryptedOnly, isEmpty);
    });

    test('视频源多维评分融合日常观影真实起播速度，且人工评级优先级最高并受低分禁用保护', () {
      final fastPlayed = computeSourceScore(
        sourceId: 'fast',
        telemetry: const SourcePlaybackTelemetry(
          avgFirstFrameMs: 900,
          playSuccessCount: 5,
          playFailCount: 0,
        ),
        stats: const SourceVideoStats(
          videoCount: 1200,
          hdCount: 450,
          totalPages: 500,
          avgLatencyMs: 280,
        ),
      );
      final slowFailed = computeSourceScore(
        sourceId: 'slow',
        telemetry: const SourcePlaybackTelemetry(
          avgFirstFrameMs: 9500,
          playSuccessCount: 1,
          playFailCount: 4,
          bufferEvents: 8,
        ),
        stats: const SourceVideoStats(
          videoCount: 100,
          hdCount: 5,
          totalPages: 20,
          avgLatencyMs: 3200,
          failCount: 3,
        ),
      );
      final manualPinned = computeSourceScore(
        sourceId: 'manual',
        manual: const SourceManualRating(stars: 5, pinned: true),
        stats: const SourceVideoStats(videoCount: 10, failCount: 2),
      );

      expect(fastPlayed.effectiveScore, greaterThan(85));
      expect(slowFailed.effectiveScore, lessThan(45));
      expect(manualPinned.effectiveScore, 100);

      final sources = [
        const Source(id: 'slow', name: '慢源', api: 'https://slow', priority: 1),
        const Source(id: 'fast', name: '快源', api: 'https://fast', priority: 2),
        const Source(
          id: 'manual',
          name: '人工源',
          api: 'https://manual',
          priority: 3,
        ),
      ];
      final scoreMap = {
        'fast': fastPlayed,
        'slow': slowFailed,
        'manual': manualPinned,
      };

      final sorted = List<Source>.from(sources)
        ..sort(
          (a, b) =>
              compareSourcesByMode(a, b, scoreMap, SourceSortMode.composite),
        );
      expect(sorted.map((s) => s.id).toList(), ['manual', 'fast', 'slow']);

      // 低于 60 分批量禁用：只命中 slow，不会误伤人工置顶/评过分的源
      final toDisable = findLowScoreSources(
        sources: sources,
        scores: scoreMap,
        threshold: 60,
      );
      expect(toDisable.map((s) => s.id).toList(), ['slow']);
    });

    test('HlsProxyService 正确重写 m3u8 分片与 AES-128 密钥地址并支持本地环回并发服务', () async {
      const m3u8 = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-KEY:METHOD=AES-128,URI="keys/enc.key"
#EXTINF:5.0,
seg0.ts
#EXTINF:5.0,
/abs/seg1.ts
#EXT-X-ENDLIST
''';
      final rewritten = rewriteM3u8ForLocalProxy(
        m3u8Text: m3u8,
        baseUrl: 'https://cdn.example/live/index.m3u8',
        streamId: 's1',
        port: 12345,
      );
      expect(rewritten.keyUrls, ['https://cdn.example/live/keys/enc.key']);
      expect(rewritten.segmentUrls, [
        'https://cdn.example/live/seg0.ts',
        'https://cdn.example/abs/seg1.ts',
      ]);
      expect(
        rewritten.rewrittenM3u8,
        contains('URI="http://127.0.0.1:12345/k/s1/0"'),
      );
      expect(
        rewritten.rewrittenM3u8,
        contains('http://127.0.0.1:12345/s/s1/0'),
      );
      expect(
        rewritten.rewrittenM3u8,
        contains('http://127.0.0.1:12345/s/s1/1'),
      );

      // 端到端测试本地环回代理服务（假上游返回 m3u8 + 分片字节）
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter({
        'cdn.example': utf8.encode(m3u8),
      }, {});
      final proxy = HlsProxyService(dio: dio);
      addTearDown(proxy.dispose);
      final wrapped = await proxy.wrapUrl('https://cdn.example/live/index.m3u8');
      expect(wrapped, startsWith('http://127.0.0.1:'));
      expect(wrapped, endsWith('/index.m3u8'));
      // 非 m3u8 URL 保持原样透明直连
      expect(
        await proxy.wrapUrl('https://cdn.example/movie.mp4'),
        'https://cdn.example/movie.mp4',
      );
    });

    test('MaccmsClient.probeStreamUrl 区分有效 #EXTM3U 流与失效死链', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter(
        {
          'ok.cdn': utf8.encode('#EXTM3U\n#EXTINF:5,\nseg0.ts\n'),
          'bad.cdn': utf8.encode('<html>404 Not Found</html>'),
        },
        {'down.cdn'},
      );
      final client = MaccmsClient(dio: dio);
      final okRes = await client.probeStreamUrl('https://ok.cdn/v/index.m3u8');
      expect(okRes.ok, isTrue);

      final badBody = await client.probeStreamUrl(
        'https://bad.cdn/v/index.m3u8',
      );
      expect(badBody.ok, isFalse);

      final downRes = await client.probeStreamUrl(
        'https://down.cdn/v/index.m3u8',
      );
      expect(downRes.ok, isFalse);
    });

    test('normalizeManualTagList 支持中英文逗号/空格拆分、去 # 前缀与去重', () {
      expect(
        normalizeManualTagList(const ['#成人, 限制级', '伦理、成人', '  #悬疑 烧脑  ']),
        ['成人', '限制级', '伦理', '悬疑', '烧脑'],
      );
    });

    test('DLNA 设备 XML 解析、DIDL-Lite 元数据构造与时间格式化', () {
      const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>客厅小米电视</friendlyName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/control/AVTransport1</controlURL>
      </service>
    </serviceList>
  </device>
</root>
''';
      final dev = parseDlnaDeviceXml(xml, 'http://192.168.1.25:49152/desc.xml');
      expect(dev, isNotNull);
      expect(dev!.name, '客厅小米电视');
      expect(dev.host, '192.168.1.25');
      expect(
        dev.avTransportControlUrl,
        'http://192.168.1.25:49152/upnp/control/AVTransport1',
      );

      final meta = buildDidlLiteMetadata(
        title: '流浪地球 & 三体',
        uri: 'https://cdn.example/v/index.m3u8?a=1&b=2',
      );
      expect(meta, contains('application/x-mpegURL'));
      expect(meta, contains('流浪地球 &amp; 三体'));
      expect(meta, contains('a=1&amp;b=2'));

      expect(formatDlnaTime(const Duration(hours: 1, minutes: 2, seconds: 5)), '01:02:05');
      expect(parseDlnaTime('01:02:05.500'), const Duration(hours: 1, minutes: 2, seconds: 5));
    });

    test('MaccmsClient.getList 单条影片级过滤：剔除仅含官采网页或私有加密串的空壳片', () async {
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter({
        'mixed.example': _listJson([
          {
            'vod_id': 1,
            'vod_name': '正常可播片',
            'vod_play_from': 'ffm3u8',
            'vod_play_url': 'HD\$https://cdn.example/1.m3u8',
          },
          {
            'vod_id': 2,
            'vod_name': '纯优酷官采空壳片',
            'vod_play_from': 'youku',
            'vod_play_url': '第01集\$https://v.youku.com/v_show/id_xxx.html',
          },
          {
            'vod_id': 3,
            'vod_name': '纯加密串空壳片',
            'vod_play_from': 'NSYS',
            'vod_play_url': '1\$NSYS-H7B3rzX6==|fcfeac',
          },
        ]),
      }, {});
      final client = MaccmsClient(dio: dio);
      final res = await client.getList(
        const Source(id: 'mixed', name: '混合源', api: 'https://mixed.example/api'),
      );
      expect(res.items.map((e) => e.title).toList(), ['正常可播片']);
    });
  });
}
