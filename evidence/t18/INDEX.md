# T18 证据索引（v0.7.0：首页推荐架换源为 playlist 歌单式长视频）

本目录只收录报告/注释/测试里**直接引用**的读数。改前备份、负向控制脚本、探针源码、
GUI 截图与抓包原样字节留在本地，不进仓库。

## 基线 / 前置

| 文件 | 内容 |
| :--- | :--- |
| `T00-baseline.log` | 宿主 2.1.150 单宿主契约 **177/177**（改代码前） |
| `probe_playlist_search.log` | playlist 分类端点排除：web `-1200`、app 空壳 |
| `probe_playlist_keyword.log` | 关键词 playlist/歌单/Playlist 纯音乐实测：时长中位 50.4 min、白名单分布、翻页重叠、`order=click` 对照 |
| `probe_playlist_pool.log` | 深池实测：ps=50×2 页=100 行 / 148,203 B，白名单去重 85 候选 |
| `playlist_pool_capture.json` | 深池 85 候选真站回包（T18#09 预算门输入，148,203 B） |

## 实现 / 测试

| 文件 | 内容 |
| :--- | :--- |
| `T01-first-run.log`（本地） | 首跑 T18#03 红（测试设计问题，已修） |
| `T01-contract-final.log` / `T02-contract-final.log` | T01 后与全部编辑后的最终契约测试，**166/166** |
| `NEGATIVE-CONTROLS.log` | 五条负向控制全红 + N5 偏差说明 + 逐字节恢复 |
| `NC-N1-run.log` … `NC-N5-run.log` | 五条控制各次完整测试输出 |

## 打包

| 文件 | 内容 |
| :--- | :--- |
| `PACKAGE.log` | v0.7.0 打包：15/15 逐字节一致、sha256 `97574e8688d45…643c81`；发布物为 Release 资产 `community.bilibili.music.zip` |

## 报告

| 文件 | 内容 |
| :--- | :--- |
| `../../docs/releases/v0.7.0.md` | 本版发布说明（改动、门禁、负向控制、真机、移交项、偏差记录） |
