import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/app_dependencies.dart';
import '../../core/utils/jm_id_extractor.dart';
import '../../core/utils/jm_image_descrambler.dart';
import '../../domain/models/comic_item.dart';
import '../../domain/models/comic_source.dart';
import '../../domain/models/reader_models.dart';
import 'cross_source_matcher.dart';

/// Supported reverse image search engines (4 in-app + 4 external browser helpers).
enum ImageSearchEngine {
  saucenao('SauceNAO', true, 'https://saucenao.com/'),
  traceMoe('trace.moe', true, 'https://trace.moe/'),
  ascii2d('ascii2d', true, 'https://ascii2d.net/'),
  iqdb('iqdb', true, 'https://iqdb.org/'),
  soutubot('搜图bot', false, 'https://soutubot.moe/'),
  googleLens('Google 搜图 / Lens', false, 'https://www.google.com/imghp'),
  yandex('Yandex 搜图', false, 'https://yandex.com/images/'),
  tineye('TinEye', false, 'https://tineye.com/');

  const ImageSearchEngine(this.displayName, this.inAppSupported, this.homeUrl);

  final String displayName;
  final bool inAppSupported;
  final String homeUrl;
}

enum ImageSearchStatus {
  idle,
  loading,
  success,
  empty,
  blockedChallenge,
  rateLimited,
  error,
}

class EhGalleryLink {
  const EhGalleryLink({
    required this.gid,
    required this.token,
    required this.isExHentai,
    required this.url,
  });

  final String gid;
  final String token;
  final bool isExHentai;
  final String url;
}

class ImageSearchInput {
  const ImageSearchInput({
    this.bytes,
    this.imageUrl,
    this.fileName = 'query.jpg',
    this.localFilePath,
    this.sourceLabel = '',
    this.isPublicDirectUrl = false,
  });

  final Uint8List? bytes;
  final String? imageUrl;
  final String fileName;
  final String? localFilePath;
  final String sourceLabel;
  final bool isPublicDirectUrl;

  bool get hasBytes => bytes != null && bytes!.isNotEmpty;
  bool get hasUrl => imageUrl != null && imageUrl!.trim().isNotEmpty;
  bool get isValid => hasBytes || hasUrl;

  ImageSearchInput copyWith({
    Uint8List? bytes,
    String? imageUrl,
    String? fileName,
    String? localFilePath,
    String? sourceLabel,
    bool? isPublicDirectUrl,
  }) {
    return ImageSearchInput(
      bytes: bytes ?? this.bytes,
      imageUrl: imageUrl ?? this.imageUrl,
      fileName: fileName ?? this.fileName,
      localFilePath: localFilePath ?? this.localFilePath,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      isPublicDirectUrl: isPublicDirectUrl ?? this.isPublicDirectUrl,
    );
  }
}

class ImageSearchMatch {
  const ImageSearchMatch({
    required this.engine,
    required this.title,
    this.similarity,
    this.author = '',
    this.sourceSite = '',
    this.thumbnailUrl = '',
    this.externalUrls = const [],
    this.ehLink,
    this.jmId,
    this.extraInfo = '',
    this.suggestedSearchQuery = '',
  });

  final ImageSearchEngine engine;
  final String title;
  final double? similarity;
  final String author;
  final String sourceSite;
  final String thumbnailUrl;
  final List<String> externalUrls;
  final EhGalleryLink? ehLink;
  final String? jmId;
  final String extraInfo;
  final String suggestedSearchQuery;
}

class ImageSearchEngineResult {
  const ImageSearchEngineResult({
    required this.engine,
    required this.status,
    this.matches = const [],
    this.message,
    required this.browserFallbackUrl,
  });

  final ImageSearchEngine engine;
  final ImageSearchStatus status;
  final List<ImageSearchMatch> matches;
  final String? message;
  final String browserFallbackUrl;
}

/// Multi-engine reverse image search client, response parser, and Hedone media resolver.
class ImageSearchService {
  ImageSearchService({required this.deps});

  final AppDependencies deps;

  static const String _browserUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static final RegExp _ehUrlRegex = RegExp(
    r'https?://(e-hentai|exhentai)\.org/g/(\d+)/([0-9a-f]{10})',
    caseSensitive: false,
  );

  /// Validates JPEG/PNG/GIF/WebP/BMP/AVIF magic bytes so corrupt blobs never enter Skia.
  static bool hasValidImageBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true;
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return true;
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) return true;
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      return true;
    }
    return false;
  }

  /// Extracts an E-Hentai or ExHentai `/g/{gid}/{token}` gallery target from URLs or text.
  static EhGalleryLink? extractEhGalleryLink(
    Iterable<String> urls, {
    String? fallbackText,
  }) {
    for (final raw in urls) {
      final m = _ehUrlRegex.firstMatch(raw);
      if (m != null) {
        final host = m.group(1)!.toLowerCase();
        final gid = m.group(2)!;
        final token = m.group(3)!.toLowerCase();
        return EhGalleryLink(
          gid: gid,
          token: token,
          isExHentai: host == 'exhentai',
          url: 'https://$host.org/g/$gid/$token/',
        );
      }
    }
    if (fallbackText != null && fallbackText.isNotEmpty) {
      final m = _ehUrlRegex.firstMatch(fallbackText);
      if (m != null) {
        final host = m.group(1)!.toLowerCase();
        final gid = m.group(2)!;
        final token = m.group(3)!.toLowerCase();
        return EhGalleryLink(
          gid: gid,
          token: token,
          isExHentai: host == 'exhentai',
          url: 'https://$host.org/g/$gid/$token/',
        );
      }
    }
    return null;
  }

  /// Extracts a plausible JM album ID from URLs/text when explicitly tagged.
  static String? extractJmId(Iterable<String> urls, {String? fallbackText}) {
    final combined = [...urls, ?fallbackText].join(' ');
    if (combined.trim().isEmpty) return null;
    final matches = JmIdExtractor.extract(combined);
    for (final m in matches) {
      if (m.kind != JmIdMatchKind.numeric) return m.id;
    }
    return null;
  }

  /// Builds external browser search/home URLs for all 8 engines.
  static String buildExternalSearchUrl(
    ImageSearchEngine engine, {
    String? publicImageUrl,
  }) {
    final url = publicImageUrl?.trim() ?? '';
    final hasPublicUrl =
        url.startsWith('http://') || url.startsWith('https://');
    if (!hasPublicUrl) {
      return engine.homeUrl;
    }
    final encoded = Uri.encodeComponent(url);
    return switch (engine) {
      ImageSearchEngine.saucenao => 'https://saucenao.com/search.php?url=$encoded',
      ImageSearchEngine.traceMoe => 'https://trace.moe/?url=$encoded',
      ImageSearchEngine.ascii2d => 'https://ascii2d.net/search/url/$encoded',
      ImageSearchEngine.iqdb => 'https://iqdb.org/?url=$encoded',
      ImageSearchEngine.soutubot => 'https://soutubot.moe/',
      ImageSearchEngine.googleLens =>
        'https://lens.google.com/uploadbyurl?url=$encoded',
      ImageSearchEngine.yandex =>
        'https://yandex.com/images/search?rpt=imageview&url=$encoded',
      ImageSearchEngine.tineye => 'https://tineye.com/search?url=$encoded',
    };
  }

  /// Detects Cloudflare, Turnstile, hCaptcha, or reCAPTCHA anti-bot responses
  /// without attempting any bypass.
  static bool isChallengeResponse({
    int? statusCode,
    required String body,
    Map<String, List<String>>? headers,
  }) {
    final mitigated = headers?['cf-mitigated']?.join(',').toLowerCase() ?? '';
    if (mitigated.contains('challenge')) return true;

    final lower = body.toLowerCase();
    final markers = [
      'just a moment...',
      'challenges.cloudflare.com',
      'cf-browser-verification',
      'cf_chl_opt',
      'attention required! | cloudflare',
      'verify you are human',
      'g-recaptcha',
      'hcaptcha.com/1/api.js',
    ];
    if (markers.any(lower.contains)) {
      return true;
    }
    if ((statusCode == 403 || statusCode == 503) &&
        (lower.contains('cloudflare') || lower.contains('captcha'))) {
      return true;
    }
    return false;
  }

  /// Parses SauceNAO JSON API (`output_type=2`) response cleanly.
  static ImageSearchEngineResult parseSauceNaoResponse(
    Map<String, dynamic> json, {
    required String fallbackUrl,
    required bool hasApiKey,
  }) {
    final header = json['header'] is Map
        ? Map<String, dynamic>.from(json['header'] as Map)
        : const <String, dynamic>{};
    final status = (header['status'] as num?)?.toInt() ?? 0;
    final headerMsg = (header['message'] ?? '').toString().trim();

    if (status < 0) {
      final lower = headerMsg.toLowerCase();
      final isLimit = lower.contains('limit') ||
          lower.contains('rate') ||
          lower.contains('daily') ||
          lower.contains('search');
      final keyHint = hasApiKey ? '' : '（可在设置中配置 SauceNAO API Key 提高配额）';
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.saucenao,
        status: isLimit ? ImageSearchStatus.rateLimited : ImageSearchStatus.error,
        message: headerMsg.isNotEmpty
            ? '$headerMsg$keyHint'
            : 'SauceNAO 请求受限 (status=$status)$keyHint',
        browserFallbackUrl: fallbackUrl,
      );
    }

    final rawResults = json['results'] as List? ?? const [];
    final matches = <ImageSearchMatch>[];

    for (final item in rawResults) {
      if (item is! Map) continue;
      final rMap = Map<String, dynamic>.from(item);
      final rHeader = rMap['header'] is Map
          ? Map<String, dynamic>.from(rMap['header'] as Map)
          : const <String, dynamic>{};
      final rData = rMap['data'] is Map
          ? Map<String, dynamic>.from(rMap['data'] as Map)
          : const <String, dynamic>{};

      final sim = double.tryParse((rHeader['similarity'] ?? '').toString());
      final thumb = (rHeader['thumbnail'] ?? '').toString().trim();
      final indexName = (rHeader['index_name'] ?? '').toString().trim();

      final extUrls = <String>[
        for (final u in (rData['ext_urls'] as List? ?? const []))
          if (u.toString().trim().isNotEmpty) u.toString().trim(),
      ];

      final pixivId = rData['pixiv_id']?.toString().trim() ?? '';
      if (pixivId.isNotEmpty &&
          !extUrls.any((u) => u.contains('pixiv.net'))) {
        extUrls.add('https://www.pixiv.net/artworks/$pixivId');
      }
      final danbooruId = rData['danbooru_id']?.toString().trim() ?? '';
      if (danbooruId.isNotEmpty &&
          !extUrls.any((u) => u.contains('danbooru.donmai.us'))) {
        extUrls.add('https://danbooru.donmai.us/posts/$danbooruId');
      }

      String firstNonEmpty(List<String> keys) {
        for (final k in keys) {
          final v = rData[k];
          if (v is List && v.isNotEmpty) {
            final joined = v.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).join(', ');
            if (joined.isNotEmpty) return joined;
          } else if (v != null && v.toString().trim().isNotEmpty) {
            return v.toString().trim();
          }
        }
        return '';
      }

      final jpName = firstNonEmpty(['jp_name']);
      final engName = firstNonEmpty(['eng_name']);
      final title = firstNonEmpty([
        'title',
        'jp_name',
        'eng_name',
        'source',
        'material',
      ]);
      final author = firstNonEmpty([
        'author_name',
        'creator',
        'member_name',
        'author',
        'twitter_user_handle',
      ]);
      final part = firstNonEmpty(['part', 'est_time']);
      final resolvedTitle = title.isNotEmpty
          ? title
          : (indexName.isNotEmpty ? indexName : 'SauceNAO 匹配结果');
      final suggestedSource = jpName.isNotEmpty
          ? jpName
          : (engName.isNotEmpty ? engName : resolvedTitle);

      final ehLink = extractEhGalleryLink(
        extUrls,
        fallbackText: '$title ${rData['source'] ?? ''}',
      );
      final jmId = extractJmId(extUrls, fallbackText: title);

      matches.add(
        ImageSearchMatch(
          engine: ImageSearchEngine.saucenao,
          title: resolvedTitle,
          similarity: sim,
          author: author,
          sourceSite: _cleanSauceNaoIndexName(indexName),
          thumbnailUrl: thumb,
          externalUrls: extUrls,
          ehLink: ehLink,
          jmId: jmId,
          extraInfo: part,
          suggestedSearchQuery: CrossSourceMatcher.normalizeTitle(suggestedSource),
        ),
      );
    }

    return ImageSearchEngineResult(
      engine: ImageSearchEngine.saucenao,
      status: matches.isEmpty ? ImageSearchStatus.empty : ImageSearchStatus.success,
      matches: matches,
      message: matches.isEmpty ? 'SauceNAO 未找到高匹配度结果' : null,
      browserFallbackUrl: fallbackUrl,
    );
  }

  static String _cleanSauceNaoIndexName(String raw) {
    if (raw.isEmpty) return 'SauceNAO';
    return raw
        .replaceFirst(RegExp(r'^Index #\d+:\s*'), '')
        .replaceFirst(RegExp(r'\s*-\s*.*$'), '')
        .trim();
  }

  /// Parses trace.moe `/search` JSON response.
  static ImageSearchEngineResult parseTraceMoeResponse(
    Map<String, dynamic> json, {
    required String fallbackUrl,
  }) {
    final err = (json['error'] ?? '').toString().trim();
    if (err.isNotEmpty) {
      final isLimit = err.toLowerCase().contains('quota') ||
          err.toLowerCase().contains('rate') ||
          err.toLowerCase().contains('limit') ||
          err.contains('429');
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.traceMoe,
        status: isLimit ? ImageSearchStatus.rateLimited : ImageSearchStatus.error,
        message: err,
        browserFallbackUrl: fallbackUrl,
      );
    }

    final list = json['result'] as List? ?? const [];
    final matches = <ImageSearchMatch>[];
    for (final entry in list) {
      if (entry is! Map) continue;
      final m = Map<String, dynamic>.from(entry);
      final rawSim = (m['similarity'] as num?)?.toDouble();
      final sim = rawSim != null ? (rawSim * 100.0) : null;
      final anilistRaw = m['anilist'];
      final anilistMap = anilistRaw is Map
          ? Map<String, dynamic>.from(anilistRaw)
          : const <String, dynamic>{};
      final anilistId = anilistMap['id']?.toString() ??
          (anilistRaw is num ? anilistRaw.toString() : '');
      final titleObj = anilistMap['title'] is Map
          ? Map<String, dynamic>.from(anilistMap['title'] as Map)
          : const <String, dynamic>{};
      final title = [
        titleObj['native']?.toString().trim() ?? '',
        titleObj['romaji']?.toString().trim() ?? '',
        titleObj['english']?.toString().trim() ?? '',
        m['filename']?.toString().trim() ?? '',
      ].firstWhere((s) => s.isNotEmpty, orElse: () => '未知动画作品');

      final episode = m['episode']?.toString().trim() ?? '';
      final fromSec = (m['from'] as num?)?.toDouble();
      final ts = fromSec != null ? _formatTimestamp(fromSec) : '';
      final infoParts = [
        if (episode.isNotEmpty) '第 $episode 话',
        if (ts.isNotEmpty) '时间点 $ts',
      ];
      final extUrls = <String>[
        if (anilistId.isNotEmpty) 'https://anilist.co/anime/$anilistId',
      ];

      matches.add(
        ImageSearchMatch(
          engine: ImageSearchEngine.traceMoe,
          title: title,
          similarity: sim,
          sourceSite: 'AniList / trace.moe',
          thumbnailUrl: (m['image'] ?? '').toString().trim(),
          externalUrls: extUrls,
          extraInfo: infoParts.join(' · '),
          suggestedSearchQuery: CrossSourceMatcher.normalizeTitle(title),
        ),
      );
    }

    return ImageSearchEngineResult(
      engine: ImageSearchEngine.traceMoe,
      status: matches.isEmpty ? ImageSearchStatus.empty : ImageSearchStatus.success,
      matches: matches,
      message: matches.isEmpty ? 'trace.moe 未找到匹配的动画画面' : null,
      browserFallbackUrl: fallbackUrl,
    );
  }

  static String _formatTimestamp(double seconds) {
    final total = seconds.round().clamp(0, 86400);
    final mins = (total ~/ 60).toString().padLeft(2, '0');
    final secs = (total % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  /// Extracts ascii2d BOVW feature-search URL from color result HTML or current URL.
  static String? extractAscii2dBovwUrl(String htmlText, {String? currentUrl}) {
    final doc = html_parser.parse(htmlText);
    for (final anchor in doc.querySelectorAll('a[href]')) {
      final href = anchor.attributes['href']?.trim() ?? '';
      if (href.contains('/search/bovw/')) {
        return _resolveRelativeUrl('https://ascii2d.net', href);
      }
    }
    if (currentUrl != null && currentUrl.contains('/search/color/')) {
      return currentUrl.replaceFirst('/search/color/', '/search/bovw/');
    }
    return null;
  }

  /// Parses ascii2d HTML (`.item-box` cards) into [ImageSearchEngineResult].
  static ImageSearchEngineResult parseAscii2dHtml(
    String htmlText, {
    required String modeLabel,
    required String fallbackUrl,
    int? statusCode,
    Map<String, List<String>>? headers,
  }) {
    if (isChallengeResponse(
      statusCode: statusCode,
      body: htmlText,
      headers: headers,
    )) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.ascii2d,
        status: ImageSearchStatus.blockedChallenge,
        message: 'ascii2d 触发站点防护 / 人机验证，请点击「在浏览器中打开」完成检索',
        browserFallbackUrl: fallbackUrl,
      );
    }

    final doc = html_parser.parse(htmlText);
    final items = doc.querySelectorAll('.item-box');
    final matches = <ImageSearchMatch>[];

    for (var i = 0; i < items.length; i++) {
      final box = items[i];
      final detailBox = box.querySelector('.detail-box');
      if (detailBox == null) continue;

      final anchors = detailBox.querySelectorAll('a[href]');
      if (anchors.isEmpty) continue;

      final extUrls = <String>[];
      String title = '';
      String author = '';
      String sourceSite = modeLabel;

      final heading = detailBox.querySelector('h6');
      final headingLinks = heading?.querySelectorAll('a[href]') ?? const [];
      if (headingLinks.isNotEmpty) {
        title = headingLinks.first.text.trim();
        for (final link in headingLinks) {
          final href = link.attributes['href']?.trim() ?? '';
          final resolved = _resolveRelativeUrl('https://ascii2d.net', href);
          if (resolved.startsWith('http')) extUrls.add(resolved);
        }
        if (headingLinks.length >= 2) {
          author = headingLinks[1].text.trim();
        }
        final small = heading?.querySelector('small')?.text.trim() ?? '';
        if (small.isNotEmpty) {
          sourceSite = '$small · $modeLabel';
        }
      }

      if (extUrls.isEmpty) {
        for (final link in anchors) {
          final href = link.attributes['href']?.trim() ?? '';
          if (href.startsWith('http')) {
            extUrls.add(href);
            if (title.isEmpty && link.text.trim().isNotEmpty) {
              title = link.text.trim();
            }
          }
        }
      }

      if (extUrls.isEmpty && title.isEmpty) continue;

      final imgEl = box.querySelector('.image-box img');
      final thumbSrc = imgEl?.attributes['src']?.trim() ?? '';
      final thumbUrl = thumbSrc.isNotEmpty
          ? _resolveRelativeUrl('https://ascii2d.net', thumbSrc)
          : '';
      final detailText = detailBox.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final ehLink = extractEhGalleryLink(extUrls, fallbackText: detailText);
      final jmId = extractJmId(extUrls, fallbackText: title);
      final resolvedTitle = title.isNotEmpty
          ? title
          : (detailText.length > 64
                ? '${detailText.substring(0, 64)}...'
                : detailText);

      matches.add(
        ImageSearchMatch(
          engine: ImageSearchEngine.ascii2d,
          title: resolvedTitle,
          author: author,
          sourceSite: sourceSite,
          thumbnailUrl: thumbUrl,
          externalUrls: extUrls.toSet().toList(),
          ehLink: ehLink,
          jmId: jmId,
          extraInfo: modeLabel,
          suggestedSearchQuery: CrossSourceMatcher.normalizeTitle(resolvedTitle),
        ),
      );
    }

    return ImageSearchEngineResult(
      engine: ImageSearchEngine.ascii2d,
      status: matches.isEmpty ? ImageSearchStatus.empty : ImageSearchStatus.success,
      matches: matches,
      message: matches.isEmpty ? 'ascii2d 未找到相关图源记录' : null,
      browserFallbackUrl: fallbackUrl,
    );
  }

  /// Parses iqdb HTML result tables under `#pages > div`.
  static ImageSearchEngineResult parseIqdbHtml(
    String htmlText, {
    required String fallbackUrl,
    int? statusCode,
    Map<String, List<String>>? headers,
  }) {
    if (isChallengeResponse(
      statusCode: statusCode,
      body: htmlText,
      headers: headers,
    )) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.iqdb,
        status: ImageSearchStatus.blockedChallenge,
        message: 'iqdb 请求受限或触发验证，请点击「在浏览器中打开」查看',
        browserFallbackUrl: fallbackUrl,
      );
    }

    final doc = html_parser.parse(htmlText);
    final pageDivs = doc.querySelectorAll('#pages > div');
    final matches = <ImageSearchMatch>[];

    for (final div in pageDivs) {
      final text = div.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty ||
          text.contains('Your image') ||
          text.contains('No relevant matches')) {
        continue;
      }

      final anchor = div.querySelector('a[href]');
      if (anchor == null) continue;
      final rawHref = anchor.attributes['href']?.trim() ?? '';
      if (rawHref.isEmpty) continue;
      final resolvedHref = _resolveRelativeUrl('https://iqdb.org', rawHref);

      final imgEl = div.querySelector('img');
      final rawThumb = imgEl?.attributes['src']?.trim() ?? '';
      final thumbUrl = rawThumb.isNotEmpty
          ? _resolveRelativeUrl('https://iqdb.org', rawThumb)
          : '';

      final simMatch =
          RegExp(r'(\d+(?:\.\d+)?)%\s*similarity', caseSensitive: false)
              .firstMatch(text);
      final similarity =
          simMatch != null ? double.tryParse(simMatch.group(1)!) : null;

      final qualityHeading = div.querySelector('th')?.text.trim() ?? 'iqdb 匹配';
      final host = Uri.tryParse(resolvedHref)?.host ?? 'iqdb';
      final ehLink = extractEhGalleryLink([resolvedHref], fallbackText: text);
      final jmId = extractJmId([resolvedHref], fallbackText: text);

      final infoTokens = div
          .querySelectorAll('td')
          .map((e) => e.text.replaceAll(RegExp(r'\s+'), ' ').trim())
          .where((t) =>
              t.isNotEmpty &&
              !t.toLowerCase().contains('similarity') &&
              !t.contains('»'))
          .toList();

      matches.add(
        ImageSearchMatch(
          engine: ImageSearchEngine.iqdb,
          title: '$qualityHeading · $host',
          similarity: similarity,
          sourceSite: host,
          thumbnailUrl: thumbUrl,
          externalUrls: [resolvedHref],
          ehLink: ehLink,
          jmId: jmId,
          extraInfo: infoTokens.join(' · '),
        ),
      );
    }

    return ImageSearchEngineResult(
      engine: ImageSearchEngine.iqdb,
      status: matches.isEmpty ? ImageSearchStatus.empty : ImageSearchStatus.success,
      matches: matches,
      message: matches.isEmpty ? 'iqdb 未找到匹配图像' : null,
      browserFallbackUrl: fallbackUrl,
    );
  }

  static String _resolveRelativeUrl(String baseOrigin, String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    final baseUri = Uri.parse(baseOrigin);
    return baseUri.resolve(trimmed).toString();
  }

  /// Prepares image bytes for multipart upload, downscaling huge images (> 4 MB).
  static Future<Uint8List> prepareUploadBytes(Uint8List rawBytes) async {
    if (rawBytes.length <= 4 * 1024 * 1024) {
      return rawBytes;
    }
    return compute(_downscaleImageBytes, rawBytes);
  }

  static Uint8List _downscaleImageBytes(Uint8List rawBytes) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return rawBytes;
    const maxDim = 1600;
    final resized = (decoded.width > maxDim || decoded.height > maxDim)
        ? img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? maxDim : null,
            height: decoded.height > decoded.width ? maxDim : null,
          )
        : decoded;
    return Uint8List.fromList(img.encodeJpg(resized, quality: 88));
  }

  /// Executes reverse image search against one [engine].
  Future<ImageSearchEngineResult> searchEngine(
    ImageSearchEngine engine,
    ImageSearchInput input,
  ) async {
    final fallbackUrl = buildExternalSearchUrl(
      engine,
      publicImageUrl: input.isPublicDirectUrl ? input.imageUrl : null,
    );

    if (!engine.inAppSupported) {
      return ImageSearchEngineResult(
        engine: engine,
        status: ImageSearchStatus.idle,
        message: '该引擎需通过外部浏览器完成识图',
        browserFallbackUrl: fallbackUrl,
      );
    }

    if (!input.isValid) {
      return ImageSearchEngineResult(
        engine: engine,
        status: ImageSearchStatus.error,
        message: '请先选择图片或输入图片 URL',
        browserFallbackUrl: fallbackUrl,
      );
    }

    try {
      return switch (engine) {
        ImageSearchEngine.saucenao => await _searchSauceNao(input, fallbackUrl),
        ImageSearchEngine.traceMoe => await _searchTraceMoe(input, fallbackUrl),
        ImageSearchEngine.ascii2d => await _searchAscii2d(input, fallbackUrl),
        ImageSearchEngine.iqdb => await _searchIqdb(input, fallbackUrl),
        _ => ImageSearchEngineResult(
            engine: engine,
            status: ImageSearchStatus.idle,
            browserFallbackUrl: fallbackUrl,
          ),
      };
    } catch (e) {
      return ImageSearchEngineResult(
        engine: engine,
        status: ImageSearchStatus.error,
        message: '请求异常：$e',
        browserFallbackUrl: fallbackUrl,
      );
    }
  }

  Future<ImageSearchEngineResult> _searchSauceNao(
    ImageSearchInput input,
    String fallbackUrl,
  ) async {
    final apiKey = deps.store.sauceNaoApiKey.trim();
    final query = <String, dynamic>{
      'output_type': 2,
      'numres': 16,
      'db': 999,
      if (apiKey.isNotEmpty) 'api_key': apiKey,
    };

    final Response<dynamic> resp;
    if (input.hasBytes) {
      final uploadBytes = await prepareUploadBytes(input.bytes!);
      final form = FormData.fromMap({
        'file': MultipartFile.fromBytes(
          uploadBytes,
          filename: input.fileName.isEmpty ? 'query.jpg' : input.fileName,
        ),
      });
      resp = await deps.httpClient.dio.post<dynamic>(
        'https://saucenao.com/search.php',
        queryParameters: query,
        data: form,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          headers: const {'User-Agent': _browserUserAgent},
        ),
      );
    } else {
      query['url'] = input.imageUrl!.trim();
      resp = await deps.httpClient.dio.get<dynamic>(
        'https://saucenao.com/search.php',
        queryParameters: query,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          headers: const {'User-Agent': _browserUserAgent},
        ),
      );
    }

    final rawText = resp.data is Map
        ? jsonEncode(resp.data)
        : (resp.data?.toString() ?? '');
    if (resp.statusCode == 429) {
      final hint = apiKey.isEmpty ? '，可在设置中配置 SauceNAO API Key' : '';
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.saucenao,
        status: ImageSearchStatus.rateLimited,
        message: 'SauceNAO 请求频率超限 (429)$hint',
        browserFallbackUrl: fallbackUrl,
      );
    }
    if (isChallengeResponse(
      statusCode: resp.statusCode,
      body: rawText,
      headers: resp.headers.map,
    )) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.saucenao,
        status: ImageSearchStatus.blockedChallenge,
        message: 'SauceNAO 触发安全验证，请点击「在浏览器中打开」使用',
        browserFallbackUrl: fallbackUrl,
      );
    }

    try {
      final decoded = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : Map<String, dynamic>.from(jsonDecode(rawText) as Map);
      return parseSauceNaoResponse(
        decoded,
        fallbackUrl: fallbackUrl,
        hasApiKey: apiKey.isNotEmpty,
      );
    } catch (e) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.saucenao,
        status: ImageSearchStatus.error,
        message: 'SauceNAO 响应解析失败 (HTTP ${resp.statusCode})：$e',
        browserFallbackUrl: fallbackUrl,
      );
    }
  }

  Future<ImageSearchEngineResult> _searchTraceMoe(
    ImageSearchInput input,
    String fallbackUrl,
  ) async {
    final Response<dynamic> resp;
    if (input.hasBytes) {
      final uploadBytes = await prepareUploadBytes(input.bytes!);
      final form = FormData.fromMap({
        'image': MultipartFile.fromBytes(
          uploadBytes,
          filename: input.fileName.isEmpty ? 'query.jpg' : input.fileName,
        ),
      });
      resp = await deps.httpClient.dio.post<dynamic>(
        'https://api.trace.moe/search?anilistInfo',
        data: form,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          headers: const {'User-Agent': _browserUserAgent},
        ),
      );
    } else {
      resp = await deps.httpClient.dio.get<dynamic>(
        'https://api.trace.moe/search',
        queryParameters: {
          'anilistInfo': '',
          'url': input.imageUrl!.trim(),
        },
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          headers: const {'User-Agent': _browserUserAgent},
        ),
      );
    }

    final rawText = resp.data is Map
        ? jsonEncode(resp.data)
        : (resp.data?.toString() ?? '');
    if (resp.statusCode == 429) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.traceMoe,
        status: ImageSearchStatus.rateLimited,
        message: 'trace.moe 请求次数超限 (429)，请稍后再试或浏览器打开',
        browserFallbackUrl: fallbackUrl,
      );
    }

    try {
      final decoded = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : Map<String, dynamic>.from(jsonDecode(rawText) as Map);
      return parseTraceMoeResponse(decoded, fallbackUrl: fallbackUrl);
    } catch (e) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.traceMoe,
        status: ImageSearchStatus.error,
        message: 'trace.moe 响应解析失败 (HTTP ${resp.statusCode})：$e',
        browserFallbackUrl: fallbackUrl,
      );
    }
  }

  Future<ImageSearchEngineResult> _searchAscii2d(
    ImageSearchInput input,
    String fallbackUrl,
  ) async {
    final Response<String> colorResp;
    if (input.hasBytes) {
      final uploadBytes = await prepareUploadBytes(input.bytes!);
      final form = FormData.fromMap({
        'file': MultipartFile.fromBytes(
          uploadBytes,
          filename: input.fileName.isEmpty ? 'query.jpg' : input.fileName,
        ),
      });
      colorResp = await deps.httpClient.dio.post<String>(
        'https://ascii2d.net/search/file',
        data: form,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          headers: const {
            'User-Agent': _browserUserAgent,
            'Referer': 'https://ascii2d.net/',
          },
        ),
      );
    } else {
      final encoded = Uri.encodeComponent(input.imageUrl!.trim());
      colorResp = await deps.httpClient.dio.get<String>(
        'https://ascii2d.net/search/url/$encoded',
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          headers: const {
            'User-Agent': _browserUserAgent,
            'Referer': 'https://ascii2d.net/',
          },
        ),
      );
    }

    final colorHtml = colorResp.data ?? '';
    final colorUriStr = colorResp.realUri.toString();
    final effectiveFallback =
        colorUriStr.startsWith('http') ? colorUriStr : fallbackUrl;

    if (colorResp.statusCode == 429) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.ascii2d,
        status: ImageSearchStatus.rateLimited,
        message: 'ascii2d 访问频率受限 (429)，请稍后再试或浏览器打开',
        browserFallbackUrl: effectiveFallback,
      );
    }

    final colorParsed = parseAscii2dHtml(
      colorHtml,
      modeLabel: '色合检索',
      fallbackUrl: effectiveFallback,
      statusCode: colorResp.statusCode,
      headers: colorResp.headers.map,
    );

    if (colorParsed.status == ImageSearchStatus.blockedChallenge) {
      return colorParsed;
    }

    final mergedMatches = <ImageSearchMatch>[...colorParsed.matches];
    final bovwUrl = extractAscii2dBovwUrl(
      colorHtml,
      currentUrl: colorUriStr.startsWith('http') ? colorUriStr : null,
    );

    if (bovwUrl != null) {
      try {
        final bovwResp = await deps.httpClient.dio.get<String>(
          bovwUrl,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (s) => s != null && s < 600,
            headers: {
              'User-Agent': _browserUserAgent,
              'Referer': effectiveFallback,
            },
          ),
        );
        final bovwParsed = parseAscii2dHtml(
          bovwResp.data ?? '',
          modeLabel: '特征检索',
          fallbackUrl: effectiveFallback,
          statusCode: bovwResp.statusCode,
          headers: bovwResp.headers.map,
        );
        if (bovwParsed.status == ImageSearchStatus.success) {
          final seenUrls = <String>{
            for (final m in mergedMatches) ...m.externalUrls,
          };
          for (final m in bovwParsed.matches) {
            final isDup = m.externalUrls.isNotEmpty &&
                m.externalUrls.every(seenUrls.contains);
            if (!isDup) {
              mergedMatches.add(m);
              seenUrls.addAll(m.externalUrls);
            }
          }
        }
      } catch (_) {
        // Preserve color search results if feature search fails.
      }
    }

    return ImageSearchEngineResult(
      engine: ImageSearchEngine.ascii2d,
      status: mergedMatches.isEmpty
          ? ImageSearchStatus.empty
          : ImageSearchStatus.success,
      matches: mergedMatches,
      message: mergedMatches.isEmpty ? 'ascii2d 未找到匹配结果' : null,
      browserFallbackUrl: effectiveFallback,
    );
  }

  Future<ImageSearchEngineResult> _searchIqdb(
    ImageSearchInput input,
    String fallbackUrl,
  ) async {
    Future<Response<String>> submitTo(String endpoint) async {
      if (input.hasBytes) {
        final uploadBytes = await prepareUploadBytes(input.bytes!);
        final form = FormData.fromMap({
          'file': MultipartFile.fromBytes(
            uploadBytes,
            filename: input.fileName.isEmpty ? 'query.jpg' : input.fileName,
          ),
        });
        return deps.httpClient.dio.post<String>(
          endpoint,
          data: form,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (s) => s != null && s < 600,
            headers: const {'User-Agent': _browserUserAgent},
          ),
        );
      }
      final form = FormData.fromMap({'url': input.imageUrl!.trim()});
      return deps.httpClient.dio.post<String>(
        endpoint,
        data: form,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          headers: const {'User-Agent': _browserUserAgent},
        ),
      );
    }

    Response<String> resp;
    try {
      resp = await submitTo('https://iqdb.org/');
    } on DioException {
      resp = await submitTo('http://iqdb.org/');
    }

    if (resp.statusCode == 429) {
      return ImageSearchEngineResult(
        engine: ImageSearchEngine.iqdb,
        status: ImageSearchStatus.rateLimited,
        message: 'iqdb 请求过于频繁 (429)',
        browserFallbackUrl: fallbackUrl,
      );
    }

    return parseIqdbHtml(
      resp.data ?? '',
      fallbackUrl: fallbackUrl,
      statusCode: resp.statusCode,
      headers: resp.headers.map,
    );
  }

  /// Resolves comic cover bytes for in-app / external reverse image search.
  Future<ImageSearchInput> resolveCoverForSearch(ComicSummary summary) async {
    final url = summary.coverUrl.trim();
    if (url.isEmpty) {
      throw StateError('该漫画暂无封面地址');
    }
    final headers = summary.source == ComicSource.ehentai
        ? deps.ehApi.buildHeaders(useExHentai: summary.isExHentai)
        : null;
    final resp = await deps.httpClient.getWithRetry<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes, headers: headers),
    );
    final bytes = Uint8List.fromList(resp.data ?? const []);
    if (bytes.isEmpty || !hasValidImageBytes(bytes)) {
      throw const FormatException('封面图片下载失败或格式无效');
    }
    final isPublicDirect =
        summary.source == ComicSource.bika ||
        (summary.source == ComicSource.ehentai && !summary.isExHentai);
    return ImageSearchInput(
      bytes: bytes,
      imageUrl: isPublicDirect ? url : null,
      fileName: '${summary.source.name}_${summary.id}_cover.jpg',
      sourceLabel: '封面 · ${summary.title}',
      isPublicDirectUrl: isPublicDirect,
    );
  }

  /// Resolves currently viewed reader page bytes (offline, JM descrambled, Bika, or EH).
  Future<ImageSearchInput> resolveReaderPageForSearch({
    required ComicSummary summary,
    required ComicPageData page,
    required Future<void> Function() ensureEhResolved,
  }) async {
    final localPath = page.localFilePath?.trim() ?? '';
    if (localPath.isNotEmpty) {
      final f = File(localPath);
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        if (bytes.isNotEmpty) {
          return ImageSearchInput(
            bytes: bytes,
            fileName: p.basename(localPath),
            localFilePath: localPath,
            sourceLabel: '离线页面 P.${page.pageNumber}',
            isPublicDirectUrl: false,
          );
        }
      }
    }

    if (summary.source == ComicSource.ehentai &&
        (page.imageUrl == null || page.imageUrl!.isEmpty)) {
      await ensureEhResolved();
    }

    final url = page.imageUrl?.trim() ?? '';
    if (url.isEmpty) {
      throw StateError('当前页面图片地址尚未就绪');
    }

    if (summary.source == ComicSource.jmcomic) {
      try {
        final cacheFile = await JmImageDescrambler.getCacheFile(
          page.chapterId,
          url,
        );
        if (await cacheFile.exists()) {
          final cached = await cacheFile.readAsBytes();
          if (cached.isNotEmpty) {
            return ImageSearchInput(
              bytes: cached,
              fileName: 'jm_${page.chapterId}_p${page.pageNumber}.png',
              localFilePath: cacheFile.path,
              sourceLabel: 'JM P.${page.pageNumber}（已反混淆）',
              isPublicDirectUrl: false,
            );
          }
        }
      } catch (_) {}

      final resp = await deps.httpClient.getWithRetry<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      var bytes = Uint8List.fromList(resp.data ?? const []);
      if (bytes.isEmpty) throw const FormatException('JM 页面图片下载为空');
      final sliceCount = JmImageDescrambler.calculateSliceCount(
        page.chapterId,
        url,
        scrambleId: page.scrambleId,
      );
      if (sliceCount > 1) {
        bytes = await JmImageDescrambler.descrambleInIsolate(bytes, sliceCount);
      }
      return ImageSearchInput(
        bytes: bytes,
        fileName: 'jm_${page.chapterId}_p${page.pageNumber}.png',
        sourceLabel: 'JM P.${page.pageNumber}',
        isPublicDirectUrl: false,
      );
    }

    final headers = summary.source == ComicSource.ehentai
        ? deps.ehApi.buildHeaders(useExHentai: deps.ehRepo.isExHentai)
        : null;
    final resp = await deps.httpClient.getWithRetry<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes, headers: headers),
    );
    final bytes = Uint8List.fromList(resp.data ?? const []);
    if (bytes.isEmpty || !hasValidImageBytes(bytes)) {
      throw const FormatException('当前页面图片读取失败');
    }

    return ImageSearchInput(
      bytes: bytes,
      imageUrl: summary.source == ComicSource.bika ? url : null,
      fileName: '${summary.source.name}_p${page.pageNumber}.jpg',
      sourceLabel: '${summary.badgeLabel} P.${page.pageNumber}',
      isPublicDirectUrl: summary.source == ComicSource.bika,
    );
  }

  /// Saves image bytes to a temporary folder so external browsers can upload it easily.
  Future<File> saveTempImage(
    Uint8List bytes, {
    String fileName = 'hedone_search.jpg',
  }) async {
    final tempDir = await getTemporaryDirectory();
    final dir = Directory(p.join(tempDir.path, 'hedone_image_search'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final safeName = fileName
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'^_+'), '');
    final finalName = safeName.isEmpty ? 'hedone_search.jpg' : safeName;
    final file = File(
      p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}_$finalName'),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}
