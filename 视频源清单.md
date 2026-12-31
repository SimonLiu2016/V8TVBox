# dongguaTV（冬瓜TV）视频源清单

> 来源：https://github.com/Minerchu/dongguaTV/blob/main/sources.json（共 33 个采集站）
> 验证时间：2026-12-30，逐个请求 `?ac=list&pg=1` 并解析 Maccms JSON 响应。

## 项目概况

- **项目**：冬瓜TV —— Node.js + Express 影视聚合平台，TMDb 智能刮削 + 全网聚合 + 极速播放
- **后台地址**：`http://服务器IP:3000/admin.html`
- **默认后台密码**：`ADMIN_PASSWORD=admin`（**公网部署前务必修改**）
- **添加源方式**：后台「采集站管理 → 导入采集源」，每行一个 `名称,接口地址`
- **接口验证方法**：地址加 `?ac=list&pg=1`，返回含 `list` 的 JSON 即有效

## 33 个视频源总表

| # | key | 名称 | 接口地址 | 有效性 | 实测情况 |
|---|---|---|---|---|---|
| 1 | ffzy | 非凡资源 | `https://api.ffzyapi.com/api.php/provide/vod` | ✅ 可用 | 1.2s，总约 9.9 万条 |
| 2 | bfzy | 暴风资源 | `https://bfzyapi.com/api.php/provide/vod` | ✅ 可用 | 0.8s，总约 17.7 万条 |
| 3 | dyttzy | 电影天堂 | `http://caiji.dyttzyapi.com/api.php/provide/vod` | ✅ 可用 | 1.0s，总约 8.6 万条 |
| 4 | tyyszy | 天涯资源 | `https://tyyszy.com/api.php/provide/vod` | ✅ 可用 | 1.0s |
| 5 | zy360 | 360资源 | `https://360zy.com/api.php/provide/vod` | ⚠️ 可用但很慢 | ~19s，总约 7.8 万条 |
| 6 | maotaizy | 茅台资源 | `https://caiji.maotaizy.cc/api.php/provide/vod` | ✅ 可用 | 2.0s |
| 7 | jisu | 极速资源 | `https://jszyapi.com/api.php/provide/vod` | ✅ 可用 | 0.7s，总约 12 万条 |
| 8 | mdzy | 魔都资源 | `https://www.mdzyapi.com/api.php/provide/vod` | ✅ 可用 | 1.2s |
| 9 | zuid | 最大资源 | `https://api.zuidapi.com/api.php/provide/vod` | ✅ 可用 | 1.1s，总约 12.7 万条 |
| 10 | yinghua | 樱花资源 | `https://m3u8.apiyhzy.com/api.php/provide/vod` | ✅ 可用 | 1.3s |
| 11 | wujin | 无尽资源 | `https://api.wujinapi.me/api.php/provide/vod/from/wjm3u8` | ✅ 可用 | 0.7s |
| 12 | ikun | iKun资源 | `https://ikunzyapi.com/api.php/provide/vod` | ✅ 可用 | 1.1s |
| 13 | lzi | 量子资源 | `https://cj.lziapi.com/api.php/provide/vod` | ✅ 可用 | 0.8s |
| 14 | hongniuzy | 红牛资源 | `https://www.hongniuzy2.com/api.php/provide/vod` | ✅ 可用 | 1.0s |
| 15 | xinlangaa | 新浪资源 | `https://api.xinlangapi.com/xinlangapi.php/provide/vod` | ✅ 可用 | 1.4s |
| 16 | ckzy | CK资源 | `https://ckzy.me/api.php/provide/vod` | ✅ 可用 | 0.9s |
| 17 | ukuapi | U酷资源 | `https://api.ukuapi.com/api.php/provide/vod` | ✅ 可用 | 1.7s |
| 18 | 1080zyk | 1080资源 | `https://api.1080zyku.com/inc/apijson.php/` | ✅ 可用 | 2.7s |
| 19 | hhzyapi | 豪华资源 | `https://hhzyapi.com/api.php/provide/vod` | ✅ 可用 | 0.8s |
| 20 | subocaiji | 速播资源 | `https://subocaiji.com/api.php/provide/vod` | ✅ 可用 | 1.0s |
| 21 | aqyzy | 爱奇艺 | `https://iqiyizyapi.com/api.php/provide/vod` | ✅ 可用 | 2.4s |
| 22 | yzzy | 优质资源 | `https://api.yzzy-api.com/inc/apijson.php` | ⚠️ 可用但慢 | ~11s |
| 23 | rycj | 如意资源 | `https://cj.rycjapi.com/api.php/provide/vod` | ✅ 可用 | 1.5s |
| 24 | jinyingzy | 金鹰资源 | `https://jyzyapi.com/api.php/provide/vod` | ✅ 可用 | 0.8s |
| 25 | guangsuapi | 光速资源 | `https://api.guangsuapi.com/api.php/provide/vod` | ✅ 可用 | 0.9s |
| 26 | huyaapi | 虎牙资源 | `https://www.huyaapi.com/api.php/provide/vod` | ✅ 可用 | 0.8s |
| 27 | wolong | 卧龙资源 | `https://wolongzyw.com/api.php/provide/vod` | ❌ 已失效 | 域名显示 "This domain is for sale" |
| 28 | mozhua | 魔爪资源 | `https://mozhuazy.com/api.php/provide/vod` | ❌ 已失效 | 域名显示 "This domain is for sale" |
| 29 | wwzy | 旺旺短剧 | `https://wwzy.tv/api.php/provide/vod` | ❌ 已失效 | 域名被挪用，返回天涯影视网站首页 |
| 30 | bdzy | 百度资源 | `https://api.apibdzy.com/api.php/provide/vod` | ❌ 已失效 | 502 Bad Gateway |
| 31 | dbzy | 豆瓣资源 | `https://dbzy.tv/api.php/provide/vod` | ❌ 已失效 | SSL 连接中断（证书/服务异常） |
| 32 | myzy | 猫眼资源 | `https://api.maoyanapi.top/api.php/provide/vod` | ❌ 已失效 | 500 Internal Server Error |
| 33 | p2100 | 飘零资源 | `https://p2100.net/api.php/provide/vod` | ⚠️ 存疑 | 403 Forbidden（疑似 WAF/Cloudflare 拦截，建议在真实客户端复测） |

## 汇总

- **✅ 可用：26 个**（其中 2 个可用但响应偏慢：360资源、优质资源）
- **❌ 已失效：6 个**（卧龙、魔爪、旺旺短剧、百度、豆瓣、猫眼）
- **⚠️ 存疑：1 个**（飘零资源 403，需真实环境确认）

## 失效原因分类

| 原因 | 源 |
|---|---|
| 域名到期/出售 | 卧龙资源、魔爪资源 |
| 域名被挪用 | 旺旺短剧 |
| 服务端 5xx | 百度资源（502）、猫眼资源（500） |
| SSL/证书异常 | 豆瓣资源 |
| WAF 拦截（存疑） | 飘零资源 |

## 相关凭据（非源地址）

| 凭据 | 默认值 | 说明 |
|---|---|---|
| `ADMIN_PASSWORD` | `admin` | 后台登录密码，公网部署前**必须修改** |
| `TMDB_API_KEY` / `TMDB_READ_TOKEN` | 空 | TMDb 刮削凭据，二选一 |
| `PANSOU_USER` / `PANSOU_PASS` | 空 | PanSou 认证账号密码（可选） |
