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
/// 返回：`movie` | `drama` | `variety` | `anime` | `doc` | `sports` | `other`。
String classifyCategoryGroup(String typeName) {
  final t = typeName.trim().toLowerCase();
  if (t.isEmpty) return 'other';
  if (t.contains('体育') ||
      t.contains('篮球') ||
      t.contains('足球') ||
      t.contains('赛事') ||
      t.contains('nba')) {
    return 'sports';
  }
  if (t.contains('纪录') || t.contains('记录')) {
    return 'doc';
  }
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

/// 搜索页多维度过滤与排序条件（频道、题材含伦理/成人、AI 语义标签、地区、年份、状态、评分、排序）。
class SearchFilter {
  final String categoryGroup; // '' | movie | drama | variety | anime | short | doc | sports
  final String genre; // '' | 剧情 | 动作 | 喜剧 | 爱情 | 科幻 | 悬疑 | 恐怖 | 古装 | 都市 | 战争 | 伦理 | 成人
  final String aiTag; // '' | 任意 AI 语义标签（如「悬疑」「甜宠」「限制级」）
  final String area; // '' | 中国大陆 | 中国香港 | 中国台湾 | 美国 | 日本 | 韩国 | 英国 | 泰国 | 法国 | 其他
  final String year; // '' | 2026 | 2025 | 2024 | 2023 | 2022 | 2020s | 2010s | earlier
  final String status; // '' | completed | ongoing | hd | cn
  final double minRating; // 0 | 9.0 | 8.0 | 7.0
  final String sortBy; // latest | rating | year

  const SearchFilter({
    this.categoryGroup = '',
    this.genre = '',
    this.aiTag = '',
    this.area = '',
    this.year = '',
    this.status = '',
    this.minRating = 0,
    this.sortBy = 'latest',
  });

  bool get hasAny =>
      categoryGroup.isNotEmpty ||
      genre.isNotEmpty ||
      aiTag.isNotEmpty ||
      area.isNotEmpty ||
      year.isNotEmpty ||
      status.isNotEmpty ||
      minRating > 0;

  int get activeCount =>
      (categoryGroup.isNotEmpty ? 1 : 0) +
      (genre.isNotEmpty ? 1 : 0) +
      (aiTag.isNotEmpty ? 1 : 0) +
      (area.isNotEmpty ? 1 : 0) +
      (year.isNotEmpty ? 1 : 0) +
      (status.isNotEmpty ? 1 : 0) +
      (minRating > 0 ? 1 : 0);

  SearchFilter copyWith({
    String? categoryGroup,
    String? genre,
    String? aiTag,
    String? area,
    String? year,
    String? status,
    double? minRating,
    String? sortBy,
  }) => SearchFilter(
    categoryGroup: categoryGroup ?? this.categoryGroup,
    genre: genre ?? this.genre,
    aiTag: aiTag ?? this.aiTag,
    area: area ?? this.area,
    year: year ?? this.year,
    status: status ?? this.status,
    minRating: minRating ?? this.minRating,
    sortBy: sortBy ?? this.sortBy,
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
    if (genre.isNotEmpty &&
        !matchesGenre(v.typeName, genre) &&
        !v.aiTags.any((tag) => matchesGenre(tag, genre))) {
      return false;
    }
    if (aiTag.isNotEmpty) {
      final needle = aiTag.trim().toLowerCase();
      final hit = v.aiTags.any((t) => t.toLowerCase().contains(needle));
      if (!hit) return false;
    }
    if (area.isNotEmpty && !matchesArea(v.area, area)) {
      return false;
    }
    if (year.isNotEmpty && !matchesYear(v.year, year)) {
      return false;
    }
    if (status.isNotEmpty && !matchesStatus(v.remarks, status)) {
      return false;
    }
    if (minRating > 0) {
      final score = double.tryParse(v.rating.trim()) ?? 0;
      if (score < minRating) return false;
    }
    return true;
  }

  /// 细分题材关键词匹配（含伦理、成人等）。
  static List<String> genreKeywords(String target) {
    switch (target) {
      case '爱情':
        return const ['爱情', '恋爱', '言情'];
      case '悬疑':
        return const ['悬疑', '犯罪', '推理'];
      case '恐怖':
        return const ['恐怖', '惊悚', '丧尸', '灵异'];
      case '古装':
        return const ['古装', '仙侠', '武侠', '历史'];
      case '伦理':
        return const ['伦理', '情色'];
      case '成人':
        return const ['成人', '福利', '伦理', '情色', '写真', '里番'];
      default:
        return target.isEmpty ? const [] : [target];
    }
  }

  static bool matchesGenre(String rawTypeName, String target) {
    if (target.isEmpty) return true;
    final t = rawTypeName.trim();
    if (t.isEmpty) return false;
    return genreKeywords(target).any(t.contains);
  }

  /// 状态 / 画质匹配（基于 `vod_remarks`）。
  static bool matchesStatus(String rawRemarks, String target) {
    if (target.isEmpty) return true;
    final r = rawRemarks.trim().toLowerCase();
    if (r.isEmpty) return false;
    switch (target) {
      case 'completed':
        return r.contains('全集') || r.contains('完结') || r.contains('正片');
      case 'ongoing':
        return r.contains('更新') && !r.contains('全集') && !r.contains('完结');
      case 'hd':
        return r.contains('hd') ||
            r.contains('高清') ||
            r.contains('4k') ||
            r.contains('蓝光') ||
            r.contains('1080');
      case 'cn':
        return r.contains('中字') || r.contains('国语') || r.contains('中文');
      default:
        return true;
    }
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
          '法国',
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
  final String actor;
  final String director;
  final String lang;
  final bool isAdult;
  final List<String> aiTags;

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
    this.actor = '',
    this.director = '',
    this.lang = '',
    this.isAdult = false,
    this.aiTags = const [],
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
      actor: _str(json['vod_actor']),
      director: _str(json['vod_director']),
      lang: _str(json['vod_lang']),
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
    'actor': actor,
    'director': director,
    'lang': lang,
    'isAdult': isAdult,
    'aiTags': aiTags,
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
    actor: json['actor'] as String? ?? '',
    director: json['director'] as String? ?? '',
    lang: json['lang'] as String? ?? '',
    isAdult: json['isAdult'] as bool? ?? false,
    aiTags: (json['aiTags'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList(),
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

  /// 是否为标准 HTTP/HTTPS URL（过滤私有加密串如 NSYS-... / PAN1-... / JP-...）
  bool get isHttpUrl {
    final u = url.trim().toLowerCase();
    return u.startsWith('http://') || u.startsWith('https://');
  }

  /// 是否为不可直接播放的官采视频网站网页链接（如腾讯/优酷/爱奇艺/B站/芒果等）
  bool get isOfficialWebPage {
    if (isDirect) return false;
    final host = (Uri.tryParse(url.trim())?.host ?? '').toLowerCase();
    if (host.isEmpty) return false;
    const officialHosts = [
      'qq.com',
      'iqiyi.com',
      'qiyi.com',
      'youku.com',
      'bilibili.com',
      'mgtv.com',
      'le.com',
      'sohu.com',
      '1905.com',
      'pptv.com',
      'ixigua.com',
    ];
    return officialHosts.any((h) => host == h || host.endsWith('.$h'));
  }

  /// 是否明显不可直接播放（非 HTTP 私有加密串，或官采官网网页链接）
  bool get isUnplayable => !isHttpUrl || isOfficialWebPage;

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

  /// 该线路所属的视频源 ID（跨源聚合时用于精确归因播放速度遥测）。
  final String sourceId;

  const PlaySource({
    required this.name,
    required this.episodes,
    this.sourceId = '',
  });

  bool get hasContent => episodes.isNotEmpty;

  /// 该线路是否包含至少一条可直接播放的媒体流（.m3u8 / .mp4 等）
  bool get hasDirectEpisodes => episodes.any((e) => e.isDirect);

  /// 该线路是否全部由官采网页链接组成（无任何可直链播放分集）
  bool get isAllOfficialWebPages =>
      episodes.isNotEmpty && episodes.every((e) => e.isOfficialWebPage);

  /// 该线路是否全部由不可播地址组成（私有加密串或官采网页）
  bool get isUnplayableLine =>
      episodes.isNotEmpty && episodes.every((e) => e.isUnplayable);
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
