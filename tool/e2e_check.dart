// ignore_for_file: avoid_print
//
// 端到端数据层自检：真实源 → 分类 → 列表 → 搜索 → 详情 → 播放地址解析。
// 运行：flutter pub run tool/e2e_check.dart（或 dart run tool/e2e_check.dart）
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:tvbox/config/default_sources.dart';
import 'package:tvbox/data/maccms_client.dart';
import 'package:tvbox/models/models.dart';
import 'package:tvbox/services/source_aggregator.dart';

Future<void> main() async {
  final client = MaccmsClient();
  final enabled = DefaultSources.all.where((s) => s.enabled).toList();
  print('启用源数量: ${enabled.length}');

  // 1. 分类
  final ffzy = enabled.first;
  final cats = await client.getCategories(ffzy);
  print(
    '分类: ${cats.length} 个; 顶层: ${cats.where((c) => c.isTop).map((c) => '${c.id}=${c.name}').join(', ')}',
  );

  // 2. 聚合首页（所有源第 1 页，短超时）
  final agg = SourceAggregator(client: client, concurrency: 8);
  final sw = Stopwatch()..start();
  final home = await agg.aggregateList(sources: enabled.take(6).toList());
  sw.stop();
  print(
    '聚合首页: ${home.items.length} 条, 成功 ${home.succeededSources}, 失败 ${home.failedSources}, 耗时 ${sw.elapsedMilliseconds}ms, partial=${home.partial}',
  );
  print('示例: ${home.items.take(3).map((v) => v.title).join(' | ')}');
  if (home.items.isEmpty) {
    print('首页聚合为空，终止');
    exit(1);
  }

  // 3. 搜索
  final kw = '流浪地球';
  final search = await agg.aggregateSearch(
    sources: enabled.take(4).toList(),
    keyword: kw,
  );
  print(
    '搜索 "$kw": ${search.items.length} 条, 成功 ${search.succeededSources}, 失败 ${search.failedSources}',
  );
  print(
    '搜索示例: ${search.items.take(3).map((v) => '${v.title}(${v.year})').join(' | ')}',
  );

  // 4. 详情 + 线路解析
  // 优先挑选直链源（zuid / wujin / zy360），用于验证真实 m3u8 可拉取。
  const directPreferred = ['zuid', 'wujin', 'zy360', 'ffzy'];
  VideoItem pick = home.items.first;
  for (final id in directPreferred) {
    final hit = search.items.where((v) => v.sourceId == id);
    if (hit.isNotEmpty) {
      pick = hit.first;
      break;
    }
    final hit2 = home.items.where((v) => v.sourceId == id);
    if (hit2.isNotEmpty) {
      pick = hit2.first;
      break;
    }
  }
  final source = enabled.firstWhere(
    (s) => s.id == pick.sourceId,
    orElse: () => ffzy,
  );
  final detail = await client.getDetail(source, pick.id);
  final lines = parsePlaySources(
    playUrl: detail.playUrl,
    playFrom: detail.playFrom,
    playNote: detail.playNote,
  );
  print(
    '详情: ${detail.title} | 线路 ${lines.length} 条: ${lines.map((l) => '${l.name}(${l.episodes.length}集)').join(', ')}',
  );
  if (lines.isEmpty) {
    print('详情无播放线路');
    exit(1);
  }
  final ep = lines
      .expand((l) => l.episodes)
      .firstWhere((e) => e.isDirect, orElse: () => lines.first.episodes.first);
  print('首集: ${ep.name} -> ${ep.url} 直链=${ep.isDirect} (来源源=${pick.sourceId})');

  // 5. 探测 m3u8 是否可下载
  if (ep.isDirect) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        responseType: ResponseType.bytes,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/126.0 Safari/537.36',
        },
      ),
    );
    try {
      final r = await dio.get<List<int>>(ep.url);
      final body = String.fromCharCodes((r.data ?? const []).take(200));
      print(
        'm3u8 探测: HTTP ${r.statusCode}, bytes=${r.data?.length}, content-type=${r.headers.value('content-type')}',
      );
      print('开头: ${body.replaceAll('\n', ' / ')}');
      print('是 HLS 播放列表: ${body.contains('#EXTM3U')}');
    } catch (e) {
      print('m3u8 探测失败: $e');
    }
  }
  print('E2E OK');
}
