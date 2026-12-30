import 'package:flutter_test/flutter_test.dart';
import 'package:tvbox/data/maccms_client.dart';
import 'package:tvbox/models/models.dart';
import 'package:tvbox/services/source_aggregator.dart';

void main() {
  group('parsePlaySources', () {
    test('多线路 + 多集', () {
      final sources = parsePlaySources(
        playUrl:
            '第01集\$https://a.com/1.m3u8#第02集\$https://a.com/2.m3u8\$\$\$HD\$https://b.com/1.mp4',
        playFrom: 'ffm3u8\$\$\$zuidam3u8',
        playNote: 'note1\$\$\$note2',
      );
      expect(sources.length, 2);
      expect(sources[0].name, 'ffm3u8');
      expect(sources[0].episodes.length, 2);
      expect(sources[0].episodes[0].name, '第01集');
      expect(sources[0].episodes[0].url, 'https://a.com/1.m3u8');
      expect(sources[0].episodes[0].isDirect, isTrue);
      expect(sources[1].name, 'zuidam3u8');
      expect(sources[1].episodes.single.name, 'HD');
      expect(sources[1].episodes.single.isDirect, isTrue);
    });

    test('空地址返回空', () {
      expect(
        parsePlaySources(playUrl: '', playFrom: '', playNote: ''),
        isEmpty,
      );
    });

    test('无分隔符时使用整段作为 URL', () {
      final sources = parsePlaySources(
        playUrl: 'https://a.com/only.m3u8',
        playFrom: 'line1',
        playNote: '',
      );
      expect(sources.single.episodes.single.url, 'https://a.com/only.m3u8');
    });

    test('非直链识别', () {
      const ep = Episode(name: '1', url: 'https://a.com/share/abc123');
      expect(ep.isDirect, isFalse);
    });
  });

  group('normalizeTitle', () {
    test('去空白/大小写/季后缀/清晰度标记', () {
      expect(normalizeTitle('  权力的游戏  '), normalizeTitle('权力的游戏'));
      expect(normalizeTitle('权力的游戏 第一季'), normalizeTitle('权力的游戏'));
      expect(normalizeTitle('权力的游戏（国语）'), normalizeTitle('权力的游戏'));
      expect(
        normalizeTitle('Game Of Thrones'),
        normalizeTitle('game of thrones'),
      );
      expect(normalizeTitle('庆余年2'), normalizeTitle('庆余年2'));
    });
  });

  group('SourceAggregator.completeness', () {
    final agg = SourceAggregator(client: MaccmsClient());
    test('字段更全者得分更高', () {
      const sparse = VideoItem(
        id: 1,
        title: 'x',
        typeId: 0,
        typeName: '',
        poster: '',
        remarks: '',
        year: '',
        area: '',
        rating: '',
        sourceId: '',
      );
      const full = VideoItem(
        id: 1,
        title: 'x',
        typeId: 1,
        typeName: '电影',
        poster: 'https://a/p.jpg',
        remarks: 'HD',
        year: '2024',
        area: '大陆',
        rating: '8.0',
        sourceId: '',
      );
      expect(agg.completeness(full), greaterThan(agg.completeness(sparse)));
    });
  });

  group('Source model', () {
    test('toJson/fromJson 往返', () {
      const s = Source(
        id: 'ffzy',
        name: '非凡资源',
        api: 'https://api.ffzyapi.com/api.php/provide/vod',
        priority: 1,
        remark: 'ok',
      );
      final back = Source.fromJson(s.toJson());
      expect(back.id, s.id);
      expect(back.api, s.api);
      expect(back.enabled, isTrue);
      expect(back.remark, 'ok');
      expect(back, s);
    });

    test('copyWith 切换启用', () {
      const s = Source(id: 'a', name: 'A', api: 'https://a');
      expect(s.copyWith(enabled: false).enabled, isFalse);
      expect(s.enabled, isTrue);
    });
  });

  group('VideoItem.fromListJson', () {
    test('映射 maccms 字段', () {
      final v = VideoItem.fromListJson({
        'vod_id': 42,
        'vod_name': '测试影片',
        'type_id': 1,
        'type_name': '电影',
        'vod_pic': 'https://img/p.jpg',
        'vod_remarks': 'HD',
        'vod_year': '2024',
        'vod_area': '大陆',
        'vod_score': '7.5',
      }, sourceId: 'ffzy');
      expect(v.id, 42);
      expect(v.title, '测试影片');
      expect(v.poster, 'https://img/p.jpg');
      expect(v.rating, '7.5');
      expect(v.sourceId, 'ffzy');
    });
  });

  group('VideoDetail.fromDetailJson', () {
    test('保留原始播放字段', () {
      final d = VideoDetail.fromDetailJson({
        'vod_id': 1,
        'vod_name': 'A',
        'vod_play_from': 'ffm3u8',
        'vod_play_url': '第1集\$https://a/1.m3u8',
        'vod_play_note': '',
      }, sourceId: 'ffzy');
      expect(d.playFrom, 'ffm3u8');
      expect(d.playUrl, '第1集\$https://a/1.m3u8');
      expect(d.playSources, isEmpty);
      final withSrc = d.copyWith(
        playSources: parsePlaySources(
          playUrl: d.playUrl,
          playFrom: d.playFrom,
          playNote: d.playNote,
        ),
      );
      expect(
        withSrc.playSources.single.episodes.single.url,
        'https://a/1.m3u8',
      );
    });
  });
}
