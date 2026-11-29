import 'package:flutter/foundation.dart';

import '../../../core/app_dependencies.dart';
import '../../../core/utils/eh_tag_translator.dart';
import '../../../data/bika/bika_repository.dart';
import '../../../data/ehentai/eh_url.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';

class DirectComicTarget {
  const DirectComicTarget({
    required this.source,
    required this.id,
    this.token = '',
  });

  final ComicSource source;
  final String id;
  final String token;
}

class JmSortOption {
  const JmSortOption(this.code, this.label);
  final String code;
  final String label;
}

class SearchViewModel extends ChangeNotifier {
  SearchViewModel({required this.deps});

  final AppDependencies deps;

  static const List<JmSortOption> jmSorts = [
    JmSortOption('mv', '最多观看'),
    JmSortOption('mr', '最新'),
    JmSortOption('tf', '最多爱心'),
    JmSortOption('mv_t', '日榜'),
    JmSortOption('mv_w', '周榜'),
    JmSortOption('mv_m', '月榜'),
  ];

  SourceScope _scope = SourceScope.all;
  String _query = '';
  String _activeCategorySlug = '';
  String _activeBikaCategory = '';
  String _jmSort = 'mv';
  String _bikaSort = 'dd';

  // E-Hentai advanced filters
  int _ehCategoryMask = EhUrl.allCategoryMask;
  bool _ehAdvanced = false;
  int? _ehMinRating;
  int? _ehMinPages;
  int? _ehMaxPages;
  bool _ehIncludeExpunged = false;
  bool _ehOnlyTorrents = false;

  // Discovery data
  JmCategoriesData? _jmCategories;
  List<String> _jmHotTags = [];
  List<BikaCategoryItem> _bikaCategories = [];
  bool _loadingMeta = false;

  // Search results
  bool _isSearching = false;
  bool _isLoadingMore = false;
  bool _hasExecutedSearch = false;
  String? _error;
  List<ComicSummary> _results = [];
  int _jmPage = 1;
  bool _jmHasMore = false;
  int _bikaPage = 1;
  bool _bikaHasMore = false;
  String? _ehNextCursor;
  bool _ehHasMore = false;
  List<TagSuggestion> _suggestions = [];
  int _searchSeq = 0;

  SourceScope get scope => _scope;
  String get query => _query;
  String get activeCategorySlug => _activeCategorySlug;
  String get activeBikaCategory => _activeBikaCategory;
  String get jmSort => _jmSort;
  String get bikaSort => _bikaSort;
  int get ehCategoryMask => _ehCategoryMask;
  bool get ehAdvanced => _ehAdvanced;
  int? get ehMinRating => _ehMinRating;
  int? get ehMinPages => _ehMinPages;
  int? get ehMaxPages => _ehMaxPages;
  bool get ehIncludeExpunged => _ehIncludeExpunged;
  bool get ehOnlyTorrents => _ehOnlyTorrents;

  JmCategoriesData? get jmCategories => _jmCategories;
  List<String> get jmHotTags => _jmHotTags;
  List<BikaCategoryItem> get bikaCategories => _bikaCategories;
  bool get loadingMeta => _loadingMeta;

  bool get isSearching => _isSearching;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasExecutedSearch => _hasExecutedSearch;
  String? get error => _error;
  List<ComicSummary> get results => _results;
  bool get hasMore => _jmHasMore || _bikaHasMore || _ehHasMore;
  List<TagSuggestion> get suggestions => _suggestions;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> loadMeta() async {
    final needJm = _jmCategories == null;
    final needBika = deps.store.isBikaLoggedIn && _bikaCategories.isEmpty;
    if (_loadingMeta || (!needJm && !needBika)) return;
    _loadingMeta = true;
    _safeNotify();

    try {
      final catsFuture = needJm
          ? deps.jmRepo.fetchCategories().then<JmCategoriesData?>(
              (v) => v,
              onError: (_) => null,
            )
          : Future<JmCategoriesData?>.value(_jmCategories);
      final tagsFuture = needJm
          ? deps.jmRepo.fetchHotTags().then<List<String>>(
              (v) => v,
              onError: (_) => const <String>[],
            )
          : Future<List<String>>.value(_jmHotTags);
      final bikaFuture = needBika
          ? deps.bikaRepo.fetchCategories().then<List<BikaCategoryItem>>(
              (v) => v,
              onError: (_) => const <BikaCategoryItem>[],
            )
          : Future<List<BikaCategoryItem>>.value(_bikaCategories);
      _jmCategories = await catsFuture;
      _jmHotTags = await tagsFuture;
      _bikaCategories = await bikaFuture;
    } catch (_) {
      // Non-fatal if discovery fails while offline.
    } finally {
      _loadingMeta = false;
      _safeNotify();
    }
  }

  void setScope(SourceScope next) {
    if (_scope == next) return;
    _scope = next;
    notifyListeners();
    if (_hasExecutedSearch) {
      if (_activeCategorySlug.isNotEmpty && next == SourceScope.jmcomic) {
        searchByJmCategory(_activeCategorySlug);
      } else if (_activeBikaCategory.isNotEmpty && next == SourceScope.bika) {
        searchByBikaCategory(_activeBikaCategory);
      } else if (_query.isNotEmpty) {
        executeSearch(_query);
      }
    }
  }

  void setJmSort(String sortCode) {
    if (_jmSort == sortCode) return;
    _jmSort = sortCode;
    notifyListeners();
    if (_hasExecutedSearch) {
      if (_activeCategorySlug.isNotEmpty) {
        searchByJmCategory(_activeCategorySlug);
      } else if (_query.isNotEmpty) {
        executeSearch(_query);
      }
    }
  }

  void setBikaSort(String sortCode) {
    if (_bikaSort == sortCode) return;
    _bikaSort = sortCode;
    notifyListeners();
    if (_hasExecutedSearch) {
      if (_activeBikaCategory.isNotEmpty) {
        searchByBikaCategory(_activeBikaCategory);
      } else if (_query.isNotEmpty) {
        executeSearch(_query);
      }
    }
  }

  void updateSuggestions(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      _suggestions = [];
    } else {
      // Suggest from last token if typing multiple tags.
      final lastToken = trimmed.split(RegExp(r'\s+')).last;
      _suggestions = deps.tagTranslator.suggest(lastToken, limit: 20);
    }
    notifyListeners();
  }

  void updateEhFilters({
    int? categoryMask,
    bool? advanced,
    int? minRating,
    bool clearMinRating = false,
    int? minPages,
    int? maxPages,
    bool? includeExpunged,
    bool? onlyTorrents,
  }) {
    if (categoryMask != null) _ehCategoryMask = categoryMask;
    if (advanced != null) _ehAdvanced = advanced;
    if (clearMinRating) {
      _ehMinRating = null;
    } else if (minRating != null) {
      _ehMinRating = minRating;
    }
    if (minPages != null) _ehMinPages = minPages <= 0 ? null : minPages;
    if (maxPages != null) _ehMaxPages = maxPages <= 0 ? null : maxPages;
    if (includeExpunged != null) _ehIncludeExpunged = includeExpunged;
    if (onlyTorrents != null) _ehOnlyTorrents = onlyTorrents;
    notifyListeners();
  }

  /// Detects direct JM ID (`JM123456` / `123456`) or E-Hentai gallery URL (`/g/gid/token`).
  static DirectComicTarget? detectDirectTarget(String input) {
    final trimmed = input.trim();
    final ehMatch = RegExp(
      r'https?://(?:e-hentai|exhentai)\.org/g/(\d+)/([0-9a-f]{10})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (ehMatch != null) {
      return DirectComicTarget(
        source: ComicSource.ehentai,
        id: ehMatch.group(1)!,
        token: ehMatch.group(2)!,
      );
    }

    final jmMatch = RegExp(r'^(?:jm)?(\d{5,8})$', caseSensitive: false)
        .firstMatch(trimmed);
    if (jmMatch != null) {
      return DirectComicTarget(
        source: ComicSource.jmcomic,
        id: jmMatch.group(1)!,
      );
    }
    return null;
  }

  void clearResults() {
    _hasExecutedSearch = false;
    _activeCategorySlug = '';
    _activeBikaCategory = '';
    _results = [];
    _error = null;
    _suggestions = [];
    notifyListeners();
  }

  Future<void> searchFromTag({
    required ComicSource source,
    required String query,
  }) async {
    _scope = switch (source) {
      ComicSource.jmcomic => SourceScope.jmcomic,
      ComicSource.bika => SourceScope.bika,
      ComicSource.ehentai => SourceScope.ehentai,
    };
    if (source == ComicSource.ehentai) {
      _ehCategoryMask = EhUrl.allCategoryMask;
      _ehAdvanced = false;
    }
    await executeSearch(query);
  }

  Future<void> searchWithScope({
    required SourceScope scope,
    required String query,
  }) async {
    _scope = scope;
    if (scope == SourceScope.all || scope == SourceScope.ehentai) {
      _ehCategoryMask = EhUrl.allCategoryMask;
      _ehAdvanced = false;
    }
    await executeSearch(query);
  }

  Future<void> searchByJmCategory(String slug) async {
    final seq = ++_searchSeq;
    _scope = SourceScope.jmcomic;
    _activeCategorySlug = slug;
    _activeBikaCategory = '';
    _query = '';
    _jmPage = 1;
    _bikaHasMore = false;
    _ehHasMore = false;
    _hasExecutedSearch = true;
    _isSearching = true;
    _error = null;
    _suggestions = [];
    notifyListeners();

    try {
      final res = await deps.jmRepo.fetchCategoryFilter(
        categorySlug: slug,
        sort: _jmSort,
        page: 1,
      );
      if (seq != _searchSeq) return;
      _results = res.items;
      _jmHasMore = res.hasMore;
      if (res.hasMore) _jmPage = 2;
    } catch (e) {
      if (seq != _searchSeq) return;
      _error = e.toString();
      _results = [];
    } finally {
      if (seq == _searchSeq) {
        _isSearching = false;
        _safeNotify();
      }
    }
  }

  Future<void> searchByBikaCategory(String categoryTitle) async {
    final seq = ++_searchSeq;
    _scope = SourceScope.bika;
    _activeBikaCategory = categoryTitle;
    _activeCategorySlug = '';
    _query = '';
    _bikaPage = 1;
    _jmHasMore = false;
    _ehHasMore = false;
    _hasExecutedSearch = true;
    _isSearching = true;
    _error = null;
    _suggestions = [];
    notifyListeners();

    try {
      final res = await deps.bikaRepo.fetchComics(
        category: categoryTitle,
        sort: _bikaSort,
        page: 1,
      );
      if (seq != _searchSeq) return;
      _results = res.items;
      _bikaHasMore = res.hasMore;
      if (res.hasMore) _bikaPage = 2;
    } catch (e) {
      if (seq != _searchSeq) return;
      _error = e.toString();
      _results = [];
    } finally {
      if (seq == _searchSeq) {
        _isSearching = false;
        _safeNotify();
      }
    }
  }

  Future<void> executeSearch(String rawQuery, {bool saveHistory = true}) async {
    final seq = ++_searchSeq;
    final q = rawQuery.trim();
    _query = q;
    _activeCategorySlug = '';
    _activeBikaCategory = '';
    _suggestions = [];
    _hasExecutedSearch = true;
    _isSearching = true;
    _error = null;
    _jmPage = 1;
    _bikaPage = 1;
    _ehNextCursor = null;
    notifyListeners();

    if (saveHistory && q.isNotEmpty) {
      await deps.store.addSearchQuery(q);
    }

    try {
      await _fetchPage(reset: true, requestSeq: seq);
    } catch (e) {
      if (seq != _searchSeq) return;
      _error = e.toString();
      _results = [];
    } finally {
      if (seq == _searchSeq) {
        _isSearching = false;
        _safeNotify();
      }
    }
  }

  Future<void> loadMore() async {
    if (_isSearching || _isLoadingMore || !hasMore) return;
    final seq = _searchSeq;
    _isLoadingMore = true;
    notifyListeners();

    try {
      if (_activeCategorySlug.isNotEmpty) {
        final res = await deps.jmRepo.fetchCategoryFilter(
          categorySlug: _activeCategorySlug,
          sort: _jmSort,
          page: _jmPage,
        );
        if (seq != _searchSeq) return;
        _results = [..._results, ...res.items];
        _jmHasMore = res.hasMore;
        if (res.hasMore) _jmPage++;
      } else if (_activeBikaCategory.isNotEmpty) {
        final res = await deps.bikaRepo.fetchComics(
          category: _activeBikaCategory,
          sort: _bikaSort,
          page: _bikaPage,
        );
        if (seq != _searchSeq) return;
        _results = [..._results, ...res.items];
        _bikaHasMore = res.hasMore;
        if (res.hasMore) _bikaPage++;
      } else {
        await _fetchPage(reset: false, requestSeq: seq);
      }
    } catch (e) {
      if (seq != _searchSeq) return;
      _error = e.toString();
    } finally {
      if (seq == _searchSeq) {
        _isLoadingMore = false;
        _safeNotify();
      }
    }
  }

  Future<void> _fetchPage({
    required bool reset,
    required int requestSeq,
  }) async {
    ComicListResult? jmRes;
    ComicListResult? bikaRes;
    ComicListResult? ehRes;
    final errors = <String>[];

    final runJm = (_scope == SourceScope.all || _scope == SourceScope.jmcomic) &&
        (reset || _jmHasMore);
    final runBika = ((_scope == SourceScope.all && deps.store.isBikaLoggedIn) ||
            _scope == SourceScope.bika) &&
        (reset || _bikaHasMore);
    final runEh = (_scope == SourceScope.all || _scope == SourceScope.ehentai) &&
        (reset || _ehHasMore);

    final futures = <Future<void>>[];

    if (runJm) {
      futures.add(
        deps.jmRepo
            .search(query: _query, sort: _jmSort, page: _jmPage)
            .then((v) => jmRes = v)
            .catchError((Object e) {
              errors.add('JMComic: $e');
              return const ComicListResult(items: []);
            }),
      );
    }
    if (runBika) {
      futures.add(
        (_query.isEmpty
                ? deps.bikaRepo.fetchComics(sort: _bikaSort, page: _bikaPage)
                : deps.bikaRepo.advancedSearch(
                    keyword: _query,
                    sort: _bikaSort,
                    page: _bikaPage,
                  ))
            .then((v) => bikaRes = v)
            .catchError((Object e) {
              errors.add('Bika: $e');
              return const ComicListResult(items: []);
            }),
      );
    }
    if (runEh) {
      futures.add(
        deps.ehRepo
            .fetchGalleryList(
              searchQuery: _query,
              enabledCategoryMask: _ehCategoryMask,
              nextCursor: _ehNextCursor,
              advancedSearch: _ehAdvanced,
              minRating: _ehMinRating,
              minPages: _ehMinPages,
              maxPages: _ehMaxPages,
              includeExpunged: _ehIncludeExpunged,
              onlyTorrents: _ehOnlyTorrents,
            )
            .then((v) => ehRes = v)
            .catchError((Object e) {
              errors.add('E-Hentai: $e');
              return const ComicListResult(items: []);
            }),
      );
    }

    await Future.wait(futures);
    if (requestSeq != _searchSeq) return;

    final jmItems = jmRes?.items ?? const <ComicSummary>[];
    final bikaItems = bikaRes?.items ?? const <ComicSummary>[];
    final ehItems = ehRes?.items ?? const <ComicSummary>[];
    if (reset &&
        jmItems.isEmpty &&
        bikaItems.isEmpty &&
        ehItems.isEmpty &&
        errors.isNotEmpty) {
      throw StateError(errors.join('\n'));
    }
    if (errors.isNotEmpty) {
      _error = errors.join('\n');
    }

    final merged = <ComicSummary>[];
    var maxLen = jmItems.length;
    if (bikaItems.length > maxLen) maxLen = bikaItems.length;
    if (ehItems.length > maxLen) maxLen = ehItems.length;
    for (var i = 0; i < maxLen; i++) {
      if (i < jmItems.length) merged.add(jmItems[i]);
      if (i < bikaItems.length) merged.add(bikaItems[i]);
      if (i < ehItems.length) merged.add(ehItems[i]);
    }

    _results = reset ? merged : [..._results, ...merged];
    if (runJm) {
      _jmHasMore = jmRes?.hasMore ?? false;
      if (_jmHasMore) _jmPage++;
    } else if (reset) {
      _jmHasMore = false;
    }

    if (runBika) {
      _bikaHasMore = bikaRes?.hasMore ?? false;
      if (_bikaHasMore) _bikaPage++;
    } else if (reset) {
      _bikaHasMore = false;
    }

    if (runEh) {
      _ehHasMore = ehRes?.hasMore ?? false;
      _ehNextCursor = ehRes?.nextCursor;
    } else if (reset) {
      _ehHasMore = false;
    }
  }
}
