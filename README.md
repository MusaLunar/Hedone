<div align="center">
  <img src="assets/images/logo.png" alt="Hedone Logo" width="128" height="128" />
  <h1>Hedone</h1>
  <p>基于 Flutter 与 Material Design 3 构建的 JMComic3 × 哔咔漫画（Bika）× E-Hentai/ExHentai 三源漫画阅读器</p>
  <p>
    <a href="LICENSE">AGPL-3.0 License</a> ·
    <a href="CHANGELOG.md">Changelog</a>
  </p>
</div>

---

## ✨ 主要特性

### 三源聚合与网络加速
- **三源统一架构（JMComic → Bika → E-Hentai）**：
  - **JMComic3**：动态线路发现、AES/MD5 请求加解密、章节切片拼图反混淆（支持不同 `aid` 区间与 GIF 跳过）、推荐榜与周榜分类浏览。
  - **哔咔漫画（Bika / PicACG）**：HMAC-SHA256 签名鉴权、每日打卡、排行榜（H24 / D7 / D30）、分类与高级检索、多章节分页、图片多图源域名回退与画质切换（`original` / `high` / `medium` / `low`）。
  - **E-Hentai / ExHentai**：表里站切换、10 位分类掩码过滤（`f_cats`）、热门/关注/排行榜与高级搜索、`showpage` 大图解析及 ExHentai 限流探测；内置优选 Host、域名前置（SNI 绕过）与 DoH 解析直连加速（代理与直连自动协同切换）。
- **多源交错混排与慢源不阻塞**：探索首页提供「多源精选推荐」与「多源最新混排」轮转交错，任一数据源先返回即即时渲染，未就绪源异步补齐并支持单源局部重试。
- **统一线路调控与批量识别**：探索/搜索/书架右上角统一快捷调控面板一站式调节排版列数与各源分流/测速；内置 `JmIdExtractor` 从任意剪贴文本/链接提取去重 JM 车牌号并批量收藏；内置 Mapaler 二进制 EH 标签中文词库。

### 跨源找同本与以图搜本
- **单源漫画跨源找同本**：详情页一键并发检索另外两个漫画源，内置标题修饰语归一化清洗、多候选关键词切换与作者/社团/页数相关性评分。
- **8 引擎以图搜本工作台**：从搜索页或阅读器当前页发起识图，内置 **SauceNAO**、**trace.moe**、**ascii2d**、**IQDB** 应用内直连解析与 Cloudflare 降级引导，同时联动 **搜图bot / Google Lens / Yandex / TinEye**，支持本地选图（含桌面/Android 系统选择器）与图片 URL，识别结果可一键跳回 Hedone 内页。

### 沉浸式阅读器与交互增强
- **4 种阅读模式**：**条漫模式**、**日漫右翻左**、**左翻右**、**双页并排**。
- **按阅读方向智能预加载**：阅读中根据前/后翻页方向后台预加载后续 3–5 页大图（JM 同步预完成拼图反混淆与缓存，EH 提前解析图片链接并预热大图），支持 3 / 4 / 5 页自定义与切章自动取消。
- **双端流畅缩放与滚轮控制**：手机端支持**双击 `2.5×` 平滑缩放/复位**与双指捏合；桌面端修复滚轮逻辑，**普通鼠标滚轮**在条漫自然滚动、在单/双页直接翻页，**`Ctrl + 鼠标滚轮`** 围绕光标位置平滑缩放。
- **实用辅助交互**：
  - **长按保存原图**：阅读中长按任意页面直接保存原图/反混淆后高清图（Android 通过 `MediaStore` 保存至 `Pictures/Hedone`，Windows/桌面端保存至用户 `Pictures/Hedone`）；
  - **Android 音量键翻页**：阅读时支持拦截硬件音量加/减键快捷上下翻页，可在设置中随时开启或关闭；
  - **独立护眼暖色滤镜**：支持独立于夜间亮度遮罩的琥珀暖色护眼滤镜，提供阅读器顶栏一键开关及 10%–85% 暖色强度滑块。

### 界面、系统融合与隐私安全
- **Material Design 3 & Material You 动态取色**：全局内置 **思源黑体（Source Han Sans CN）**，支持悬浮液态玻璃胶囊导航与可折叠侧边栏切换、AMOLED 纯黑与 3 档对比度调节，并原生支持 **Android 12+ 壁纸动态取色**与 **Windows 系统强调色**跟随。
- **应用锁与生物识别**：支持加盐 SHA-256 数字密码与后台自动锁定延迟配置，原生接入 **Android `BiometricPrompt` 指纹/生物识别**与 **Windows Hello**。
- **桌面端与移动端体验打磨**：桌面端横向卡片栏支持鼠标拖拽、`Shift + 滚轮` 与悬停左右箭头按钮；修复了全量图标打包、悬浮通知与底栏防遮挡间距及手机端云端收藏三源切换按钮自适应排版。
- **启动自动检查更新**：应用启动时静默检测 GitHub Releases 新版本并弹窗展示更新日志，支持**忽略此版本**、**稍后提醒**与按当前平台直达下载安装包。

---

## 🛠️ 开发与构建

### 环境要求
- Flutter SDK（当前工程 Dart SDK 约束为 `^3.13.5`）
- Windows：Visual Studio 2022（含桌面 C++ 开发工具链）与 Windows 10/11 SDK
- Android：Android SDK 与 JDK 17+

### 常用命令

```bash
# 安装依赖
flutter pub get

# 静态检查与测试
flutter analyze --no-pub
flutter test -j 1

# 运行桌面或移动端调试版
flutter run -d windows
flutter run -d android

# 打包 Release 版本（保留全量图标字形）
flutter build windows --release --no-tree-shake-icons
flutter build apk --release --no-tree-shake-icons
```

---

## 🙏 致谢与参考项目

本项目的协议实现、交互设计与界面细节参考并学习了以下优秀开源项目（感谢各项目作者与贡献者）：

- [ComicSparks/jasmine](https://github.com/ComicSparks/jasmine) — JMComic 跨平台客户端设计与云端收藏夹交互参考
- [ComicSparks/pikapika](https://github.com/ComicSparks/pikapika) — 哔咔漫画（Bika / PicACG）协议签名、分流与图片加载机制参考
- [xiaojieonly/Ehviewer_CN_SXJ](https://github.com/xiaojieonly/Ehviewer_CN_SXJ) — E-Hentai/ExHentai 解析协议、内置 Hosts / 域名前置直连加速与论坛登录参考
- [Tom6814/JMComic3-APK-NO-Ads](https://github.com/Tom6814/JMComic3-APK-NO-Ads) — JMComic3 线路、签名及图像反混淆逻辑参考
- [delta-comic/delta-comic](https://github.com/delta-comic/delta-comic) — 多源漫画聚合客户端架构参考
- [chen08209/FlClash](https://github.com/chen08209/FlClash) — 悬浮胶囊导航栏、折叠侧边栏与平滑主题过渡动效参考
- [lwhhz/Android-MD3-Knowledge](https://github.com/lwhhz/Android-MD3-Knowledge) — Material Design 3 色彩、排版、间距与对比度规范

---

## 📄 开源协议

本项目基于 [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE) 开源。
