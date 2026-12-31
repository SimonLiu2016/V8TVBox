/// 本地确定性成人内容识别规则（0ms，离线免费，用于入库实时初筛与远程流式兜底过滤）。
class AdultContentClassifier {
  static const List<String> _adultTypeKeywords = [
    '伦理',
    '成人',
    '福利',
    '情色',
    '写真',
    '里番',
    '限制级',
    '三级',
    '色情',
    '午夜',
    '涩',
    'av',
    'r18',
    '18+',
    'nsfw',
  ];

  /// 标题/备注中的高置信度成人词组（避免误伤如「成人礼」「成年人」等正常影片）。
  static const List<String> _adultTitleKeywords = [
    '伦理片',
    '成人片',
    '成人电影',
    '成人动漫',
    '成人向',
    '三级片',
    '情色片',
    '限制级',
    '里番',
    '无码',
    '有码',
    '中文字幕av',
    'r18',
    '18禁',
    '福利姬',
    '偷拍',
    '偷情',
    '做爱',
    '口交',
    '后入',
    '高潮',
    '喷水',
    '肉棒',
    '换脸',
    '翘臀',
    '少妇',
    '黑丝',
    '巨乳',
    '爆乳',
    '自拍做爱',
    '情事',
    '未亡人',
    '人妻',
    '痴汉',
    '调教',
    '性爱',
    '约炮',
    '乱伦',
    '强奸',
    '迷奸',
    '春药',
    '淫荡',
    '色诱',
  ];

  static const List<String> _adultTagKeywords = [
    '成人',
    '伦理',
    '情色',
    '限制级',
    'r18',
    '18+',
    '里番',
    '福利',
  ];

  /// 判断某部影片是否属于成人内容。
  static bool isAdult({
    required String title,
    required String typeName,
    String remarks = '',
    String aiTags = '',
  }) {
    final typeLower = typeName.trim().toLowerCase();
    if (typeLower.isNotEmpty) {
      for (final kw in _adultTypeKeywords) {
        if (typeLower.contains(kw)) return true;
      }
    }

    final titleLower = title.trim().toLowerCase();
    if (titleLower.isNotEmpty) {
      for (final kw in _adultTitleKeywords) {
        if (titleLower.contains(kw)) return true;
      }
    }

    final remarksLower = remarks.trim().toLowerCase();
    if (remarksLower.isNotEmpty) {
      for (final kw in _adultTitleKeywords) {
        if (remarksLower.contains(kw)) return true;
      }
    }

    final tagsLower = aiTags.trim().toLowerCase();
    if (tagsLower.isNotEmpty) {
      for (final kw in _adultTagKeywords) {
        if (tagsLower.contains(kw)) return true;
      }
    }

    return false;
  }

  /// 为本地识别或安全审核隔离的限制级影片生成规范本地标签（不为空，便于关闭儿童保护后展示与检索）。
  static List<String> generateLocalAdultTags({
    required String title,
    required String typeName,
    String area = '',
  }) {
    final text = '$typeName $title $area'.toLowerCase();
    final tags = <String>['成人', '限制级'];
    void addIf(bool cond, String tag) {
      if (cond && !tags.contains(tag)) tags.add(tag);
    }

    addIf(text.contains('伦理'), '伦理');
    addIf(text.contains('里番') || text.contains('动漫') || text.contains('动画'), '里番');
    addIf(text.contains('福利') || text.contains('写真'), '福利');
    addIf(text.contains('三级'), '三级');
    addIf(text.contains('情色'), '情色');
    if (tags.length < 4) {
      addIf(text.contains('日本') || text.contains('日韩') || text.contains('韩国'), '日韩');
      addIf(text.contains('港台') || text.contains('香港') || text.contains('台湾'), '港台');
      addIf(text.contains('欧美') || text.contains('美国'), '欧美');
      addIf(text.contains('大陆') || text.contains('国产') || text.contains('中国'), '国产');
    }
    return tags.take(4).toList();
  }

  /// 当 AI 单批偶发漏返回某部普通影片时，根据分类与地区生成本地兜底标签，确保每部影片都有标签。
  static List<String> generateLocalFallbackTags({
    required String typeName,
    String area = '',
    String year = '',
  }) {
    final tags = <String>[];
    final t = typeName.trim();
    if (t.isNotEmpty) tags.add(t);
    final a = area.trim();
    if (a.isNotEmpty && !tags.contains(a)) tags.add(a);
    final y = year.trim();
    if (y.length == 4 && int.tryParse(y) != null) {
      tags.add('$y年');
    }
    if (tags.isEmpty) tags.add('影视');
    return tags.take(3).toList();
  }
}
