# Changelog

All notable changes to **Hedone** will be documented in this file.

## [1.1.0] - 2026-11-29

### Added
- **哔咔漫画（Bika / PicACG）全链路接入**：支持 HMAC-SHA256 签名鉴权、每日打卡、排行榜/分类/随机/高级搜索、多章节阅读、云端收藏同步与评论查看发送，并与 JMComic、E-Hentai 统一按 `JMComic → Bika → E-Hentai` 排列。
- **E-Hentai / ExHentai 直连加速**：内置优选 IP 映射、域名前置（SNI 绕过）与 DoH 解析，支持在设置页与快捷设置面板开关并测速，代理配置与直连加速自动互斥协同。
- **单源漫画跨源找同本与 8 引擎以图搜本**：
  - 详情页支持标题归一化清洗与多候选词并发检索其他漫画源，按标题/作者/页数加权标注匹配度；
  - 搜索页及阅读器当前页支持 8 引擎以图搜本（SauceNAO / trace.moe / ascii2d / IQDB 应用内直连 + 4 外部引擎联动，支持桌面及移动端本地选图）。
- **首页多源混排与并发渐进加载**：首页「多源精选推荐」与「多源最新混排」实现三源轮转交错并去除重复条目，慢源不阻塞快源先到达渲染，支持单源局部重试。
- **阅读器智能预加载与实用交互增强**：
  - 按当前翻页方向智能后台预加载后续 3–5 页大图（支持 3/4/5 页配置与切章自动取消，JM 同步反混淆缓存，EH 提前解析并预取大图）；
  - 新增手机端双击 `2.5×` 平滑缩放/复位；
  - 新增阅读中长按当前页（含条漫/单页/双页逐侧）直接「保存原图」（Android `MediaStore` 相册 / 桌面 `Pictures/Hedone`）；
  - 新增 Android 硬件音量键翻页（`MainActivity` 拦截 `KEYCODE_VOLUME_UP/DOWN` 并配合设置开关）与独立于亮度遮罩的护眼暖色滤镜（`10%–85%` 强度可调）。
- **Material You 动态取色与桌面/移动端体验完善**：
  - 原生接入 Android 12+ 壁纸强调色与 Windows DWM 系统强调色动态主题；
  - 新增应用锁功能（加盐 SHA-256 数字密码 + Android `BiometricPrompt` 指纹 / Windows Hello + 后台自动锁定延迟）；
  - 新增启动自动检查更新弹窗（支持「忽略此版本」「稍后提醒」「前往下载」）及桌面端横向卡片栏 `DesktopHorizontalCardRail`（鼠标拖拽、`Shift + 滚轮`、悬停左右翻页按钮）。

### Changed & Fixed
- **桌面端渲染与交互修复**：修复桌面端 Release 打包部分图标缺失问题（保留全量 Material Icons 字形）；修复桌面端阅读时普通鼠标滚轮误放大问题（普通滚轮滚动条漫/翻页，仅 `Ctrl + 滚轮` 缩放）。
- **界面布局细节优化**：统一 JMComic 与 E-Hentai 线路/CDN 选择交互；抬高悬浮导航模式下的 `SnackBar` 间距避免遮挡导航栏；优化手机端书架「云端收藏」三源切换按钮的三档自适应排版与缩放防截断。
- **Bika 与 EH 协议稳定性修复**：修复 Bika 直连/代理图片加载回退策略与 E-Hentai 直连加速切换适配器时的 `Bad state` 异常。

---

## [1.0.0] - 2026-11-22

### Added
- **双源漫画聚合架构**：内置 JMComic3（动态 Host 解密、API 加解密、图片切片反混淆）与 E-Hentai / ExHentai（表里站切换、分类掩码、热门/订阅/排行、高级搜索与图片解析）双源仓库。
- **批量识别 JM 车牌号收藏**：新增 `JmIdExtractor` 与批量识别导入界面，支持从任意文本或 URL 自动提取并去重 JM ID，自动跳过日期、手机号和 E-Hentai 链接并支持批量加入收藏。
- **界面与动效系统（Material Design 3）**：
  - 内置悬浮液态玻璃胶囊导航栏（`PrismNavigationDock`）、可折叠侧边栏（`PrismSidebar`）、滑动分段控制器与主题切换叠化过渡（`PrismThemeCrossFade`）；
  - 对齐 Material Design 3 规范，提供 5 套主题色预设、AMOLED 纯黑模式、3 档对比度、2–5 列/自动排版切换以及单按钮深浅色快捷切换；
  - 全局内置思源黑体（`SourceHanSansCN` Regular / Medium / Bold），保留原版人物应用图标并配置 Android Adaptive Icon。
- **四模式阅读器与离线管理**：支持条漫、日漫右翻左、左翻右、双页并排阅读，内置章节下载队列、本地多收藏夹管理、阅读历史记录与 EhTagTranslation 中文词库。
- **云端收藏夹、快捷设置与更新检查**：
  - 支持展示 JMComic 云端 `folder_list` 收藏夹切换、排序切换（`收藏时间 mr` / `更新时间 mp`）及分页加载，以及 E-Hentai / ExHentai 全部分组与 `favcat 0..9` 云端收藏夹；
  - 整合探索/搜索/书架顶栏快捷排版与线路面板，并在设置中提供「关于」页面与 GitHub Release 版本更新检查。

### Fixed
- **云端收藏自动同步与缓存**：进入书架「云端收藏」标签页时自动拉取并按账号与收藏夹缓存结果，切换页面不再要求每次手动同步；同时保留下拉刷新与手动同步按钮，并在账号或里站配置变更时自动失效缓存。
- **E-Hentai 论坛账密登录**：修复 Dio 开启 `followRedirects: true` 时丢失 302 重定向链中的 `Set-Cookie` 问题；登录流程现先请求登录页获取会话 Cookie，再以手动重定向循环收集每一跳的 `ipb_member_id` / `ipb_pass_hash`，随后探测 `sk` 与 `igneous`，并在触发 CAPTCHA 人机验证时给出明确提示与 Cookie 登录跳转入口（不再在缺失有效 Cookie 时误报登录成功）。
