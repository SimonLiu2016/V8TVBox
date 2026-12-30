import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvbox/data/maccms_client.dart';
import 'package:tvbox/models/models.dart';
import 'package:tvbox/services/config_service.dart';
import 'package:tvbox/services/player_window_service.dart';
import 'package:tvbox/services/source_aggregator.dart';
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
      );
      final decoded = PlayerLaunchPayload.decode(payload.encode());
      expect(decoded.detail.id, 99);
      expect(decoded.detail.title, '星际穿越');
      expect(decoded.sourceIndex, 0);
      expect(decoded.episodeIndex, 1);
      expect(decoded.currentEpisode.name, '4K');
      expect(decoded.currentEpisode.url, 'https://play.example/2.m3u8');
    });
  });
}
