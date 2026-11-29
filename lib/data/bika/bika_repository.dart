import '../../core/storage/local_store.dart';
import '../../domain/models/comic_item.dart';
import '../../domain/models/comic_source.dart';
import '../../domain/models/reader_models.dart';
import 'bika_api_service.dart';

class BikaCategoryItem {
  const BikaCategoryItem({
    required this.title,
    this.description = '',
    this.thumbUrl = '',
  });

  final String title;
  final String description;
  final String thumbUrl;
}

class BikaSortOption {
  const BikaSortOption(this.code, this.label);

  final String code;
  final String label;
}

/// High-level Bika / PicACG repository mapping API responses into unified domain models.
class BikaRepository {
  BikaRepository({
    required BikaApiService api,
    required LocalStore store,
  }) : _api = api,
       _store = store;

  static const List<BikaSortOption> sortOptions = [
    BikaSortOption('dd', '新到旧'),
    BikaSortOption('da', '旧到新'),
    BikaSortOption('ld', '最多爱心'),
    BikaSortOption('vd', '最多指名'),
  ];

  static const List<BikaSortOption> leaderboardWindows = [
    BikaSortOption('H24', '24小时榜'),
    BikaSortOption('D7', '7日榜'),
    BikaSortOption('D30', '30日榜'),
  ];

  final BikaApiService _api;
  // Kept for symmetry with sibling repositories & potential user-scoped caching.
  // ignore: unused_field
  final LocalStore _store;

  List<BikaCategoryItem> parseCategories(dynamic raw) {
    final List<dynamic> list;
    if (raw is Map && raw['categories'] is List) {
      list = raw['categories'] as List<dynamic>;
    } else if (raw is List) {
      list = raw;
    } else {
      return const [];
    }

    final result = <BikaCategoryItem>[];
    final seen = <String>{};
    for (final entry in list) {
      if (entry is! Map) continue;
      final m = Map<String, dynamic>.from(entry);
      if (m['isWeb'] == true) continue;
      final title = (m['title'] ?? '').toString().trim();
      if (title.isEmpty || !seen.add(title)) continue;
      final thumb = m['thumb'] is Map
          ? Map<String, dynamic>.from(m['thumb'] as Map)
          : const <String, dynamic>{};
      result.add(
        BikaCategoryItem(
          title: title,
          description: (m['description'] ?? '').toString().trim(),
          thumbUrl: _api.resolveConfiguredImageUrl(
            thumb['fileServer']?.toString(),
            thumb['path']?.toString(),
          ),
        ),
      );
    }
    return result;
  }

  ComicSummary parseComicSummary(Map<String, dynamic> map) {
    final id = (map['_id'] ?? map['id'] ?? '').toString().trim();
    final thumb = map['thumb'] is Map
        ? Map<String, dynamic>.from(map['thumb'] as Map)
        : const <String, dynamic>{};
    final coverUrl = _api.resolveConfiguredImageUrl(
      thumb['fileServer']?.toString(),
      thumb['path']?.toString(),
    );
    final categories = (map['categories'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final tags = (map['tags'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final author = (map['author'] ?? '').toString().trim();
    final pagesCount = (map['pagesCount'] as num?)?.toInt();

    return ComicSummary(
      id: id,
      source: ComicSource.bika,
      title: (map['title'] ?? '').toString().trim(),
      subtitle: author.isNotEmpty ? author : categories.take(2).join(' · '),
      coverUrl: coverUrl,
      category: categories.isNotEmpty ? categories.first : '',
      author: author,
      pageCount: pagesCount != null && pagesCount > 0 ? pagesCount : null,
      posted: (map['updated_at'] ?? '').toString(),
      tags: tags.isNotEmpty ? tags : categories,
      isFavorite: map['isFavourite'] == true,
      liked: map['isLiked'] == true,
    );
  }

  ComicListResult parseComicList(dynamic raw) {
    if (raw is List) {
      final items = raw
          .whereType<Map>()
          .map((e) => parseComicSummary(Map<String, dynamic>.from(e)))
          .where((e) => e.id.isNotEmpty)
          .toList();
      return ComicListResult(items: items, total: items.length, hasMore: false);
    }
    if (raw is! Map) {
      return const ComicListResult(items: []);
    }

    final map = Map<String, dynamic>.from(raw);
    final rawComics = map['comics'] ?? map;

    if (rawComics is List) {
      final items = rawComics
          .whereType<Map>()
          .map((e) => parseComicSummary(Map<String, dynamic>.from(e)))
          .where((e) => e.id.isNotEmpty)
          .toList();
      return ComicListResult(items: items, total: items.length, hasMore: false);
    }

    if (rawComics is! Map) {
      return const ComicListResult(items: []);
    }

    final pageMap = Map<String, dynamic>.from(rawComics);
    final docs = pageMap['docs'] as List? ?? const [];
    final items = docs
        .whereType<Map>()
        .map((e) => parseComicSummary(Map<String, dynamic>.from(e)))
        .where((e) => e.id.isNotEmpty)
        .toList();
    final total = (pageMap['total'] as num?)?.toInt() ?? items.length;
    final page = int.tryParse((pageMap['page'] ?? '1').toString()) ?? 1;
    final pages = int.tryParse((pageMap['pages'] ?? '1').toString()) ?? 1;

    return ComicListResult(
      items: items,
      total: total,
      hasMore: page < pages && items.isNotEmpty,
      totalText: total > 0 ? '共 $total 部 (第 $page/$pages 页)' : '',
    );
  }

  Future<List<BikaCategoryItem>> fetchCategories() async {
    final raw = await _api.get('categories');
    return parseCategories(raw);
  }

  Future<ComicListResult> fetchLeaderboard({String tt = 'H24'}) async {
    final raw = await _api.get(
      'comics/leaderboard',
      queryParameters: {
        'tt': tt,
        'ct': 'VC',
      },
    );
    return parseComicList(raw);
  }

  Future<ComicListResult> fetchRandom() async {
    final raw = await _api.get('comics/random');
    return parseComicList(raw);
  }

  Future<ComicListResult> fetchComics({
    String? category,
    String? tag,
    String sort = 'dd',
    int page = 1,
  }) async {
    final params = <String, dynamic>{
      'page': page,
      's': sort,
      if (category != null && category.trim().isNotEmpty) 'c': category.trim(),
      if (tag != null && tag.trim().isNotEmpty) 't': tag.trim(),
    };
    final raw = await _api.get('comics', queryParameters: params);
    return parseComicList(raw);
  }

  Future<ComicListResult> advancedSearch({
    required String keyword,
    String sort = 'dd',
    List<String> categories = const [],
    int page = 1,
  }) async {
    final body = <String, dynamic>{
      'keyword': keyword.trim(),
      'sort': sort,
      if (categories.isNotEmpty) 'categories': categories,
    };
    final raw = await _api.post(
      'comics/advanced-search',
      queryParameters: {'page': page, 's': sort},
      body: body,
    );
    return parseComicList(raw);
  }

  Future<ComicDetail> fetchDetail(String comicId) async {
    final detailFuture = _api.get('comics/$comicId');
    final epsFuture = _fetchAllChapters(comicId);
    final commentsFuture = _api
        .get('comics/$comicId/comments', queryParameters: {'page': 1})
        .catchError((_) => null);
    final recFuture = _api
        .get('comics/$comicId/recommendation')
        .catchError((_) => null);

    final rawDetail = await detailFuture;
    final rawComic = rawDetail is Map && rawDetail['comic'] is Map
        ? Map<String, dynamic>.from(rawDetail['comic'] as Map)
        : (rawDetail is Map
              ? Map<String, dynamic>.from(rawDetail)
              : const <String, dynamic>{});

    final summary = parseComicSummary(rawComic);
    final chapters = await epsFuture;
    final rawComments = await commentsFuture;
    final rawRec = await recFuture;

    final categories = (rawComic['categories'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final tags = (rawComic['tags'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final chineseTeam = (rawComic['chineseTeam'] ?? '').toString().trim();

    final tagGroups = <String, List<String>>{};
    if (categories.isNotEmpty) tagGroups['分类'] = categories;
    if (tags.isNotEmpty) tagGroups['标签'] = tags;
    if (summary.author.isNotEmpty) tagGroups['作者'] = [summary.author];
    if (chineseTeam.isNotEmpty) tagGroups['汉化组'] = [chineseTeam];

    final comments = _parseComments(rawComments);
    final related = parseComicList(rawRec).items;
    final uploader = rawComic['_creator'] is Map
        ? (rawComic['_creator']['name'] ?? '').toString().trim()
        : '';

    return ComicDetail(
      summary: summary,
      description: (rawComic['description'] ?? '').toString().trim(),
      views: (rawComic['viewsCount'] ?? rawComic['totalViews'] ?? '').toString(),
      likes: (rawComic['likesCount'] ?? rawComic['totalLikes'] ?? '').toString(),
      favoriteCount: (rawComic['totalLikes'] ?? '').toString(),
      uploader: uploader,
      posted: (rawComic['updated_at'] ?? '').toString(),
      isFavorited: rawComic['isFavourite'] == true,
      isLiked: rawComic['isLiked'] == true,
      tagGroups: tagGroups,
      chapters: chapters,
      comments: comments,
      related: related,
    );
  }

  Future<List<ComicChapter>> _fetchAllChapters(String comicId) async {
    final all = <({int order, ComicChapter chapter})>[];
    var page = 1;
    var totalPages = 1;

    do {
      final raw = await _api.get(
        'comics/$comicId/eps',
        queryParameters: {'page': page},
      );
      final epsMap = raw is Map && raw['eps'] is Map
          ? Map<String, dynamic>.from(raw['eps'] as Map)
          : const <String, dynamic>{};
      final docs = epsMap['docs'] as List? ?? const [];
      totalPages = int.tryParse((epsMap['pages'] ?? '1').toString()) ?? 1;

      for (final entry in docs) {
        if (entry is! Map) continue;
        final m = Map<String, dynamic>.from(entry);
        final order = (m['order'] as num?)?.toInt() ?? (all.length + 1);
        final title = (m['title'] ?? '第 $order 话').toString().trim();
        all.add((
          order: order,
          chapter: ComicChapter(
            id: '$comicId:$order',
            title: title.isEmpty ? '第 $order 话' : title,
            sort: '$order',
            index: all.length,
          ),
        ));
      }
      page++;
    } while (page <= totalPages && page <= 10);

    all.sort((a, b) => a.order.compareTo(b.order));
    return [
      for (var i = 0; i < all.length; i++)
        ComicChapter(
          id: all[i].chapter.id,
          title: all[i].chapter.title,
          sort: all[i].chapter.sort,
          index: i,
        ),
    ];
  }

  List<ComicComment> _parseComments(dynamic raw) {
    if (raw is! Map) return const [];
    final commentsMap = raw['comments'] is Map
        ? Map<String, dynamic>.from(raw['comments'] as Map)
        : const <String, dynamic>{};
    final docs = commentsMap['docs'] as List? ?? const [];
    final out = <ComicComment>[];
    for (final entry in docs) {
      if (entry is! Map) continue;
      final m = Map<String, dynamic>.from(entry);
      final user = m['_user'] is Map
          ? Map<String, dynamic>.from(m['_user'] as Map)
          : const <String, dynamic>{};
      final avatar = user['avatar'] is Map
          ? Map<String, dynamic>.from(user['avatar'] as Map)
          : const <String, dynamic>{};
      final level = (user['level'] as num?)?.toInt();
      out.add(
        ComicComment(
          id: (m['_id'] ?? '').toString(),
          author: (user['name'] ?? '匿名用户').toString(),
          content: (m['content'] ?? '').toString(),
          postedAt: (m['created_at'] ?? '').toString(),
          avatarUrl: _api.resolveConfiguredImageUrl(
            avatar['fileServer']?.toString(),
            avatar['path']?.toString(),
          ),
          level: level != null && level > 0 ? 'Lv.$level' : '',
        ),
      );
    }
    return out;
  }

  Future<List<ComicPageData>> fetchChapterPages({
    required String comicId,
    required int order,
  }) async {
    final pagesOut = <ComicPageData>[];
    var page = 1;
    var totalPages = 1;
    final chapterId = '$comicId:$order';

    do {
      final raw = await _api.get(
        'comics/$comicId/order/$order/pages',
        queryParameters: {'page': page},
      );
      final pagesMap = raw is Map && raw['pages'] is Map
          ? Map<String, dynamic>.from(raw['pages'] as Map)
          : const <String, dynamic>{};
      final docs = pagesMap['docs'] as List? ?? const [];
      totalPages = int.tryParse((pagesMap['pages'] ?? '1').toString()) ?? 1;

      for (final entry in docs) {
        if (entry is! Map) continue;
        final m = Map<String, dynamic>.from(entry);
        final media = m['media'] is Map
            ? Map<String, dynamic>.from(m['media'] as Map)
            : const <String, dynamic>{};
        final url = _api.resolveConfiguredImageUrl(
          media['fileServer']?.toString(),
          media['path']?.toString(),
        );
        if (url.isEmpty) continue;
        final idx = pagesOut.length;
        pagesOut.add(
          ComicPageData(
            pageIndex: idx,
            pageNumber: idx + 1,
            imageUrl: url,
            chapterId: chapterId,
            scrambleId: 0,
          ),
        );
      }
      page++;
    } while (page <= totalPages && page <= 25);

    return pagesOut;
  }

  Future<CloudFavoritesResult> fetchCloudFavorites({
    String sort = 'dd',
    int page = 1,
  }) async {
    final raw = await _api.get(
      'users/favourite',
      queryParameters: {
        's': sort,
        'page': page,
      },
    );
    final parsed = parseComicList(raw);
    return CloudFavoritesResult(
      items: parsed.items,
      folders: const [
        CloudFavoriteFolder(id: 'default', name: '哔咔云端收藏'),
      ],
      total: parsed.total,
      hasMore: parsed.hasMore,
      totalText: parsed.totalText,
    );
  }

  Future<({bool isFavorited, String message})> toggleCloudFavorite(
    String comicId,
  ) async {
    final raw = await _api.post('comics/$comicId/favourite');
    final action = raw is Map ? (raw['action'] ?? '').toString() : '';
    final isFav = action == 'favourite';
    return (
      isFavorited: isFav,
      message: isFav ? '已加入哔咔云端收藏' : '已移出哔咔云端收藏',
    );
  }

  Future<void> sendComment(String comicId, String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    await _api.post(
      'comics/$comicId/comments',
      body: {'content': trimmed},
    );
  }
}
