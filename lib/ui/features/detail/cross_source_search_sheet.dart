import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/app_dependencies.dart';
import '../../../core/theme/md3_tokens.dart';
import '../../../data/services/cross_source_matcher.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';
import '../../prism/aura_components.dart';
import '../../widgets/async_state_view.dart';
import '../../widgets/jm_descrambled_image.dart';
import '../settings/settings_screen.dart';
import 'comic_detail_screen.dart';

enum _TargetSearchPhase { idle, loading, done, needsLogin, error }

class _TargetSourceState {
  _TargetSearchPhase phase = _TargetSearchPhase.idle;
  List<CrossSourceMatch> matches = const [];
  String? error;
}

/// Cross-source comic finder sheet/page searching all other comic sources
/// concurrently with non-blocking progressive rendering.
class CrossSourceSearchScreen extends StatefulWidget {
  const CrossSourceSearchScreen({
    super.key,
    required this.deps,
    required this.sourceSummary,
    this.sourceDetail,
    this.onSearchTag,
    this.onSearchScope,
    this.onOpenSettings,
  });

  final AppDependencies deps;
  final ComicSummary sourceSummary;
  final ComicDetail? sourceDetail;
  final void Function(ComicSource source, String tagQuery)? onSearchTag;
  final void Function(SourceScope scope, String query)? onSearchScope;
  final VoidCallback? onOpenSettings;

  @override
  State<CrossSourceSearchScreen> createState() =>
      _CrossSourceSearchScreenState();
}

class _CrossSourceSearchScreenState extends State<CrossSourceSearchScreen> {
  late final List<CrossSourceCandidateQuery> _candidates;
  late final List<ComicSource> _targets;
  late final TextEditingController _queryController;
  final Map<ComicSource, _TargetSourceState> _states = {};

  ComicSource? _filterSource;
  String _activeQuery = '';
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    _candidates = CrossSourceMatcher.buildCandidateQueries(
      widget.sourceSummary,
      detail: widget.sourceDetail,
    );
    _targets = CrossSourceMatcher.targetSourcesFor(widget.sourceSummary.source);
    for (final t in _targets) {
      _states[t] = _TargetSourceState();
    }
    final initialQuery = _candidates.isNotEmpty
        ? _candidates.first.query
        : widget.sourceSummary.title.trim();
    _queryController = TextEditingController(text: initialQuery);
    _activeQuery = initialQuery;
    _startSearch(initialQuery, skipPreSetState: true);
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _startSearch(String rawQuery, {bool skipPreSetState = false}) {
    final clean = rawQuery.trim();
    if (clean.isEmpty) return;

    final seq = ++_searchSeq;
    _activeQuery = clean;
    for (final target in _targets) {
      final st = _states[target]!;
      if (target == ComicSource.bika && !widget.deps.store.isBikaLoggedIn) {
        st.phase = _TargetSearchPhase.needsLogin;
        st.matches = const [];
        st.error = null;
      } else {
        st.phase = _TargetSearchPhase.loading;
        st.matches = const [];
        st.error = null;
      }
    }
    if (!skipPreSetState && mounted) {
      setState(() {});
    }

    for (final target in _targets) {
      if (target == ComicSource.bika && !widget.deps.store.isBikaLoggedIn) {
        continue;
      }
      unawaited(_searchSingleSource(target, clean, seq));
    }
  }

  Future<void> _searchSingleSource(
    ComicSource target,
    String query,
    int seq, {
    bool resetToLoading = false,
  }) async {
    final st = _states[target]!;
    if (resetToLoading && mounted) {
      setState(() {
        st.phase = _TargetSearchPhase.loading;
        st.error = null;
      });
    }

    try {
      final matches = await CrossSourceMatcher.searchSource(
        deps: widget.deps,
        target: target,
        query: query,
        source: widget.sourceSummary,
        sourceDetail: widget.sourceDetail,
      );
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        st.phase = _TargetSearchPhase.done;
        st.matches = matches;
        st.error = null;
      });
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        st.phase = _TargetSearchPhase.error;
        st.error = e.toString();
      });
    }
  }

  Future<void> _openBikaSettings() async {
    await openBikaSettingsPage(context, widget.deps);
    if (!mounted) return;
    if (widget.deps.store.isBikaLoggedIn && _activeQuery.isNotEmpty) {
      await _searchSingleSource(
        ComicSource.bika,
        _activeQuery,
        _searchSeq,
        resetToLoading: true,
      );
    } else {
      setState(() {});
    }
  }

  void _openInMainSearch() {
    final q = _queryController.text.trim().isNotEmpty
        ? _queryController.text.trim()
        : _activeQuery;
    if (widget.onSearchScope != null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onSearchScope!(SourceScope.all, q);
    } else if (widget.onSearchTag != null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onSearchTag!(_targets.first, q);
    } else {
      Navigator.of(context).pop(q);
    }
  }

  void _openComicDetail(ComicSummary comic) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComicDetailScreen(
          deps: widget.deps,
          summary: comic,
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  List<CrossSourceMatch> _visibleMatches() {
    final list = <CrossSourceMatch>[];
    for (final target in _targets) {
      if (_filterSource != null && _filterSource != target) continue;
      final st = _states[target];
      if (st != null && st.matches.isNotEmpty) {
        list.addAll(st.matches);
      }
    }
    list.sort((a, b) => b.score.compareTo(a.score));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pageMargin = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(context).width);
    final pendingSources = _targets
        .where((t) => _states[t]?.phase == _TargetSearchPhase.loading)
        .toList();
    final visibleMatches = _visibleMatches();
    final allDone = _targets.every(
      (t) =>
          _states[t]?.phase != _TargetSearchPhase.loading &&
          _states[t]?.phase != _TargetSearchPhase.idle,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '跨源找同本',
          style: Md3Typography.emphasized(theme.textTheme.titleLarge),
        ),
        actions: [
          TextButton.icon(
            key: const Key('cross_source_open_search_page'),
            onPressed: _openInMainSearch,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('在搜索页查看更多'),
          ),
          const SizedBox(width: MD3Spacing.space50),
        ],
      ),
      body: ListView(
        padding: EdgeInsetsDirectional.fromSTEB(
          pageMargin,
          MD3Spacing.space100,
          pageMargin,
          MD3Spacing.space400,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SurfaceCard(
                    level: MD3SurfaceLevel.level1,
                    padding: const EdgeInsetsDirectional.all(MD3Spacing.space150),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前作品（${widget.sourceSummary.source.displayName}）',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(height: MD3Spacing.space50),
                        Text(
                          widget.sourceSummary.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Md3Typography.emphasized(
                            theme.textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(height: MD3Spacing.space125),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('cross_source_query_input'),
                                controller: _queryController,
                                textInputAction: TextInputAction.search,
                                decoration: const InputDecoration(
                                  labelText: '检索关键词（支持手动编辑）',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onSubmitted: _startSearch,
                              ),
                            ),
                            const SizedBox(width: MD3Spacing.space100),
                            FluidButton(
                              key: const Key('cross_source_submit_button'),
                              label: '搜索',
                              icon: Icons.search_rounded,
                              size: FluidButtonSize.medium,
                              onPressed: () =>
                                  _startSearch(_queryController.text),
                            ),
                          ],
                        ),
                        if (_candidates.isNotEmpty) ...[
                          const SizedBox(height: MD3Spacing.space125),
                          Text(
                            '候选检索词',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: MD3Spacing.space75),
                          Wrap(
                            spacing: MD3Spacing.space100,
                            runSpacing: MD3Spacing.space75,
                            children: _candidates.map((cand) {
                              final selected = _activeQuery == cand.query;
                              return ChoiceChip(
                                selected: selected,
                                label: Text('${cand.label}: ${cand.query}'),
                                onSelected: (_) {
                                  _queryController.text = cand.query;
                                  _queryController.selection =
                                      TextSelection.collapsed(
                                    offset: cand.query.length,
                                  );
                                  _startSearch(cand.query);
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: MD3Spacing.space125),
                  Wrap(
                    spacing: MD3Spacing.space100,
                    runSpacing: MD3Spacing.space75,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ChoiceChip(
                        selected: _filterSource == null,
                        label: Text(
                          '按匹配度 (${_targets.fold<int>(0, (sum, t) => sum + (_states[t]?.matches.length ?? 0))})',
                          style: Md3Typography.tabularFigures(null),
                        ),
                        onSelected: (_) => setState(() => _filterSource = null),
                      ),
                      ..._targets.map((t) {
                        final count = _states[t]?.matches.length ?? 0;
                        return ChoiceChip(
                          selected: _filterSource == t,
                          label: Text(
                            '${t.displayName} ($count)',
                            style: Md3Typography.tabularFigures(null),
                          ),
                          onSelected: (_) => setState(() => _filterSource = t),
                        );
                      }),
                    ],
                  ),
                  if (pendingSources.isNotEmpty) ...[
                    const SizedBox(height: MD3Spacing.space125),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: StatusBadge(
                        label:
                            '正在检索 ${pendingSources.map((s) => s.displayName).join('、')}...',
                        tone: AuraStatusTone.info,
                        icon: Icons.sync_rounded,
                        livePulse: false,
                      ),
                    ),
                  ],
                  if (_states[ComicSource.bika]?.phase ==
                      _TargetSearchPhase.needsLogin) ...[
                    const SizedBox(height: MD3Spacing.space125),
                    SurfaceCard(
                      level: MD3SurfaceLevel.level1,
                      padding: const EdgeInsetsDirectional.all(
                        MD3Spacing.space150,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, color: cs.primary),
                          const SizedBox(width: MD3Spacing.space125),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '哔咔 (Bika) 尚未登录',
                                  style: Md3Typography.emphasized(
                                    theme.textTheme.titleSmall,
                                  ),
                                ),
                                const SizedBox(height: MD3Spacing.space25),
                                Text(
                                  '已自动跳过哔咔请求以避免鉴权错误，登录后可立即检索哔咔同本。',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: MD3Spacing.space100),
                          FluidButton(
                            key: const Key('cross_source_bika_login_button'),
                            label: '去登录',
                            size: FluidButtonSize.compact,
                            variant: FluidButtonVariant.tonal,
                            onPressed: _openBikaSettings,
                          ),
                        ],
                      ),
                    ),
                  ],
                  for (final target in _targets)
                    if (_states[target]?.phase == _TargetSearchPhase.error &&
                        _states[target]?.error != null) ...[
                      const SizedBox(height: MD3Spacing.space125),
                      InlineErrorBanner(
                        message:
                            '${target.displayName} 检索失败：${_states[target]!.error}',
                        onRetry: () => _searchSingleSource(
                          target,
                          _activeQuery,
                          _searchSeq,
                          resetToLoading: true,
                        ),
                      ),
                    ],
                  const SizedBox(height: MD3Spacing.space150),
                  if (visibleMatches.isEmpty && pendingSources.isNotEmpty)
                    const Padding(
                      padding: EdgeInsetsDirectional.symmetric(
                        vertical: MD3Spacing.space300,
                      ),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (visibleMatches.isEmpty && allDone)
                    AsyncStatePlaceholder(
                      isLoading: false,
                      error: null,
                      isEmpty: true,
                      emptyTitle: '暂无高匹配度的跨源结果',
                      emptySubtitle: '可以点击上方其他候选词或编辑关键词后重新检索',
                      actionLabel: '在搜索页查看更多',
                      onAction: _openInMainSearch,
                      onRetry: () => _startSearch(_activeQuery),
                    )
                  else
                    for (final match in visibleMatches) ...[
                      _CrossSourceMatchCard(
                        match: match,
                        deps: widget.deps,
                        onTap: () => _openComicDetail(match.comic),
                      ),
                      const SizedBox(height: MD3Spacing.space100),
                    ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CrossSourceMatchCard extends StatelessWidget {
  const _CrossSourceMatchCard({
    required this.match,
    required this.deps,
    required this.onTap,
  });

  final CrossSourceMatch match;
  final AppDependencies deps;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final comic = match.comic;
    final tone = switch (match.confidence) {
      CrossSourceConfidence.high => AuraStatusTone.ok,
      CrossSourceConfidence.medium => AuraStatusTone.info,
      CrossSourceConfidence.low => AuraStatusTone.neutral,
    };

    return SurfaceCard(
      level: MD3SurfaceLevel.level1,
      enableHoverLift: true,
      padding: const EdgeInsetsDirectional.all(MD3Spacing.space150),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(MD3Radius.small),
            child: SizedBox(
              width: 82,
              height: 112,
              child: HedoneImage(
                url: comic.coverUrl,
                httpClient: deps.httpClient,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(width: MD3Spacing.space150),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: MD3Spacing.space75,
                  runSpacing: MD3Spacing.space50,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(
                      label: comic.badgeLabel,
                      tone: AuraStatusTone.info,
                    ),
                    StatusBadge(
                      label: '${match.confidence.label} · ${match.percent}%',
                      tone: tone,
                    ),
                    if (comic.pageCount != null && comic.pageCount! > 0)
                      Text(
                        '${comic.pageCount}P',
                        style: Md3Typography.tabularFigures(
                          theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: MD3Spacing.space75),
                Text(
                  comic.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Md3Typography.emphasized(theme.textTheme.titleSmall),
                ),
                if (comic.author.isNotEmpty) ...[
                  const SizedBox(height: MD3Spacing.space50),
                  Text(
                    '作者：${comic.author}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
                if (match.matchedReasons.isNotEmpty) ...[
                  const SizedBox(height: MD3Spacing.space75),
                  Text(
                    match.matchedReasons.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
