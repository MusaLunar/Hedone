import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/data/services/cross_source_matcher.dart';
import 'package:hedone/data/services/image_search_service.dart';
import 'package:hedone/domain/models/comic_item.dart';
import 'package:hedone/domain/models/comic_source.dart';

void main() {
  group('CrossSourceMatcher', () {
    test('normalizeTitle removes brackets, con codes, translation/version modifiers and normalizes width', () {
      expect(
        CrossSourceMatcher.normalizeTitle(
          '[C104] (同人誌) [丸居まる] Ｈｅｌｌｏ　Ｗｏｒｌｄ！！ [中国翻訳] [無修正] [DL版]',
        ),
        'Hello World',
      );
      expect(
        CrossSourceMatcher.normalizeTitle(
          '【個人漢化】秘密の放課後（デジタル）',
        ),
        '秘密の放課後',
      );
      expect(
        CrossSourceMatcher.normalizeTitle('[Pure Title]'),
        'Pure Title',
      );
    });

    test('targetSourcesFor preserves JMComic -> Bika -> E-Hentai order excluding current source', () {
      expect(
        CrossSourceMatcher.targetSourcesFor(ComicSource.jmcomic),
        [ComicSource.bika, ComicSource.ehentai],
      );
      expect(
        CrossSourceMatcher.targetSourcesFor(ComicSource.bika),
        [ComicSource.jmcomic, ComicSource.ehentai],
      );
      expect(
        CrossSourceMatcher.targetSourcesFor(ComicSource.ehentai),
        [ComicSource.jmcomic, ComicSource.bika],
      );
    });

    test('buildCandidateQueries prioritizes cleaned primary, JP title, creator combo, and raw title', () {
      const summary = ComicSummary(
        id: '10001',
        source: ComicSource.ehentai,
        title: '[CircleA (AuthorX)] Summer Memories [Chinese]',
        coverUrl: '',
        author: 'AuthorX',
        pageCount: 32,
      );
      const detail = ComicDetail(
        summary: summary,
        titleJpn: '(C104) [CircleA (AuthorX)] 夏の記憶 [デジタル]',
        tagGroups: {
          'artist': ['authorx'],
          'group': ['circlea'],
        },
      );

      final queries = CrossSourceMatcher.buildCandidateQueries(
        summary,
        detail: detail,
      );
      expect(queries, isNotEmpty);
      expect(queries.first.query, 'Summer Memories');
      expect(queries.any((q) => q.query == '夏の記憶'), isTrue);
      expect(queries.any((q) => q.query == 'Summer Memories AuthorX'), isTrue);
      expect(queries.last.label, '原始标题');
    });

    test('scoreCandidate ranks true match with creator & page match above unrelated result', () {
      const source = ComicSummary(
        id: '512345',
        source: ComicSource.jmcomic,
        title: '[作者甲] 星空恋曲 [汉化]',
        coverUrl: '',
        author: '作者甲',
        pageCount: 28,
      );
      const exactCandidate = ComicSummary(
        id: '3001001',
        source: ComicSource.ehentai,
        token: 'abcdef1234',
        title: '[C104] (作者甲) 星空恋曲 [DL版]',
        coverUrl: '',
        author: '作者甲',
        pageCount: 28,
      );
      const noisyCandidate = ComicSummary(
        id: '3001002',
        source: ComicSource.ehentai,
        token: 'abcdef5678',
        title: '完全无关的另一部作品',
        coverUrl: '',
        author: '路人乙',
        pageCount: 120,
      );

      final exactScore = CrossSourceMatcher.scoreCandidate(
        source: source,
        candidate: exactCandidate,
      );
      final noisyScore = CrossSourceMatcher.scoreCandidate(
        source: source,
        candidate: noisyCandidate,
      );

      expect(exactScore.score, greaterThan(noisyScore.score));
      expect(exactScore.confidence, CrossSourceConfidence.high);
      expect(exactScore.matchedReasons, contains('作者/社团一致'));
      expect(exactScore.matchedReasons, contains('页数高度接近'));
      expect(noisyScore.confidence, CrossSourceConfidence.low);
    });
  });

  group('ImageSearchService parsers & helpers', () {
    test('extractEhGalleryLink handles e-hentai and exhentai URLs', () {
      final eh = ImageSearchService.extractEhGalleryLink([
        'https://www.pixiv.net/artworks/123',
        'https://e-hentai.org/g/2987654/a1b2c3d4e5/',
      ]);
      expect(eh, isNotNull);
      expect(eh!.gid, '2987654');
      expect(eh.token, 'a1b2c3d4e5');
      expect(eh.isExHentai, isFalse);

      final exh = ImageSearchService.extractEhGalleryLink([
        'https://exhentai.org/g/1234567/0123456789',
      ]);
      expect(exh, isNotNull);
      expect(exh!.isExHentai, isTrue);
    });

    test('buildExternalSearchUrl covers all 8 engines with and without public URL', () {
      const publicUrl = 'https://cdn.example.com/cover.jpg';
      for (final engine in ImageSearchEngine.values) {
        final home = ImageSearchService.buildExternalSearchUrl(engine);
        expect(home, engine.homeUrl);

        final withUrl = ImageSearchService.buildExternalSearchUrl(
          engine,
          publicImageUrl: publicUrl,
        );
        expect(withUrl.startsWith('https://'), isTrue);
      }

      expect(
        ImageSearchService.buildExternalSearchUrl(
          ImageSearchEngine.googleLens,
          publicImageUrl: publicUrl,
        ),
        contains('lens.google.com/uploadbyurl'),
      );
      expect(
        ImageSearchService.buildExternalSearchUrl(
          ImageSearchEngine.yandex,
          publicImageUrl: publicUrl,
        ),
        contains('rpt=imageview'),
      );
      expect(
        ImageSearchService.buildExternalSearchUrl(
          ImageSearchEngine.tineye,
          publicImageUrl: publicUrl,
        ),
        contains('tineye.com/search?url='),
      );
    });

    test('parseSauceNaoResponse extracts E-Hentai link, similarity, and rate limit hint', () {
      final ok = ImageSearchService.parseSauceNaoResponse(
        {
          'header': {'status': 0},
          'results': [
            {
              'header': {
                'similarity': '94.32',
                'thumbnail': 'https://img.saucenao.test/thumb.jpg',
                'index_name': 'Index #18: H-Misc (E-Hentai) - test',
              },
              'data': {
                'source': 'Sample Doujin',
                'jp_name': '[Circle] サンプル同人誌 [中国翻訳]',
                'creator': ['AuthorOne'],
                'ext_urls': ['https://e-hentai.org/g/2987654/abcdef1234/'],
              },
            },
          ],
        },
        fallbackUrl: 'https://saucenao.com/',
        hasApiKey: false,
      );

      expect(ok.status, ImageSearchStatus.success);
      expect(ok.matches.length, 1);
      expect(ok.matches.first.similarity, closeTo(94.32, 0.01));
      expect(ok.matches.first.author, 'AuthorOne');
      expect(ok.matches.first.ehLink?.gid, '2987654');
      expect(ok.matches.first.suggestedSearchQuery, 'サンプル同人誌');

      final limited = ImageSearchService.parseSauceNaoResponse(
        {
          'header': {'status': -1, 'message': 'Daily Search Limit Exceeded'},
        },
        fallbackUrl: 'https://saucenao.com/',
        hasApiKey: false,
      );
      expect(limited.status, ImageSearchStatus.rateLimited);
      expect(limited.message, contains('API Key'));
    });

    test('parseTraceMoeResponse extracts title, episode, formatted timestamp, and quota error', () {
      final ok = ImageSearchService.parseTraceMoeResponse(
        {
          'error': '',
          'result': [
            {
              'anilist': {
                'id': 113415,
                'title': {
                  'native': '呪術廻戦',
                  'romaji': 'Jujutsu Kaisen',
                },
              },
              'episode': 7,
              'from': 125.0,
              'similarity': 0.9612,
              'image': 'https://media.trace.moe/image/sample.jpg',
            },
          ],
        },
        fallbackUrl: 'https://trace.moe/',
      );

      expect(ok.status, ImageSearchStatus.success);
      expect(ok.matches.single.title, '呪術廻戦');
      expect(ok.matches.single.similarity, closeTo(96.12, 0.05));
      expect(ok.matches.single.extraInfo, contains('第 7 话'));
      expect(ok.matches.single.extraInfo, contains('02:05'));

      final err = ImageSearchService.parseTraceMoeResponse(
        {'error': 'Search quota depleted'},
        fallbackUrl: 'https://trace.moe/',
      );
      expect(err.status, ImageSearchStatus.rateLimited);
    });

    test('parseAscii2dHtml handles matches, bovw link extraction, and Cloudflare block degradation', () {
      const sampleHtml = '''
        <html><body>
          <a href="/search/bovw/deadbeef00112233">特徴検索</a>
          <div class="item-box">
            <div class="image-box"><img src="/thumbnail/test.jpg" /></div>
            <div class="detail-box">
              <h6>
                <small>pixiv</small>
                <a href="https://www.pixiv.net/artworks/99887766">Test Artwork</a>
                <a href="https://www.pixiv.net/users/12345">PainterA</a>
              </h6>
            </div>
          </div>
        </body></html>
      ''';

      expect(
        ImageSearchService.extractAscii2dBovwUrl(sampleHtml),
        'https://ascii2d.net/search/bovw/deadbeef00112233',
      );
      final ok = ImageSearchService.parseAscii2dHtml(
        sampleHtml,
        modeLabel: '色合检索',
        fallbackUrl: 'https://ascii2d.net/',
      );
      expect(ok.status, ImageSearchStatus.success);
      expect(ok.matches.single.title, 'Test Artwork');
      expect(ok.matches.single.author, 'PainterA');
      expect(
        ok.matches.single.thumbnailUrl,
        'https://ascii2d.net/thumbnail/test.jpg',
      );

      final blocked = ImageSearchService.parseAscii2dHtml(
        '<html><title>Just a moment...</title><body>challenges.cloudflare.com</body></html>',
        modeLabel: '色合检索',
        fallbackUrl: 'https://ascii2d.net/',
        statusCode: 403,
        headers: const {
          'cf-mitigated': ['challenge'],
        },
      );
      expect(blocked.status, ImageSearchStatus.blockedChallenge);
    });

    test('parseIqdbHtml parses match rows and skips query header', () {
      const iqdbHtml = '''
        <html><body>
          <div id="pages">
            <div><table><tr><th>Your image</th></tr></table></div>
            <div>
              <table>
                <tr><th>Best match</th></tr>
                <tr><td class="image"><a href="//danbooru.donmai.us/posts/777"><img src="/thu/thu_777.jpg" /></a></td></tr>
                <tr><td>1200x1600 [Safe]</td></tr>
                <tr><td>91% similarity</td></tr>
              </table>
            </div>
          </div>
        </body></html>
      ''';

      final res = ImageSearchService.parseIqdbHtml(
        iqdbHtml,
        fallbackUrl: 'https://iqdb.org/',
      );
      expect(res.status, ImageSearchStatus.success);
      expect(res.matches.length, 1);
      expect(
        res.matches.first.externalUrls.first,
        'https://danbooru.donmai.us/posts/777',
      );
      expect(res.matches.first.similarity, 91.0);
      expect(
        res.matches.first.thumbnailUrl,
        'https://iqdb.org/thu/thu_777.jpg',
      );
    });
  });
}
