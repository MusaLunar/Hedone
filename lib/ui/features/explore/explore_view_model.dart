import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/app_dependencies.dart';
import '../../../data/bika/bika_repository.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';

enum JmExploreTab {
  promote('推荐'),
  latest('最新'),
  weekly('每周必看');

  const JmExploreTab(this.label);
  final String label;
}

enum BikaExploreTab {
  leaderboard('排行榜'),
  latest('最新'),
  random('随机推荐'),
  categories('分类');

  const BikaExploreTab(this.label);
  final String label;
}

enum EhExploreTab {
  frontPage('最新'),
  popular('热门'),
  toplist('排行榜'),
  watched('关注');

  const EhExploreTab(this.label);
  final String label;
}

class ExploreViewModel extends ChangeNotifier {
  ExploreViewModel({required this.deps});

  final AppDependencies deps;

  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;
  int _requestGeneration = 0;

  // Multi-source aggregated state (progressive independent loading)
  JmPromoteSection? _aggFeaturedSection;
  List<ComicSummary> _aggFeatured = [];
  List<ComicSummary> _aggItems = [];
  List<ComicSummary> _aggJmPromoteItems = [];
  List<ComicSummary> _aggJmItems = [];
  List<ComicSummary> _aggBikaItems = [];
  List<ComicSummary> _aggEhItems = [];
  List<ComicSummary> _aggExtraItems = [];
  int _aggJmPage = 1;
  int _aggBikaPage = 1;
  String? _aggEhNextCursor;
  bool _aggJmHasMore = true;
  bool _aggBikaHasMore = true;
  bool _aggEhHasMore = true;
  bool _aggJmLoading = false;
  bool _aggBikaLoading = false;
  bool _aggEhLoading = false;
  bool _aggPromoteLoading = false;
  String? _aggJmError;
  String? _aggBikaError;
  String? _aggEhError;

  // JMComic dedicated state
  JmExploreTab _jmTab = JmExploreTab.promote;
  List<JmPromoteSection> _jmPromoteSections = [];
  List<ComicSummary> _jmLatestItems = [];
  int _jmLatestPage = 1;
  bool _jmLatestHasMore = true;
  JmWeekMeta? _jmWeekMeta;
  String _selectedWeekPeriodId = '';
  String _selectedWeekTypeId = 'manga';
  List<ComicSummary> _jmWeekItems = [];
  int _jmWeekPage = 0;
  bool _jmWeekHasMore = false;

  // Bika dedicated state
  BikaExploreTab _bikaTab = BikaExploreTab.leaderboard;
  String _bikaLeaderboardWindow = 'H24';
  String _bikaSort = 'dd';
  String _bikaCategory = '';
  List<BikaCategoryItem> _bikaCategories = [];
  List<ComicSummary> _bikaItems = [];
  int _bikaPage = 1;
  bool _bikaHasMore = false;

  // E-Hentai dedicated state
  EhExploreTab _ehTab = EhExploreTab.frontPage;
  List<ComicSummary> _ehItems = [];
  String? _ehNextCursor;
  bool _ehHasMore = false;
  String _ehToplistBoard = '15';
  int _ehToplistPage = 0;

  SourceScope get scope => deps.store.exploreScope;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  String? get error => _error;

  JmPromoteSection? get aggFeaturedSection => _aggFeaturedSection;
  List<ComicSummary> get aggFeatured => _aggFeatured;
  List<ComicSummary> get aggItems => _aggItems;
  bool get aggHasMore => _aggJmHasMore || _aggBikaHasMore || _aggEhHasMore;
  bool get aggJmLoading => _aggJmLoading;
  bool get aggBikaLoading => _aggBikaLoading;
  bool get aggEhLoading => _aggEhLoading;
  String? get aggJmError => _aggJmError;
  String? get aggBikaError => _aggBikaError;
  String? get aggEhError => _aggEhError;

  bool get isAggPartialLoading =>
      scope == SourceScope.all &&
      (_aggJmLoading || _aggBikaLoading || _aggEhLoading || _aggPromoteLoading) &&
      (_aggItems.isNotEmpty || _aggFeatured.isNotEmpty);

  String? get aggPendingHint {
    if (!isAggPartialLoading) return null;
    final ready = <String>[
      if (_aggJmItems.isNotEmpty) 'JMComic',
      if (_aggBikaItems.isNotEmpty) 'Bika',
      if (_aggEhItems.isNotEmpty) 'E-Hentai',
    ];
    final waiting = <String>[
      if (_aggJmLoading) 'JMComic',
      if (_aggBikaLoading) 'Bika',
      if (_aggEhLoading) 'E-Hentai',
    ];
    if (ready.isNotEmpty && waiting.isNotEmpty) {
      return '${ready.join('、')} 已就绪，正在等待 ${waiting.join('、')}...';
    }
    if (waiting.length == 1) {
      return '正在加载 ${waiting.single}...';
    }
    if (_aggPromoteLoading && waiting.isEmpty) {
      return '正在加载 JMComic 精选推荐...';
    }
    return '正在同步多源内容...';
  }

  String? get aggPartialError {
    if (scope != SourceScope.all) return null;
    final parts = <String>[];
    if (_aggJmError != null) parts.add('JMComic: $_aggJmError');
    if (_aggBikaError != null) parts.add('Bika: $_aggBikaError');
    if (_aggEhError != null) parts.add('E-Hentai: $_aggEhError');
    if (parts.isEmpty) return null;
    return parts.join(' | ');
  }

  JmExploreTab get jmTab => _jmTab;
  List<JmPromoteSection> get jmPromoteSections => _jmPromoteSections;
  List<ComicSummary> get jmLatestItems => _jmLatestItems;
  bool get jmLatestHasMore => _jmLatestHasMore;
  JmWeekMeta? get jmWeekMeta => _jmWeekMeta;
  String get selectedWeekPeriodId => _selectedWeekPeriodId;
  String get selectedWeekTypeId => _selectedWeekTypeId;
  List<ComicSummary> get jmWeekItems => _jmWeekItems;
  bool get jmWeekHasMore => _jmWeekHasMore;

  BikaExploreTab get bikaTab => _bikaTab;
  String get bikaLeaderboardWindow => _bikaLeaderboardWindow;
  String get bikaSort => _bikaSort;
  String get bikaCategory => _bikaCategory;
  List<BikaCategoryItem> get bikaCategories => _bikaCategories;
  List<ComicSummary> get bikaItems => _bikaItems;
  bool get bikaHasMore => _bikaHasMore;

  EhExploreTab get ehTab => _ehTab;
  List<ComicSummary> get ehItems => _ehItems;
  bool get ehHasMore => _ehHasMore;
  String get ehToplistBoard => _ehToplistBoard;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (_isLoading) return;
    switch (scope) {
      case SourceScope.all:
        if (_aggItems.isEmpty &&
            !_aggJmLoading &&
            !_aggBikaLoading &&
            !_aggEhLoading) {
          await refresh();
        }
      case SourceScope.jmcomic:
        if (_jmTab == JmExploreTab.promote && _jmPromoteSections.isEmpty) {
          await refresh();
        } else if (_jmTab == JmExploreTab.latest && _jmLatestItems.isEmpty) {
          await refresh();
        } else if (_jmTab == JmExploreTab.weekly && _jmWeekItems.isEmpty) {
          await refresh();
        }
      case SourceScope.bika:
        if (deps.store.isBikaLoggedIn && _bikaItems.isEmpty) {
          await refresh();
        }
      case SourceScope.ehentai:
        if (_ehItems.isEmpty) await refresh();
    }
  }

  Future<void> setScope(SourceScope next) async {
    if (scope == next) return;
    _requestGeneration++;
    await deps.store.setExploreScope(next);
    _error = null;
    _isLoading = false;
    _aggJmLoading = false;
    _aggBikaLoading = false;
    _aggEhLoading = false;
    _aggPromoteLoading = false;
    _safeNotify();
    await ensureLoaded();
  }

  Future<void> setJmTab(JmExploreTab tab) async {
    if (_jmTab == tab) return;
    _jmTab = tab;
    _error = null;
    _safeNotify();
    await ensureLoaded();
  }

  Future<void> setBikaTab(BikaExploreTab tab) async {
    if (_bikaTab == tab) return;
    _bikaTab = tab;
    _bikaItems = [];
    _bikaPage = 1;
    _bikaHasMore = false;
    _error = null;
    _safeNotify();
    await refresh();
  }

  Future<void> setBikaLeaderboardWindow(String window) async {
    if (_bikaLeaderboardWindow == window) return;
    _bikaLeaderboardWindow = window;
    _bikaItems = [];
    await refresh();
  }

  Future<void> setBikaSort(String sort) async {
    if (_bikaSort == sort) return;
    _bikaSort = sort;
    _bikaItems = [];
    _bikaPage = 1;
    await refresh();
  }

  Future<void> setBikaCategory(String category) async {
    if (_bikaCategory == category) return;
    _bikaCategory = category;
    _bikaItems = [];
    _bikaPage = 1;
    await refresh();
  }

  Future<void> setEhTab(EhExploreTab tab) async {
    if (_ehTab == tab) return;
    _ehTab = tab;
    _ehItems = [];
    _ehNextCursor = null;
    _ehToplistPage = 0;
    _error = null;
    _safeNotify();
    await refresh();
  }

  Future<void> setEhToplistBoard(String boardId) async {
    if (_ehToplistBoard == boardId) return;
    _ehToplistBoard = boardId;
    _ehToplistPage = 0;
    _ehItems = [];
    await refresh();
  }

  Future<void> toggleEhCategoryBit(int bit) async {
    final nextMask = deps.store.ehCategoryMask ^ bit;
    await deps.store.setEhCategoryMask(nextMask == 0 ? bit : nextMask);
    if (scope == SourceScope.ehentai && _ehTab == EhExploreTab.frontPage) {
      await refresh();
    } else if (scope == SourceScope.all) {
      await refresh();
    }
  }

  Future<void> setWeekFilter({String? periodId, String? typeId}) async {
    if (periodId != null) _selectedWeekPeriodId = periodId;
    if (typeId != null) _selectedWeekTypeId = typeId;
    _jmWeekPage = 0;
    _jmWeekItems = [];
    await refresh();
  }

  Future<void> refresh() async {
    final gen = ++_requestGeneration;
    _isLoading = true;
    _error = null;
    _safeNotify();

    try {
      switch (scope) {
        case SourceScope.all:
          await _loadAggregatedReset(gen);
        case SourceScope.jmcomic:
          await _loadJm(reset: true, gen: gen);
          if (gen == _requestGeneration) _isLoading = false;
        case SourceScope.bika:
          await _loadBika(reset: true, gen: gen);
          if (gen == _requestGeneration) _isLoading = false;
        case SourceScope.ehentai:
          await _loadEh(reset: true, gen: gen);
          if (gen == _requestGeneration) _isLoading = false;
      }
    } catch (e) {
      if (gen == _requestGeneration) {
        _error = e.toString();
        _isLoading = false;
      }
    } finally {
      _safeNotify();
    }
  }

  Future<void> loadMore() async {
    if (_isLoading || _isLoadingMore) return;
    if (scope == SourceScope.all && !aggHasMore) return;
    if (scope == SourceScope.bika && !_bikaHasMore) return;
    if (scope == SourceScope.ehentai && !_ehHasMore) return;

    final gen = _requestGeneration;
    _isLoadingMore = true;
    _safeNotify();

    try {
      switch (scope) {
        case SourceScope.all:
          await _loadAggregatedMore(gen);
        case SourceScope.jmcomic:
          await _loadJm(reset: false, gen: gen);
        case SourceScope.bika:
          await _loadBika(reset: false, gen: gen);
        case SourceScope.ehentai:
          await _loadEh(reset: false, gen: gen);
      }
    } catch (e) {
      if (gen == _requestGeneration) {
        _error = e.toString();
      }
    } finally {
      if (gen == _requestGeneration) {
        _isLoadingMore = false;
        _safeNotify();
      }
    }
  }

  Future<void> retryFailedAggSources() async {
    if (scope != SourceScope.all) return;
    final gen = _requestGeneration;
    final retryJm = _aggJmError != null && !_aggJmLoading;
    final retryBika =
        deps.store.isBikaLoggedIn && _aggBikaError != null && !_aggBikaLoading;
    final retryEh = _aggEhError != null && !_aggEhLoading;
    if (!retryJm && !retryBika && !retryEh) {
      await refresh();
      return;
    }

    final tasks = <Future<void>>[];
    if (retryJm) {
      _aggJmLoading = true;
      _aggJmError = null;
      tasks.add(_fetchAggJmPage(gen: gen, reset: _aggJmItems.isEmpty));
    }
    if (retryBika) {
      _aggBikaLoading = true;
      _aggBikaError = null;
      tasks.add(_fetchAggBikaPage(gen: gen, reset: _aggBikaItems.isEmpty));
    }
    if (retryEh) {
      _aggEhLoading = true;
      _aggEhError = null;
      tasks.add(_fetchAggEhPage(gen: gen, reset: _aggEhItems.isEmpty));
    }
    _safeNotify();
    await Future.wait(tasks);
  }

  Future<void> _loadAggregatedReset(int gen) async {
    final bikaEnabled = deps.store.isBikaLoggedIn;
    _aggJmPage = 1;
    _aggBikaPage = 1;
    _aggEhNextCursor = null;
    _aggJmHasMore = true;
    _aggBikaHasMore = bikaEnabled;
    _aggEhHasMore = true;
    _aggJmItems = [];
    _aggBikaItems = [];
    _aggEhItems = [];
    _aggJmPromoteItems = [];
    _aggExtraItems = [];
    _aggItems = [];
    _aggFeatured = [];
    _aggFeaturedSection = null;
    _aggJmError = null;
    _aggBikaError = null;
    _aggEhError = null;
    _aggJmLoading = true;
    _aggBikaLoading = bikaEnabled;
    _aggEhLoading = true;
    _aggPromoteLoading = true;
    _safeNotify();

    final firstContentReady = Completer<void>();

    void maybeResolveInitial() {
      if (firstContentReady.isCompleted) return;
      if (_aggItems.isNotEmpty ||
          (!_aggJmLoading && !_aggBikaLoading && !_aggEhLoading)) {
        firstContentReady.complete();
      }
    }

    // Fire JM Promote, JM Latest, Bika (if logged in), and EH Latest concurrently.
    deps.jmRepo.fetchPromote().then(
      (sections) {
        if (gen != _requestGeneration || _disposed) return;
        _aggPromoteLoading = false;
        if (sections.isNotEmpty) {
          _aggFeaturedSection = sections.first;
          _aggJmPromoteItems = sections.first.items;
          _rebuildAggregatedFeeds();
          if (_aggItems.isNotEmpty ||
              (!_aggJmLoading && !_aggBikaLoading && !_aggEhLoading)) {
            _isLoading = false;
          }
        }
        _safeNotify();
      },
      onError: (_) {
        if (gen != _requestGeneration || _disposed) return;
        _aggPromoteLoading = false;
        _safeNotify();
      },
    );

    _fetchAggJmPage(
      gen: gen,
      reset: true,
      onSettled: maybeResolveInitial,
    );
    if (bikaEnabled) {
      _fetchAggBikaPage(
        gen: gen,
        reset: true,
        onSettled: maybeResolveInitial,
      );
    }
    _fetchAggEhPage(
      gen: gen,
      reset: true,
      onSettled: maybeResolveInitial,
    );

    await firstContentReady.future;
  }

  /// Round-robin interleaves multiple source lists while deduplicating [uniqueKey].
  static List<ComicSummary> interleaveSources(
    List<List<ComicSummary>> lists, {
    int? maxTotal,
  }) {
    final result = <ComicSummary>[];
    final seen = <String>{};
    var maxLen = 0;
    for (final list in lists) {
      if (list.length > maxLen) maxLen = list.length;
    }
    for (var i = 0; i < maxLen; i++) {
      for (final list in lists) {
        if (i >= list.length) continue;
        final item = list[i];
        if (seen.add(item.uniqueKey)) {
          result.add(item);
          if (maxTotal != null && result.length >= maxTotal) {
            return result;
          }
        }
      }
    }
    return result;
  }

  void _rebuildAggregatedFeeds() {
    final jmTop = _aggJmPromoteItems.isNotEmpty
        ? _aggJmPromoteItems.take(6).toList()
        : (_aggJmItems.length >= 2
              ? _aggJmItems.take(5).toList()
              : const <ComicSummary>[]);
    final bikaTop = _aggBikaItems.length >= 2
        ? _aggBikaItems
              .take((_aggBikaItems.length ~/ 2).clamp(1, 6))
              .toList()
        : const <ComicSummary>[];
    final ehSorted = List<ComicSummary>.from(_aggEhItems)
      ..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
    final ehTop = ehSorted.length >= 2
        ? ehSorted.take((ehSorted.length ~/ 2).clamp(1, 6)).toList()
        : const <ComicSummary>[];

    _aggFeatured = interleaveSources(
      [jmTop, bikaTop, ehTop],
      maxTotal: 15,
    );

    final featuredKeys = _aggFeatured.map((e) => e.uniqueKey).toSet();
    final firstWave = interleaveSources([
      [
        for (final item in _aggJmItems)
          if (!featuredKeys.contains(item.uniqueKey)) item,
      ],
      [
        for (final item in _aggBikaItems)
          if (!featuredKeys.contains(item.uniqueKey)) item,
      ],
      [
        for (final item in _aggEhItems)
          if (!featuredKeys.contains(item.uniqueKey)) item,
      ],
    ]);
    if (_aggExtraItems.isEmpty) {
      _aggItems = firstWave;
    } else {
      final seen = firstWave.map((e) => e.uniqueKey).toSet();
      _aggItems = [
        ...firstWave,
        for (final extra in _aggExtraItems)
          if (!featuredKeys.contains(extra.uniqueKey) &&
              seen.add(extra.uniqueKey))
            extra,
      ];
    }
  }

  Future<List<ComicSummary>> _fetchAggJmPage({
    required int gen,
    required bool reset,
    VoidCallback? onSettled,
  }) async {
    try {
      final res = await deps.jmRepo.fetchLatest(page: _aggJmPage);
      if (gen != _requestGeneration || _disposed) return const [];
      _aggJmLoading = false;
      _aggJmError = null;
      _aggJmHasMore = res.hasMore;
      if (res.hasMore) _aggJmPage++;

      if (res.items.isNotEmpty) {
        if (reset) {
          _aggJmItems = res.items;
          _rebuildAggregatedFeeds();
        }
        _isLoading = false;
        _error = null;
      } else {
        _finalizeAggErrorIfEmpty();
      }
      return res.items;
    } catch (e) {
      if (gen != _requestGeneration || _disposed) return const [];
      _aggJmLoading = false;
      _aggJmError = e.toString();
      _aggJmHasMore = false;
      _finalizeAggErrorIfEmpty();
      return const [];
    } finally {
      if (gen == _requestGeneration && !_disposed) {
        _safeNotify();
        onSettled?.call();
      }
    }
  }

  Future<List<ComicSummary>> _fetchAggBikaPage({
    required int gen,
    required bool reset,
    VoidCallback? onSettled,
  }) async {
    try {
      final res = await deps.bikaRepo.fetchComics(sort: 'dd', page: _aggBikaPage);
      if (gen != _requestGeneration || _disposed) return const [];
      _aggBikaLoading = false;
      _aggBikaError = null;
      _aggBikaHasMore = res.hasMore;
      if (res.hasMore) _aggBikaPage++;

      if (res.items.isNotEmpty) {
        if (reset) {
          _aggBikaItems = res.items;
          _rebuildAggregatedFeeds();
        }
        _isLoading = false;
        _error = null;
      } else {
        _finalizeAggErrorIfEmpty();
      }
      return res.items;
    } catch (e) {
      if (gen != _requestGeneration || _disposed) return const [];
      _aggBikaLoading = false;
      _aggBikaError = e.toString();
      _aggBikaHasMore = false;
      _finalizeAggErrorIfEmpty();
      return const [];
    } finally {
      if (gen == _requestGeneration && !_disposed) {
        _safeNotify();
        onSettled?.call();
      }
    }
  }

  Future<List<ComicSummary>> _fetchAggEhPage({
    required int gen,
    required bool reset,
    VoidCallback? onSettled,
  }) async {
    try {
      final res = await deps.ehRepo.fetchGalleryList(
        nextCursor: _aggEhNextCursor,
      );
      if (gen != _requestGeneration || _disposed) return const [];
      _aggEhLoading = false;
      _aggEhError = null;
      _aggEhNextCursor = res.nextCursor;
      _aggEhHasMore = res.hasMore;

      if (res.items.isNotEmpty) {
        if (reset) {
          _aggEhItems = res.items;
          _rebuildAggregatedFeeds();
        }
        _isLoading = false;
        _error = null;
      } else {
        _finalizeAggErrorIfEmpty();
      }
      return res.items;
    } catch (e) {
      if (gen != _requestGeneration || _disposed) return const [];
      _aggEhLoading = false;
      _aggEhError = e.toString();
      _aggEhHasMore = false;
      _finalizeAggErrorIfEmpty();
      return const [];
    } finally {
      if (gen == _requestGeneration && !_disposed) {
        _safeNotify();
        onSettled?.call();
      }
    }
  }

  Future<void> _loadAggregatedMore(int gen) async {
    final fetchJm = _aggJmHasMore && !_aggJmLoading && _aggJmError == null;
    final fetchBika =
        deps.store.isBikaLoggedIn &&
        _aggBikaHasMore &&
        !_aggBikaLoading &&
        _aggBikaError == null;
    final fetchEh = _aggEhHasMore && !_aggEhLoading && _aggEhError == null;
    if (!fetchJm && !fetchBika && !fetchEh) return;

    Future<List<ComicSummary>>? jmFuture;
    Future<List<ComicSummary>>? bikaFuture;
    Future<List<ComicSummary>>? ehFuture;
    if (fetchJm) {
      _aggJmLoading = true;
      jmFuture = _fetchAggJmPage(gen: gen, reset: false);
    }
    if (fetchBika) {
      _aggBikaLoading = true;
      bikaFuture = _fetchAggBikaPage(gen: gen, reset: false);
    }
    if (fetchEh) {
      _aggEhLoading = true;
      ehFuture = _fetchAggEhPage(gen: gen, reset: false);
    }
    _safeNotify();
    final batches = await Future.wait([
      ?jmFuture,
      ?bikaFuture,
      ?ehFuture,
    ]);
    if (gen != _requestGeneration || _disposed) return;
    final mixed = interleaveSources(batches);
    if (mixed.isNotEmpty) {
      final seen = {
        ..._aggItems.map((e) => e.uniqueKey),
        ..._aggExtraItems.map((e) => e.uniqueKey),
      };
      _aggExtraItems = [
        ..._aggExtraItems,
        for (final item in mixed)
          if (seen.add(item.uniqueKey)) item,
      ];
      _rebuildAggregatedFeeds();
      _safeNotify();
    }
  }

  void _finalizeAggErrorIfEmpty() {
    if (!_aggJmLoading && !_aggBikaLoading && !_aggEhLoading) {
      _isLoading = false;
      if (_aggItems.isEmpty && _aggFeatured.isEmpty) {
        final combined = aggPartialError;
        if (combined != null) {
          _error = combined;
        }
      }
    }
  }

  Future<void> _loadBika({required bool reset, required int gen}) async {
    if (!deps.store.isBikaLoggedIn) {
      _bikaItems = [];
      _bikaHasMore = false;
      _error = null;
      return;
    }

    if (reset) {
      _bikaPage = 1;
    }

    final ComicListResult res;
    switch (_bikaTab) {
      case BikaExploreTab.leaderboard:
        if (!reset) return;
        res = await deps.bikaRepo.fetchLeaderboard(tt: _bikaLeaderboardWindow);
      case BikaExploreTab.latest:
        if (!reset && !_bikaHasMore) return;
        res = await deps.bikaRepo.fetchComics(sort: _bikaSort, page: _bikaPage);
      case BikaExploreTab.random:
        if (!reset) return;
        res = await deps.bikaRepo.fetchRandom();
      case BikaExploreTab.categories:
        if (_bikaCategories.isEmpty) {
          final cats = await deps.bikaRepo.fetchCategories();
          if (gen != _requestGeneration || _disposed) return;
          _bikaCategories = cats;
          if (_bikaCategory.isEmpty && cats.isNotEmpty) {
            _bikaCategory = cats.first.title;
          }
        }
        if (_bikaCategory.isEmpty) {
          _bikaItems = [];
          _bikaHasMore = false;
          return;
        }
        if (!reset && !_bikaHasMore) return;
        res = await deps.bikaRepo.fetchComics(
          category: _bikaCategory,
          sort: _bikaSort,
          page: _bikaPage,
        );
    }

    if (gen != _requestGeneration || _disposed) return;
    _bikaItems = reset ? res.items : [..._bikaItems, ...res.items];
    _bikaHasMore = res.hasMore;
    if (res.hasMore) _bikaPage++;
  }

  Future<void> _loadJm({required bool reset, required int gen}) async {
    switch (_jmTab) {
      case JmExploreTab.promote:
        if (!reset) return;
        final sections = await deps.jmRepo.fetchPromote();
        if (gen != _requestGeneration || _disposed) return;
        _jmPromoteSections = sections;
      case JmExploreTab.latest:
        if (reset) {
          _jmLatestPage = 1;
        } else if (!_jmLatestHasMore) {
          return;
        }
        final res = await deps.jmRepo.fetchLatest(page: _jmLatestPage);
        if (gen != _requestGeneration || _disposed) return;
        _jmLatestItems =
            reset ? res.items : [..._jmLatestItems, ...res.items];
        _jmLatestHasMore = res.hasMore;
        if (res.hasMore) _jmLatestPage++;
      case JmExploreTab.weekly:
        if (_jmWeekMeta == null || reset && _selectedWeekPeriodId.isEmpty) {
          final meta = await deps.jmRepo.fetchWeeklyMeta();
          if (gen != _requestGeneration || _disposed) return;
          _jmWeekMeta = meta;
          if (_selectedWeekPeriodId.isEmpty && meta.periods.isNotEmpty) {
            _selectedWeekPeriodId = meta.periods.first.id;
          }
          if (meta.types.isNotEmpty &&
              !meta.types.any((t) => t.id == _selectedWeekTypeId)) {
            _selectedWeekTypeId = meta.types.first.id;
          }
        }
        if (_selectedWeekPeriodId.isEmpty) return;
        if (reset) {
          _jmWeekPage = 0;
        } else if (!_jmWeekHasMore) {
          return;
        }
        final res = await deps.jmRepo.fetchWeeklyList(
          categoryId: _selectedWeekPeriodId,
          typeId: _selectedWeekTypeId,
          page: _jmWeekPage,
        );
        if (gen != _requestGeneration || _disposed) return;
        _jmWeekItems = reset ? res.items : [..._jmWeekItems, ...res.items];
        _jmWeekHasMore = res.items.length >= 20;
        if (_jmWeekHasMore) _jmWeekPage++;
    }
  }

  Future<void> _loadEh({required bool reset, required int gen}) async {
    if (reset) {
      _ehNextCursor = null;
      _ehToplistPage = 0;
    }

    final ComicListResult res;
    switch (_ehTab) {
      case EhExploreTab.frontPage:
        res = await deps.ehRepo.fetchGalleryList(
          nextCursor: _ehNextCursor,
        );
      case EhExploreTab.popular:
        if (!reset) return;
        res = await deps.ehRepo.fetchPopular();
      case EhExploreTab.toplist:
        res = await deps.ehRepo.fetchToplist(
          boardId: _ehToplistBoard,
          page: _ehToplistPage,
        );
        if (gen != _requestGeneration || _disposed) return;
        if (res.hasMore) _ehToplistPage++;
      case EhExploreTab.watched:
        res = await deps.ehRepo.fetchWatched(nextCursor: _ehNextCursor);
    }

    if (gen != _requestGeneration || _disposed) return;
    _ehItems = reset ? res.items : [..._ehItems, ...res.items];
    _ehNextCursor = res.nextCursor;
    _ehHasMore = res.hasMore;
  }
}
