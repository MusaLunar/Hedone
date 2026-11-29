import 'package:flutter/foundation.dart';

import '../../../core/app_dependencies.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';
import '../../../domain/models/reader_models.dart';
import '../library/library_screen.dart';

class DetailViewModel extends ChangeNotifier {
  DetailViewModel({
    required this.deps,
    required this.initialSummary,
  });

  final AppDependencies deps;
  final ComicSummary initialSummary;

  ComicDetail? _detail;
  bool _isLoading = true;
  String? _error;
  int _currentPreviewPage = 0;
  bool _isLoadingPreviews = false;

  ComicDetail? get detail => _detail;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get currentPreviewPage => _currentPreviewPage;
  bool get isLoadingPreviews => _isLoadingPreviews;

  ComicSummary get summary => _detail?.summary ?? initialSummary;

  bool get isLocalFavorite =>
      deps.store.isFavorite(initialSummary.source, initialSummary.id);

  bool get isCloudFavorite => _detail?.isFavorited ?? initialSummary.isFavorite;

  bool get isSourceLoggedIn => switch (summary.source) {
    ComicSource.jmcomic => deps.store.isJmLoggedIn,
    ComicSource.bika => deps.store.isBikaLoggedIn,
    ComicSource.ehentai => deps.store.isEhLoggedIn,
  };

  ReadingProgress? get readingProgress =>
      deps.store.getProgress(initialSummary.source, initialSummary.id);

  Future<void> loadDetail({bool showAllComments = false}) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      switch (initialSummary.source) {
        case ComicSource.jmcomic:
          _detail = await deps.jmRepo.fetchDetail(initialSummary.id);
        case ComicSource.bika:
          _detail = await deps.bikaRepo.fetchDetail(initialSummary.id);
        case ComicSource.ehentai:
          _detail = await deps.ehRepo.fetchDetail(
            initialSummary.id,
            initialSummary.token,
            previewPage: _currentPreviewPage,
            showAllComments: showAllComments,
          );
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadPreviewPage(int pageIndex) async {
    if (initialSummary.source != ComicSource.ehentai || _detail == null) return;
    _isLoadingPreviews = true;
    notifyListeners();

    try {
      final previews = await deps.ehRepo.fetchPreviewPage(
        gid: initialSummary.id,
        token: initialSummary.token,
        previewPage: pageIndex,
      );
      _currentPreviewPage = pageIndex;
      _detail = _detail!.copyWith(previews: previews);
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoadingPreviews = false;
      notifyListeners();
    }
  }

  Future<void> saveToFavoriteFolder(String folderId) async {
    await deps.store.saveFavorite(summary, folderId: folderId);
    notifyListeners();
  }

  Future<void> removeLocalFavorite() async {
    await deps.store.removeFavorite(summary.source, summary.id);
    notifyListeners();
  }

  Future<({List<CloudFavoriteFolder> folders, String? selectedFolderId})>
      loadCloudFavoriteFolders() async {
    switch (summary.source) {
      case ComicSource.jmcomic:
        final folders = await deps.jmRepo.fetchCloudFavoriteFolders();
        return (
          folders: [
            const CloudFavoriteFolder(id: '0', name: '默认云端收藏'),
            ...folders,
          ],
          selectedFolderId: isCloudFavorite ? '0' : null,
        );
      case ComicSource.bika:
        return (
          folders: const [CloudFavoriteFolder(id: 'default', name: '哔咔云端收藏')],
          selectedFolderId: isCloudFavorite ? 'default' : null,
        );
      case ComicSource.ehentai:
        final info = await deps.ehRepo.fetchCloudFavoriteOptions(
          gid: summary.id,
          token: summary.token,
        );
        return (
          folders: info.folders,
          selectedFolderId: info.selectedFavCat,
        );
    }
  }

  Future<String> saveCloudFavorite({
    required String folderId,
    required String folderName,
  }) async {
    try {
      switch (summary.source) {
        case ComicSource.jmcomic:
          if (!deps.store.isJmLoggedIn) {
            return '请先在设置中登录 JMComic 账号';
          }
          final res = await deps.jmRepo.setCloudFavorite(
            comicId: summary.id,
            currentlyFavorited: isCloudFavorite,
            folderId: folderId,
          );
          if (_detail != null) {
            _detail = _detail!.copyWith(
              isFavorited: res.isFavorited,
              favoriteFolderName: res.isFavorited ? folderName : '',
              summary: _detail!.summary.copyWith(isFavorite: res.isFavorited),
            );
            notifyListeners();
          }
          LibraryScreen.invalidateCloudCache(deps.store, ComicSource.jmcomic);
          return res.message;
        case ComicSource.bika:
          if (!deps.store.isBikaLoggedIn) {
            return '请先在设置中登录哔咔账号';
          }
          if (isCloudFavorite) {
            return '已在哔咔云端收藏中';
          }
          var res = await deps.bikaRepo.toggleCloudFavorite(summary.id);
          if (!res.isFavorited) {
            res = await deps.bikaRepo.toggleCloudFavorite(summary.id);
          }
          if (_detail != null) {
            _detail = _detail!.copyWith(
              isFavorited: res.isFavorited,
              favoriteFolderName: res.isFavorited ? folderName : '',
              summary: _detail!.summary.copyWith(isFavorite: res.isFavorited),
            );
            notifyListeners();
          }
          LibraryScreen.invalidateCloudCache(deps.store, ComicSource.bika);
          return res.message;
        case ComicSource.ehentai:
          if (!deps.store.isEhLoggedIn) {
            return '请先在设置中登录 E-Hentai 账号或 Cookie';
          }
          await deps.ehRepo.toggleCloudFavorite(
            gid: summary.id,
            token: summary.token,
            remove: false,
            favCat: folderId,
          );
          if (_detail != null) {
            _detail = _detail!.copyWith(
              isFavorited: true,
              favoriteFolderName: folderName,
              summary: _detail!.summary.copyWith(isFavorite: true),
            );
            notifyListeners();
          }
          LibraryScreen.invalidateCloudCache(deps.store, ComicSource.ehentai);
          return '已加入云端收藏夹「$folderName」';
      }
    } catch (e) {
      return '云端操作失败: $e';
    }
  }

  Future<String> removeCloudFavorite() async {
    try {
      switch (summary.source) {
        case ComicSource.jmcomic:
          if (!deps.store.isJmLoggedIn) {
            return '请先在设置中登录 JMComic 账号';
          }
          final res = await deps.jmRepo.removeCloudFavorite(summary.id);
          if (_detail != null) {
            _detail = _detail!.copyWith(
              isFavorited: res.isFavorited,
              favoriteFolderName:
                  res.isFavorited ? _detail!.favoriteFolderName : '',
              summary: _detail!.summary.copyWith(isFavorite: res.isFavorited),
            );
            notifyListeners();
          }
          LibraryScreen.invalidateCloudCache(deps.store, ComicSource.jmcomic);
          return res.message;
        case ComicSource.bika:
          if (!deps.store.isBikaLoggedIn) {
            return '请先在设置中登录哔咔账号';
          }
          var res = await deps.bikaRepo.toggleCloudFavorite(summary.id);
          if (res.isFavorited) {
            res = await deps.bikaRepo.toggleCloudFavorite(summary.id);
          }
          if (_detail != null) {
            _detail = _detail!.copyWith(
              isFavorited: res.isFavorited,
              favoriteFolderName: '',
              summary: _detail!.summary.copyWith(isFavorite: res.isFavorited),
            );
            notifyListeners();
          }
          LibraryScreen.invalidateCloudCache(deps.store, ComicSource.bika);
          return '已从哔咔云端收藏移除';
        case ComicSource.ehentai:
          if (!deps.store.isEhLoggedIn) {
            return '请先在设置中登录 E-Hentai 账号或 Cookie';
          }
          await deps.ehRepo.toggleCloudFavorite(
            gid: summary.id,
            token: summary.token,
            remove: true,
          );
          if (_detail != null) {
            _detail = _detail!.copyWith(
              isFavorited: false,
              favoriteFolderName: '',
              summary: _detail!.summary.copyWith(isFavorite: false),
            );
            notifyListeners();
          }
          LibraryScreen.invalidateCloudCache(deps.store, ComicSource.ehentai);
          return '已从 E-Hentai 云端收藏移除';
      }
    } catch (e) {
      return '移出云端失败: $e';
    }
  }

  Future<String?> postComment(String text) async {
    if (summary.source == ComicSource.ehentai) {
      return 'E-Hentai 暂不支持直接发表评论';
    }
    if (summary.source == ComicSource.jmcomic && !deps.store.isJmLoggedIn) {
      return '请先在设置中登录 JMComic 账号';
    }
    if (summary.source == ComicSource.bika && !deps.store.isBikaLoggedIn) {
      return '请先在设置中登录哔咔账号';
    }
    if (text.trim().isEmpty) return '请输入评论内容';
    try {
      if (summary.source == ComicSource.jmcomic) {
        await deps.jmRepo.sendComment(summary.id, text);
      } else {
        await deps.bikaRepo.sendComment(summary.id, text);
      }
      await loadDetail();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> postJmComment(String text) => postComment(text);
}
