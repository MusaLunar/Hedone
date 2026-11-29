import 'package:flutter/material.dart';

import '../../../core/app_dependencies.dart';
import '../../../core/theme/md3_tokens.dart';
import '../../../data/bika/bika_repository.dart';
import '../../../data/ehentai/eh_url.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';
import '../../prism/aura_components.dart';
import '../../prism/prism_navigation_dock.dart';
import '../../prism/prism_segmented_control.dart';
import '../../widgets/async_state_view.dart';
import '../../widgets/comic_card.dart';
import '../../widgets/comic_grid_layout.dart';
import '../../widgets/desktop_horizontal_rail.dart';
import '../../widgets/quick_settings_sheet.dart';
import '../detail/comic_detail_screen.dart';
import '../settings/settings_screen.dart';
import 'explore_view_model.dart';
import 'jm_promote_list_screen.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    super.key,
    required this.deps,
    required this.onSearchTag,
    this.onSearchScope,
    required this.onOpenSettings,
  });

  final AppDependencies deps;
  final void Function(ComicSource source, String tagQuery) onSearchTag;
  final void Function(SourceScope scope, String query)? onSearchScope;
  final VoidCallback onOpenSettings;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  late final ExploreViewModel _vm;
  final ScrollController _scrollController = ScrollController();
  late bool _lastBikaLoggedIn;
  late String _lastBikaChannel;
  late String _lastBikaHost;
  late String _lastProxyAddress;

  @override
  void initState() {
    super.initState();
    _vm = ExploreViewModel(deps: widget.deps);
    final store = widget.deps.store;
    _lastBikaLoggedIn = store.isBikaLoggedIn;
    _lastBikaChannel = store.bikaChannel;
    _lastBikaHost = store.bikaApiHost;
    _lastProxyAddress = store.proxyAddress;
    _vm.ensureLoaded();
    _scrollController.addListener(_onScroll);
    store.addListener(_onStoreChanged);
  }

  @override
  void dispose() {
    widget.deps.store.removeListener(_onStoreChanged);
    _scrollController.dispose();
    _vm.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    final store = widget.deps.store;
    final bikaAuthChanged = store.isBikaLoggedIn != _lastBikaLoggedIn;
    final networkChanged =
        store.bikaChannel != _lastBikaChannel ||
        store.bikaApiHost != _lastBikaHost ||
        store.proxyAddress != _lastProxyAddress;
    _lastBikaLoggedIn = store.isBikaLoggedIn;
    _lastBikaChannel = store.bikaChannel;
    _lastBikaHost = store.bikaApiHost;
    _lastProxyAddress = store.proxyAddress;

    if (bikaAuthChanged ||
        (networkChanged &&
            (_vm.scope == SourceScope.bika || _vm.scope == SourceScope.all))) {
      _vm.refresh();
    }
    if (mounted) setState(() {});
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 360) {
      _vm.loadMore();
    }
  }

  void _openDetail(ComicSummary item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComicDetailScreen(
          deps: widget.deps,
          summary: item,
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: Listenable.merge([_vm, widget.deps.store]),
      builder: (context, _) {
        final windowWidth = MediaQuery.sizeOf(context).width;
        final margin = Md3Breakpoints.pageMargin(windowWidth);
        final isCompact = Md3Breakpoints.ofWidth(windowWidth).isCompact;
        final bottomInset = PrismBottomInsetScope.of(context);

        return Scaffold(
          body: Stack(
            children: [
              RefreshIndicator(
                onRefresh: _vm.refresh,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverAppBar(
                      floating: true,
                      snap: true,
                      pinned: false,
                      title: Row(
                        children: [
                          ExcludeSemantics(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(Md3Shapes.small),
                              child: Image.asset(
                                'assets/images/logo.png',
                                width: 28,
                                height: 28,
                              ),
                            ),
                          ),
                          const SizedBox(width: Md3Spacing.s12),
                          Flexible(
                            child: Text(
                              'Hedone',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      actions: [
                        if (isCompact)
                          IconButton(
                            key: const Key('theme_mode_toggle_button'),
                            tooltip: isDark ? '切换浅色模式' : '切换深色模式',
                            onPressed: () => widget.deps.store
                                .toggleDarkLightMode(Theme.of(context).brightness),
                            icon: Icon(
                              isDark
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                            ),
                          ),
                        IconButton(
                          tooltip: '排版与线路设置',
                          onPressed: () => showQuickSettingsSheet(
                            context,
                            widget.deps,
                            onOpenSettings: widget.onOpenSettings,
                          ),
                          icon: const Icon(Icons.tune_rounded),
                        ),
                        IconButton(
                          tooltip: '刷新列表',
                          onPressed: _vm.refresh,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                        const SizedBox(width: Md3Spacing.s4),
                      ],
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          margin,
                          MD3Spacing.space50,
                          margin,
                          MD3Spacing.space100,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Builder(
                              builder: (context) {
                                final compactSegments =
                                    MediaQuery.textScalerOf(context).scale(1.0) >=
                                            1.35 ||
                                        MediaQuery.sizeOf(context).width < 360;
                                return PrismSegmentedControl<SourceScope>(
                                  value: _vm.scope,
                                  onChanged: _vm.setScope,
                                  segments: [
                                    (
                                      SourceScope.all,
                                      compactSegments ? '聚合' : '多源聚合',
                                    ),
                                    (
                                      SourceScope.jmcomic,
                                      compactSegments ? 'JM' : 'JMComic',
                                    ),
                                    const (SourceScope.bika, 'Bika'),
                                    (
                                      SourceScope.ehentai,
                                      compactSegments ? 'EH' : 'E-Hentai',
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_vm.scope == SourceScope.jmcomic)
                      SliverToBoxAdapter(child: _buildJmSubBar(margin)),
                    if (_vm.scope == SourceScope.bika &&
                        widget.deps.store.isBikaLoggedIn)
                      SliverToBoxAdapter(child: _buildBikaSubBar(margin)),
                    if (_vm.scope == SourceScope.ehentai)
                      SliverToBoxAdapter(child: _buildEhSubBar(margin)),
                    ..._buildContentSlivers(context, margin, bottomInset),
                  ],
                ),
              ),
              Builder(
                builder: (context) {
                  final bannerMessage = _vm.scope == SourceScope.all
                      ? (_vm.aggPartialError ?? _vm.error)
                      : _vm.error;
                  final retryAction =
                      _vm.scope == SourceScope.all &&
                              _vm.aggPartialError != null
                          ? _vm.retryFailedAggSources
                          : _vm.refresh;
                  if (bannerMessage == null || !_hasVisibleItems()) {
                    return const SizedBox.shrink();
                  }
                  return PositionedDirectional(
                    start: margin,
                    end: margin,
                    bottom: MD3Spacing.space200 + bottomInset,
                    child: InlineErrorBanner(
                      message: bannerMessage,
                      onRetry: retryAction,
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  bool _hasVisibleItems() {
    switch (_vm.scope) {
      case SourceScope.all:
        return _vm.aggItems.isNotEmpty || _vm.aggFeatured.isNotEmpty;
      case SourceScope.jmcomic:
        if (_vm.jmTab == JmExploreTab.promote) {
          return _vm.jmPromoteSections.isNotEmpty;
        }
        return (_vm.jmTab == JmExploreTab.latest
                ? _vm.jmLatestItems
                : _vm.jmWeekItems)
            .isNotEmpty;
      case SourceScope.bika:
        return _vm.bikaItems.isNotEmpty;
      case SourceScope.ehentai:
        return _vm.ehItems.isNotEmpty;
    }
  }

  void _openPromoteSection(JmPromoteSection section) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => JmPromoteListScreen(
          deps: widget.deps,
          section: section,
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  Widget _buildJmSubBar(double margin) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        margin,
        0,
        margin,
        MD3Spacing.space100,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: JmExploreTab.values.map((tab) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: MD3Spacing.space100,
                  ),
                  child: ChoiceChip(
                    selected: _vm.jmTab == tab,
                    label: Text(tab.label),
                    onSelected: (_) => _vm.setJmTab(tab),
                  ),
                );
              }).toList(),
            ),
          ),
          if (_vm.jmTab == JmExploreTab.weekly && _vm.jmWeekMeta != null) ...[
            const SizedBox(height: MD3Spacing.space100),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _vm.selectedWeekPeriodId.isNotEmpty
                          ? _vm.selectedWeekPeriodId
                          : null,
                      items: _vm.jmWeekMeta!.periods
                          .map(
                            (p) => DropdownMenuItem(
                              value: p.id,
                              child: Text(p.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) _vm.setWeekFilter(periodId: v);
                      },
                    ),
                  ),
                  const SizedBox(width: MD3Spacing.space150),
                  ..._vm.jmWeekMeta!.types.map((t) {
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: MD3Spacing.space100,
                      ),
                      child: FilterChip(
                        selected: _vm.selectedWeekTypeId == t.id,
                        label: Text(t.label),
                        onSelected: (_) => _vm.setWeekFilter(typeId: t.id),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEhSubBar(double margin) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        margin,
        0,
        margin,
        MD3Spacing.space100,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: EhExploreTab.values.map((tab) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: MD3Spacing.space100,
                  ),
                  child: ChoiceChip(
                    selected: _vm.ehTab == tab,
                    label: Text(tab.label),
                    onSelected: (_) => _vm.setEhTab(tab),
                  ),
                );
              }).toList(),
            ),
          ),
          if (_vm.ehTab == EhExploreTab.frontPage) ...[
            const SizedBox(height: MD3Spacing.space100),
            SizedBox(
              height: Md3Breakpoints.scaledChipBarHeight(context),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: EhUrl.categories.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MD3Spacing.space100),
                itemBuilder: (_, i) {
                  final cat = EhUrl.categories[i];
                  final enabled = (widget.deps.store.ehCategoryMask & cat.bit) != 0;
                  return FilterChip(
                    selected: enabled,
                    label: Text(cat.label),
                    onSelected: (_) => _vm.toggleEhCategoryBit(cat.bit),
                  );
                },
              ),
            ),
          ],
          if (_vm.ehTab == EhExploreTab.toplist) ...[
            const SizedBox(height: MD3Spacing.space100),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: EhUrl.toplistBoards.map((board) {
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: MD3Spacing.space100,
                    ),
                    child: FilterChip(
                      selected: _vm.ehToplistBoard == board.id,
                      label: Text(board.label),
                      onSelected: (_) => _vm.setEhToplistBoard(board.id),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBikaSubBar(double margin) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        margin,
        0,
        margin,
        MD3Spacing.space100,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: BikaExploreTab.values.map((tab) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: MD3Spacing.space100,
                  ),
                  child: ChoiceChip(
                    selected: _vm.bikaTab == tab,
                    label: Text(tab.label),
                    onSelected: (_) => _vm.setBikaTab(tab),
                  ),
                );
              }).toList(),
            ),
          ),
          if (_vm.bikaTab == BikaExploreTab.leaderboard) ...[
            const SizedBox(height: MD3Spacing.space100),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: BikaRepository.leaderboardWindows.map((w) {
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: MD3Spacing.space100,
                    ),
                    child: FilterChip(
                      selected: _vm.bikaLeaderboardWindow == w.code,
                      label: Text(w.label),
                      onSelected: (_) => _vm.setBikaLeaderboardWindow(w.code),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
          if (_vm.bikaTab == BikaExploreTab.latest ||
              _vm.bikaTab == BikaExploreTab.categories) ...[
            const SizedBox(height: MD3Spacing.space100),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: BikaRepository.sortOptions.map((s) {
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: MD3Spacing.space100,
                    ),
                    child: FilterChip(
                      selected: _vm.bikaSort == s.code,
                      label: Text(s.label),
                      onSelected: (_) => _vm.setBikaSort(s.code),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
          if (_vm.bikaTab == BikaExploreTab.categories &&
              _vm.bikaCategories.isNotEmpty) ...[
            const SizedBox(height: MD3Spacing.space100),
            SizedBox(
              height: Md3Breakpoints.scaledChipBarHeight(context),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _vm.bikaCategories.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MD3Spacing.space100),
                itemBuilder: (_, i) {
                  final cat = _vm.bikaCategories[i];
                  return ChoiceChip(
                    selected: _vm.bikaCategory == cat.title,
                    label: Text(cat.title),
                    onSelected: (_) => _vm.setBikaCategory(cat.title),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildContentSlivers(
    BuildContext context,
    double margin,
    double bottomInset,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    if (_vm.scope == SourceScope.jmcomic && _vm.jmTab == JmExploreTab.promote) {
      if (_vm.jmPromoteSections.isEmpty) {
        return [
          SliverFillRemaining(
            child: AsyncStatePlaceholder(
              isLoading: _vm.isLoading,
              error: _vm.error,
              isEmpty: true,
              useSkeletonOnLoad: true,
              actionLabel: '刷新推荐',
              onAction: _vm.refresh,
              onRetry: _vm.refresh,
            ),
          ),
        ];
      }
      return [
        SliverPadding(
          padding: EdgeInsetsDirectional.fromSTEB(
            margin,
            MD3Spacing.space50,
            margin,
            MD3Spacing.space400 + bottomInset,
          ),
          sliver: SliverList.builder(
            itemCount: _vm.jmPromoteSections.length,
            itemBuilder: (context, idx) {
              final section = _vm.jmPromoteSections[idx];
              final cs = Theme.of(context).colorScheme;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      vertical: Md3Spacing.s12,
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(MD3Radius.medium),
                      onTap: section.canOpenMore
                          ? () => _openPromoteSection(section)
                          : null,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: MD3Spacing.space50,
                          vertical: MD3Spacing.space50,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                section.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (section.canOpenMore) ...[
                              Text(
                                '查看更多',
                                style: textTheme.labelMedium?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: MD3Spacing.space25),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: cs.primary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final metrics = computeComicCardMetrics(
                        availableWidth: constraints.maxWidth,
                        gridColumns: widget.deps.store.gridColumns,
                        maxCrossAxisExtent: 196,
                        textScale: MediaQuery.textScalerOf(context).scale(1.0),
                      );
                      return DesktopHorizontalCardRail(
                        height: metrics.height,
                        itemSpacing: metrics.spacing,
                        itemCount: section.items.length,
                        itemBuilder: (_, i) {
                          final item = section.items[i];
                          return SizedBox(
                            width: metrics.width,
                            child: ComicCard(
                              comic: item,
                              httpClient: widget.deps.httpClient,
                              progress: widget.deps.store
                                  .getProgress(item.source, item.id),
                              onTap: () => _openDetail(item),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ];
    }

    if (_vm.scope == SourceScope.bika && !widget.deps.store.isBikaLoggedIn) {
      return [
        SliverFillRemaining(
          child: AsyncStatePlaceholder(
            isLoading: false,
            error: null,
            isEmpty: true,
            emptyTitle: '请先登录哔咔漫画账号',
            emptySubtitle: '哔咔漫画接口需登录后访问，请在设置中完成登录',
            actionLabel: '前往登录',
            onAction: () => openBikaSettingsPage(context, widget.deps),
            onRetry: _vm.refresh,
          ),
        ),
      ];
    }

    final List<ComicSummary> items;
    final bool hasMore;
    switch (_vm.scope) {
      case SourceScope.all:
        items = _vm.aggItems;
        hasMore = _vm.aggHasMore;
      case SourceScope.jmcomic:
        items = _vm.jmTab == JmExploreTab.latest
            ? _vm.jmLatestItems
            : _vm.jmWeekItems;
        hasMore = _vm.jmTab == JmExploreTab.latest
            ? _vm.jmLatestHasMore
            : _vm.jmWeekHasMore;
      case SourceScope.bika:
        items = _vm.bikaItems;
        hasMore = _vm.bikaHasMore;
      case SourceScope.ehentai:
        items = _vm.ehItems;
        hasMore = _vm.ehHasMore;
    }

    final hasAggHeroOnly =
        _vm.scope == SourceScope.all && _vm.aggFeatured.isNotEmpty;
    if (items.isEmpty && !hasAggHeroOnly) {
      return [
        SliverFillRemaining(
          child: AsyncStatePlaceholder(
            isLoading: _vm.isLoading,
            error: _vm.error,
            isEmpty: true,
            useSkeletonOnLoad: true,
            actionLabel: '重新加载',
            onAction: _vm.refresh,
            onRetry: _vm.refresh,
          ),
        ),
      ];
    }

    return [
      if (_vm.scope == SourceScope.all &&
          _vm.isAggPartialLoading &&
          _vm.aggPendingHint != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              margin,
              MD3Spacing.space100,
              margin,
              MD3Spacing.space50,
            ),
            child: SurfaceCard(
              level: MD3SurfaceLevel.level1,
              cornerRadius: MD3Radius.medium,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: MD3Spacing.space150,
                vertical: MD3Spacing.space100,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _vm.aggPendingHint!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: MD3Spacing.space100),
                  const StatusBadge(
                    label: '并发加载中',
                    tone: AuraStatusTone.info,
                    icon: Icons.sync_rounded,
                  ),
                ],
              ),
            ),
          ),
        ),
      if (_vm.scope == SourceScope.all && _vm.aggFeatured.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              margin,
              MD3Spacing.space100,
              margin,
              MD3Spacing.space100,
            ),
            child: SurfaceCard(
              level: MD3SurfaceLevel.level2,
              cornerRadius: MD3Radius.largeIncreased,
              padding: const EdgeInsetsDirectional.all(MD3Spacing.space150),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: MD3Spacing.space50,
                      bottom: MD3Spacing.space150,
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(MD3Radius.medium),
                      onTap: (_vm.aggFeaturedSection?.canOpenMore ?? false)
                          ? () => _openPromoteSection(_vm.aggFeaturedSection!)
                          : null,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '多源精选推荐',
                              style: textTheme.titleSmall?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          StatusBadge(
                            label: '${_vm.aggFeatured.length} 部',
                            tone: AuraStatusTone.info,
                          ),
                          if (_vm.aggFeaturedSection?.canOpenMore ?? false) ...[
                            const SizedBox(width: MD3Spacing.space100),
                            Text(
                              'JM 专题',
                              style: textTheme.labelMedium?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: cs.primary,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final metrics = computeComicCardMetrics(
                        availableWidth: constraints.maxWidth,
                        gridColumns: widget.deps.store.gridColumns,
                        maxCrossAxisExtent: 196,
                        textScale: MediaQuery.textScalerOf(context).scale(1.0),
                      );
                      return DesktopHorizontalCardRail(
                        height: metrics.height,
                        itemSpacing: metrics.spacing,
                        itemCount: _vm.aggFeatured.length,
                        itemBuilder: (_, i) {
                          final item = _vm.aggFeatured[i];
                          return SizedBox(
                            width: metrics.width,
                            child: ComicCard(
                              comic: item,
                              httpClient: widget.deps.httpClient,
                              progress: widget.deps.store
                                  .getProgress(item.source, item.id),
                              onTap: () => _openDetail(item),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              margin,
              MD3Spacing.space200,
              margin,
              MD3Spacing.space100,
            ),
            child: Text(
              '多源最新混排',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
      SliverPadding(
        padding: EdgeInsetsDirectional.fromSTEB(
          margin,
          MD3Spacing.space50,
          margin,
          (hasMore || _vm.isLoadingMore)
              ? MD3Spacing.space200
              : MD3Spacing.space300 + bottomInset,
        ),
        sliver: SliverGrid.builder(
          gridDelegate: buildComicGridDelegate(
            widget.deps.store.gridColumns,
            maxCrossAxisExtent: 196,
          ),
          itemCount: items.length,
          itemBuilder: (_, index) {
            final item = items[index];
            return ComicCard(
              comic: item,
              httpClient: widget.deps.httpClient,
              progress: widget.deps.store.getProgress(item.source, item.id),
              onTap: () => _openDetail(item),
            );
          },
        ),
      ),
      if (hasMore || _vm.isLoadingMore)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              bottom: MD3Spacing.space400 + bottomInset,
            ),
            child: Center(
              child: _vm.isLoadingMore
                  ? const CircularProgressIndicator()
                  : FluidButton(
                      label: '加载更多',
                      variant: FluidButtonVariant.tonal,
                      onPressed: _vm.loadMore,
                    ),
            ),
          ),
        ),
    ];
  }
}
