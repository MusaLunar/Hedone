import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../core/app_dependencies.dart';
import '../../../data/bika/bika_api_service.dart';
import '../../../data/ehentai/eh_parser.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';
import '../../../domain/models/download_task.dart';
import '../../../domain/models/reader_models.dart';
import '../../widgets/jm_descrambled_image.dart';

class ReaderViewModel extends ChangeNotifier {
  ReaderViewModel({
    required this.deps,
    required this.summary,
    this.detail,
    this.initialChapter,
    this.initialPageIndex = 0,
    this.offlineTask,
  }) : _mode = deps.store.defaultReaderMode,
       _currentPageIndex = initialPageIndex;

  final AppDependencies deps;
  final ComicSummary summary;
  final ComicDetail? detail;
  final ComicChapter? initialChapter;
  final int initialPageIndex;
  final DownloadTask? offlineTask;

  ReaderMode _mode;
  ComicChapter? _currentChapter;
  List<ComicPageData> _pages = [];
  int _currentPageIndex;
  bool _isLoadingChapter = true;
  String? _error;

  String? _ehShowKey;
  final Map<int, String> _ehTokenMap = {};
  final Map<int, Future<void>> _previewPageLoads = {};
  final Set<int> _resolvingIndices = {};
  int _ehPerPreviewPage = 20;
  int _readingDirection = 1;
  int _chapterGeneration = 0;
  CancelToken _preloadCancelToken = CancelToken();
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _preloadCancelToken.cancel();
    super.dispose();
  }

  /// Computes the upcoming page indices to preload based on reading direction
  /// and mode (clamping preload window to 3..5 pages).
  static List<int> computePreloadIndices({
    required int currentIndex,
    required int totalPages,
    required int preloadCount,
    required int direction,
    required ReaderMode mode,
  }) {
    if (totalPages <= 0) return const [];
    final count = preloadCount.clamp(3, 5);
    final dir = direction < 0 ? -1 : 1;
    final startStep = (mode == ReaderMode.doublePage && dir > 0) ? 2 : 1;
    final targets = <int>[];
    for (var step = 0; step < count; step++) {
      final idx = currentIndex + dir * (startStep + step);
      if (idx >= 0 && idx < totalPages) {
        targets.add(idx);
      }
    }
    return targets;
  }

  ReaderMode get mode => _mode;
  ComicChapter? get currentChapter => _currentChapter;
  List<ComicPageData> get pages => _pages;
  int get currentPageIndex => _currentPageIndex;
  bool get isLoadingChapter => _isLoadingChapter;
  String? get error => _error;

  List<ComicChapter> get chapters => detail?.chapters ?? const [];

  bool get _hasChapterSource =>
      summary.source == ComicSource.jmcomic || summary.source == ComicSource.bika;

  bool get hasPrevChapter {
    if (!_hasChapterSource || chapters.length <= 1) {
      return false;
    }
    final idx = chapters.indexWhere((c) => c.id == _currentChapter?.id);
    return idx > 0;
  }

  bool get hasNextChapter {
    if (!_hasChapterSource || chapters.length <= 1) {
      return false;
    }
    final idx = chapters.indexWhere((c) => c.id == _currentChapter?.id);
    return idx >= 0 && idx < chapters.length - 1;
  }

  Future<void> init() async {
    _currentChapter = initialChapter ??
        (chapters.isNotEmpty
            ? chapters.first
            : ComicChapter(
                id: summary.id,
                title: summary.title,
                sort: '1',
                index: 0,
              ));
    await _loadCurrentSourcePages(resetPageIndex: false);
  }

  Future<void> _loadCurrentSourcePages({bool resetPageIndex = true}) async {
    _chapterGeneration++;
    _preloadCancelToken.cancel();
    _preloadCancelToken = CancelToken();
    _readingDirection = 1;
    _isLoadingChapter = true;
    _error = null;
    if (resetPageIndex) _currentPageIndex = 0;
    notifyListeners();

    try {
      final chapterId = _currentChapter?.id ?? summary.id;
      final completedDl =
          offlineTask ?? deps.store.findCompletedDownload(summary.source, chapterId);

      if (completedDl != null && completedDl.pages.isNotEmpty) {
        _pages = completedDl.pages
            .map(
              (asset) => ComicPageData(
                pageIndex: asset.pageNumber - 1,
                pageNumber: asset.pageNumber,
                imageUrl: asset.imageUrl,
                localFilePath: asset.localPath,
                chapterId: completedDl.chapterId,
                scrambleId: completedDl.scrambleId,
              ),
            )
            .toList();
      } else if (summary.source == ComicSource.jmcomic) {
        final payload = await deps.jmRepo.fetchChapterPages(chapterId);
        _pages = payload.pages;
      } else if (summary.source == ComicSource.bika) {
        final order =
            int.tryParse(_currentChapter?.sort ?? '') ??
            ((_currentChapter?.index ?? 0) + 1);
        _pages = await deps.bikaRepo.fetchChapterPages(
          comicId: summary.id,
          order: order,
        );
      } else {
        _ehTokenMap.clear();
        _previewPageLoads.clear();
        var resolvedDetail = detail;
        resolvedDetail ??= await deps.ehRepo.fetchDetail(
          summary.id,
          summary.token,
        );
        if (resolvedDetail.previews.isNotEmpty) {
          _ehPerPreviewPage = resolvedDetail.previews.length >= 40 ? 40 : 20;
          _previewPageLoads[0] = Future<void>.value();
          for (final item in resolvedDetail.previews) {
            _ehTokenMap[item.pageNumber] = item.pageToken;
          }
        }
        final total = resolvedDetail.summary.pageCount ??
            resolvedDetail.previews.length;
        _pages = deps.ehRepo.buildPagePlaceholders(
          totalPages: total,
          initialPreviews: resolvedDetail.previews,
        );
      }

      if (_pages.isNotEmpty) {
        _currentPageIndex = _currentPageIndex.clamp(0, _pages.length - 1);
      } else {
        _currentPageIndex = 0;
      }

      _saveProgress();
      if (_pages.isNotEmpty) {
        triggerDirectionalPreload(_currentPageIndex);
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoadingChapter = false;
      notifyListeners();
    }
  }

  Future<void> switchChapter(ComicChapter chapter) async {
    if (_currentChapter?.id == chapter.id) return;
    _currentChapter = chapter;
    await _loadCurrentSourcePages(resetPageIndex: true);
  }

  Future<void> goToNextChapter() async {
    final idx = chapters.indexWhere((c) => c.id == _currentChapter?.id);
    if (idx >= 0 && idx < chapters.length - 1) {
      await switchChapter(chapters[idx + 1]);
    }
  }

  Future<void> goToPrevChapter() async {
    final idx = chapters.indexWhere((c) => c.id == _currentChapter?.id);
    if (idx > 0) {
      await switchChapter(chapters[idx - 1]);
    }
  }

  Future<void> setMode(ReaderMode nextMode) async {
    _mode = nextMode;
    await deps.store.setDefaultReaderMode(nextMode);
    notifyListeners();
  }

  void onPageChanged(int index) {
    if (index < 0 || index >= _pages.length) return;
    if (_currentPageIndex == index) return;
    _readingDirection = index >= _currentPageIndex ? 1 : -1;
    _currentPageIndex = index;
    _saveProgress();
    triggerDirectionalPreload(index);
    notifyListeners();
  }

  void _saveProgress() {
    if (_pages.isEmpty) return;
    final chapter = _currentChapter;
    deps.store.updateProgress(
      ReadingProgress(
        source: summary.source,
        comicId: summary.id,
        chapterId: chapter?.id ?? summary.id,
        chapterTitle: chapter?.title ?? summary.title,
        pageIndex: _currentPageIndex,
        totalPages: _pages.length,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        summary: summary,
      ),
    );
  }

  void triggerDirectionalPreload(int anchorIndex) {
    if (_disposed || _pages.isEmpty) return;
    final targets = computePreloadIndices(
      currentIndex: anchorIndex,
      totalPages: _pages.length,
      preloadCount: deps.store.readerPreloadCount,
      direction: _readingDirection,
      mode: _mode,
    );
    final token = _preloadCancelToken;
    final gen = _chapterGeneration;

    if (summary.source == ComicSource.ehentai) {
      unawaited(() async {
        await ensureEhPageResolved(anchorIndex);
        if (_disposed || gen != _chapterGeneration || token.isCancelled) return;
        final anchorPage = _pages[anchorIndex];
        if ((anchorPage.localFilePath ?? '').isEmpty &&
            (anchorPage.imageUrl ?? '').isNotEmpty) {
          unawaited(
            prefetchHedoneImage(
              url: anchorPage.imageUrl!,
              httpClient: deps.httpClient,
              headers: deps.ehApi.buildImageHeaders(
                anchorPage.imageUrl!,
                useExHentai: deps.ehRepo.isExHentai,
                referer: anchorPage.ehPageUrl,
              ),
              cancelToken: token,
            ),
          );
        }
        for (final idx in targets) {
          if (_disposed || gen != _chapterGeneration || token.isCancelled) {
            return;
          }
          await ensureEhPageResolved(idx);
          if (_disposed || gen != _chapterGeneration || token.isCancelled) {
            return;
          }
          final page = _pages[idx];
          if ((page.localFilePath ?? '').isEmpty &&
              (page.imageUrl ?? '').isNotEmpty) {
            unawaited(
              prefetchHedoneImage(
                url: page.imageUrl!,
                httpClient: deps.httpClient,
                headers: deps.ehApi.buildImageHeaders(
                  page.imageUrl!,
                  useExHentai: deps.ehRepo.isExHentai,
                  referer: page.ehPageUrl,
                ),
                cancelToken: token,
              ),
            );
          }
        }
      }());
      return;
    }

    for (final idx in targets) {
      final page = _pages[idx];
      if ((page.localFilePath ?? '').isNotEmpty) continue;
      final url = page.imageUrl ?? '';
      if (url.isEmpty) continue;
      if (summary.source == ComicSource.jmcomic) {
        unawaited(
          prefetchJmDescrambledImage(
            chapterId: page.chapterId,
            imageUrl: url,
            scrambleId: page.scrambleId,
            httpClient: deps.httpClient,
            cancelToken: token,
          ),
        );
      } else if (summary.source == ComicSource.bika) {
        unawaited(
          prefetchHedoneImage(
            url: url,
            httpClient: deps.httpClient,
            headers: BikaApiService.buildImageHeaders(),
            cancelToken: token,
          ),
        );
      }
    }
  }

  Future<void> ensureEhPageResolved(
    int index, {
    bool forceNlReload = false,
  }) async {
    if (summary.source != ComicSource.ehentai) return;
    if (index < 0 || index >= _pages.length) return;
    final current = _pages[index];
    if (current.localFilePath != null && current.localFilePath!.isNotEmpty) {
      return;
    }
    if (!forceNlReload &&
        current.imageUrl != null &&
        current.imageUrl!.isNotEmpty) {
      return;
    }
    if (_resolvingIndices.contains(index)) return;

    _resolvingIndices.add(index);
    _pages[index] = current.copyWith(isLoading: true, clearError: true);
    notifyListeners();

    Future<void> loadPreviewPageIndex(int previewPageIdx) {
      final existing = _previewPageLoads[previewPageIdx];
      if (existing != null) return existing;
      final fut = () async {
        try {
          final previews = await deps.ehRepo.fetchPreviewPage(
            gid: summary.id,
            token: summary.token,
            previewPage: previewPageIdx,
          );
          for (final pItem in previews) {
            _ehTokenMap[pItem.pageNumber] = pItem.pageToken;
          }
        } catch (e) {
          _previewPageLoads.remove(previewPageIdx);
          rethrow;
        }
      }();
      _previewPageLoads[previewPageIdx] = fut;
      return fut;
    }

    try {
      var pToken = current.ehPageToken ?? _ehTokenMap[current.pageNumber];
      if (pToken == null || pToken.isEmpty) {
        final previewPageIdx = (current.pageNumber - 1) ~/ _ehPerPreviewPage;
        await loadPreviewPageIndex(previewPageIdx);
        pToken = _ehTokenMap[current.pageNumber];

        if (pToken == null || pToken.isEmpty) {
          final altPerPage = _ehPerPreviewPage == 20 ? 40 : 20;
          final altIdx = (current.pageNumber - 1) ~/ altPerPage;
          if (altIdx != previewPageIdx) {
            await loadPreviewPageIndex(altIdx);
            pToken = _ehTokenMap[current.pageNumber];
          }
        }
      }

      if (pToken == null || pToken.isEmpty) {
        throw EhParseException('无法定位第 ${current.pageNumber} 页令牌');
      }

      final resolved = await deps.ehRepo.resolvePageImage(
        gid: summary.id,
        galleryToken: summary.token,
        pageToken: pToken,
        pageNumber: current.pageNumber,
        showKey: forceNlReload ? null : _ehShowKey,
        nlKey: forceNlReload ? current.skipHathKey : null,
      );

      if (resolved.showKey != null && resolved.showKey!.isNotEmpty) {
        _ehShowKey = resolved.showKey;
      }

      if (resolved.is509) {
        _pages[index] = _pages[index].copyWith(
          isLoading: false,
          errorMessage: 'E-Hentai 509 配额超限',
          ehPageToken: pToken,
          skipHathKey: resolved.skipHathKey,
        );
      } else {
        _pages[index] = _pages[index].copyWith(
          imageUrl: resolved.imageUrl,
          ehPageToken: pToken,
          skipHathKey: resolved.skipHathKey,
          isLoading: false,
          clearError: true,
        );
      }
    } catch (e) {
      _pages[index] = _pages[index].copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    } finally {
      _resolvingIndices.remove(index);
      if (!_disposed) {
        notifyListeners();
      }
    }
  }
}
