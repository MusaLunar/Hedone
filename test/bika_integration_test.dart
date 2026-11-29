import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/app.dart';
import 'package:hedone/core/app_dependencies.dart';
import 'package:hedone/domain/models/comic_source.dart';
import 'package:hedone/ui/prism/prism_navigation_dock.dart';
import 'package:hedone/ui/prism/prism_segmented_control.dart';

void main() {
  testWidgets(
    '3-source progressive aggregation, Bika explore/detail/tag-search, and quick settings controls work cleanly',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);
      await deps.store.setBikaAuth(
        token: 'bika-test-jwt',
        email: 'reader@picacg.test',
        nickname: '骑士测试号',
      );

      var ehCompleter = Completer<ResponseBody>();
      var ehFail = false;

      String ehHtml(String id, String title) => '''
        <html><body>
          <table class="itg gltc"><tbody>
            <tr>
              <td class="gl1c glcat"><div class="cn">Doujinshi</div></td>
              <td class="gl2c"><div class="glthumb"><div><img src="" /></div></div></td>
              <td class="gl3c glname">
                <a href="https://e-hentai.org/g/$id/abcdef1234/">
                  <div class="glink">$title</div>
                </a>
              </td>
            </tr>
          </tbody></table>
        </body></html>
      ''';

      Map<String, dynamic> bikaComicJson({
        required String id,
        required String title,
        String author = 'BikaArtist',
      }) => {
        '_id': id,
        'title': title,
        'author': author,
        'pagesCount': 24,
        'epsCount': 2,
        'categories': ['全彩', '纯爱'],
        'tags': ['纯爱', '全彩'],
        'thumb': {
          'fileServer': 'https://storage1.picacomic.com',
          'path': 'sample/$id.jpg',
        },
        'isFavourite': false,
        'isLiked': false,
      };

      deps.httpClient.dio.httpClientAdapter = _BikaFakeAdapter((options) async {
        if (options.responseType == ResponseType.bytes &&
            options.method == 'GET') {
          return ResponseBody.fromBytes(Uint8List(0), 404);
        }
        final uri = options.uri;
        if (uri.host.contains('e-hentai.org')) {
          if (ehFail) {
            return ResponseBody.fromString('error', 500);
          }
          return ehCompleter.future;
        }
        if (uri.host.contains('picacomic.com')) {
          final p = uri.path;
          if (p.endsWith('/categories')) {
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {
                'categories': [
                  {'title': '全彩', 'isWeb': false},
                  {'title': '纯爱', 'isWeb': false},
                ],
              },
            });
          }
          if (p.endsWith('/comics/leaderboard')) {
            final tt = uri.queryParameters['tt'] ?? 'H24';
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {
                'comics': [
                  bikaComicJson(
                    id: 'bika_rank_$tt',
                    title: 'Bika 榜单 $tt 作品',
                  ),
                ],
              },
            });
          }
          if (p.endsWith('/comics/advanced-search')) {
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {
                'comics': {
                  'docs': [
                    bikaComicJson(
                      id: 'bika_search_1',
                      title: 'Bika 标签检索结果',
                    ),
                  ],
                  'total': 1,
                  'page': 1,
                  'pages': 1,
                },
              },
            });
          }
          if (p.endsWith('/eps')) {
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {
                'eps': {
                  'docs': [
                    {'_id': 'ep1', 'title': '第1话 初遇', 'order': 1},
                    {'_id': 'ep2', 'title': '第2话 续章', 'order': 2},
                  ],
                  'total': 2,
                  'page': 1,
                  'pages': 1,
                },
              },
            });
          }
          if (p.endsWith('/comments')) {
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {
                'comments': {
                  'docs': [
                    {
                      '_id': 'c1',
                      'content': '哔咔神作打卡',
                      'created_at': '2026-11-28',
                      '_user': {'name': '骑士甲', 'level': 12},
                    },
                  ],
                },
              },
            });
          }
          if (p.endsWith('/recommendation')) {
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {'comics': []},
            });
          }
          if (RegExp(r'/comics/[^/]+$').hasMatch(p)) {
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {
                'comic': {
                  ...bikaComicJson(
                    id: 'bika_rank_D7',
                    title: 'Bika 榜单 D7 作品',
                  ),
                  'description': '哔咔详细简介',
                  'viewsCount': 1234,
                  'likesCount': 321,
                },
              },
            });
          }
          if (p.endsWith('/comics')) {
            return _jsonBody({
              'code': 200,
              'message': 'success',
              'data': {
                'comics': {
                  'docs': [
                    bikaComicJson(id: 'bika_latest_1', title: 'Bika 聚合最新本'),
                  ],
                  'total': 1,
                  'page': 1,
                  'pages': 1,
                },
              },
            });
          }
        }
        if (uri.path.endsWith('/promote')) {
          return _jsonBody({
            'code': 200,
            'data': [
              {
                'id': 26,
                'title': '连载更新',
                'type': 'promote',
                'slug': '',
                'content': [
                  {'id': '80001', 'name': 'JM 精选作品', 'author': 'JMA'},
                ],
              },
            ],
          });
        }
        if (uri.path.endsWith('/latest')) {
          return _jsonBody({
            'code': 200,
            'data': [
              {'id': '80002', 'name': 'JM 最新聚合作品', 'author': 'JMB'},
            ],
          });
        }
        return _jsonBody({'code': 200, 'data': {}});
      });

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      // 1. Both JM and Bika land before slow E-Hentai completes.
      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();

      expect(find.text('JM 最新聚合作品'), findsOneWidget);
      expect(find.text('Bika 聚合最新本'), findsOneWidget);
      expect(
        find.text('JMComic、Bika 已就绪，正在等待 E-Hentai...'),
        findsOneWidget,
      );

      // Complete E-Hentai cleanly.
      ehCompleter.complete(
        ResponseBody.fromString(
          ehHtml('3920001', 'EH 慢源到达作品'),
          200,
          headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('EH 慢源到达作品'), findsOneWidget);

      // Single-source failure in 3-source aggregation preserves JM & Bika and retries EH cleanly.
      ehFail = true;
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      expect(find.text('JM 最新聚合作品'), findsOneWidget);
      expect(find.text('Bika 聚合最新本'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      ehFail = false;
      ehCompleter = Completer<ResponseBody>()
        ..complete(
          ResponseBody.fromString(
            ehHtml('3920002', 'EH 单源重试到达'),
            200,
            headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
          ),
        );
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('EH 单源重试到达'), findsOneWidget);
      expect(find.text('重试'), findsNothing);

      // 2. Switch to Bika dedicated scope & D7 leaderboard.
      await tester.tap(
        find.descendant(
          of: find.byType(PrismSegmentedControl<SourceScope>),
          matching: find.text('Bika'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bika 榜单 H24 作品'), findsOneWidget);

      await tester.tap(find.text('7日榜'));
      await tester.pumpAndSettle();
      expect(find.text('Bika 榜单 D7 作品'), findsOneWidget);

      // 3. Open Bika detail -> verify chapters, comments, and tag-to-search.
      await tester.tap(find.text('Bika 榜单 D7 作品'));
      await tester.pumpAndSettle();

      expect(find.text('哔咔详细简介'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('第1话 初遇'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('第1话 初遇'), findsOneWidget);
      expect(find.text('第2话 续章'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('哔咔神作打卡'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('哔咔神作打卡'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.widgetWithText(ActionChip, '纯爱').first,
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, '纯爱').first);
      await tester.pumpAndSettle();

      // Auto-routed back to Search in SourceScope.bika.
      expect(find.text('Bika 标签检索结果'), findsOneWidget);

      // 4. Open QuickSettingsSheet and switch Bika channel & quality.
      await tester.tap(find.byTooltip('排版与线路设置').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('分流 3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('分流 3'));
      await tester.pumpAndSettle();
      expect(deps.store.bikaChannel, '3');

      await tester.ensureVisible(find.text('中'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('中'));
      await tester.pumpAndSettle();
      expect(deps.store.bikaImageQuality, 'medium');

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Mobile 390x844 with 2.0x text scale handles 4-source segmented bars without overflow',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);

      deps.httpClient.dio.httpClientAdapter = _BikaFakeAdapter((_) async {
        return _jsonBody({'code': 200, 'data': []});
      });

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();
      expect(find.text('Bika'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.search_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Bika'), findsWidgets);

      await tester.tap(find.byIcon(Icons.bookmarks_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('云端收藏'));
      await tester.pumpAndSettle();
      expect(find.text('Bika'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(PrismNavigationDock),
          matching: find.byIcon(Icons.settings_outlined),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('哔咔漫画 (Bika) 与账号'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('哔咔漫画 (Bika) 与账号'));
      await tester.pumpAndSettle();
      expect(find.text('API 分流线路'), findsOneWidget);
      expect(find.text('图片画质档位'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );
}

ResponseBody _jsonBody(Map<String, dynamic> map) {
  return ResponseBody.fromString(
    jsonEncode(map),
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

class _BikaFakeAdapter implements HttpClientAdapter {
  _BikaFakeAdapter(this._handler);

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
