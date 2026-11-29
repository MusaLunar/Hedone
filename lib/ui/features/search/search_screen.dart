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
import '../../widgets/quick_settings_sheet.dart';
import '../detail/comic_detail_screen.dart';
import '../library/jm_batch_import_screen.dart';
import '../settings/settings_screen.dart';
import 'image_search_screen.dart';
import 'search_view_model.dart';

class SearchRequest {
  const SearchRequest({
    this.source,
    this.scope,
    required this.query,
    required this.token,
  });

  final ComicSource? source;
  final SourceScope? scope;
  final String query;
  final int token;
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.deps,
    this.externalRequest,
    required this.onSearchTag,
    this.onSearchScope,
    this.onOpenSettings,
  });

  final AppDependencies deps;
  final SearchRequest? externalRequest;
  final void Function(ComicSource source, String tagQuery) onSearchTag;
  final void Function(SourceScope scope, String query)? onSearchScope;
  final VoidCallback? onOpenSettings;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with SingleTickerProviderStateMixin {
  late final SearchViewModel _vm;
  late final TextEditingController _textController;
  late final TabController _discoveryTabController;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _vm = SearchViewModel(deps: widget.deps);
    _textController = TextEditingController();
    _discoveryTabController = TabController(length: 3, vsync: this);
    _vm.loadMeta();
    _scrollController.addListener(_onScroll);
    widget.deps.store.addListener(_onStoreChanged);
    final req = widget.externalRequest;
    if (req != null) {
      _handleExternalRequest(req);
    }
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final req = widget.externalRequest;
    if (req != null && req.token != oldWidget.externalRequest?.token) {
      _handleExternalRequest(req);
    }
  }

  void _handleExternalRequest(SearchRequest req) {
    _textController.text = req.query;
    _textController.selection =
        TextSelection.collapsed(offset: req.query.length);
    if (mounted) {
      FocusScope.of(context).unfocus();
    }
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    if (req.scope != null) {
      _vm.searchWithScope(scope: req.scope!, query: req.query);
    } else {
      _vm.searchFromTag(
        source: req.source ?? ComicSource.jmcomic,
        query: req.query,
      );
    }
  }

  @override
  void dispose() {
    widget.deps.store.removeListener(_onStoreChanged);
    _scrollController.dispose();
    _textController.dispose();
    _discoveryTabController.dispose();
    _vm.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) {
      _vm.loadMeta();
      setState(() {});
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 340) {
      _vm.loadMore();
    }
  }

  void _submitSearch(String raw) {
    final trimmed = raw.trim();
    final direct = SearchViewModel.detectDirectTarget(trimmed);
    if (direct != null) {
      _openDetail(
        ComicSummary(
          id: direct.id,
          token: direct.token,
          source: direct.source,
          title: direct.source == ComicSource.jmcomic
              ? 'JM${direct.id}'
              : '画廊 ${direct.id}',
          coverUrl: direct.source == ComicSource.jmcomic
              ? widget.deps.jmRepo.coverUrl(direct.id)
              : '',
          isExHentai: widget.deps.ehRepo.isExHentai,
        ),
      );
      return;
    }
    _vm.executeSearch(trimmed);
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

  void _openImageSearch() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ImageSearchScreen(
          deps: widget.deps,
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  void _applySuggestion(String fullTag) {
    final current = _textController.text.trim();
    final parts = current.isEmpty ? <String>[] : current.split(RegExp(r'\s+'));
    if (parts.isNotEmpty) {
      parts.removeLast();
    }
    parts.add(fullTag);
    final nextText = '${parts.join(' ')} ';
    _textController.text = nextText;
    _textController.selection = TextSelection.collapsed(offset: nextText.length);
    _vm.updateSuggestions('');
  }

  Future<void> _showEhAdvancedSheet() async {
    final minPageCtrl =
        TextEditingController(text: _vm.ehMinPages?.toString() ?? '');
    final maxPageCtrl =
        TextEditingController(text: _vm.ehMaxPages?.toString() ?? '');
    var tempMask = _vm.ehCategoryMask;
    var tempMinRating = _vm.ehMinRating;
    var tempExpunged = _vm.ehIncludeExpunged;
    var tempTorrents = _vm.ehOnlyTorrents;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final horizontal = Md3Breakpoints.pageMargin(
              MediaQuery.sizeOf(ctx).width,
            );
            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsetsDirectional.fromSTEB(
                  horizontal,
                  0,
                  horizontal,
                  MD3Spacing.space200 + MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'E-Hentai 高级筛选',
                          style: Md3Typography.emphasized(
                            Theme.of(ctx).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: Md3Spacing.s12),
                        Text('包含分类', style: Theme.of(ctx).textTheme.labelLarge),
                        const SizedBox(height: Md3Spacing.s8),
                        Wrap(
                          spacing: Md3Spacing.s8,
                          runSpacing: Md3Spacing.s8,
                          children: EhUrl.categories.map((cat) {
                            final selected = (tempMask & cat.bit) != 0;
                            return FilterChip(
                              selected: selected,
                              label: Text(cat.label),
                              onSelected: (v) {
                                setModalState(() {
                                  tempMask = v
                                      ? (tempMask | cat.bit)
                                      : (tempMask & ~cat.bit);
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: Md3Spacing.s16),
                        Text('最低评分', style: Theme.of(ctx).textTheme.labelLarge),
                        const SizedBox(height: Md3Spacing.s8),
                        Wrap(
                          spacing: Md3Spacing.s8,
                          children: [null, 2, 3, 4, 5].map((r) {
                            return ChoiceChip(
                              selected: tempMinRating == r,
                              label: Text(r == null ? '不限' : '$r 星及以上'),
                              onSelected: (_) =>
                                  setModalState(() => tempMinRating = r),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: Md3Spacing.s16),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: minPageCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: '最少页数',
                                ),
                              ),
                            ),
                            const SizedBox(width: Md3Spacing.s12),
                            Expanded(
                              child: TextField(
                                controller: maxPageCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: '最多页数',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Md3Spacing.s8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('包含已删除画廊 (Expunged)'),
                          value: tempExpunged,
                          onChanged: (v) =>
                              setModalState(() => tempExpunged = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('仅显示包含种子的画廊'),
                          value: tempTorrents,
                          onChanged: (v) =>
                              setModalState(() => tempTorrents = v),
                        ),
                        const SizedBox(height: Md3Spacing.s12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () {
                              final minP =
                                  int.tryParse(minPageCtrl.text.trim()) ?? 0;
                              final maxP =
                                  int.tryParse(maxPageCtrl.text.trim()) ?? 0;
                              final hasAdv = tempMinRating != null ||
                                  minP > 0 ||
                                  maxP > 0 ||
                                  tempExpunged ||
                                  tempTorrents;
                              _vm.updateEhFilters(
                                categoryMask: tempMask == 0
                                    ? EhUrl.allCategoryMask
                                    : tempMask,
                                advanced: hasAdv,
                                minRating: tempMinRating,
                                clearMinRating: tempMinRating == null,
                                minPages: minP,
                                maxPages: maxP,
                                includeExpunged: tempExpunged,
                                onlyTorrents: tempTorrents,
                              );
                              Navigator.pop(ctx);
                              _vm.setScope(SourceScope.ehentai);
                              _vm.executeSearch(_textController.text);
                            },
                            child: const Text('应用并搜索 E-Hentai'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openBatchImport() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JmBatchImportScreen(
          deps: widget.deps,
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pageMargin = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(context).width);
    final directTarget = SearchViewModel.detectDirectTarget(_textController.text);

    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final bottomInset = PrismBottomInsetScope.of(context);
        return Scaffold(
          body: _vm.hasExecutedSearch
              ? Stack(
                  children: [
                    CustomScrollView(
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        _buildSliverAppBar(theme),
                        _buildSearchControlsSliver(
                          theme: theme,
                          cs: cs,
                          pageMargin: pageMargin,
                          directTarget: directTarget,
                        ),
                        ..._buildSearchResultSlivers(pageMargin, bottomInset),
                      ],
                    ),
                    if (_vm.error != null && _vm.results.isNotEmpty)
                      PositionedDirectional(
                        start: pageMargin,
                        end: pageMargin,
                        bottom: MD3Spacing.space200 + bottomInset,
                        child: InlineErrorBanner(
                          message: _vm.error!,
                          onRetry: () => _vm.executeSearch(
                            _vm.query,
                            saveHistory: false,
                          ),
                        ),
                      ),
                  ],
                )
              : NestedScrollView(
                  floatHeaderSlivers: true,
                  headerSliverBuilder: (context, innerBoxIsScrolled) {
                    return [
                      _buildSliverAppBar(theme),
                      _buildSearchControlsSliver(
                        theme: theme,
                        cs: cs,
                        pageMargin: pageMargin,
                        directTarget: directTarget,
                      ),
                      if (widget.deps.store.searchHistory.isNotEmpty)
                        _buildSearchHistorySliver(pageMargin),
                      SliverToBoxAdapter(
                        child: TabBar(
                          controller: _discoveryTabController,
                          tabs: const [
                            Tab(text: 'JMComic'),
                            Tab(text: 'Bika'),
                            Tab(text: 'E-Hentai'),
                          ],
                        ),
                      ),
                    ];
                  },
                  body: TabBarView(
                    controller: _discoveryTabController,
                    children: [
                      _buildJmCategoryTab(pageMargin),
                      _buildBikaCategoryTab(pageMargin),
                      _buildEhCategoryTab(pageMargin),
                    ],
                  ),
                ),
        );
      },
    );
  }

  SliverAppBar _buildSliverAppBar(ThemeData theme) {
    return SliverAppBar(
      floating: true,
      snap: true,
      pinned: false,
      title: Text(
        '搜索与分类',
        style: Md3Typography.emphasized(theme.textTheme.titleLarge),
      ),
      actions: [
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
          tooltip: '批量识别 JM 车牌号',
          onPressed: _openBatchImport,
          icon: const Icon(Icons.playlist_add_rounded),
        ),
        IconButton(
          tooltip: 'E-Hentai 高级筛选',
          onPressed: _showEhAdvancedSheet,
          icon: Badge(
            isLabelVisible:
                _vm.ehAdvanced || _vm.ehCategoryMask != EhUrl.allCategoryMask,
            child: const Icon(Icons.filter_list_rounded),
          ),
        ),
        const SizedBox(width: Md3Spacing.s4),
      ],
    );
  }

  Widget _buildSearchControlsSliver({
    required ThemeData theme,
    required ColorScheme cs,
    required double pageMargin,
    required DirectComicTarget? directTarget,
  }) {
    return SliverToBoxAdapter(
      child: Column(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  pageMargin,
                  MD3Spacing.space50,
                  pageMargin,
                  MD3Spacing.space100,
                ),
                child: Column(
                  children: [
                    SearchBar(
                      controller: _textController,
                      hintText: '搜索关键词、标签、JM车号，或右侧以图搜本',
                      leading: const Icon(Icons.search_rounded),
                      trailing: [
                        if (_textController.text.isNotEmpty)
                          IconButton(
                            tooltip: '清空',
                            onPressed: () {
                              _textController.clear();
                              _vm.clearResults();
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                        IconButton(
                          key: const Key('search_image_search_button'),
                          tooltip: '以图搜本',
                          onPressed: _openImageSearch,
                          icon: const Icon(Icons.image_search_rounded),
                        ),
                        IconButton(
                          tooltip: '搜索',
                          onPressed: () => _submitSearch(_textController.text),
                          icon: const Icon(Icons.arrow_forward_rounded),
                        ),
                      ],
                      onChanged: (v) {
                        _vm.updateSuggestions(v);
                        setState(() {});
                      },
                      onSubmitted: _submitSearch,
                    ),
                    const SizedBox(height: Md3Spacing.s8),
                    Row(
                      children: [
                        Expanded(
                          child: PrismSegmentedControl<SourceScope>(
                            value: _vm.scope,
                            onChanged: _vm.setScope,
                            segments: const [
                              (SourceScope.all, '聚合'),
                              (SourceScope.jmcomic, 'JM'),
                              (SourceScope.bika, 'Bika'),
                              (SourceScope.ehentai, 'EH'),
                            ],
                          ),
                        ),
                        if ((_vm.scope == SourceScope.all ||
                                _vm.scope == SourceScope.jmcomic) &&
                            _vm.hasExecutedSearch) ...[
                          const SizedBox(width: Md3Spacing.s8),
                          DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _vm.jmSort,
                              items: SearchViewModel.jmSorts
                                  .map(
                                    (s) => DropdownMenuItem(
                                      value: s.code,
                                      child: Text(s.label),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) _vm.setJmSort(v);
                              },
                            ),
                          ),
                        ] else if (_vm.scope == SourceScope.bika &&
                            _vm.hasExecutedSearch) ...[
                          const SizedBox(width: Md3Spacing.s8),
                          DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _vm.bikaSort,
                              items: BikaRepository.sortOptions
                                  .map(
                                    (s) => DropdownMenuItem(
                                      value: s.code,
                                      child: Text(s.label),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) _vm.setBikaSort(v);
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (directTarget != null)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    pageMargin,
                    0,
                    pageMargin,
                    MD3Spacing.space100,
                  ),
                  child: SurfaceCard(
                    backgroundColor: cs.primaryContainer,
                    borderSide: BorderSide(
                      color: cs.primary.withValues(alpha: 0.35),
                      width: 0.8,
                    ),
                    cornerRadius: MD3Radius.medium,
                    padding: EdgeInsetsDirectional.zero,
                    onTap: () => _submitSearch(_textController.text),
                    child: ListTile(
                      textColor: cs.onPrimaryContainer,
                      iconColor: cs.onPrimaryContainer,
                      leading: const Icon(Icons.bolt_rounded),
                      title: Text(
                        directTarget.source == ComicSource.jmcomic
                            ? '直达 JMComic 车号：JM${directTarget.id}'
                            : '直达 E-Hentai 画廊：${directTarget.id}',
                      ),
                      trailing: const Icon(Icons.open_in_new_rounded),
                    ),
                  ),
                ),
              ),
            ),
          if (_vm.suggestions.isNotEmpty)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 720,
                  maxHeight: 220,
                ),
                child: Padding(
                  padding: EdgeInsetsDirectional.symmetric(horizontal: pageMargin),
                  child: SurfaceCard(
                    level: MD3SurfaceLevel.level3,
                    restingElevation: 2,
                    cornerRadius: MD3Radius.large,
                    padding: EdgeInsetsDirectional.zero,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _vm.suggestions.length,
                      itemBuilder: (_, i) {
                        final s = _vm.suggestions[i];
                        return ListTile(
                          title: Text('${s.chinese} (${s.fullTag})'),
                          trailing: Text(
                            s.namespaceZh,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.primary,
                            ),
                          ),
                          onTap: () => _applySuggestion(s.fullTag),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchHistorySliver(double pageMargin) {
    final history = widget.deps.store.searchHistory;
    return SliverToBoxAdapter(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              pageMargin,
              MD3Spacing.space50,
              pageMargin,
              MD3Spacing.space50,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '搜索历史',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: widget.deps.store.clearSearchHistory,
                      child: const Text('清空'),
                    ),
                  ],
                ),
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: history.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: Md3Spacing.s8),
                    itemBuilder: (_, i) {
                      final q = history[i];
                      return InputChip(
                        label: Text(q),
                        onPressed: () {
                          _textController.text = q;
                          _submitSearch(q);
                        },
                        onDeleted: () =>
                            widget.deps.store.removeSearchQuery(q),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSearchResultSlivers(
    double pageMargin,
    double bottomInset,
  ) {
    if (_vm.results.isEmpty) {
      return [
        SliverFillRemaining(
          child: AsyncStatePlaceholder(
            isLoading: _vm.isSearching,
            error: _vm.error,
            isEmpty: true,
            useSkeletonOnLoad: true,
            emptyTitle: '没有找到相关漫画',
            emptySubtitle: '试试更换关键词、调整分类或切换数据源',
            actionLabel: '返回分类',
            onAction: _vm.clearResults,
            onRetry: () {
              if (_vm.activeCategorySlug.isNotEmpty) {
                _vm.searchByJmCategory(_vm.activeCategorySlug);
              } else if (_vm.activeBikaCategory.isNotEmpty) {
                _vm.searchByBikaCategory(_vm.activeBikaCategory);
              } else {
                _vm.executeSearch(_vm.query, saveHistory: false);
              }
            },
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: EdgeInsetsDirectional.fromSTEB(
          pageMargin,
          MD3Spacing.space50,
          pageMargin,
          (_vm.hasMore || _vm.isLoadingMore)
              ? MD3Spacing.space200
              : MD3Spacing.space300 + bottomInset,
        ),
        sliver: SliverGrid.builder(
          gridDelegate: buildComicGridDelegate(
            widget.deps.store.gridColumns,
            maxCrossAxisExtent: 190,
          ),
          itemCount: _vm.results.length,
          itemBuilder: (_, idx) {
            final item = _vm.results[idx];
            return ComicCard(
              comic: item,
              httpClient: widget.deps.httpClient,
              progress: widget.deps.store.getProgress(item.source, item.id),
              onTap: () => _openDetail(item),
            );
          },
        ),
      ),
      if (_vm.hasMore || _vm.isLoadingMore)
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

  Widget _buildJmCategoryTab(double pageMargin) {
    if (_vm.loadingMeta && _vm.jmCategories == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final data = _vm.jmCategories;
    final theme = Theme.of(context);
    final bottomInset = PrismBottomInsetScope.of(context);

    return ListView(
      padding: EdgeInsetsDirectional.fromSTEB(
        pageMargin,
        MD3Spacing.space200,
        pageMargin,
        MD3Spacing.space300 + bottomInset,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_vm.jmHotTags.isNotEmpty) ...[
                  Text(
                    '热门搜索',
                    style: Md3Typography.emphasized(theme.textTheme.titleSmall),
                  ),
                  const SizedBox(height: Md3Spacing.s8),
                  Wrap(
                    spacing: Md3Spacing.s8,
                    runSpacing: Md3Spacing.s8,
                    children: _vm.jmHotTags.map((tag) {
                      return ActionChip(
                        label: Text(tag),
                        onPressed: () {
                          _textController.text = tag;
                          _vm.setScope(SourceScope.jmcomic);
                          _vm.executeSearch(tag);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: Md3Spacing.s16),
                ],
                if (data != null && data.categories.isNotEmpty) ...[
                  Text(
                    '作品分区',
                    style: Md3Typography.emphasized(theme.textTheme.titleSmall),
                  ),
                  const SizedBox(height: Md3Spacing.s8),
                  Wrap(
                    spacing: Md3Spacing.s8,
                    runSpacing: Md3Spacing.s8,
                    children: data.categories.map((cat) {
                      final slugOrId =
                          cat.slug.isNotEmpty ? cat.slug : cat.id;
                      return FilledButton.tonal(
                        onPressed: () => _vm.searchByJmCategory(slugOrId),
                        child: Text(cat.name),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: Md3Spacing.s16),
                ],
                if (data != null)
                  ...data.blocks.map((block) {
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(
                        bottom: MD3Spacing.space200,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            block.title,
                            style: Md3Typography.emphasized(
                              theme.textTheme.titleSmall,
                            ),
                          ),
                          const SizedBox(height: MD3Spacing.space100),
                          Wrap(
                            spacing: MD3Spacing.space100,
                            runSpacing: MD3Spacing.space100,
                            children: block.tags.map((tag) {
                              return ActionChip(
                                label: Text(tag),
                                onPressed: () {
                                  _textController.text = tag;
                                  _vm.setScope(SourceScope.jmcomic);
                                  _vm.executeSearch(tag);
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBikaCategoryTab(double pageMargin) {
    final theme = Theme.of(context);
    final bottomInset = PrismBottomInsetScope.of(context);

    if (!widget.deps.store.isBikaLoggedIn) {
      return Center(
        child: Padding(
          padding: EdgeInsetsDirectional.all(pageMargin),
          child: AsyncStatePlaceholder(
            isLoading: false,
            error: null,
            isEmpty: true,
            emptyTitle: '请先登录哔咔漫画账号',
            emptySubtitle: '登录后可浏览哔咔分区并执行高级检索',
            actionLabel: '前往登录',
            onAction: () => openBikaSettingsPage(context, widget.deps),
            onRetry: _vm.loadMeta,
          ),
        ),
      );
    }

    if (_vm.loadingMeta && _vm.bikaCategories.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: EdgeInsetsDirectional.fromSTEB(
        pageMargin,
        MD3Spacing.space200,
        pageMargin,
        MD3Spacing.space300 + bottomInset,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '哔咔漫画分区导航',
                  style: Md3Typography.emphasized(theme.textTheme.titleSmall),
                ),
                const SizedBox(height: MD3Spacing.space100),
                if (_vm.bikaCategories.isEmpty)
                  FluidButton(
                    label: '加载哔咔分类',
                    variant: FluidButtonVariant.tonal,
                    onPressed: _vm.loadMeta,
                  )
                else
                  Wrap(
                    spacing: MD3Spacing.space100,
                    runSpacing: MD3Spacing.space100,
                    children: _vm.bikaCategories.map((cat) {
                      return FilledButton.tonal(
                        onPressed: () => _vm.searchByBikaCategory(cat.title),
                        child: Text(cat.title),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEhCategoryTab(double pageMargin) {
    final theme = Theme.of(context);
    final bottomInset = PrismBottomInsetScope.of(context);
    return ListView(
      padding: EdgeInsetsDirectional.fromSTEB(
        pageMargin,
        MD3Spacing.space200,
        pageMargin,
        MD3Spacing.space300 + bottomInset,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '点击分类直接浏览 E-Hentai 对应分区',
                  style: Md3Typography.emphasized(theme.textTheme.titleSmall),
                ),
                const SizedBox(height: MD3Spacing.space150),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 170,
                    mainAxisSpacing: MD3Spacing.space100,
                    crossAxisSpacing: MD3Spacing.space100,
                    childAspectRatio: 2.3,
                  ),
                  itemCount: EhUrl.categories.length,
                  itemBuilder: (_, i) {
                    final cat = EhUrl.categories[i];
                    return SurfaceCard(
                      backgroundColor: cat.color.withValues(alpha: 0.16),
                      borderSide: BorderSide(
                        color: cat.color.withValues(alpha: 0.42),
                        width: 0.9,
                      ),
                      cornerRadius: MD3Radius.medium,
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: MD3Spacing.space150,
                      ),
                      onTap: () {
                        _vm.updateEhFilters(categoryMask: cat.bit);
                        _vm.setScope(SourceScope.ehentai);
                        _vm.executeSearch(
                          _textController.text,
                          saveHistory: false,
                        );
                      },
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 24,
                            decoration: BoxDecoration(
                              color: cat.color,
                                  borderRadius: BorderRadius.circular(
                                    Md3Shapes.extraSmall,
                                  ),
                                ),
                              ),
                              const SizedBox(width: Md3Spacing.s8),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      cat.label,
                                      style: Md3Typography.emphasized(
                                        theme.textTheme.titleSmall,
                                      ),
                                    ),
                                    Text(
                                      cat.key,
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                  },
                ),
                const SizedBox(height: Md3Spacing.s24),
                Text(
                  '常用中文汉化快速检索',
                  style: Md3Typography.emphasized(theme.textTheme.titleSmall),
                ),
                const SizedBox(height: Md3Spacing.s8),
                Wrap(
                  spacing: Md3Spacing.s8,
                  runSpacing: Md3Spacing.s8,
                  children: [
                    r'language:chinese$',
                    r'language:chinese$ f:"sole female$"',
                    r'language:chinese$ o:"full color$"',
                    r'language:chinese$ p:"blue archive$"',
                    r'language:chinese$ p:"genshin impact$"',
                    r'language:chinese$ o:uncensored$',
                  ].map((preset) {
                    return ActionChip(
                      label: Text(preset),
                      onPressed: () {
                        _textController.text = preset;
                        _vm.updateEhFilters(categoryMask: EhUrl.allCategoryMask);
                        _vm.setScope(SourceScope.ehentai);
                        _vm.executeSearch(preset);
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
