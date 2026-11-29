import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/app.dart';
import 'package:hedone/core/app_dependencies.dart';
import 'package:hedone/core/theme/hedone_theme.dart';
import 'package:hedone/core/utils/local_image_picker.dart';
import 'package:hedone/domain/models/comic_item.dart';
import 'package:hedone/domain/models/comic_source.dart';
import 'package:hedone/ui/features/detail/comic_detail_screen.dart';

final Uint8List _kValid1x1Png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

void main() {
  testWidgets(
    'Cross-source finder loads progressively without blocking, skips unlogged Bika, and navigates to matched detail',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);

      final ehCompleter = Completer<ResponseBody>();
      var bikaCalled = false;

      deps.httpClient.dio.httpClientAdapter = _MultiEngineFakeAdapter((options) async {
        if (options.responseType == ResponseType.bytes) {
          return ResponseBody.fromBytes(_kValid1x1Png, 200);
        }
        final uri = options.uri;
        if (uri.path.contains('/album')) {
          return _jsonBody({
            'code': 200,
            'data': {
              'id': '654321',
              'name': '[AuthorA] 星空协奏曲 [汉化]',
              'author': ['AuthorA'],
              'tags': ['纯爱'],
              'series': [],
              'related_list': [],
            },
          });
        }
        if (uri.host.contains('picacomic.com')) {
          bikaCalled = true;
          return _jsonBody({'code': 401, 'message': 'unauthorized'}, status: 401);
        }
        if (uri.host.contains('e-hentai.org')) {
          if (uri.path.contains('/g/')) {
            return ResponseBody.fromString(
              '''
              <html><body>
                <h1 id="gn">[AuthorA] 星空协奏曲 [中国翻訳]</h1>
                <h1 id="gj">星空コンチェルト</h1>
                <div id="gdn"><a>AuthorA</a></div>
                <div id="gdd"><table><tr><td class="gdt1">Length:</td><td class="gdt2">24 pages</td></tr></table></div>
              </body></html>
              ''',
              200,
              headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
            );
          }
          return ehCompleter.future;
        }
        return _jsonBody({'code': 200, 'data': {}});
      });

      const sourceSummary = ComicSummary(
        id: '654321',
        source: ComicSource.jmcomic,
        title: '[AuthorA] 星空协奏曲 [汉化]',
        coverUrl: '',
        author: 'AuthorA',
        pageCount: 24,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: HedoneTheme.buildTheme(
            brightness: Brightness.dark,
            seedColor: HedoneTheme.presets.first.color,
          ),
          home: ComicDetailScreen(deps: deps, summary: sourceSummary),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('detail_cross_source_button')), findsOneWidget);
      expect(find.text('在 哔咔、E-Hentai 中搜寻同本作品'), findsOneWidget);
      expect(
        find.byKey(const Key('detail_cover_image_search_button')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('detail_cross_source_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('跨源找同本'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cross_source_query_input')), findsOneWidget);
      // Unlogged Bika is skipped cleanly without emitting a 401 HTTP call.
      expect(bikaCalled, isFalse);
      expect(find.text('正在检索 E-Hentai...'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('哔咔 (Bika) 尚未登录'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('哔咔 (Bika) 尚未登录'), findsOneWidget);

      ehCompleter.complete(
        ResponseBody.fromString(
          '''
          <html><body>
            <table class="itg gltc"><tbody>
              <tr>
                <td class="gl1c glcat"><div class="cn">Doujinshi</div></td>
                <td class="gl2c"><div class="glthumb"><div><img src="" /></div></div></td>
                <td class="gl3c glname">
                  <a href="https://e-hentai.org/g/2990001/abcdef1234/">
                    <div class="glink">[C104] [AuthorA] 星空协奏曲 [中国翻訳]</div>
                  </a>
                </td>
              </tr>
            </tbody></table>
          </body></html>
          ''',
          200,
          headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('高度疑似同本'), findsOneWidget);
      expect(find.text('[C104] [AuthorA] 星空协奏曲 [中国翻訳]'), findsOneWidget);

      await tester.tap(find.text('[C104] [AuthorA] 星空协奏曲 [中国翻訳]'));
      await tester.pumpAndSettle();

      expect(find.text('GID 2990001 · AuthorA'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Image search workbench handles URL, local picker, Cloudflare degradation, Hedone EH jump, and 2.0x scale at 390x844',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);
      addTearDown(() => LocalImagePicker.pickImageOverride = null);

      deps.httpClient.dio.httpClientAdapter = _MultiEngineFakeAdapter((options) async {
        if (options.responseType == ResponseType.bytes) {
          return ResponseBody.fromBytes(_kValid1x1Png, 200);
        }
        final uri = options.uri;
        if (uri.host.contains('saucenao.com')) {
          return _jsonBody({
            'header': {'status': 0},
            'results': [
              {
                'header': {
                  'similarity': '92.5',
                  'thumbnail': '',
                  'index_name': 'Index #18: H-Misc (E-Hentai)',
                },
                'data': {
                  'jp_name': '[AuthorB] 星海幻想 [中国翻訳]',
                  'creator': 'AuthorB',
                  'ext_urls': ['https://e-hentai.org/g/2881234/0123456789/'],
                },
              },
            ],
          });
        }
        if (uri.host.contains('trace.moe')) {
          return _jsonBody({'error': '', 'result': []});
        }
        if (uri.host.contains('ascii2d.net')) {
          return ResponseBody.fromString(
            '<html><title>Just a moment...</title><body>challenges.cloudflare.com</body></html>',
            403,
            headers: {
              Headers.contentTypeHeader: ['text/html'],
              'cf-mitigated': ['challenge'],
            },
          );
        }
        if (uri.host.contains('iqdb.org')) {
          return ResponseBody.fromString(
            '''
            <html><body>
              <div id="pages">
                <div><table><tr><th>Best match</th></tr>
                  <tr><td><a href="//danbooru.donmai.us/posts/991">danbooru</a></td></tr>
                  <tr><td>88% similarity</td></tr>
                </table></div>
              </div>
            </body></html>
            ''',
            200,
            headers: {Headers.contentTypeHeader: ['text/html']},
          );
        }
        if (uri.host.contains('e-hentai.org') && uri.path.contains('/g/')) {
          return ResponseBody.fromString(
            '<html><body><h1 id="gn">[AuthorB] 星海幻想</h1></body></html>',
            200,
            headers: {Headers.contentTypeHeader: ['text/html']},
          );
        }
        return _jsonBody({'code': 200, 'data': {}});
      });

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.search_outlined));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('search_image_search_button')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('以图搜本'), findsOneWidget);

      // Test mocked native local image picker.
      LocalImagePicker.pickImageOverride = () async => PickedLocalImage(
        bytes: _kValid1x1Png,
        fileName: 'test_page.png',
      );
      await tester.tap(find.byKey(const Key('image_search_pick_local')));
      await tester.pumpAndSettle();
      expect(find.text('本地图片 · test_page.png'), findsOneWidget);

      // Also test URL loading & running all 4 in-app engines.
      await tester.enterText(
        find.byKey(const Key('image_search_url_input')),
        'https://cdn.example.com/sample.jpg',
      );
      await tester.tap(find.byKey(const Key('image_search_apply_url')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('image_search_start_button')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(
        find.byKey(const Key('image_search_start_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('image_search_start_button')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('需要人机验证'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('在 Hedone 中直接打开'),
        220,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('在 Hedone 中直接打开'), findsOneWidget);
      expect(find.text('跨源搜索此作品'), findsOneWidget);

      await tester.tap(find.text('在 Hedone 中直接打开'));
      await tester.pumpAndSettle();

      expect(find.textContaining('GID 2881234'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

ResponseBody _jsonBody(Map<String, dynamic> data, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: {Headers.contentTypeHeader: ['application/json']},
  );
}

class _MultiEngineFakeAdapter implements HttpClientAdapter {
  _MultiEngineFakeAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}
