import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';
import 'adult_classifier.dart';
import 'source_aggregator.dart';

/// 追剧条目（含更新检测状态）。
class FollowingEntry {
  final String normalizedTitle;
  final VideoItem item;
  final String lastRemarks;
  final String latestRemarks;
  final bool hasUpdate;
  final int updatedAt;

  const FollowingEntry({
    required this.normalizedTitle,
    required this.item,
    required this.lastRemarks,
    required this.latestRemarks,
    required this.hasUpdate,
    required this.updatedAt,
  });
}

/// 离线下载任务记录。
class DownloadTaskRecord {
  final String id;
  final int vodId;
  final String sourceId;
  final String normalizedTitle;
  final String title;
  final String poster;
  final String sourceName;
  final String epName;
  final String epUrl;
  final String localPath;
  final String status; // queued | downloading | completed | failed | canceled
  final double progress;
  final int totalSegments;
  final int doneSegments;
  final int bytesDownloaded;
  final String? error;
  final int createdAt;

  const DownloadTaskRecord({
    required this.id,
    required this.vodId,
    required this.sourceId,
    required this.normalizedTitle,
    required this.title,
    required this.poster,
    required this.sourceName,
    required this.epName,
    required this.epUrl,
    required this.localPath,
    required this.status,
    required this.progress,
    required this.totalSegments,
    required this.doneSegments,
    required this.bytesDownloaded,
    this.error,
    required this.createdAt,
  });

  bool get isCompleted => status == 'completed';
  bool get isActive => status == 'queued' || status == 'downloading';

  DownloadTaskRecord copyWith({
    String? localPath,
    String? status,
    double? progress,
    int? totalSegments,
    int? doneSegments,
    int? bytesDownloaded,
    String? error,
  }) => DownloadTaskRecord(
    id: id,
    vodId: vodId,
    sourceId: sourceId,
    normalizedTitle: normalizedTitle,
    title: title,
    poster: poster,
    sourceName: sourceName,
    epName: epName,
    epUrl: epUrl,
    localPath: localPath ?? this.localPath,
    status: status ?? this.status,
    progress: progress ?? this.progress,
    totalSegments: totalSegments ?? this.totalSegments,
    doneSegments: doneSegments ?? this.doneSegments,
    bytesDownloaded: bytesDownloaded ?? this.bytesDownloaded,
    error: error,
    createdAt: createdAt,
  );

  Map<String, dynamic> toRow() => {
    'id': id,
    'vod_id': vodId,
    'source_id': sourceId,
    'normalized_title': normalizedTitle,
    'title': title,
    'poster': poster,
    'source_name': sourceName,
    'ep_name': epName,
    'ep_url': epUrl,
    'local_path': localPath,
    'status': status,
    'progress': progress,
    'total_segments': totalSegments,
    'done_segments': doneSegments,
    'bytes_downloaded': bytesDownloaded,
    'error': error,
    'created_at': createdAt,
  };

  factory DownloadTaskRecord.fromRow(Map<String, Object?> r) =>
      DownloadTaskRecord(
        id: r['id'] as String,
        vodId: (r['vod_id'] as num).toInt(),
        sourceId: (r['source_id'] as String?) ?? '',
        normalizedTitle: (r['normalized_title'] as String?) ?? '',
        title: (r['title'] as String?) ?? '',
        poster: (r['poster'] as String?) ?? '',
        sourceName: (r['source_name'] as String?) ?? '',
        epName: (r['ep_name'] as String?) ?? '',
        epUrl: (r['ep_url'] as String?) ?? '',
        localPath: (r['local_path'] as String?) ?? '',
        status: (r['status'] as String?) ?? 'queued',
        progress: ((r['progress'] as num?) ?? 0).toDouble(),
        totalSegments: ((r['total_segments'] as num?) ?? 0).toInt(),
        doneSegments: ((r['done_segments'] as num?) ?? 0).toInt(),
        bytesDownloaded: ((r['bytes_downloaded'] as num?) ?? 0).toInt(),
        error: r['error'] as String?,
        createdAt: ((r['created_at'] as num?) ?? 0).toInt(),
      );
}

/// 单个视频源的同步断点与健康状态。
class SourceSyncState {
  final String sourceId;
  final int lastPage;
  final int totalPages;
  final int lastSyncAt;
  final int avgLatencyMs;
  final int failCount;

  const SourceSyncState({
    required this.sourceId,
    this.lastPage = 0,
    this.totalPages = 0,
    this.lastSyncAt = 0,
    this.avgLatencyMs = 0,
    this.failCount = 0,
  });

  factory SourceSyncState.fromRow(Map<String, Object?> r) => SourceSyncState(
    sourceId: r['source_id'] as String,
    lastPage: ((r['last_page'] as num?) ?? 0).toInt(),
    totalPages: ((r['total_pages'] as num?) ?? 0).toInt(),
    lastSyncAt: ((r['last_sync_at'] as num?) ?? 0).toInt(),
    avgLatencyMs: ((r['avg_latency_ms'] as num?) ?? 0).toInt(),
    failCount: ((r['fail_count'] as num?) ?? 0).toInt(),
  );
}

/// V8TV 统一本地 SQLite 数据库：
/// - `videos`：各源统一文本元数据索引（不存大图与视频）
/// - `source_sync_state`：采集断点、耗时与健康度
/// - `favorites`：收藏（我的片单）
/// - `following`：追剧列表与更新检测
/// - `hidden_items`：隐藏剧列表（按 normalized_title 跨源过滤）
/// - `downloads`：离线下载记录与本地文件路径
class CatalogDb {
  Database? _db;

  bool get isOpen => _db != null && _db!.isOpen;

  Future<void> init({String? customPath}) async {
    if (isOpen) return;
    final String dbPath;
    if (customPath != null) {
      dbPath = customPath;
    } else {
      final dir = await getApplicationSupportDirectory();
      final v8Dir = Directory(p.join(dir.path, 'V8TV'));
      if (!v8Dir.existsSync()) {
        v8Dir.createSync(recursive: true);
      }
      dbPath = p.join(v8Dir.path, 'v8tv_catalog.db');
    }

    _db = await openDatabase(
      dbPath,
      version: 3,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          for (final col in ['actor', 'director', 'lang']) {
            try {
              await db.execute(
                "ALTER TABLE videos ADD COLUMN $col TEXT NOT NULL DEFAULT ''",
              );
            } catch (_) {}
          }
        }
        if (oldVersion < 3) {
          for (final stmt in [
            'ALTER TABLE videos ADD COLUMN is_adult INTEGER NOT NULL DEFAULT 0',
            "ALTER TABLE videos ADD COLUMN ai_tags TEXT NOT NULL DEFAULT ''",
            'ALTER TABLE videos ADD COLUMN ai_tagged INTEGER NOT NULL DEFAULT 0',
          ]) {
            try {
              await db.execute(stmt);
            } catch (_) {}
          }
          try {
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_videos_adult ON videos(is_adult)',
            );
          } catch (_) {}
          await _backfillAdultFlags(db);
        }
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE videos (
            source_id TEXT NOT NULL,
            vod_id INTEGER NOT NULL,
            normalized_title TEXT NOT NULL,
            title TEXT NOT NULL,
            type_id INTEGER NOT NULL DEFAULT 0,
            type_name TEXT NOT NULL DEFAULT '',
            category_group TEXT NOT NULL DEFAULT 'other',
            poster TEXT NOT NULL DEFAULT '',
            slide_poster TEXT NOT NULL DEFAULT '',
            remarks TEXT NOT NULL DEFAULT '',
            year TEXT NOT NULL DEFAULT '',
            area TEXT NOT NULL DEFAULT '',
            rating TEXT NOT NULL DEFAULT '',
            vod_time TEXT NOT NULL DEFAULT '',
            actor TEXT NOT NULL DEFAULT '',
            director TEXT NOT NULL DEFAULT '',
            lang TEXT NOT NULL DEFAULT '',
            is_adult INTEGER NOT NULL DEFAULT 0,
            ai_tags TEXT NOT NULL DEFAULT '',
            ai_tagged INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (source_id, vod_id)
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_videos_norm_title ON videos(normalized_title)',
        );
        await db.execute(
          'CREATE INDEX idx_videos_cat_time ON videos(category_group, updated_at DESC)',
        );
        await db.execute('CREATE INDEX idx_videos_title ON videos(title)');
        await db.execute('CREATE INDEX idx_videos_adult ON videos(is_adult)');

        await db.execute('''
          CREATE TABLE source_sync_state (
            source_id TEXT PRIMARY KEY,
            last_page INTEGER NOT NULL DEFAULT 0,
            total_pages INTEGER NOT NULL DEFAULT 0,
            last_sync_at INTEGER NOT NULL DEFAULT 0,
            avg_latency_ms INTEGER NOT NULL DEFAULT 0,
            fail_count INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE favorites (
            normalized_title TEXT PRIMARY KEY,
            item_json TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE following (
            normalized_title TEXT PRIMARY KEY,
            item_json TEXT NOT NULL,
            last_remarks TEXT NOT NULL DEFAULT '',
            latest_remarks TEXT NOT NULL DEFAULT '',
            has_update INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE hidden_items (
            normalized_title TEXT PRIMARY KEY,
            item_json TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE downloads (
            id TEXT PRIMARY KEY,
            vod_id INTEGER NOT NULL,
            source_id TEXT NOT NULL,
            normalized_title TEXT NOT NULL,
            title TEXT NOT NULL,
            poster TEXT NOT NULL DEFAULT '',
            source_name TEXT NOT NULL DEFAULT '',
            ep_name TEXT NOT NULL DEFAULT '',
            ep_url TEXT NOT NULL,
            local_path TEXT NOT NULL DEFAULT '',
            status TEXT NOT NULL DEFAULT 'queued',
            progress REAL NOT NULL DEFAULT 0,
            total_segments INTEGER NOT NULL DEFAULT 0,
            done_segments INTEGER NOT NULL DEFAULT 0,
            bytes_downloaded INTEGER NOT NULL DEFAULT 0,
            error TEXT,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_downloads_vod ON downloads(vod_id, ep_name)',
        );
      },
    );
  }

  Database get _requireDb {
    final db = _db;
    if (db == null) {
      throw StateError('CatalogDb not initialized');
    }
    return db;
  }

  Future<void> _backfillAdultFlags(Database db) async {
    final rows = await db.query(
      'videos',
      columns: ['source_id', 'vod_id', 'title', 'type_name', 'remarks', 'ai_tags'],
    );
    final batch = db.batch();
    var count = 0;
    for (final r in rows) {
      final adult = AdultContentClassifier.isAdult(
        title: (r['title'] as String?) ?? '',
        typeName: (r['type_name'] as String?) ?? '',
        remarks: (r['remarks'] as String?) ?? '',
        aiTags: (r['ai_tags'] as String?) ?? '',
      );
      if (adult) {
        batch.update(
          'videos',
          {'is_adult': 1},
          where: 'source_id = ? AND vod_id = ?',
          whereArgs: [r['source_id'], r['vod_id']],
        );
        count++;
      }
    }
    if (count > 0) {
      await batch.commit(noResult: true);
    }
  }

  // ---------- 影片索引 ----------

  Future<void> upsertVideos(List<VideoItem> items) async {
    if (!isOpen || items.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = _requireDb.batch();
    for (final v in items) {
      final norm = normalizeTitle(v.title);
      if (norm.isEmpty) continue;
      final adult = v.isAdult ||
          AdultContentClassifier.isAdult(
            title: v.title,
            typeName: v.typeName,
            remarks: v.remarks,
            aiTags: v.aiTags.join(','),
          );
      batch.rawInsert(
        '''
        INSERT INTO videos (
          source_id, vod_id, normalized_title, title, type_id, type_name,
          category_group, poster, slide_poster, remarks, year, area, rating,
          vod_time, actor, director, lang, is_adult, ai_tags, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(source_id, vod_id) DO UPDATE SET
          normalized_title = excluded.normalized_title,
          title = excluded.title,
          type_id = excluded.type_id,
          type_name = excluded.type_name,
          category_group = excluded.category_group,
          poster = CASE WHEN excluded.poster != '' THEN excluded.poster ELSE videos.poster END,
          slide_poster = CASE WHEN excluded.slide_poster != '' THEN excluded.slide_poster ELSE videos.slide_poster END,
          remarks = excluded.remarks,
          year = CASE WHEN excluded.year != '' THEN excluded.year ELSE videos.year END,
          area = CASE WHEN excluded.area != '' THEN excluded.area ELSE videos.area END,
          rating = CASE WHEN excluded.rating != '' THEN excluded.rating ELSE videos.rating END,
          vod_time = excluded.vod_time,
          actor = CASE WHEN excluded.actor != '' THEN excluded.actor ELSE videos.actor END,
          director = CASE WHEN excluded.director != '' THEN excluded.director ELSE videos.director END,
          lang = CASE WHEN excluded.lang != '' THEN excluded.lang ELSE videos.lang END,
          is_adult = CASE WHEN videos.ai_tagged = 2 THEN videos.is_adult ELSE MAX(videos.is_adult, excluded.is_adult) END,
          updated_at = excluded.updated_at
        ''',
        [
          v.sourceId,
          v.id,
          norm,
          v.title,
          v.typeId,
          v.typeName,
          v.categoryGroup,
          v.poster,
          v.slidePoster,
          v.remarks,
          v.year,
          v.area,
          v.rating,
          v.vodTime,
          v.actor,
          v.director,
          v.lang,
          adult ? 1 : 0,
          v.aiTags.join(','),
          now,
        ],
      );
    }
    await batch.commit(noResult: true);
  }

  /// 查询去重后的最新影片（自动过滤隐藏剧；当 [excludeAdult] 为 true 时强制过滤成人内容）。
  Future<List<VideoItem>> queryVideos({
    String? categoryGroup,
    String? typeNameKeyword,
    bool excludeAdult = true,
    int limit = 60,
    int offset = 0,
  }) async {
    if (!isOpen) return const [];
    final whereParts = <String>[
      'normalized_title NOT IN (SELECT normalized_title FROM hidden_items)',
    ];
    final args = <Object?>[];

    if (excludeAdult) {
      whereParts.add('is_adult = 0');
    }
    if (categoryGroup != null && categoryGroup.isNotEmpty) {
      whereParts.add('category_group = ?');
      args.add(categoryGroup);
    }
    if (typeNameKeyword != null && typeNameKeyword.isNotEmpty) {
      whereParts.add('type_name LIKE ?');
      args.add('%$typeNameKeyword%');
    }

    // 优先选带海报且最新更新的条目，并用 GROUP_CONCAT 聚合该片全部候选海报 URL 供自动 Fallback
    final rows = await _requireDb.rawQuery(
      '''
      SELECT *, GROUP_CONCAT(poster, '||') AS all_posters
      FROM videos
      WHERE ${whereParts.join(' AND ')}
      GROUP BY normalized_title
      ORDER BY (CASE WHEN poster != '' THEN 1 ELSE 0 END) DESC,
               vod_time DESC,
               updated_at DESC
      LIMIT ? OFFSET ?
      ''',
      [...args, limit, offset],
    );
    return rows.map(_rowToVideoItem).toList();
  }

  /// 构造本地搜索与筛选的公共 WHERE 条件，供分页查询与精确计数共享。
  ({String whereSql, List<Object?> args}) _buildSearchWhere(
    String q, {
    required SearchFilter filter,
    required bool excludeAdult,
  }) {
    final whereParts = <String>[
      'normalized_title NOT IN (SELECT normalized_title FROM hidden_items)',
    ];
    final args = <Object?>[];

    if (excludeAdult) {
      whereParts.add('is_adult = 0');
    }

    if (q.isNotEmpty) {
      final pattern = '%$q%';
      final normPattern = '%${normalizeTitle(q)}%';
      whereParts.add(
        '(title LIKE ? OR normalized_title LIKE ? OR type_name LIKE ? '
        'OR area LIKE ? OR actor LIKE ? OR director LIKE ? OR lang LIKE ? OR ai_tags LIKE ?)',
      );
      args.addAll([
        pattern,
        normPattern,
        pattern,
        pattern,
        pattern,
        pattern,
        pattern,
        pattern,
      ]);
    }

    if (filter.categoryGroup.isNotEmpty) {
      if (filter.categoryGroup == 'short') {
        whereParts.add("(type_name LIKE '%短剧%' OR type_name LIKE '%漫剧%')");
      } else {
        whereParts.add('category_group = ?');
        args.add(filter.categoryGroup);
      }
    }

    if (filter.genre.isNotEmpty) {
      final kws = SearchFilter.genreKeywords(filter.genre);
      if (kws.isNotEmpty) {
        final clauses = kws
            .map((_) => '(type_name LIKE ? OR ai_tags LIKE ?)')
            .join(' OR ');
        whereParts.add('($clauses)');
        for (final k in kws) {
          args.addAll(['%$k%', '%$k%']);
        }
      }
    }

    if (filter.aiTag.isNotEmpty) {
      whereParts.add('ai_tags LIKE ?');
      args.add('%${filter.aiTag.trim()}%');
    }

    if (filter.area.isNotEmpty) {
      switch (filter.area) {
        case '中国大陆':
          whereParts.add(
            "(area LIKE '%大陆%' OR area LIKE '%内地%' OR area = '中国' OR area = '国产')",
          );
          break;
        case '中国香港':
          whereParts.add("area LIKE '%香港%'");
          break;
        case '中国台湾':
          whereParts.add("area LIKE '%台湾%'");
          break;
        case '其他':
          whereParts.add(
            "area != '' AND area NOT LIKE '%大陆%' AND area NOT LIKE '%内地%' "
            "AND area != '中国' AND area NOT LIKE '%香港%' AND area NOT LIKE '%台湾%' "
            "AND area NOT LIKE '%美国%' AND area NOT LIKE '%日本%' AND area NOT LIKE '%韩国%' "
            "AND area NOT LIKE '%英国%' AND area NOT LIKE '%泰国%' AND area NOT LIKE '%法国%'",
          );
          break;
        default:
          whereParts.add('area LIKE ?');
          args.add('%${filter.area}%');
      }
    }

    if (filter.year.isNotEmpty) {
      switch (filter.year) {
        case '2020s':
          whereParts.add(
            "CAST(year AS INTEGER) >= 2020 AND CAST(year AS INTEGER) <= 2029",
          );
          break;
        case '2010s':
          whereParts.add(
            "CAST(year AS INTEGER) >= 2010 AND CAST(year AS INTEGER) <= 2019",
          );
          break;
        case 'earlier':
          whereParts.add(
            "CAST(year AS INTEGER) > 0 AND CAST(year AS INTEGER) < 2010",
          );
          break;
        default:
          whereParts.add('year = ?');
          args.add(filter.year);
      }
    }

    if (filter.status.isNotEmpty) {
      switch (filter.status) {
        case 'completed':
          whereParts.add(
            "(remarks LIKE '%全集%' OR remarks LIKE '%完结%' OR remarks LIKE '%正片%')",
          );
          break;
        case 'ongoing':
          whereParts.add(
            "(remarks LIKE '%更新%' AND remarks NOT LIKE '%全集%' AND remarks NOT LIKE '%完结%')",
          );
          break;
        case 'hd':
          whereParts.add(
            "(LOWER(remarks) LIKE '%hd%' OR remarks LIKE '%高清%' OR LOWER(remarks) LIKE '%4k%' OR remarks LIKE '%蓝光%' OR remarks LIKE '%1080%')",
          );
          break;
        case 'cn':
          whereParts.add(
            "(remarks LIKE '%中字%' OR remarks LIKE '%国语%' OR remarks LIKE '%中文%')",
          );
          break;
      }
    }

    if (filter.minRating > 0) {
      whereParts.add('CAST(rating AS REAL) >= ?');
      args.add(filter.minRating);
    }

    return (whereSql: whereParts.join(' AND '), args: args);
  }

  /// 统计本地检索与筛选命中的真实去重总条数（无 200 条上限）。
  Future<int> countSearchLocal(
    String keyword, {
    SearchFilter filter = const SearchFilter(),
    bool excludeAdult = true,
  }) async {
    if (!isOpen) return 0;
    final q = keyword.trim();
    if (q.isEmpty && !filter.hasAny) return 0;
    final built = _buildSearchWhere(
      q,
      filter: filter,
      excludeAdult: excludeAdult,
    );
    final rows = await _requireDb.rawQuery(
      '''
      SELECT COUNT(DISTINCT normalized_title) AS c
      FROM videos
      WHERE ${built.whereSql}
      ''',
      built.args,
    );
    return ((rows.first['c'] as num?) ?? 0).toInt();
  }

  /// 本地毫秒级搜索与多维度筛选（支持 `limit` + `offset` 分页，自动排除隐藏剧；[excludeAdult] 开启时强制过滤成人内容）。
  Future<List<VideoItem>> searchLocal(
    String keyword, {
    SearchFilter filter = const SearchFilter(),
    bool excludeAdult = true,
    int limit = 60,
    int offset = 0,
  }) async {
    if (!isOpen) return const [];
    final q = keyword.trim();
    if (q.isEmpty && !filter.hasAny) return const [];

    final built = _buildSearchWhere(
      q,
      filter: filter,
      excludeAdult: excludeAdult,
    );
    final args = List<Object?>.from(built.args);

    final String orderClause;
    if (filter.sortBy == 'rating') {
      orderClause =
          'ORDER BY CAST(rating AS REAL) DESC, (CASE WHEN poster != \'\' THEN 1 ELSE 0 END) DESC, vod_time DESC';
    } else if (filter.sortBy == 'year') {
      orderClause =
          'ORDER BY CAST(year AS INTEGER) DESC, (CASE WHEN poster != \'\' THEN 1 ELSE 0 END) DESC, vod_time DESC';
    } else if (q.isNotEmpty) {
      orderClause = '''
          ORDER BY (CASE WHEN title = ? THEN 0 WHEN title LIKE ? THEN 1 ELSE 2 END),
                   (CASE WHEN poster != '' THEN 1 ELSE 0 END) DESC,
                   vod_time DESC
          ''';
      args.addAll([q, '$q%']);
    } else {
      orderClause = '''
          ORDER BY (CASE WHEN poster != '' THEN 1 ELSE 0 END) DESC,
                   vod_time DESC,
                   updated_at DESC
          ''';
    }

    final rows = await _requireDb.rawQuery(
      '''
      SELECT *, GROUP_CONCAT(poster, '||') AS all_posters
      FROM videos
      WHERE ${built.whereSql}
      GROUP BY normalized_title
      $orderClause
      LIMIT ? OFFSET ?
      ''',
      [...args, limit, offset],
    );
    return rows.map(_rowToVideoItem).toList();
  }

  /// 获取某大类下本地已有的细分 `type_name` 列表（用于子分类芯片）。
  Future<List<String>> distinctSubTypes(
    String categoryGroup, {
    bool excludeAdult = true,
  }) async {
    if (!isOpen) return const [];
    final adultClause = excludeAdult ? 'AND is_adult = 0' : '';
    final rows = await _requireDb.rawQuery(
      '''
      SELECT type_name, COUNT(DISTINCT normalized_title) AS cnt
      FROM videos
      WHERE category_group = ? AND type_name != '' $adultClause
      GROUP BY type_name
      ORDER BY cnt DESC
      LIMIT 16
      ''',
      [categoryGroup],
    );
    return rows.map((r) => r['type_name'] as String).toList();
  }

  /// 聚合每个视频源已入库的影片数与高清（4K/蓝光/1080P/HD）影片数，用于视频源自动评分。
  Future<Map<String, ({int videoCount, int hdCount})>>
  getPerSourceVideoStats() async {
    if (!isOpen) return const {};
    final rows = await _requireDb.rawQuery('''
      SELECT source_id,
             COUNT(*) AS cnt,
             SUM(CASE
               WHEN LOWER(remarks) LIKE '%4k%'
                 OR remarks LIKE '%蓝光%'
                 OR remarks LIKE '%1080%'
                 OR LOWER(remarks) LIKE '%hd%'
                 OR remarks LIKE '%高清%'
               THEN 1 ELSE 0 END) AS hd_cnt
      FROM videos
      GROUP BY source_id
    ''');
    return {
      for (final r in rows)
        (r['source_id'] as String): (
          videoCount: ((r['cnt'] as num?) ?? 0).toInt(),
          hdCount: ((r['hd_cnt'] as num?) ?? 0).toInt(),
        ),
    };
  }

  /// 查询同一影片（按标准化片名）在本地索引中所有来源源的 `(sourceId, vodId)` 引用，
  /// 用于详情页跨源并发聚合可播线路。
  Future<List<({String sourceId, int vodId})>> findSourceRefsByTitle(
    String title,
  ) async {
    if (!isOpen) return const [];
    final norm = normalizeTitle(title);
    if (norm.isEmpty) return const [];
    final rows = await _requireDb.rawQuery(
      '''
      SELECT source_id, vod_id
      FROM videos
      WHERE normalized_title = ?
      ORDER BY updated_at DESC
      ''',
      [norm],
    );
    final seen = <String>{};
    final out = <({String sourceId, int vodId})>[];
    for (final r in rows) {
      final sid = (r['source_id'] as String?) ?? '';
      final vid = ((r['vod_id'] as num?) ?? 0).toInt();
      if (sid.isNotEmpty && vid > 0 && seen.add(sid)) {
        out.add((sourceId: sid, vodId: vid));
      }
    }
    return out;
  }

  /// 统计本地索引中高频 AI 语义标签（按去重片名聚合，自动遵循儿童保护开关）。
  Future<List<({String tag, int count})>> topAiTags({
    bool excludeAdult = true,
    int limit = 28,
  }) async {
    if (!isOpen) return const [];
    final adultClause = excludeAdult ? 'AND is_adult = 0' : '';
    final rows = await _requireDb.rawQuery('''
      SELECT normalized_title, MAX(ai_tags) AS tags
      FROM videos
      WHERE ai_tags != '' $adultClause
      GROUP BY normalized_title
    ''');
    return aggregateAiTagCounts(
      rows.map((r) => (r['tags'] as String?) ?? ''),
      limit: limit,
    );
  }

  // ---------- AI 批量打标签查询与回写 ----------

  /// 拉取一批尚未经 AI 标注的去重影片。
  Future<List<Map<String, Object?>>> queryUntaggedVideos({
    int limit = 25,
  }) async {
    if (!isOpen) return const [];
    return _requireDb.rawQuery(
      '''
      SELECT normalized_title, title, type_name, area, year, remarks, actor
      FROM videos
      WHERE ai_tagged = 0 AND is_adult = 0
      GROUP BY normalized_title
      ORDER BY updated_at DESC
      LIMIT ?
      ''',
      [limit],
    );
  }

  /// 用最新本地规则回扫未标注影片（以及已标记限制级但标签为空的存量影片），
  /// 自动写入本地语义标签并标记为已处理，避免将露骨标题发送给外部大模型触发内容审核 400。
  Future<int> prefilterAdultUntagged() async {
    if (!isOpen) return 0;
    final rows = await _requireDb.rawQuery(
      '''
      SELECT normalized_title, title, type_name, area, remarks, ai_tags, is_adult
      FROM videos
      WHERE ai_tagged != 2 AND (ai_tagged = 0 OR (is_adult = 1 AND (ai_tags IS NULL OR ai_tags = '')))
      ''',
    );
    final adultTagMap = <String, String>{};
    for (final r in rows) {
      final alreadyAdult = ((r['is_adult'] as num?) ?? 0).toInt() == 1;
      final title = (r['title'] as String?) ?? '';
      final typeName = (r['type_name'] as String?) ?? '';
      final area = (r['area'] as String?) ?? '';
      final remarks = (r['remarks'] as String?) ?? '';
      final aiTags = (r['ai_tags'] as String?) ?? '';
      final matched = alreadyAdult ||
          AdultContentClassifier.isAdult(
            title: title,
            typeName: typeName,
            remarks: remarks,
            aiTags: aiTags,
          );
      if (matched) {
        final key = (r['normalized_title'] as String?) ?? '';
        if (key.isNotEmpty && !adultTagMap.containsKey(key)) {
          adultTagMap[key] = AdultContentClassifier.generateLocalAdultTags(
            title: title,
            typeName: typeName,
            area: area,
          ).join(',');
        }
      }
    }
    if (adultTagMap.isEmpty) return 0;
    final batch = _requireDb.batch();
    for (final entry in adultTagMap.entries) {
      batch.rawUpdate(
        '''
        UPDATE videos
        SET is_adult = 1,
            ai_tagged = 1,
            ai_tags = CASE WHEN ai_tags IS NULL OR ai_tags = '' THEN ? ELSE ai_tags END
        WHERE normalized_title = ? AND ai_tagged != 2
        ''',
        [entry.value, entry.key],
      );
    }
    await batch.commit(noResult: true);
    return adultTagMap.length;
  }

  /// 批量写入 AI 标注结果（按 normalized_title 更新所有源的同片记录）。
  Future<void> applyAiTagResults(
    List<({String key, bool isAdult, List<String> tags})> results,
  ) async {
    if (!isOpen || results.isEmpty) return;
    final batch = _requireDb.batch();
    for (final r in results) {
      final tagsStr = r.tags.where((e) => e.trim().isNotEmpty).join(',');
      batch.rawUpdate(
        '''
        UPDATE videos
        SET ai_tags = ?,
            ai_tagged = 1,
            is_adult = MAX(is_adult, ?)
        WHERE normalized_title = ? AND ai_tagged != 2
        ''',
        [tagsStr, r.isAdult ? 1 : 0, r.key],
      );
    }
    await batch.commit(noResult: true);
  }

  /// 统计 AI 打标进度与成人内容标注数量（含人工锁定标注 ai_tagged = 2）。
  Future<({int total, int tagged, int adultCount})> countTaggingStats() async {
    if (!isOpen) return (total: 0, tagged: 0, adultCount: 0);
    final rows = await _requireDb.rawQuery('''
      SELECT
        COUNT(DISTINCT normalized_title) AS total,
        COUNT(DISTINCT CASE WHEN ai_tagged >= 1 THEN normalized_title END) AS tagged,
        COUNT(DISTINCT CASE WHEN is_adult = 1 THEN normalized_title END) AS adult_cnt
      FROM videos
    ''');
    final r = rows.first;
    return (
      total: ((r['total'] as num?) ?? 0).toInt(),
      tagged: ((r['tagged'] as num?) ?? 0).toInt(),
      adultCount: ((r['adult_cnt'] as num?) ?? 0).toInt(),
    );
  }

  /// 读取单部影片在本地索引中的最新标签、成人状态及是否已人工锁定。
  Future<({List<String> tags, bool isAdult, bool isManual})?> getVideoTagState(
    String title,
  ) async {
    if (!isOpen) return null;
    final norm = normalizeTitle(title);
    if (norm.isEmpty) return null;
    final rows = await _requireDb.rawQuery(
      '''
      SELECT ai_tags, is_adult, ai_tagged
      FROM videos
      WHERE normalized_title = ?
      ORDER BY ai_tagged DESC, updated_at DESC
      LIMIT 1
      ''',
      [norm],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    final tags = normalizeManualTagList(
      ((r['ai_tags'] as String?) ?? '').split(','),
    );
    return (
      tags: tags,
      isAdult: ((r['is_adult'] as num?) ?? 0).toInt() == 1,
      isManual: ((r['ai_tagged'] as num?) ?? 0).toInt() == 2,
    );
  }

  /// 人工编辑单部影片的标签与成人状态（按 normalized_title 跨源同步，并锁定 ai_tagged = 2 防止被覆盖）。
  Future<int> updateManualVideoTags({
    required String title,
    required List<String> tags,
    required bool isAdult,
  }) async {
    if (!isOpen) return 0;
    final norm = normalizeTitle(title);
    if (norm.isEmpty) return 0;
    final cleaned = normalizeManualTagList(tags);
    return _requireDb.rawUpdate(
      '''
      UPDATE videos
      SET ai_tags = ?,
          is_adult = ?,
          ai_tagged = 2
      WHERE normalized_title = ?
      ''',
      [cleaned.join(','), isAdult ? 1 : 0, norm],
    );
  }

  /// 重置自动 AI 标注状态（保留 ai_tagged = 2 的人工编辑锁定记录）。
  Future<void> resetAiTags() async {
    if (!isOpen) return;
    await _requireDb.rawUpdate(
      "UPDATE videos SET ai_tags = '', ai_tagged = 0 WHERE ai_tagged != 2",
    );
  }

  Future<int> countDistinctVideos() async {
    if (!isOpen) return 0;
    final rows = await _requireDb.rawQuery(
      'SELECT COUNT(DISTINCT normalized_title) AS c FROM videos',
    );
    return ((rows.first['c'] as num?) ?? 0).toInt();
  }

  Future<void> clearCatalog() async {
    if (!isOpen) return;
    await _requireDb.delete('videos');
    await _requireDb.delete('source_sync_state');
  }

  /// 删除指定已禁用/已移除视频源在本地索引中的残留记录。
  Future<int> deleteVideosBySourceIds(Iterable<String> sourceIds) async {
    if (!isOpen) return 0;
    final ids = sourceIds.where((e) => e.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return 0;
    final placeholders = List.filled(ids.length, '?').join(',');
    return _requireDb.rawDelete(
      'DELETE FROM videos WHERE source_id IN ($placeholders)',
      ids,
    );
  }

  VideoItem _rowToVideoItem(Map<String, Object?> r) {
    final primaryPoster = (r['poster'] as String?) ?? '';
    final concat = (r['all_posters'] as String?) ?? '';
    final fallbacks = concat
        .split('||')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != primaryPoster)
        .toSet()
        .toList();
    return VideoItem(
      id: (r['vod_id'] as num).toInt(),
      title: (r['title'] as String?) ?? '',
      typeId: ((r['type_id'] as num?) ?? 0).toInt(),
      typeName: (r['type_name'] as String?) ?? '',
      poster: primaryPoster.isNotEmpty
          ? primaryPoster
          : (fallbacks.isNotEmpty ? fallbacks.first : ''),
      fallbackPosters: fallbacks,
      slidePoster: (r['slide_poster'] as String?) ?? '',
      remarks: (r['remarks'] as String?) ?? '',
      year: (r['year'] as String?) ?? '',
      area: (r['area'] as String?) ?? '',
      rating: (r['rating'] as String?) ?? '',
      sourceId: (r['source_id'] as String?) ?? '',
      vodTime: (r['vod_time'] as String?) ?? '',
      actor: (r['actor'] as String?) ?? '',
      director: (r['director'] as String?) ?? '',
      lang: (r['lang'] as String?) ?? '',
      isAdult: ((r['is_adult'] as num?) ?? 0).toInt() == 1,
      aiTags: ((r['ai_tags'] as String?) ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
    );
  }

  // ---------- 源同步状态 ----------

  Future<Map<String, SourceSyncState>> getAllSyncStates() async {
    if (!isOpen) return const {};
    final rows = await _requireDb.query('source_sync_state');
    return {
      for (final r in rows)
        r['source_id'] as String: SourceSyncState.fromRow(r),
    };
  }

  Future<void> upsertSyncState(SourceSyncState state) async {
    if (!isOpen) return;
    await _requireDb.insert('source_sync_state', {
      'source_id': state.sourceId,
      'last_page': state.lastPage,
      'total_pages': state.totalPages,
      'last_sync_at': state.lastSyncAt,
      'avg_latency_ms': state.avgLatencyMs,
      'fail_count': state.failCount,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---------- 收藏 ----------

  Future<List<VideoItem>> getFavorites() async {
    if (!isOpen) return const [];
    final rows = await _requireDb.query(
      'favorites',
      orderBy: 'created_at DESC',
    );
    return rows
        .map(
          (r) => VideoItem.fromJson(
            jsonDecode(r['item_json'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<void> addFavorite(VideoItem item) async {
    if (!isOpen) return;
    final key = normalizeTitle(item.title);
    await _requireDb.insert('favorites', {
      'normalized_title': key,
      'item_json': jsonEncode(item.toJson()),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> removeFavorite(String normalizedTitle) async {
    if (!isOpen) return;
    await _requireDb.delete(
      'favorites',
      where: 'normalized_title = ?',
      whereArgs: [normalizedTitle],
    );
  }

  // ---------- 追剧（含更新检测） ----------

  Future<List<FollowingEntry>> getFollowing() async {
    if (!isOpen) return const [];
    final rows = await _requireDb.query(
      'following',
      orderBy: 'has_update DESC, updated_at DESC',
    );
    return rows.map((r) {
      final item = VideoItem.fromJson(
        jsonDecode(r['item_json'] as String) as Map<String, dynamic>,
      );
      return FollowingEntry(
        normalizedTitle: r['normalized_title'] as String,
        item: item,
        lastRemarks: (r['last_remarks'] as String?) ?? '',
        latestRemarks: (r['latest_remarks'] as String?) ?? '',
        hasUpdate: ((r['has_update'] as num?) ?? 0).toInt() == 1,
        updatedAt: ((r['updated_at'] as num?) ?? 0).toInt(),
      );
    }).toList();
  }

  Future<void> addFollowing(VideoItem item) async {
    if (!isOpen) return;
    final key = normalizeTitle(item.title);
    await _requireDb.insert('following', {
      'normalized_title': key,
      'item_json': jsonEncode(item.toJson()),
      'last_remarks': item.remarks,
      'latest_remarks': item.remarks,
      'has_update': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> removeFollowing(String normalizedTitle) async {
    if (!isOpen) return;
    await _requireDb.delete(
      'following',
      where: 'normalized_title = ?',
      whereArgs: [normalizedTitle],
    );
  }

  /// 用户查看追剧详情后清除「有更新」标记，同步已读 remarks。
  Future<void> markFollowingRead(
    String normalizedTitle, {
    String? latestRemarks,
  }) async {
    if (!isOpen) return;
    final rows = await _requireDb.query(
      'following',
      where: 'normalized_title = ?',
      whereArgs: [normalizedTitle],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final r = rows.first;
    final nextRemarks =
        (latestRemarks != null && latestRemarks.isNotEmpty)
        ? latestRemarks
        : (r['latest_remarks'] as String? ?? '');
    await _requireDb.update(
      'following',
      {
        'last_remarks': nextRemarks,
        'latest_remarks': nextRemarks,
        'has_update': 0,
      },
      where: 'normalized_title = ?',
      whereArgs: [normalizedTitle],
    );
  }

  /// 用新拉取的影片批次比对追剧列表：若同名影片 remarks 发生变化则标记 `has_update = 1`。
  /// 返回本次新发现更新的数量。
  Future<int> detectFollowingUpdates(List<VideoItem> freshItems) async {
    if (!isOpen || freshItems.isEmpty) return 0;
    final followed = await getFollowing();
    if (followed.isEmpty) return 0;

    final byKey = {for (final f in followed) f.normalizedTitle: f};
    var updatedCount = 0;

    for (final v in freshItems) {
      if (v.remarks.trim().isEmpty) continue;
      final key = normalizeTitle(v.title);
      final entry = byKey[key];
      if (entry == null) continue;
      if (v.remarks.trim() != entry.lastRemarks.trim() &&
          v.remarks.trim() != entry.latestRemarks.trim()) {
        await _requireDb.update(
          'following',
          {
            'latest_remarks': v.remarks.trim(),
            'has_update': 1,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'normalized_title = ?',
          whereArgs: [key],
        );
        updatedCount++;
      }
    }
    return updatedCount;
  }

  // ---------- 隐藏剧列表 ----------

  Future<List<VideoItem>> getHiddenItems() async {
    if (!isOpen) return const [];
    final rows = await _requireDb.query(
      'hidden_items',
      orderBy: 'created_at DESC',
    );
    return rows
        .map(
          (r) => VideoItem.fromJson(
            jsonDecode(r['item_json'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<Set<String>> getHiddenKeys() async {
    if (!isOpen) return const {};
    final rows = await _requireDb.query(
      'hidden_items',
      columns: ['normalized_title'],
    );
    return rows.map((r) => r['normalized_title'] as String).toSet();
  }

  Future<void> hideItem(VideoItem item) async {
    if (!isOpen) return;
    final key = normalizeTitle(item.title);
    await _requireDb.insert('hidden_items', {
      'normalized_title': key,
      'item_json': jsonEncode(item.toJson()),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> unhideItem(String normalizedTitle) async {
    if (!isOpen) return;
    await _requireDb.delete(
      'hidden_items',
      where: 'normalized_title = ?',
      whereArgs: [normalizedTitle],
    );
  }

  // ---------- 离线下载记录 ----------

  Future<List<DownloadTaskRecord>> getDownloads() async {
    if (!isOpen) return const [];
    final rows = await _requireDb.query(
      'downloads',
      orderBy: 'created_at DESC',
    );
    return rows.map(DownloadTaskRecord.fromRow).toList();
  }

  Future<void> upsertDownload(DownloadTaskRecord record) async {
    if (!isOpen) return;
    await _requireDb.insert(
      'downloads',
      record.toRow(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteDownload(String id) async {
    if (!isOpen) return;
    await _requireDb.delete('downloads', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// 将多部去重影片的逗号分隔 `ai_tags` 聚合计数并按频次降序返回前 [limit] 项。
List<({String tag, int count})> aggregateAiTagCounts(
  Iterable<String> rawTagCsvList, {
  int limit = 28,
}) {
  final counts = <String, int>{};
  for (final csv in rawTagCsvList) {
    if (csv.trim().isEmpty) continue;
    final seenInMovie = <String>{};
    for (final part in csv.split(',')) {
      final t = part.trim();
      if (t.isNotEmpty && seenInMovie.add(t)) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
  }
  final entries = counts.entries.toList()
    ..sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
  return entries
      .take(limit)
      .map((e) => (tag: e.key, count: e.value))
      .toList();
}

/// 清洗人工输入或编辑的标签列表：支持中英文逗号/顿号/空格拆分、去 `#` 前缀与去重。
List<String> normalizeManualTagList(Iterable<String> rawTags) {
  final out = <String>[];
  final seen = <String>{};
  for (final raw in rawTags) {
    for (final part in raw.split(RegExp(r'[,，、;\s]+'))) {
      final cleaned = part.replaceFirst(RegExp(r'^#+'), '').trim();
      if (cleaned.isNotEmpty && seen.add(cleaned)) {
        out.add(cleaned);
      }
    }
  }
  return out;
}
