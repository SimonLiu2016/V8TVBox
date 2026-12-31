String _str(dynamic v) => v == null ? '' : v.toString();

int _int(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? fallback;
  return fallback;
}

/// 视频源（采集站）配置
class Source {
  final String id;
  final String name;
  final String api;
  final bool enabled;
  final int priority; // 越小优先级越高，去重时优先保留
  final String? remark;

  const Source({
    required this.id,
    required this.name,
    required this.api,
    this.enabled = true,
    this.priority = 0,
    this.remark,
  });

  Source copyWith({
    String? id,
    String? name,
    String? api,
    bool? enabled,
    int? priority,
    String? remark,
  }) {
    return Source(
      id: id ?? this.id,
      name: name ?? this.name,
      api: api ?? this.api,
      enabled: enabled ?? this.enabled,
      priority: priority ?? this.priority,
      remark: remark ?? this.remark,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'api': api,
    'enabled': enabled,
    'priority': priority,
    'remark': remark,
  };

  factory Source.fromJson(Map<String, dynamic> json) => Source(
    id: json['id'] as String,
    name: json['name'] as String,
    api: json['api'] as String,
    enabled: json['enabled'] as bool? ?? true,
    priority: json['priority'] as int? ?? 0,
    remark: json['remark'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is Source && other.id == id && other.api == api;

  @override
  int get hashCode => Object.hash(id, api);
}

/// 分类（支持父子层级）
class Category {
  final int id;
  final int parentId;
  final String name;

  const Category({
    required this.id,
    required this.parentId,
    required this.name,
  });

  bool get isTop => parentId == 0;

  factory Category.fromJson(Map<String, dynamic> json) => Category(
    id: _int(json['type_id']),
    parentId: _int(json['type_pid']),
    name: _str(json['type_name']),
  );

  @override
  bool operator ==(Object other) =>
      other is Category && other.id == id && other.parentId == parentId;

  @override
  int get hashCode => Object.hash(id, parentId);
}

/// 将各采集站五花八门的分类名归一化为统一大类标识。
///
/// 返回：`movie` | `drama` | `variety` | `anime` | `other`。
String classifyCategoryGroup(String typeName) {
  final t = typeName.trim().toLowerCase();
  if (t.isEmpty) return 'other';
  if (t.contains('动漫') ||
      t.contains('动画') ||
      t.contains('番剧') ||
      t.contains('二次元')) {
    return 'anime';
  }
  if (t.contains('综艺') || t.contains('真人秀') || t.contains('脱口秀')) {
    return 'variety';
  }
  if (t.contains('剧') ||
      t.contains('美剧') ||
      t.contains('韩剧') ||
      t.contains('日剧') ||
      t.contains('港剧') ||
      t.contains('台剧') ||
      t.contains('泰剧') ||
      t.contains('国产')) {
    return 'drama';
  }
  if (t.contains('电影') ||
      t.contains('片') ||
      t.contains('影') ||
      t.contains('4k') ||
      t.contains('蓝光')) {
    return 'movie';
  }
  return 'other';
}

/// 搜索页多维度过滤条件（类型、国家/地区、上映年份）。
class SearchFilter {
  final String categoryGroup; // '' | movie | drama | variety | anime | short
  final String area; // '' | 中国大陆 | 中国香港 | 中国台湾 | 美国 | 日本 | 韩国 | 英国 | 泰国 | 其他
  final String year; // '' | 2026 | 2025 | 2024 | 2023 | 2022 | 2020s | 2010s | earlier

  const SearchFilter({
    this.categoryGroup = '',
    this.area = '',
    this.year = '',
  });

  bool get hasAny =>
      categoryGroup.isNotEmpty || area.isNotEmpty || year.isNotEmpty;

  SearchFilter copyWith({
    String? categoryGroup,
    String? area,
    String? year,
  }) => SearchFilter(
    categoryGroup: categoryGroup ?? this.categoryGroup,
    area: area ?? this.area,
    year: year ?? this.year,
  );

  /// 远程流式结果或内存列表通用匹配判断。
  bool matches(VideoItem v) {
    if (categoryGroup.isNotEmpty) {
      if (categoryGroup == 'short') {
        final t = v.typeName;
        if (!t.contains('短剧') && !t.contains('漫剧')) return false;
      } else if (v.categoryGroup != categoryGroup) {
        return false;
      }
    }
    if (area.isNotEmpty && !matchesArea(v.area, area)) {
      return false;
    }
    if (year.isNotEmpty && !matchesYear(v.year, year)) {
      return false;
    }
    return true;
  }

  /// 地区别名兼容匹配（例如「中国大陆」同时匹配「大陆」「内地」「中国」）。
  static bool matchesArea(String rawArea, String target) {
    final a = rawArea.trim();
    if (target.isEmpty) return true;
    switch (target) {
      case '中国大陆':
        return a.contains('大陆') ||
            a.contains('内地') ||
            a == '中国' ||
            a == '国产';
      case '中国香港':
        return a.contains('香港');
      case '中国台湾':
        return a.contains('台湾');
      case '其他':
        if (a.isEmpty) return false;
        const known = [
          '大陆',
          '内地',
          '中国',
          '香港',
          '台湾',
          '美国',
          '日本',
          '韩国',
          '英国',
          '泰国',
        ];
        return !known.any(a.contains);
      default:
        return a.contains(target);
    }
  }

  /// 年份精确/年代区间匹配。
  static bool matchesYear(String rawYear, String target) {
    final y = int.tryParse(rawYear.trim());
    if (target.isEmpty) return true;
    if (y == null || y <= 0) return false;
    switch (target) {
      case '2020s':
        return y >= 2020 && y <= 2029;
      case '2010s':
        return y >= 2010 && y <= 2019;
      case 'earlier':
        return y < 2010;
      default:
        return rawYear.trim() == target;
    }
  }
}

/// 列表/搜索返回的视频条目
class VideoItem {
  final int id;
  final String title;
  final int typeId;
  final String typeName;
  final String poster;
  final List<String> fallbackPosters; // 同片在其他源的候选海报（去重）
  final String slidePoster; // 横版轮播图（若有）
  final String remarks; // 更新状态，如「更新至第05集」
  final String year;
  final String area;
  final String rating; // 评分字符串
  final String sourceId; // 来源 key
  final String vodTime; // 采集站更新时间字符串

  const VideoItem({
    required this.id,
    required this.title,
    required this.typeId,
    required this.typeName,
    required this.poster,
    this.fallbackPosters = const [],
    this.slidePoster = '',
    required this.remarks,
    required this.year,
    required this.area,
    required this.rating,
    required this.sourceId,
    this.vodTime = '',
  });

  String get categoryGroup => classifyCategoryGroup(typeName);

  /// 合并主海报与全部候选海报（去空去重）。
  List<String> get allPosters {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in [poster, ...fallbackPosters]) {
      final u = raw.trim();
      if (u.isEmpty) continue;
      final normalized = u.startsWith('//') ? 'https:$u' : u;
      if (seen.add(normalized)) {
        out.add(normalized);
      }
    }
    return out;
  }

  /// 从 Maccms list/videolist 项解析
  factory VideoItem.fromListJson(
    Map<String, dynamic> json, {
    String sourceId = '',
  }) {
    return VideoItem(
      id: _int(json['vod_id']),
      title: _str(json['vod_name']),
      typeId: _int(json['type_id']),
      typeName: _str(json['type_name']),
      poster: _str(json['vod_pic']),
      slidePoster: _str(json['vod_pic_slide']),
      remarks: _str(json['vod_remarks']),
      year: _str(json['vod_year']),
      area: _str(json['vod_area']),
      rating: _str(json['vod_score']),
      sourceId: sourceId,
      vodTime: _str(json['vod_time']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'typeId': typeId,
    'typeName': typeName,
    'poster': poster,
    'fallbackPosters': fallbackPosters,
    'slidePoster': slidePoster,
    'remarks': remarks,
    'year': year,
    'area': area,
    'rating': rating,
    'sourceId': sourceId,
    'vodTime': vodTime,
  };

  factory VideoItem.fromJson(Map<String, dynamic> json) => VideoItem(
    id: (json['id'] as num).toInt(),
    title: json['title'] as String,
    typeId: (json['typeId'] as num?)?.toInt() ?? 0,
    typeName: json['typeName'] as String? ?? '',
    poster: json['poster'] as String? ?? '',
    fallbackPosters: (json['fallbackPosters'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
    slidePoster: json['slidePoster'] as String? ?? '',
    remarks: json['remarks'] as String? ?? '',
    year: json['year'] as String? ?? '',
    area: json['area'] as String? ?? '',
    rating: json['rating'] as String? ?? '',
    sourceId: json['sourceId'] as String? ?? '',
    vodTime: json['vodTime'] as String? ?? '',
  );
}

/// 单个分集
class Episode {
  final String name;
  final String url;

  const Episode({required this.name, required this.url});

  /// 是否为可直接播放的直链
  bool get isDirect {
    final u = url.toLowerCase();
    return u.contains('.m3u8') ||
        u.contains('.mp4') ||
        u.contains('.webm') ||
        u.contains('.ogg') ||
        u.contains('.mov') ||
        u.contains('.avi') ||
        u.contains('.mkv') ||
        u.contains('.flv') ||
        u.contains('.ts');
  }

  @override
  bool operator ==(Object other) =>
      other is Episode && other.url == url && other.name == name;

  @override
  int get hashCode => Object.hash(name, url);
}

/// 一个播放来源线路（如 feifan / ffm3u8）
class PlaySource {
  final String name; // 线路名（feifan / ffm3u8 / zuidam3u8 ...）
  final List<Episode> episodes;

  const PlaySource({required this.name, required this.episodes});

  bool get hasContent => episodes.isNotEmpty;
}

/// 视频详情（含完整元数据与线路）
class VideoDetail {
  final int id;
  final String title;
  final String subTitle;
  final String poster;
  final String actor;
  final String director;
  final String blurb;
  final String remarks;
  final String year;
  final String area;
  final String lang;
  final String typeName;
  final String rating;
  final String playUrl; // 原始 vod_play_url
  final String playFrom; // 原始 vod_play_from
  final String playNote; // 原始 vod_play_note
  final List<PlaySource> playSources;
  final String sourceId;

  const VideoDetail({
    required this.id,
    required this.title,
    required this.subTitle,
    required this.poster,
    required this.actor,
    required this.director,
    required this.blurb,
    required this.remarks,
    required this.year,
    required this.area,
    required this.lang,
    required this.typeName,
    required this.rating,
    required this.playUrl,
    required this.playFrom,
    required this.playNote,
    required this.playSources,
    required this.sourceId,
  });

  /// 从 Maccms detail 项解析
  factory VideoDetail.fromDetailJson(
    Map<String, dynamic> json, {
    String sourceId = '',
  }) {
    return VideoDetail(
      id: _int(json['vod_id']),
      title: _str(json['vod_name']),
      subTitle: _str(json['vod_sub']),
      poster: _str(json['vod_pic']),
      actor: _str(json['vod_actor']),
      director: _str(json['vod_director']),
      blurb: _str(json['vod_blurb']),
      remarks: _str(json['vod_remarks']),
      year: _str(json['vod_year']),
      area: _str(json['vod_area']),
      lang: _str(json['vod_lang']),
      typeName: _str(json['type_name']),
      rating: _str(json['vod_score']),
      playUrl: _str(json['vod_play_url']),
      playFrom: _str(json['vod_play_from']),
      playNote: _str(json['vod_play_note']),
      playSources: const [],
      sourceId: sourceId,
    );
  }

  VideoDetail copyWith({List<PlaySource>? playSources}) => VideoDetail(
    id: id,
    title: title,
    subTitle: subTitle,
    poster: poster,
    actor: actor,
    director: director,
    blurb: blurb,
    remarks: remarks,
    year: year,
    area: area,
    lang: lang,
    typeName: typeName,
    rating: rating,
    playUrl: playUrl,
    playFrom: playFrom,
    playNote: playNote,
    playSources: playSources ?? this.playSources,
    sourceId: sourceId,
  );
}
