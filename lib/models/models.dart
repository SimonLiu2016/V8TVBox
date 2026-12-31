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

/// 列表/搜索返回的视频条目
class VideoItem {
  final int id;
  final String title;
  final int typeId;
  final String typeName;
  final String poster;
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
    this.slidePoster = '',
    required this.remarks,
    required this.year,
    required this.area,
    required this.rating,
    required this.sourceId,
    this.vodTime = '',
  });

  String get categoryGroup => classifyCategoryGroup(typeName);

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
