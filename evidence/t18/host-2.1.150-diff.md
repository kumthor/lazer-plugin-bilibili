# Lazer 2.1.0 → 2.1.150 宿主差异（T18 只读取证）

对照树：`_x/lz210/Lazer-nextgen`（2.1.0）vs `_x/lz21150/Lazer-2.1.150`（2.1.150，本机 exe 实测 `2.1.150+212`）。
方法：两树 `lib/` 全量 MD5 比对（old=347 / new=353 文件）+ 关键文件 `git diff --no-index`。
本轮**未改**宿主任何文件；解压新增目录 `_x/lz21150` 沿用 `_x/lz210` 惯例。

## 1. 与 bilibili 插件直接相关

| 变化 | 落点（2.1.150 行号） | 对插件的判定 |
|---|---|---|
| 指令预算 **250000 不变** | `lua_plugin_runtime_io.dart:1149`（2.1.0 在 `:1096`） | 408 墙口径不变；T9/R25「按映射行数计」仍成立。行号锚需 repin |
| 会话缓存轮换 `rotateSession` / `forgetAccount` | `catalog.dart:243`、`music_platform_state.dart`（adoptLogin/forgetAccount/signOut） | 宿主在登录/登出/插件更新时自清账号缓存。插件侧 `store.reset()` 已接线（`auth.lua:94/153/168`），互补，无需改插件；加一条账号切换不串缓存的回归断言即可 |
| 登录后立即 `refreshHome(force:true)` | `music_platform_state.dart` adoptLogin 改 async | v2.1.100「装完即登录无需重启」。homeFeed 须在登录后立刻可答；playlist 搜索游客/登录均可用，无碍 |
| 宿主 `home:` 缓存 **20 分钟不变** | `catalog.dart:530`（2.1.0 在 `:490`） | 插件 FRESH_TTL_MS=20min 对齐口径不变；行号锚需 repin |
| `homeFeed.editorialPlaylists` 两代宿主都有 | `lua_music_gateway.dart:644`、`home_pages.dart:300`（编辑精选架） | playlist 化的原生备选载体；本轮用户选定沿用 albums 架，不启用 |
| 首页货架标题仍硬编码「为你推荐的新发行」 | `home_pages.dart:292`（2.1.0 在 `:290`） | 插件不能改名/新增货架，约束不变 |
| 插件启动失败带堆栈写诊断日志 | `lua_plugin_runtime_io.dart` startupError/startupStack | 排障增强，插件无需改 |
| `text_field` 上限 2048 → **16384** | `plugin_extensions.dart` kMaxPluginPageTextFieldChars | Cookie 粘贴框 ~672 字符，远低于上限，无碍 |

## 2. 新增但本轮不接入（登记为「可用未用」）

| 新能力 | 落点 | 不接入理由 |
|---|---|---|
| `host.drm`（aes_block/aes_samples/cenc_sample/rsa_decrypt/aes_cmac/constant_time_equals） | `drm_host_api.dart`、`drm_primitives.dart`、docs lua-plugins.md | B 站常规 dash 流**非 DRM 加密**，playurl 无需解密；错误以 `{error=...}` 返回不抛异常 |
| `host.colors` / `host.set_colors` + `permissions.appearance` | `plugin_colors.dart`、`plugin_manifest.dart` | 全局强调色（如 B 站粉 #FB7299）属主题改色，超出本轮「playlist 源」范围 |
| manifest `type`（gateway/theme/other） | `plugin_manifest.dart` PluginType | 老清单缺省按 gateway，bilibili 即 gateway；显式声明为可选 cosmetic |
| Lua 主题令牌大扩张（颜色/几何/布局/正在播放/背景） | docs lua-plugins.md +264 行、`shape_scale.dart` | 面向 theme 插件；gateway 本轮不涉及 |

## 3. 视觉层（与插件逻辑无关，仅记录）

`home_pages.dart` 改动集中在圆角令牌（`AppleShape.cardRadiusOf`）、拼贴封面漂移重构（`_CoverDrift`，移动端也漂移）、`ExcludeSemantics` 修 Windows UIA 每帧报错。货架结构与数据源不变。

## 4. 基线验证

`flutter test plugin_contract_test.dart` 在 2.1.150 树：**177/177 All tests passed**（`baseline_21150.log`）。
v0.6.1 在契约层已兼容 2.1.150；本轮 T18 是内容源迭代，不是兼容性抢修。