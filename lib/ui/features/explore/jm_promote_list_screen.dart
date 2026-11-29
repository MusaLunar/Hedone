import 'package:flutter/material.dart';

import '../../../core/app_dependencies.dart';
import '../../../core/theme/md3_tokens.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';
import '../../prism/aura_components.dart';
import '../../widgets/async_state_view.dart';
import '../../widgets/comic_card.dart';
import '../../widgets/comic_grid_layout.dart';
import '../../widgets/quick_settings_sheet.dart';
import '../detail/comic_detail_screen.dart';

/// Paginated JMComic promotion / serialization / category section page opened
/// from home section headers (such as "连载更新").
class JmPromoteListScreen extends StatefulWidget {
  const JmPromoteListScreen({
    super.key,
    required this.deps,
    required this.section,
    required this.onSearchTag,
    this.onSearchScope,
    this.onOpenSettings,
  });

  final AppDependencies deps;
  final JmPromoteSection section;
  final void Function(ComicSource source, String tagQuery) onSearchTag;
  final void Function(SourceScope scope, String query)? onSearchScope;
  final VoidCallback? onOpenSettings;

  @override
  State<JmPromoteListScreen> createState() => _JmPromoteListScreenState();
}

class _JmPromoteListScreenState extends State<JmPromoteListScreen> {
  static const List<(int date, String label)> _serializationDays = [
    (1, '周一'),
    (2, '周二'),
    (3, '周三'),
    (4, '周四'),
    (5, '周五'),
    (6, '周六'),
    (7, '周日'),
    (0, '已完结'),
  ];

  static const List<(String id, String label)> _serializationTypes = [
    ('all', '全部'),
    ('manga', '日漫'),
    ('hanman', '韩漫'),
  ];

  static const List<(String code, String label)> _categorySorts = [
    ('mr', '最新'),
    ('mv', '最多点击'),
    ('mp', '最多章节'),
    ('tf', '最多爱心'),
  ];

  final ScrollController _scrollController = ScrollController();

  late List<ComicSummary> _items;
  late int _selectedDate;
  String _selectedType = 'all';
  String _selectedSort = 'mr';
  int _nextPage = 0;
  bool _hasMore = true;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now().weekday;
    if (_selectedDate < 1 || _selectedDate > 7) {
      _selectedDate = 1;
    }
    _items = widget.section.isSerialization
        ? <ComicSummary>[]
        : List<ComicSummary>.from(widget.section.items);
    _scrollController.addListener(_onScroll);
    _load(reset: true, skipPreSetState: true);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoading || _isLoadingMore || !_hasMore) {
      return;
    }
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 320) {
      _load(reset: false);
    }
  }

  Future<void> _load({
    required bool reset,
    bool skipPreSetState = false,
  }) async {
    if (reset) {
      if (_isLoading) return;
      if (skipPreSetState) {
        _isLoading = true;
        _error = null;
        _nextPage = widget.section.isPromotePageZero ? 0 : 1;
        _hasMore = true;
      } else {
        setState(() {
          _isLoading = true;
          _error = null;
          _nextPage = widget.section.isPromotePageZero ? 0 : 1;
          _hasMore = true;
        });
      }
    } else {
      if (_isLoading || _isLoadingMore || !_hasMore) return;
      setState(() {
        _isLoadingMore = true;
      });
    }

    try {
      final ComicListResult res;
      if (widget.section.isSerialization) {
        res = await widget.deps.jmRepo.fetchSerializationList(
          type: _selectedType,
          date: _selectedDate,
          page: _nextPage,
        );
      } else if (widget.section.isCategorySection) {
        res = await widget.deps.jmRepo.fetchCategoryFilter(
          categorySlug: widget.section.slug,
          sort: _selectedSort,
          page: _nextPage,
        );
      } else {
        res = await widget.deps.jmRepo.fetchPromoteList(
          promoteId: widget.section.id,
          page: _nextPage,
        );
      }

      if (!mounted) return;
      setState(() {
        if (reset) {
          _items = res.items;
        } else {
          final seen = _items.map((e) => e.uniqueKey).toSet();
          _items = [
            ..._items,
            ...res.items.where((e) => seen.add(e.uniqueKey)),
          ];
        }
        _hasMore = res.hasMore;
        if (res.hasMore) _nextPage++;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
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
    final theme = Theme.of(context);
    final windowWidth = MediaQuery.sizeOf(context).width;
    final margin = Md3Breakpoints.pageMargin(windowWidth);

    return Scaffold(
      body: ListenableBuilder(
        listenable: widget.deps.store,
        builder: (context, _) {
          return Stack(
            children: [
              RefreshIndicator(
                onRefresh: () => _load(reset: true),
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverAppBar(
                      floating: true,
                      snap: true,
                      pinned: false,
                      title: Text(
                        widget.section.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
                          tooltip: '刷新',
                          onPressed: () => _load(reset: true),
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                        const SizedBox(width: MD3Spacing.space50),
                      ],
                    ),
                    if (widget.section.isSerialization)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                            margin,
                            MD3Spacing.space50,
                            margin,
                            MD3Spacing.space100,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: _serializationDays.map((d) {
                                    return Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                        end: MD3Spacing.space100,
                                      ),
                                      child: ChoiceChip(
                                        selected: _selectedDate == d.$1,
                                        label: Text(d.$2),
                                        onSelected: (_) {
                                          if (_selectedDate == d.$1) return;
                                          setState(() => _selectedDate = d.$1);
                                          _load(reset: true);
                                        },
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                              const SizedBox(height: MD3Spacing.space100),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: _serializationTypes.map((t) {
                                    return Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                        end: MD3Spacing.space100,
                                      ),
                                      child: FilterChip(
                                        selected: _selectedType == t.$1,
                                        label: Text(t.$2),
                                        onSelected: (_) {
                                          if (_selectedType == t.$1) return;
                                          setState(() => _selectedType = t.$1);
                                          _load(reset: true);
                                        },
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (widget.section.isCategorySection)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                            margin,
                            MD3Spacing.space50,
                            margin,
                            MD3Spacing.space100,
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: _categorySorts.map((s) {
                                return Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: MD3Spacing.space100,
                                  ),
                                  child: ChoiceChip(
                                    selected: _selectedSort == s.$1,
                                    label: Text(s.$2),
                                    onSelected: (_) {
                                      if (_selectedSort == s.$1) return;
                                      setState(() => _selectedSort = s.$1);
                                      _load(reset: true);
                                    },
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
                    if (_items.isEmpty)
                      SliverFillRemaining(
                        child: AsyncStatePlaceholder(
                          isLoading: _isLoading,
                          error: _error,
                          isEmpty: true,
                          useSkeletonOnLoad: true,
                          actionLabel: '重新加载',
                          onAction: () => _load(reset: true),
                          onRetry: () => _load(reset: true),
                        ),
                      )
                    else ...[
                      SliverPadding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          margin,
                          MD3Spacing.space50,
                          margin,
                          (_hasMore || _isLoadingMore)
                              ? MD3Spacing.space200
                              : MD3Spacing.space300,
                        ),
                        sliver: SliverGrid.builder(
                          gridDelegate: buildComicGridDelegate(
                            widget.deps.store.gridColumns,
                            maxCrossAxisExtent: 196,
                          ),
                          itemCount: _items.length,
                          itemBuilder: (_, index) {
                            final item = _items[index];
                            return ComicCard(
                              comic: item,
                              httpClient: widget.deps.httpClient,
                              progress: widget.deps.store.getProgress(
                                item.source,
                                item.id,
                              ),
                              onTap: () => _openDetail(item),
                            );
                          },
                        ),
                      ),
                      if (_hasMore || _isLoadingMore)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              bottom: MD3Spacing.space400,
                            ),
                            child: Center(
                              child: _isLoadingMore
                                  ? const CircularProgressIndicator()
                                  : FluidButton(
                                      label: '加载更多',
                                      variant: FluidButtonVariant.tonal,
                                      onPressed: () => _load(reset: false),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              if (_error != null && _items.isNotEmpty)
                PositionedDirectional(
                  start: margin,
                  end: margin,
                  bottom: MD3Spacing.space200,
                  child: InlineErrorBanner(
                    message: _error!,
                    onRetry: () => _load(reset: _items.isEmpty),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

extension on JmPromoteSection {
  bool get isPromotePageZero => !isSerialization && !isCategorySection;
}
