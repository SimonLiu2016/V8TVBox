import '../models/models.dart';

/// 内置默认视频源清单。
///
/// 来源：仓库 `视频源清单.md`（2026-12-31 每小时扫描验证）。
/// ✅ 可用 43 个；⚠️ 存疑 1 个（p2100，默认禁用）；❌ 已失效源不收录。
class DefaultSources {
  static const List<Source> all = [
    Source(
      id: 'ffzy',
      name: '非凡资源',
      api: 'https://api.ffzyapi.com/api.php/provide/vod',
      priority: 1,
    ),
    Source(
      id: 'bfzy',
      name: '暴风资源',
      api: 'https://bfzyapi.com/api.php/provide/vod',
      priority: 2,
    ),
    Source(
      id: 'jisu',
      name: '极速资源',
      api: 'https://jszyapi.com/api.php/provide/vod',
      priority: 3,
    ),
    Source(
      id: 'zuid',
      name: '最大资源',
      api: 'https://api.zuidapi.com/api.php/provide/vod',
      priority: 4,
    ),
    Source(
      id: 'wujin',
      name: '无尽资源',
      api: 'https://api.wujinapi.me/api.php/provide/vod/from/wjm3u8',
      priority: 5,
    ),
    Source(
      id: 'lzi',
      name: '量子资源',
      api: 'https://cj.lziapi.com/api.php/provide/vod',
      priority: 6,
    ),
    Source(
      id: 'jinyingzy',
      name: '金鹰资源',
      api: 'https://jyzyapi.com/api.php/provide/vod',
      priority: 7,
    ),
    Source(
      id: 'huyaapi',
      name: '虎牙资源',
      api: 'https://www.huyaapi.com/api.php/provide/vod',
      priority: 8,
    ),
    Source(
      id: 'guangsuapi',
      name: '光速资源',
      api: 'https://api.guangsuapi.com/api.php/provide/vod',
      priority: 9,
    ),
    Source(
      id: 'rycj',
      name: '如意资源',
      api: 'https://cj.rycjapi.com/api.php/provide/vod',
      priority: 10,
    ),
    Source(
      id: 'subocaiji',
      name: '速播资源',
      api: 'https://subocaiji.com/api.php/provide/vod',
      priority: 11,
    ),
    Source(
      id: 'hhzyapi',
      name: '豪华资源',
      api: 'https://hhzyapi.com/api.php/provide/vod',
      priority: 12,
    ),
    Source(
      id: 'ckzy',
      name: 'CK资源',
      api: 'https://ckzy.me/api.php/provide/vod',
      priority: 13,
    ),
    Source(
      id: 'hongniuzy',
      name: '红牛资源',
      api: 'https://www.hongniuzy2.com/api.php/provide/vod',
      priority: 14,
    ),
    Source(
      id: 'xinlangaa',
      name: '新浪资源',
      api: 'https://api.xinlangapi.com/xinlangapi.php/provide/vod',
      priority: 15,
    ),
    Source(
      id: 'ukuapi',
      name: 'U酷资源',
      api: 'https://api.ukuapi.com/api.php/provide/vod',
      priority: 16,
    ),
    Source(
      id: '1080zyk',
      name: '1080资源',
      api: 'https://api.1080zyku.com/inc/apijson.php/',
      priority: 17,
    ),
    Source(
      id: 'aqyzy',
      name: '爱奇艺',
      api: 'https://iqiyizyapi.com/api.php/provide/vod',
      priority: 18,
    ),
    Source(
      id: 'dyttzy',
      name: '电影天堂',
      api: 'http://caiji.dyttzyapi.com/api.php/provide/vod',
      priority: 19,
    ),
    Source(
      id: 'tyyszy',
      name: '天涯资源',
      api: 'https://tyyszy.com/api.php/provide/vod',
      priority: 20,
    ),
    Source(
      id: 'maotaizy',
      name: '茅台资源',
      api: 'https://caiji.maotaizy.cc/api.php/provide/vod',
      priority: 21,
    ),
    Source(
      id: 'mdzy',
      name: '魔都资源',
      api: 'https://www.mdzyapi.com/api.php/provide/vod',
      priority: 22,
    ),
    Source(
      id: 'yinghua',
      name: '樱花资源',
      api: 'https://m3u8.apiyhzy.com/api.php/provide/vod',
      priority: 23,
    ),
    Source(
      id: 'ikun',
      name: 'iKun资源',
      api: 'https://ikunzyapi.com/api.php/provide/vod',
      priority: 24,
    ),
    Source(
      id: 'yzzy',
      name: '优质资源',
      api: 'https://api.yzzy-api.com/inc/apijson.php',
      priority: 25,
      remark: '响应偏慢',
    ),
    Source(
      id: 'zy360',
      name: '360资源',
      api: 'https://360zy.com/api.php/provide/vod',
      priority: 26,
      remark: '响应偏慢',
    ),
    // ⚠️ 存疑，默认禁用
    Source(
      id: 'p2100',
      name: '飘零资源',
      api: 'https://p2100.net/api.php/provide/vod',
      priority: 27,
      enabled: false,
      remark: '疑似 WAF 拦截，默认禁用',
    ),
    // 2026-12-31 GitHub 扫描新增（可用，来源：视频源清单.md）
    Source(
      id: 'sony',
      name: '索尼资源',
      api: 'https://suoniapi.com/api.php/provide/vod',
      priority: 28,
    ),
    Source(
      id: 'kuaiche',
      name: '快车资源',
      api: 'https://caiji.kuaichezy.org/api.php/provide/vod',
      priority: 29,
    ),
    Source(
      id: 'shandian',
      name: '闪电资源',
      api: 'https://sdzyapi.com/api.php/provide/vod',
      priority: 30,
    ),
    Source(
      id: 'niuniu',
      name: '牛牛资源',
      api: 'https://api.niuniuzy.me/api.php/provide/vod',
      priority: 31,
    ),
    Source(
      id: 'yaya',
      name: '丫丫资源',
      api: 'https://cj.yayazy.net/api.php/provide/vod',
      priority: 32,
    ),
    Source(
      id: 'okzy',
      name: 'OK资源',
      api: 'https://api.okzyw.net/api.php/provide/vod',
      priority: 33,
    ),
    Source(
      id: 'feifei',
      name: '飞飞资源',
      api: 'https://ffzy5.tv/api.php/provide/vod',
      priority: 34,
    ),
    Source(
      id: 'dazhong',
      name: '大众资源',
      api: 'https://cdn.dzzyapi.com/api.php/provide/vod',
      priority: 35,
    ),
    Source(
      id: 'wushuiyin',
      name: '无水印资源',
      api: 'https://api.wsyzy.net/api.php/provide/vod',
      priority: 36,
    ),
    Source(
      id: 'baihua',
      name: '百花资源',
      api: 'https://bhziyuan.com/api.php/provide/vod',
      priority: 37,
    ),
    Source(
      id: 'yuenan',
      name: '越南资源',
      api: 'https://api.vnzyz.com/api.php/provide/vod',
      priority: 38,
    ),
    Source(
      id: 'xinjipin',
      name: '新极品',
      api: 'https://jipinvip1.com/api.php/provide/vod',
      priority: 39,
    ),
    Source(
      id: 'fanqie',
      name: '番茄资源',
      api: 'https://fqzy.me/api.php/provide/vod',
      priority: 40,
    ),
    // 2026-12-31 恢复（昨日 502，今日可用，来源：视频源清单.md）
    Source(
      id: 'bdzy',
      name: '百度资源',
      api: 'https://api.apibdzy.com/api.php/provide/vod',
      priority: 41,
    ),
    // 2026-12-31 第二次扫描新增（可用，来源：视频源清单.md）
    Source(
      id: 'yyzy1080',
      name: '优质库1080',
      api: 'https://api.yyzy-tv.vip/inc/api_mac10.php',
      priority: 42,
    ),
    Source(
      id: 'jianan',
      name: '建安',
      api: 'http://154.219.117.232:9981/jacloudapi.php/provide/vod',
      priority: 43,
    ),
  ];
}
