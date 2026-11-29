import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_dependencies.dart';
import '../../../core/theme/hedone_theme.dart';
import '../../../core/theme/md3_tokens.dart';
import '../../../core/update/github_release_checker.dart';
import '../../../core/utils/jm_image_descrambler.dart';
import '../../../data/bika/bika_api_service.dart';
import '../../../data/services/image_search_service.dart';
import '../../../domain/models/reader_models.dart';
import '../../prism/aura_components.dart';
import '../../prism/prism_navigation_dock.dart';
import '../../prism/prism_segmented_control.dart';
import '../../prism/prism_theme_preview.dart';
import '../../widgets/comic_grid_layout.dart';
import '../../widgets/jm_descrambled_image.dart';
import '../../widgets/md3_segmented_list.dart';
import '../../widgets/quick_settings_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.deps,
  });

  final AppDependencies deps;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    widget.deps.store.addListener(_onChanged);
    widget.deps.tagTranslator.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.deps.store.removeListener(_onChanged);
    widget.deps.tagTranslator.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  String _themeModeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.system => '跟随系统',
    ThemeMode.light => '浅色模式',
    ThemeMode.dark => '深色模式',
  };

  void _openSubPage(Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.deps.store;
    final translator = widget.deps.tagTranslator;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pageMargin = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(context).width);
    final bottomInset = PrismBottomInsetScope.of(context);

    return Scaffold(
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            pinned: false,
            title: Text(
              '设置与账号',
              style: Md3Typography.emphasized(theme.textTheme.titleLarge),
            ),
          ),
          SliverPadding(
            padding: EdgeInsetsDirectional.fromSTEB(
              pageMargin,
              MD3Spacing.space100,
              pageMargin,
              MD3Spacing.space400 + bottomInset,
            ),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand Header Card (original uninverted logo.png)
                      SurfaceCard(
                        level: MD3SurfaceLevel.level2,
                        padding: const EdgeInsetsDirectional.all(
                          MD3Spacing.space200,
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                MD3Radius.medium,
                              ),
                              child: Image.asset(
                                'assets/images/logo.png',
                                width: 56,
                                height: 56,
                              ),
                            ),
                            const SizedBox(width: MD3Spacing.space200),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Hedone',
                                    style: Md3Typography.emphasized(
                                      theme.textTheme.titleLarge,
                                    ),
                                  ),
                                  const SizedBox(height: MD3Spacing.space25),
                                  Text(
                                    'JMComic × Bika × E-Hentai 多源 Material Design 3 漫画阅读器',
                                    style:
                                        theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Md3SectionHeader('设置分类'),
                      Md3SegmentedListGroup(
                        children: [
                          Md3ListTile(
                            leading: const Icon(Icons.palette_outlined),
                            title: const Text('外观与排版'),
                            subtitle: Text(
                              '${_themeModeLabel(store.themeMode)} · 排版 ${gridColumnsLabel(store.gridColumns)} · ${store.floatingNavBar ? "悬浮导航" : "侧边栏"}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _AppearanceSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            leading: const Icon(Icons.menu_book_outlined),
                            title: const Text('阅读器与历史'),
                            subtitle: Text(
                              '${store.defaultReaderMode.label} · 默认亮度 ${(store.readerBrightness * 100).round()}%',
                              style: Md3Typography.tabularFigures(null),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _ReaderSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            leading: const Icon(Icons.dns_outlined),
                            title: const Text('JMComic 专线与账号'),
                            subtitle: Text(
                              store.isJmLoggedIn
                                  ? '已登录 ${store.jmUsername} · ${store.jmApiHost}'
                                  : '未登录 · ${store.jmApiHost}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _JmSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            leading: const Icon(Icons.pets_outlined),
                            title: const Text('哔咔漫画 (Bika) 与账号'),
                            subtitle: Text(
                              store.isBikaLoggedIn
                                  ? '已登录 ${store.bikaNickname.isNotEmpty ? store.bikaNickname : store.bikaEmail} · 分流 ${store.bikaChannel}'
                                  : '未登录 · 分流 ${store.bikaChannel}',
                              style: Md3Typography.tabularFigures(null),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _BikaSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            leading: const Icon(Icons.translate_rounded),
                            title: const Text('E-Hentai / ExHentai 与标签汉化'),
                            subtitle: Text(
                              '${store.isEhLoggedIn ? "UID ${store.ehMemberId}" : "未登录"} · 词库 ${translator.entryCount} 条',
                              style: Md3Typography.tabularFigures(null),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _EhSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            leading: const Icon(Icons.router_outlined),
                            title: const Text('网络代理与缓存'),
                            subtitle: Text(
                              store.proxyAddress.isEmpty
                                  ? '直连 · 证书校验${store.allowBadCertificates ? "已跳过" : "已开启"}'
                                  : '代理 ${store.proxyAddress}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _NetworkCacheSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            leading: const Icon(Icons.image_search_rounded),
                            title: const Text('以图搜本与识图配置'),
                            subtitle: Text(
                              store.sauceNaoApiKey.isEmpty
                                  ? 'SauceNAO 匿名模式 · 支持 8 引擎联动'
                                  : '已配置 SauceNAO API Key · 支持 8 引擎联动',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _ImageSearchSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            key: const Key('settings_app_lock_tile'),
                            leading: const Icon(Icons.lock_outline_rounded),
                            title: const Text('隐私与应用锁'),
                            subtitle: Text(
                              store.appLockEnabled
                                  ? (store.appLockUseBiometrics
                                      ? '已开启 · 支持指纹 / 生物识别'
                                      : '已开启 · 数字密码锁定')
                                  : '未开启 · 可设置密码与指纹解锁',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _AppLockSettingsPage(deps: widget.deps),
                            ),
                          ),
                          Md3ListTile(
                            leading: const Icon(Icons.info_outline_rounded),
                            title: const Text('关于'),
                            subtitle: Text(
                              'Hedone v$kAppVersion · $kAppLicense · 检查更新',
                              style: Md3Typography.tabularFigures(null),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openSubPage(
                              _AboutSettingsPage(deps: widget.deps),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSubPageScaffold extends StatelessWidget {
  const _SettingsSubPageScaffold({
    required this.title,
    required this.listenable,
    required this.builder,
  });

  final String title;
  final Listenable listenable;
  final List<Widget> Function(BuildContext context) builder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pageMargin = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(context).width);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: Text(
              title,
              style: Md3Typography.emphasized(theme.textTheme.titleLarge),
            ),
          ),
          body: ListView(
            padding: EdgeInsetsDirectional.fromSTEB(
              pageMargin,
              MD3Spacing.space150,
              pageMargin,
              MD3Spacing.space400,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: builder(context),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AppearanceSettingsPage extends StatelessWidget {
  const _AppearanceSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    final store = deps.store;
    final dynamicTheme = deps.dynamicTheme;
    final theme = Theme.of(context);
    final normalizedContrast = store.contrastLevel >= 0.75
        ? 1.0
        : (store.contrastLevel >= 0.25 ? 0.5 : 0.0);
    final mergedListenable = Listenable.merge([store, dynamicTheme]);

    return _SettingsSubPageScaffold(
      title: '外观与排版',
      listenable: mergedListenable,
      builder: (context) {
        final dynamicSeed = dynamicTheme.seedColor;
        final activeSeed = (store.useDynamicColor && dynamicSeed != null)
            ? dynamicSeed
            : HedoneTheme.seedColorFromId(store.themeSeedId);
        return [
          SurfaceCard(
            level: MD3SurfaceLevel.level1,
            padding: const EdgeInsetsDirectional.all(MD3Spacing.space200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('主题模式', style: theme.textTheme.labelLarge),
                const SizedBox(height: Md3Spacing.s8),
                PrismThemeModePicker(
                  value: store.themeMode,
                  seedColor: activeSeed,
                  amoledBlack: store.amoledBlack,
                  contrastLevel: store.contrastLevel,
                  floatingNavBar: store.floatingNavBar,
                  onChanged: store.setThemeMode,
                ),
                const SizedBox(height: Md3Spacing.s16),
                Text('对比度档位', style: theme.textTheme.labelLarge),
                const SizedBox(height: Md3Spacing.s8),
                PrismSegmentedControl<double>(
                  value: normalizedContrast,
                  onChanged: store.setContrastLevel,
                  segments: const [
                    (0.0, '标准'),
                    (0.5, '中等'),
                    (1.0, '高'),
                  ],
                ),
                const Divider(height: Md3Spacing.s24),
                Text('网格排版列数', style: theme.textTheme.labelLarge),
                const SizedBox(height: Md3Spacing.s4),
                Text(
                  '可选择 2 至 5 列显示探索、搜索与书架漫画网格，或设为自动适配',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: Md3Spacing.s8),
                Wrap(
                  spacing: Md3Spacing.s8,
                  runSpacing: Md3Spacing.s8,
                  children: kGridColumnOptions.map((cols) {
                    return ChoiceChip(
                      selected: store.gridColumns == cols,
                      label: Text(gridColumnsLabel(cols)),
                      onSelected: (_) => store.setGridColumns(cols),
                    );
                  }).toList(),
                ),
                const Divider(height: Md3Spacing.s24),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('悬浮胶囊导航栏'),
                  subtitle: const Text(
                    '开启时使用液态玻璃悬浮胶囊导航，宽屏关闭后切换为侧边栏',
                  ),
                  value: store.floatingNavBar,
                  onChanged: store.setFloatingNavBar,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('AMOLED 纯黑背景'),
                  value: store.amoledBlack,
                  onChanged: store.setAmoledBlack,
                ),
                SwitchListTile(
                  key: const Key('dynamic_color_switch'),
                  contentPadding: EdgeInsets.zero,
                  secondary: dynamicSeed != null
                      ? CircleAvatar(
                          radius: 12,
                          backgroundColor: dynamicSeed,
                        )
                      : null,
                  title: const Text('Material You 动态取色'),
                  subtitle: Text(
                    dynamicTheme.isSupported && dynamicSeed != null
                        ? '已读取系统强调色，自动随壁纸或系统主题色生成配色'
                        : '当前系统未返回动态配色（Android 12+ 与 Windows 支持），开启后将回退至预设色',
                  ),
                  value: store.useDynamicColor,
                  onChanged: (enabled) async {
                    if (enabled && dynamicSeed == null) {
                      await dynamicTheme.refresh();
                    }
                    await store.setUseDynamicColor(enabled);
                  },
                ),
                const SizedBox(height: Md3Spacing.s8),
                Text('Material 3 主题色', style: theme.textTheme.labelLarge),
                const SizedBox(height: Md3Spacing.s8),
                Wrap(
                  spacing: Md3Spacing.s8,
                  runSpacing: Md3Spacing.s8,
                  children: HedoneTheme.presets.map((preset) {
                    return ChoiceChip(
                      selected:
                          !store.useDynamicColor &&
                          store.themeSeedId == preset.id,
                      avatar: CircleAvatar(backgroundColor: preset.color),
                      label: Text(preset.name),
                      onSelected: (_) async {
                        if (store.useDynamicColor) {
                          await store.setUseDynamicColor(false);
                        }
                        await store.setThemeSeedId(preset.id);
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ];
      },
    );
  }
}

class _ReaderSettingsPage extends StatelessWidget {
  const _ReaderSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    final store = deps.store;
    final theme = Theme.of(context);

    return _SettingsSubPageScaffold(
      title: '阅读器与历史',
      listenable: store,
      builder: (context) => [
        SurfaceCard(
          level: MD3SurfaceLevel.level1,
          padding: const EdgeInsetsDirectional.all(MD3Spacing.space200),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('默认阅读模式', style: theme.textTheme.labelLarge),
                const SizedBox(height: Md3Spacing.s8),
                Wrap(
                  spacing: Md3Spacing.s8,
                  runSpacing: Md3Spacing.s8,
                  children: ReaderMode.values.map((m) {
                    return ChoiceChip(
                      selected: store.defaultReaderMode == m,
                      label: Text(m.label),
                      onSelected: (_) => store.setDefaultReaderMode(m),
                    );
                  }).toList(),
                ),
                const Divider(height: Md3Spacing.s24),
                Row(
                  children: [
                    Text('默认阅读亮度', style: theme.textTheme.labelLarge),
                    const Spacer(),
                    Text(
                      '${(store.readerBrightness * 100).round()}%',
                      style: Md3Typography.tabularFigures(
                        theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: store.readerBrightness,
                  min: 0.2,
                  max: 1.0,
                  divisions: 16,
                  onChanged: store.setReaderBrightness,
                ),
                const Divider(height: Md3Spacing.s24),
                Text('智能预加载后续页数', style: theme.textTheme.labelLarge),
                const SizedBox(height: Md3Spacing.s4),
                Text(
                  '按当前阅读方向后台预加载后续大图（长按阅读页可直接保存原图）',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: Md3Spacing.s8),
                PrismSegmentedControl<int>(
                  value: store.readerPreloadCount,
                  onChanged: store.setReaderPreloadCount,
                  segments: const [
                    (3, '3 页'),
                    (4, '4 页'),
                    (5, '5 页'),
                  ],
                ),
                const Divider(height: Md3Spacing.s24),
                SwitchListTile(
                  key: const Key('settings_eye_care_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('护眼暖色滤镜'),
                  subtitle: const Text('独立叠加琥珀暖色滤镜，减轻夜间白底刺眼感'),
                  value: store.readerEyeCareEnabled,
                  onChanged: store.setReaderEyeCareEnabled,
                ),
                if (store.readerEyeCareEnabled) ...[
                  Row(
                    children: [
                      Text('暖色滤镜强度', style: theme.textTheme.labelLarge),
                      const Spacer(),
                      Text(
                        '${(store.readerEyeCareStrength * 100).round()}%',
                        style: Md3Typography.tabularFigures(
                          theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: store.readerEyeCareStrength,
                    min: 0.1,
                    max: 0.85,
                    onChanged: store.setReaderEyeCareStrength,
                  ),
                ],
                SwitchListTile(
                  key: const Key('settings_volume_key_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('音量键翻页'),
                  subtitle: const Text('阅读时使用设备音量+/-键切换上/下一页'),
                  value: store.readerVolumeKeyTurn,
                  onChanged: store.setReaderVolumeKeyTurn,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('记录阅读历史与页码进度'),
                  value: store.keepHistory,
                  onChanged: store.setKeepHistory,
                ),
              ],
            ),
        ),
      ],
    );
  }
}

class _JmSettingsPage extends StatelessWidget {
  const _JmSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    final store = deps.store;

    return _SettingsSubPageScaffold(
      title: 'JMComic 专线与账号',
      listenable: store,
      builder: (context) => [
        Md3SegmentedListGroup(
          children: [
            Md3ListTile(
              leading: const Icon(Icons.speed_rounded),
              title: const Text('API 线路切换与测速'),
              subtitle: Text('当前线路：${store.jmApiHost}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showJmHostSpeedDialog(context, deps),
            ),
            Md3ListTile(
              leading: const Icon(Icons.network_check_rounded),
              title: const Text('图片 CDN 测速与择优'),
              subtitle: Text(
                '当前图源 ${store.jmImgShunt} · ${store.jmImgHost}',
                style: Md3Typography.tabularFigures(null),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showJmImgSpeedDialog(context, deps),
            ),
            Md3ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('图片 CDN 分流'),
              subtitle: Text(
                '图源 ${store.jmImgShunt} · ${store.jmImgHost}',
                style: Md3Typography.tabularFigures(null),
              ),
              trailing: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: store.jmImgShunt,
                  items: const [1, 2, 3, 4]
                      .map(
                        (i) => DropdownMenuItem(
                          value: i,
                          child: Text('图源$i'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) async {
                    if (v != null) {
                      await store.setJmNetwork(imgShunt: v);
                      await deps.jmApi.syncSetting(silent: true);
                      clearHedoneImageMemoryCache();
                    }
                  },
                ),
              ),
            ),
            Md3ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: Text(
                store.isJmLoggedIn ? '已登录：${store.jmUsername}' : '登录 JMComic 账号',
              ),
              subtitle: const Text('支持同步云端收藏与发表评论'),
              trailing: store.isJmLoggedIn
                  ? TextButton(
                      onPressed: store.clearJmAuth,
                      child: const Text('退出'),
                    )
                  : const Icon(Icons.chevron_right),
              onTap: store.isJmLoggedIn
                  ? null
                  : () => _showJmLoginDialog(context, deps),
            ),
          ],
        ),
      ],
    );
  }
}

class _BikaSettingsPage extends StatelessWidget {
  const _BikaSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    final store = deps.store;
    final channelLabel = BikaApiService.channels
        .firstWhere(
          (c) => c.$1 == store.bikaChannel,
          orElse: () => BikaApiService.channels[1],
        )
        .$2;
    final qualityLabel = BikaApiService.imageQualities
        .firstWhere(
          (q) => q.$1 == store.bikaImageQuality,
          orElse: () => BikaApiService.imageQualities.first,
        )
        .$2;
    final imageHostLabel = BikaApiService.imageSwitchHosts
        .firstWhere(
          (h) => h.$1 == store.bikaImageHost,
          orElse: () => BikaApiService.imageSwitchHosts.first,
        )
        .$2;

    return _SettingsSubPageScaffold(
      title: '哔咔漫画 (Bika) 与账号',
      listenable: store,
      builder: (context) => [
        Md3SegmentedListGroup(
          children: [
            Md3ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: Text(
                store.isBikaLoggedIn
                    ? '已登录：${store.bikaNickname.isNotEmpty ? store.bikaNickname : store.bikaEmail}'
                    : '登录哔咔漫画账号',
              ),
              subtitle: Text(
                store.isBikaLoggedIn
                    ? (store.bikaEmail.isNotEmpty
                        ? store.bikaEmail
                        : 'Token 已持久化，支持云端收藏与评论')
                    : '登录后可访问排行榜、分类、高级搜索及云端收藏',
              ),
              trailing: store.isBikaLoggedIn
                  ? TextButton(
                      onPressed: deps.bikaApi.signOut,
                      child: const Text('退出'),
                    )
                  : const Icon(Icons.chevron_right),
              onTap: store.isBikaLoggedIn
                  ? null
                  : () => _showBikaLoginDialog(context, deps),
            ),
            if (store.isBikaLoggedIn)
              Md3ListTile(
                leading: const Icon(Icons.verified_outlined),
                title: const Text('每日打卡 / 同步用户信息'),
                subtitle: const Text('向哔咔服务器提交每日签到并刷新昵称'),
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      final msg = await deps.bikaApi.punchIn();
                      try {
                        await deps.bikaApi.fetchProfile();
                      } catch (_) {}
                      messenger.showSnackBar(SnackBar(content: Text(msg)));
                    } catch (e) {
                      messenger.showSnackBar(
                        SnackBar(content: Text('打卡失败：$e')),
                      );
                    }
                  },
                  child: const Text('立即打卡'),
                ),
              ),
            Md3ListTile(
              leading: const Icon(Icons.hub_outlined),
              title: const Text('API 分流线路'),
              subtitle: Text('当前选择：$channelLabel (channel=${store.bikaChannel})'),
              trailing: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: BikaApiService.channels
                          .any((c) => c.$1 == store.bikaChannel)
                      ? store.bikaChannel
                      : '2',
                  items: BikaApiService.channels
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.$1,
                          child: Text(c.$2),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      store.setBikaNetwork(channel: v);
                    }
                  },
                ),
              ),
            ),
            Md3ListTile(
              leading: const Icon(Icons.high_quality_outlined),
              title: const Text('图片画质档位'),
              subtitle: Text('当前档位：$qualityLabel (${store.bikaImageQuality})'),
              trailing: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: BikaApiService.imageQualities
                          .any((q) => q.$1 == store.bikaImageQuality)
                      ? store.bikaImageQuality
                      : 'original',
                  items: BikaApiService.imageQualities
                      .map(
                        (q) => DropdownMenuItem(
                          value: q.$1,
                          child: Text(q.$2),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      store.setBikaNetwork(imageQuality: v);
                    }
                  },
                ),
              ),
            ),
            Md3ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('图片图床分流'),
              subtitle: Text(
                store.bikaImageHost.isEmpty
                    ? '当前：$imageHostLabel (跟随接口返回)'
                    : '当前：$imageHostLabel (${store.bikaImageHost})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: BikaApiService.imageSwitchHosts
                          .any((h) => h.$1 == store.bikaImageHost)
                      ? store.bikaImageHost
                      : '',
                  items: BikaApiService.imageSwitchHosts
                      .map(
                        (h) => DropdownMenuItem(
                          value: h.$1,
                          child: Text(h.$2),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      store.setBikaNetwork(imageHost: v);
                      clearHedoneImageMemoryCache();
                    }
                  },
                ),
              ),
            ),
            Md3ListTile(
              leading: const Icon(Icons.language_outlined),
              title: const Text('自定义哔咔 API 域名'),
              subtitle: Text(store.bikaApiHost),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _showBikaApiHostDialog(context, deps),
            ),
            Md3ListTile(
              leading: const Icon(Icons.network_check_rounded),
              title: const Text('测试哔咔连通性'),
              subtitle: Text(
                store.proxyAddress.isNotEmpty
                    ? '当前走 HTTP 代理：${store.proxyAddress}'
                    : '当前走直连/分流 ${store.bikaChannel}',
              ),
              trailing: const Icon(Icons.play_arrow_rounded),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                messenger.showSnackBar(
                  const SnackBar(content: Text('正在检测哔咔服务器连通性...')),
                );
                final res = await deps.bikaApi.probeConnectivity();
                if (!context.mounted) return;
                messenger.hideCurrentSnackBar();
                messenger.showSnackBar(SnackBar(content: Text(res.message)));
              },
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _showBikaLoginDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final emailCtrl = TextEditingController(text: deps.store.bikaEmail);
  final passCtrl = TextEditingController();
  var busy = false;
  String? errMsg;

  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('登录哔咔漫画账号'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: emailCtrl,
                      decoration: const InputDecoration(
                        labelText: '账号 / 邮箱',
                      ),
                    ),
                    const SizedBox(height: MD3Spacing.space125),
                    TextField(
                      controller: passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: '密码'),
                    ),
                    if (errMsg != null) ...[
                      const SizedBox(height: MD3Spacing.space100),
                      Text(
                        errMsg!,
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setDialogState(() {
                            busy = true;
                            errMsg = null;
                          });
                          try {
                            await deps.bikaApi.signIn(
                              email: emailCtrl.text,
                              password: passCtrl.text,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                          } catch (e) {
                            setDialogState(() {
                              busy = false;
                              errMsg = e.toString();
                            });
                          }
                        },
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('登录'),
                ),
              ],
            );
          },
        );
      },
    );
  } finally {
    emailCtrl.dispose();
    passCtrl.dispose();
  }
}

Future<void> _showBikaApiHostDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final ctrl = TextEditingController(text: deps.store.bikaApiHost);
  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('哔咔 API 服务器地址'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'API 基础地址',
            hintText: 'https://picaapi.picacomic.com',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => storeResetHost(ctx, deps),
            child: const Text('恢复默认'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final next = ctrl.text.trim();
              if (next.isNotEmpty) {
                await deps.store.setBikaNetwork(apiHost: next);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  } finally {
    ctrl.dispose();
  }
}

Future<void> storeResetHost(BuildContext ctx, AppDependencies deps) async {
  await deps.store.setBikaNetwork(apiHost: BikaApiService.defaultApiHost);
  if (ctx.mounted) Navigator.pop(ctx);
}

class _EhSettingsPage extends StatelessWidget {
  const _EhSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    final store = deps.store;
    final translator = deps.tagTranslator;
    const switchTilePadding = EdgeInsetsDirectional.only(
      start: MD3Spacing.space200,
      end: MD3Spacing.space300,
      top: MD3Spacing.space50,
      bottom: MD3Spacing.space50,
    );

    return _SettingsSubPageScaffold(
      title: 'E-Hentai / ExHentai 与标签',
      listenable: Listenable.merge([store, translator]),
      builder: (context) => [
        Md3SegmentedListGroup(
          children: [
            SwitchListTile(
              contentPadding: switchTilePadding,
              secondary: const Icon(Icons.visibility_outlined),
              title: const Text('启用 ExHentai 里站'),
              subtitle: Text(
                store.isEhLoggedIn
                    ? '已配置账号 Cookie'
                    : '需要先配置 Cookie（包含 igneous）',
              ),
              value: store.ehUseExHentai,
              onChanged: (v) {
                if (v && !store.isEhLoggedIn) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('请先配置 E-Hentai Cookie')),
                  );
                  return;
                }
                store.setEhUseExHentai(v);
              },
            ),
            Md3ListTile(
              leading: const Icon(Icons.cookie_outlined),
              title: Text(
                store.isEhLoggedIn
                    ? 'Cookie 已配置 (UID: ${store.ehMemberId})'
                    : 'Cookie 登录',
                style: Md3Typography.tabularFigures(null),
              ),
              subtitle: const Text(
                '输入 ipb_member_id / ipb_pass_hash / igneous',
              ),
              trailing: store.isEhLoggedIn
                  ? TextButton(
                      onPressed: store.clearEhCookies,
                      child: const Text('清除'),
                    )
                  : const Icon(Icons.chevron_right),
              onTap: () => _showEhCookieDialog(context, deps),
            ),
            Md3ListTile(
              leading: const Icon(Icons.login_rounded),
              title: const Text('论坛账号密码登录'),
              subtitle: const Text('通过 forums.e-hentai.org 获取登录 Cookie'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _showEhPasswordLoginDialog(context, deps),
            ),
            SwitchListTile(
              contentPadding: switchTilePadding,
              secondary: const Icon(Icons.translate_rounded),
              title: const Text('E-Hentai 标签中文翻译'),
              value: store.translateEhTags,
              onChanged: store.setTranslateEhTags,
            ),
            Md3ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('中文标签词库'),
              subtitle: Text(
                translator.hasDatabase
                    ? '已加载 Mapaler 完整词库 (${translator.entryCount} 条)'
                    : '当前使用内置精选词库 (${translator.entryCount} 条)',
                style: Md3Typography.tabularFigures(null),
              ),
              trailing: translator.isUpdating
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : FilledButton.tonal(
                      onPressed: () async {
                        final ok = await translator.downloadAndUpdate(
                          deps.httpClient.dio,
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? '标签词库更新成功 (${translator.entryCount} 条)'
                                    : '更新失败: ${translator.lastError ?? ""}',
                              ),
                            ),
                          );
                        }
                      },
                      child: const Text('更新词库'),
                    ),
            ),
          ],
        ),
        const SizedBox(height: MD3Spacing.space150),
        const Md3SectionHeader('网络加速 (Built-in Hosts / DoH)'),
        Md3SegmentedListGroup(
          children: [
            SwitchListTile(
              contentPadding: switchTilePadding,
              secondary: const Icon(Icons.bolt_rounded),
              title: const Text('启用 E-Hentai / ExHentai 网络加速'),
              subtitle: Text(
                store.proxyAddress.isNotEmpty
                    ? '当前已配置 HTTP 代理，代理请求将优先于直连加速'
                    : '直连模式下通过内置优选 IP 与自定义 SNI 握手加速',
              ),
              value: store.ehEnableAcceleration,
              onChanged: (v) =>
                  store.setEhAccelerationConfig(enableAcceleration: v),
            ),
            SwitchListTile(
              contentPadding: switchTilePadding,
              secondary: const Icon(Icons.shield_outlined),
              title: const Text('SNI 绕过 (Domain Fronting)'),
              subtitle: const Text('使用优选 IP 与匿名化 SNI 握手，仍保留 Host 请求头'),
              value: store.ehDomainFronting,
              onChanged: store.ehEnableAcceleration
                  ? (v) => store.setEhAccelerationConfig(domainFronting: v)
                  : null,
            ),
            SwitchListTile(
              contentPadding: switchTilePadding,
              secondary: const Icon(Icons.dns_outlined),
              title: const Text('DoH 解析回退'),
              subtitle: const Text('内置 IP 失败或未收录域名时尝试 DNS over HTTPS 解析'),
              value: store.ehEnableDoh,
              onChanged: store.ehEnableAcceleration
                  ? (v) => store.setEhAccelerationConfig(enableDoh: v)
                  : null,
            ),
            Md3ListTile(
              leading: const Icon(Icons.radar_rounded),
              title: const Text('E-Hentai 线路测速与择优'),
              subtitle: Text(
                store.proxyAddress.isNotEmpty
                    ? '当前状态：代理优先 (${store.proxyAddress})'
                    : (store.ehEnableAcceleration
                        ? (store.ehPreferredHosts.isNotEmpty
                            ? '直连加速已启用 · 已固定 ${store.ehPreferredHosts.length} 个优选节点'
                            : '直连加速已启用 · 自动择优')
                        : '当前状态：已关闭'),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showEhAccelerationProbeDialog(context, deps),
            ),
          ],
        ),
      ],
    );
  }
}

class _NetworkCacheSettingsPage extends StatelessWidget {
  const _NetworkCacheSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    final store = deps.store;
    const switchTilePadding = EdgeInsetsDirectional.only(
      start: MD3Spacing.space200,
      end: MD3Spacing.space300,
      top: MD3Spacing.space50,
      bottom: MD3Spacing.space50,
    );

    return _SettingsSubPageScaffold(
      title: '网络代理与缓存',
      listenable: store,
      builder: (context) => [
        Md3SegmentedListGroup(
          children: [
            Md3ListTile(
              leading: const Icon(Icons.router_outlined),
              title: const Text('HTTP 代理'),
              subtitle: Text(
                store.proxyAddress.isEmpty
                    ? '直连（未配置代理）'
                    : store.proxyAddress,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _showProxyDialog(context, deps),
            ),
            SwitchListTile(
              contentPadding: switchTilePadding,
              secondary: const Icon(Icons.security_outlined),
              title: const Text('忽略 TLS/HTTPS 证书校验'),
              subtitle: const Text('用于兼容自签名代理或 CDN 镜像节点'),
              value: store.allowBadCertificates,
              onChanged: (v) =>
                  store.setNetworkConfig(allowBadCertificates: v),
            ),
            Md3ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: const Text('清理图片缓存'),
              subtitle: const Text('清除内存及 JM 反混淆磁盘缓存'),
              onTap: () async {
                clearHedoneImageMemoryCache();
                final bytes = await JmImageDescrambler.clearCache();
                if (context.mounted) {
                  final mb = (bytes / (1024 * 1024)).toStringAsFixed(2);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已清理图片缓存 ($mb MB)')),
                  );
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _AboutSettingsPage extends StatefulWidget {
  const _AboutSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  State<_AboutSettingsPage> createState() => _AboutSettingsPageState();
}

class _AboutSettingsPageState extends State<_AboutSettingsPage> {
  bool _checking = false;
  UpdateCheckResult? _result;

  Future<void> _checkUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    final checker = GithubReleaseChecker(widget.deps.httpClient.dio);
    final res = await checker.checkLatestRelease();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = res;
    });
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    var launched = false;
    if (uri != null) {
      try {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        launched = false;
      }
    }
    if (!launched && mounted) {
      await Clipboard.setData(ClipboardData(text: rawUrl));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已复制链接到剪贴板：$rawUrl')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pageMargin = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(context).width);
    final res = _result;
    final release = res?.release;

    final (String statusLabel, AuraStatusTone statusTone, bool livePulse) =
        _checking
            ? ('正在检查更新', AuraStatusTone.info, true)
            : switch (res?.status) {
                null => ('当前 v$kAppVersion', AuraStatusTone.neutral, false),
                UpdateCheckStatus.upToDate => (
                    '已是最新版本',
                    AuraStatusTone.ok,
                    false,
                  ),
                UpdateCheckStatus.updateAvailable => (
                    '发现新版本 ${release?.tagName ?? ""}',
                    AuraStatusTone.warning,
                    false,
                  ),
                UpdateCheckStatus.noRelease => (
                    '暂无正式 Release',
                    AuraStatusTone.neutral,
                    false,
                  ),
                UpdateCheckStatus.error => (
                    '检查失败',
                    AuraStatusTone.error,
                    false,
                  ),
              };

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '关于',
          style: Md3Typography.emphasized(theme.textTheme.titleLarge),
        ),
      ),
      body: ListView(
        padding: EdgeInsetsDirectional.fromSTEB(
          pageMargin,
          MD3Spacing.space150,
          pageMargin,
          MD3Spacing.space400,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SurfaceCard(
                    level: MD3SurfaceLevel.level2,
                    padding: const EdgeInsetsDirectional.all(
                      MD3Spacing.space250,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                MD3Radius.large,
                              ),
                              child: Image.asset(
                                'assets/images/logo.png',
                                width: 64,
                                height: 64,
                              ),
                            ),
                            const SizedBox(width: MD3Spacing.space200),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Hedone',
                                    style: Md3Typography.emphasized(
                                      theme.textTheme.headlineSmall,
                                    ),
                                  ),
                                  const SizedBox(height: MD3Spacing.space75),
                                  Wrap(
                                    spacing: MD3Spacing.space100,
                                    runSpacing: MD3Spacing.space50,
                                    children: [
                                      StatusBadge(
                                        label: 'v$kAppVersion',
                                        tone: AuraStatusTone.info,
                                      ),
                                      const StatusBadge(
                                        label: kAppLicense,
                                        tone: AuraStatusTone.neutral,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: MD3Spacing.space150),
                        Text(
                          'JMComic × Bika × E-Hentai 三源漫画阅读器，提供多源交错聚合浏览、跨源找同本、以图搜本、图片切片反混淆、多模式智能预加载阅读及本地/云端收藏管理。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: MD3Spacing.space250),
                  PageSection(
                    title: '版本更新',
                    child: SurfaceCard(
                      level: MD3SurfaceLevel.level1,
                      padding: const EdgeInsetsDirectional.all(
                        MD3Spacing.space200,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'GitHub Releases 更新检查',
                                  style: Md3Typography.emphasized(
                                    theme.textTheme.titleSmall,
                                  ),
                                ),
                              ),
                              StatusBadge(
                                label: statusLabel,
                                tone: statusTone,
                                livePulse: livePulse,
                              ),
                            ],
                          ),
                          const SizedBox(height: MD3Spacing.space100),
                          if (res == null && !_checking)
                            Text(
                              '点击下方按钮向 GitHub 仓库查询最新正式版本，请求自动复用当前 HTTP 代理配置。',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            )
                          else if (res?.status == UpdateCheckStatus.upToDate)
                            Text(
                              '当前已安装最新正式版本（${release?.tagName ?? kAppVersion}）。',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            )
                          else if (res?.status ==
                                  UpdateCheckStatus.updateAvailable &&
                              release != null) ...[
                            Text(
                              release.title,
                              style: Md3Typography.emphasized(
                                theme.textTheme.bodyMedium,
                              ),
                            ),
                            if (release.preferredAssetNameForCurrentPlatform !=
                                null) ...[
                              const SizedBox(height: MD3Spacing.space50),
                              Text(
                                release.preferredAssetSizeForCurrentPlatform !=
                                        null
                                    ? '安装包：${release.preferredAssetNameForCurrentPlatform} (${(release.preferredAssetSizeForCurrentPlatform! / (1024 * 1024)).toStringAsFixed(1)} MB)'
                                    : '安装包：${release.preferredAssetNameForCurrentPlatform}',
                                style: theme.textTheme.labelMedium
                                    ?.copyWith(color: cs.primary)
                                    .tabular,
                              ),
                            ],
                            const SizedBox(height: MD3Spacing.space100),
                            SurfaceCard(
                              level: MD3SurfaceLevel.level2,
                              cornerRadius: MD3Radius.medium,
                              padding: const EdgeInsetsDirectional.all(
                                MD3Spacing.space150,
                              ),
                              child: Text(
                                release.body.isNotEmpty
                                    ? release.body
                                    : '该版本未填写更新日志，请前往 GitHub 查看详情。',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ] else if (res?.status == UpdateCheckStatus.noRelease)
                            Text(
                              '当前仓库（$kGithubRepoUrl）尚未发布正式 Release，请稍后再试或直接前往仓库查看代码提交动态。',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            )
                          else if (res?.status == UpdateCheckStatus.error)
                            Text(
                              '${res?.errorMessage ?? "网络异常"}，可检查网络连接或前往「网络代理与缓存」配置代理后重试。',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.error,
                              ),
                            ),
                          const SizedBox(height: MD3Spacing.space200),
                          if (res?.status ==
                                  UpdateCheckStatus.updateAvailable &&
                              release != null) ...[
                            FluidButton(
                              key: const Key('about_download_update_button'),
                              label:
                                  release.preferredDownloadUrlForCurrentPlatform !=
                                          release.htmlUrl
                                      ? '下载新版本安装包'
                                      : '前往 GitHub 下载',
                              icon: Icons.download_rounded,
                              variant: FluidButtonVariant.filled,
                              expanded: true,
                              onPressed: () => _openExternalUrl(
                                release.preferredDownloadUrlForCurrentPlatform,
                              ),
                            ),
                            const SizedBox(height: MD3Spacing.space100),
                            Row(
                              children: [
                                Expanded(
                                  child: FluidButton(
                                    key: const Key('about_check_update_button'),
                                    label: '重新检查',
                                    icon: Icons.refresh_rounded,
                                    variant: FluidButtonVariant.tonal,
                                    isLoading: _checking,
                                    expanded: true,
                                    onPressed: _checking ? null : _checkUpdate,
                                  ),
                                ),
                                const SizedBox(width: MD3Spacing.space100),
                                Expanded(
                                  child: FluidButton(
                                    label: '查看 Release',
                                    icon: Icons.open_in_new_rounded,
                                    variant: FluidButtonVariant.outlined,
                                    expanded: true,
                                    onPressed: () =>
                                        _openExternalUrl(release.htmlUrl),
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            FluidButton(
                              key: const Key('about_check_update_button'),
                              label: _checking
                                  ? '正在检查...'
                                  : (res?.status == UpdateCheckStatus.error
                                        ? '重新检查'
                                        : '检查更新'),
                              icon: Icons.system_update_rounded,
                              variant: FluidButtonVariant.filled,
                              isLoading: _checking,
                              expanded: true,
                              onPressed: _checking ? null : _checkUpdate,
                            ),
                            if (res?.status == UpdateCheckStatus.noRelease) ...[
                              const SizedBox(height: MD3Spacing.space100),
                              FluidButton(
                                label: '前往 GitHub Releases',
                                icon: Icons.open_in_new_rounded,
                                variant: FluidButtonVariant.outlined,
                                expanded: true,
                                onPressed: () =>
                                    _openExternalUrl(kGithubReleasesPageUrl),
                              ),
                            ],
                          ],
                          const Divider(height: Md3Spacing.s24),
                          ListenableBuilder(
                            listenable: widget.deps.store,
                            builder: (context, _) {
                              final store = widget.deps.store;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SwitchListTile(
                                    key: const Key('auto_check_update_switch'),
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('启动时自动检查更新'),
                                    subtitle: const Text(
                                      '每次打开应用时静默检查 GitHub 最新版本并弹窗提醒',
                                    ),
                                    value: store.autoCheckUpdate,
                                    onChanged: store.setAutoCheckUpdate,
                                  ),
                                  if (store.ignoredUpdateVersion.isNotEmpty)
                                    Padding(
                                      padding:
                                          const EdgeInsetsDirectional.only(
                                            top: MD3Spacing.space75,
                                          ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '已忽略版本 v${store.ignoredUpdateVersion} 的弹窗提醒',
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: () => store
                                                .setIgnoredUpdateVersion(''),
                                            child: const Text('恢复提醒'),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: MD3Spacing.space250),
                  PageSection(
                    title: '项目信息',
                    child: MotionListSection(
                      children: [
                        ActionTile(
                          leading: const Icon(Icons.tag_rounded),
                          title: const Text('当前版本号'),
                          trailing: Text(
                            'v$kAppVersion',
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant)
                                .tabular,
                          ),
                        ),
                        ActionTile(
                          leading: const Icon(Icons.gavel_rounded),
                          title: const Text('开源协议'),
                          subtitle: const Text(
                            'GNU Affero General Public License v3.0',
                          ),
                          trailing: Text(
                            kAppLicense,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        ActionTile.navigation(
                          key: const Key('about_github_repo_tile'),
                          leading: const Icon(Icons.code_rounded),
                          title: const Text('GitHub 仓库'),
                          subtitle: const Text(kGithubRepoUrl),
                          trailing: const Icon(Icons.open_in_new_rounded),
                          onTap: () => _openExternalUrl(kGithubRepoUrl),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> openBikaSettingsPage(
  BuildContext context,
  AppDependencies deps,
) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => _BikaSettingsPage(deps: deps)),
  );
}

Future<void> showSauceNaoApiKeyDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final ctrl = TextEditingController(text: deps.store.sauceNaoApiKey);
  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('配置 SauceNAO API Key'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'SauceNAO API Key（可选）',
                  hintText: '留空则使用匿名查询配额',
                ),
              ),
              const SizedBox(height: MD3Spacing.space100),
              Text(
                '在 saucenao.com 登录后即可在 Account 页面获取免费 API Key，用于提升每日检索配额。',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
        actions: [
          if (deps.store.sauceNaoApiKey.isNotEmpty)
            TextButton(
              onPressed: () async {
                await deps.store.setSauceNaoApiKey('');
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('清除'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              await deps.store.setSauceNaoApiKey(ctrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  } finally {
    ctrl.dispose();
  }
}

class _ImageSearchSettingsPage extends StatelessWidget {
  const _ImageSearchSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    final store = deps.store;
    return _SettingsSubPageScaffold(
      title: '以图搜本与识图配置',
      listenable: store,
      builder: (context) => [
        Md3SegmentedListGroup(
          children: [
            Md3ListTile(
              leading: const Icon(Icons.key_rounded),
              title: const Text('SauceNAO API Key'),
              subtitle: Text(
                store.sauceNaoApiKey.isEmpty
                    ? '未配置（使用匿名查询，配额受限）'
                    : '已配置（长度 ${store.sauceNaoApiKey.length} 位）',
                style: Md3Typography.tabularFigures(null),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showSauceNaoApiKeyDialog(context, deps),
            ),
          ],
        ),
        const SizedBox(height: MD3Spacing.space150),
        const Md3SectionHeader('支持引擎与接入方式'),
        Md3SegmentedListGroup(
          children: ImageSearchEngine.values.map((engine) {
            return Md3ListTile(
              leading: Icon(
                engine.inAppSupported
                    ? Icons.hub_outlined
                    : Icons.open_in_browser_rounded,
              ),
              title: Text(engine.displayName),
              subtitle: Text(engine.homeUrl),
              trailing: StatusBadge(
                label: engine.inAppSupported ? '应用内直连' : '外部浏览器',
                tone: engine.inAppSupported
                    ? AuraStatusTone.info
                    : AuraStatusTone.neutral,
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

Future<void> _showJmLoginDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final userCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  var busy = false;
  String? errMsg;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('登录 JMComic'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(labelText: '用户名 / 邮箱'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '密码'),
                ),
                if (errMsg != null) ...[
                  const SizedBox(height: Md3Spacing.s8),
                  Text(
                    errMsg!,
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDialogState(() {
                          busy = true;
                          errMsg = null;
                        });
                        try {
                          await deps.jmRepo.login(userCtrl.text, passCtrl.text);
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (e) {
                          setDialogState(() {
                            busy = false;
                            errMsg = e.toString();
                          });
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('登录'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<void> _showEhCookieDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final memberCtrl = TextEditingController(text: deps.store.ehMemberId);
  final hashCtrl = TextEditingController(text: deps.store.ehPassHash);
  final igneousCtrl = TextEditingController(text: deps.store.ehIgneous);

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: const Text('E-Hentai Cookie 登录'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: memberCtrl,
                decoration: const InputDecoration(labelText: 'ipb_member_id'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: hashCtrl,
                decoration: const InputDecoration(labelText: 'ipb_pass_hash'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: igneousCtrl,
                decoration: const InputDecoration(
                  labelText: 'igneous（访问 ExHentai 需要）',
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () async {
                    final data = await Clipboard.getData('text/plain');
                    final raw = data?.text ?? '';
                    final mId = RegExp(r'ipb_member_id[=:\s]+([0-9]+)')
                        .firstMatch(raw)
                        ?.group(1);
                    final pHash =
                        RegExp(r'ipb_pass_hash[=:\s]+([0-9a-fA-F]{32})')
                            .firstMatch(raw)
                            ?.group(1);
                    final ign = RegExp(r'igneous[=:\s]+([0-9a-zA-Z]+)')
                        .firstMatch(raw)
                        ?.group(1);
                    if (mId != null) memberCtrl.text = mId;
                    if (pHash != null) hashCtrl.text = pHash;
                    if (ign != null) igneousCtrl.text = ign;
                  },
                  icon: const Icon(Icons.content_paste_go_rounded, size: 18),
                  label: const Text('从剪贴板自动提取'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              await deps.store.setEhCookies(
                memberId: memberCtrl.text,
                passHash: hashCtrl.text,
                igneous: igneousCtrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('保存 Cookie'),
          ),
        ],
      );
    },
  );
}

Future<void> _showEhPasswordLoginDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final userCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  var busy = false;
  String? errMsg;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('E-Hentai 论坛账号登录'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: userCtrl,
                    decoration: const InputDecoration(labelText: '用户名'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: '密码'),
                  ),
                  const SizedBox(height: Md3Spacing.s8),
                  Text(
                    '提示：若当前 IP 触发 E-Hentai 论坛人机验证（CAPTCHA），请改用「配置 Cookie」方式登录。',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  if (errMsg != null) ...[
                    const SizedBox(height: Md3Spacing.s8),
                    Text(
                      errMsg!,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _showEhCookieDialog(context, deps);
                      },
                child: const Text('改用 Cookie'),
              ),
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDialogState(() {
                          busy = true;
                          errMsg = null;
                        });
                        try {
                          final res = await deps.ehApi.signInWithPassword(
                            userCtrl.text,
                            passCtrl.text,
                          );
                          if (res.success) {
                            if (ctx.mounted) Navigator.pop(ctx);
                          } else {
                            setDialogState(() {
                              busy = false;
                              errMsg = res.errorMessage;
                            });
                          }
                        } catch (e) {
                          setDialogState(() {
                            busy = false;
                            errMsg = e.toString();
                          });
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('登录'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<void> _showProxyDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final ctrl = TextEditingController(text: deps.store.proxyAddress);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('HTTP 代理设置'),
      content: TextField(
        controller: ctrl,
        decoration: const InputDecoration(
          labelText: '代理地址（留空则直连）',
          hintText: '例如 127.0.0.1:7890',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () async {
            await deps.store.setNetworkConfig(proxyAddress: ctrl.text);
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

class _AppLockSettingsPage extends StatefulWidget {
  const _AppLockSettingsPage({required this.deps});

  final AppDependencies deps;

  @override
  State<_AppLockSettingsPage> createState() => _AppLockSettingsPageState();
}

class _AppLockSettingsPageState extends State<_AppLockSettingsPage> {
  bool _checkingBio = true;
  bool _biometricsAvailable = false;

  @override
  void initState() {
    super.initState();
    _loadBioAvailability();
  }

  Future<void> _loadBioAvailability() async {
    final available = await widget.deps.appLock.canUseBiometrics();
    if (!mounted) return;
    setState(() {
      _checkingBio = false;
      _biometricsAvailable = available;
    });
  }

  Future<bool> _showSetPinDialog({bool isChange = false}) async {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorMsg;
    var saved = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(isChange ? '修改解锁密码' : '设置应用锁密码'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('app_lock_pin_input'),
                    controller: pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: '输入 4-8 位数字密码',
                    ),
                  ),
                  const SizedBox(height: MD3Spacing.space100),
                  TextField(
                    key: const Key('app_lock_pin_confirm_input'),
                    controller: confirmCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: '再次输入密码确认',
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: MD3Spacing.space75),
                    Text(
                      errorMsg!,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(ctx).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                key: const Key('app_lock_pin_save_button'),
                onPressed: () async {
                  final pin = pinCtrl.text.trim();
                  if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
                    setDialogState(() {
                      errorMsg = '请输入 4 到 8 位数字密码';
                    });
                    return;
                  }
                  if (pin != confirmCtrl.text.trim()) {
                    setDialogState(() {
                      errorMsg = '两次输入的密码不一致';
                    });
                    return;
                  }
                  await widget.deps.store.setAppLockPin(pin);
                  saved = true;
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
    } finally {
      pinCtrl.dispose();
      confirmCtrl.dispose();
    }
    return saved;
  }

  Future<bool> _showVerifyPinDialog() async {
    final pinCtrl = TextEditingController();
    String? errorMsg;
    var verified = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('验证当前密码'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: '请输入当前解锁密码'),
                ),
                if (errorMsg != null)
                  Text(
                    errorMsg!,
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.error,
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  if (widget.deps.store.verifyAppLockPin(pinCtrl.text)) {
                    verified = true;
                    Navigator.pop(ctx);
                  } else {
                    setDialogState(() {
                      errorMsg = '密码错误';
                    });
                  }
                },
                child: const Text('验证'),
              ),
            ],
          ),
        ),
      );
    } finally {
      pinCtrl.dispose();
    }
    return verified;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.deps.store;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return _SettingsSubPageScaffold(
      title: '隐私与应用锁',
      listenable: store,
      builder: (context) => [
        SurfaceCard(
          level: MD3SurfaceLevel.level1,
          padding: const EdgeInsetsDirectional.all(MD3Spacing.space200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                key: const Key('app_lock_enable_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('启用应用锁'),
                subtitle: const Text(
                  '冷启动或从后台切回时要求身份验证后才能继续浏览',
                ),
                value: store.appLockEnabled,
                onChanged: (enable) async {
                  if (enable) {
                    if (!store.hasAppLockPin) {
                      final created = await _showSetPinDialog();
                      if (!created) return;
                    }
                    await store.setAppLockEnabled(true);
                  } else {
                    if (store.hasAppLockPin) {
                      final ok = await _showVerifyPinDialog();
                      if (!ok) return;
                    }
                    await store.setAppLockEnabled(false);
                  }
                },
              ),
              if (store.hasAppLockPin) ...[
                const Divider(height: Md3Spacing.s24),
                Md3ListTile(
                  leading: const Icon(Icons.pin_outlined),
                  title: const Text('修改解锁密码'),
                  subtitle: const Text('重新设置 4-8 位数字密码'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final ok = await _showVerifyPinDialog();
                    if (!ok || !context.mounted) return;
                    final saved = await _showSetPinDialog(isChange: true);
                    if (saved && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('应用锁密码已更新')),
                      );
                    }
                  },
                ),
              ],
              const Divider(height: Md3Spacing.s24),
              SwitchListTile(
                key: const Key('app_lock_biometric_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('指纹 / 生物识别解锁'),
                subtitle: Text(
                  _checkingBio
                      ? '正在检测设备生物识别能力...'
                      : (_biometricsAvailable
                          ? '调用系统指纹或 Windows Hello 进行快速解锁'
                          : '当前设备未配置或不支持系统生物识别'),
                ),
                value: store.appLockUseBiometrics,
                onChanged: !store.appLockEnabled
                    ? null
                    : (enable) async {
                        if (!enable) {
                          await store.setAppLockUseBiometrics(false);
                          return;
                        }
                        final canUse =
                            await widget.deps.appLock.canUseBiometrics();
                        if (!canUse) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('未检测到可用的指纹或 Windows Hello 凭据'),
                              ),
                            );
                          }
                          return;
                        }
                        widget.deps.appLockController
                            .setAuthenticatingBiometric(true);
                        final res = await widget.deps.appLock.authenticate(
                          subtitle: '验证身份以启用指纹 / 生物识别解锁',
                        );
                        widget.deps.appLockController
                            .setAuthenticatingBiometric(false);
                        if (!context.mounted) return;
                        if (res.authenticated) {
                          await store.setAppLockUseBiometrics(true);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已启用指纹 / 生物识别解锁')),
                            );
                          }
                        } else if (res.errorMessage != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(res.errorMessage!)),
                          );
                        }
                      },
              ),
              if (store.appLockEnabled) ...[
                const Divider(height: Md3Spacing.s24),
                Text('后台自动锁定延迟', style: theme.textTheme.labelLarge),
                const SizedBox(height: Md3Spacing.s8),
                PrismSegmentedControl<int>(
                  value: store.appLockTimeoutSeconds,
                  onChanged: store.setAppLockTimeoutSeconds,
                  segments: const [
                    (0, '立即'),
                    (30, '30秒'),
                    (60, '1分钟'),
                    (300, '5分钟'),
                  ],
                ),
                const SizedBox(height: MD3Spacing.space200),
                FluidButton(
                  key: const Key('app_lock_now_button'),
                  label: '立即锁定',
                  icon: Icons.lock_rounded,
                  variant: FluidButtonVariant.tonal,
                  expanded: true,
                  onPressed: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    widget.deps.appLockController.lock();
                  },
                ),
                const SizedBox(height: MD3Spacing.space100),
                Text(
                  '安全提示：解锁密码经随机盐值与 SHA-256 摘要保护后保存于本地，不会以明文形式存储。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
