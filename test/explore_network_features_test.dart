import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/app.dart';
import 'package:hedone/core/app_dependencies.dart';
import 'package:hedone/ui/features/explore/jm_promote_list_screen.dart';
import 'package:hedone/ui/widgets/comic_card.dart';

void main() {
  testWidgets(
    'Progressive dual-source aggregation renders fast JM immediately, recovers on retry, links card size, and opens promote sub-lists',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);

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

      deps.httpClient.dio.httpClientAdapter = _FakeHttpAdapter((options, _) async {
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
        if (uri.path.endsWith('/promote')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': [
                {
                  'id': 26,
                  'title': '连载更新',
                  'type': 'promote',
                  'slug': '',
                  'content': [
                    {'id': '70001', 'name': 'JM 首发测试本', 'author': 'Tester'},
                  ],
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (uri.path.endsWith('/latest')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': [
                {'id': '70002', 'name': 'JM 最新列表漫', 'author': 'AuthorB'},
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (uri.path.endsWith('/serialization')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'list': [
                  {'id': '70003', 'name': 'JM 连载星期一', 'author': 'MonAuthor'},
                ],
                'total': 1,
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (uri.path.endsWith('/setting')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {'img_host': 'https://cdn-msp.jmapiproxy1.cc'},
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (options.method == 'HEAD') {
          return ResponseBody.fromString('', 200);
        }
        return ResponseBody.fromString('{"code":200,"data":{}}', 200);
      });

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      // 1. Slow E-Hentai does not block fast JMComic rendering.
      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();

      expect(find.text('JM 最新列表漫'), findsOneWidget);
      expect(find.text('JMComic 已就绪，正在等待 E-Hentai...'), findsOneWidget);
      expect(find.text('并发加载中'), findsOneWidget);

      final cardFinderAgg = find.ancestor(
        of: find.text('JM 首发测试本'),
        matching: find.byType(ComicCard),
      );
      expect(cardFinderAgg, findsOneWidget);

      // 2. Completing E-Hentai merges items smoothly without blocking.
      ehCompleter.complete(
        ResponseBody.fromString(
          ehHtml('3910001', 'EH 慢源到达本'),
          200,
          headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('EH 慢源到达本'), findsOneWidget);
      expect(find.text('并发加载中'), findsNothing);

      // 3. Single-source failure preserves healthy source and allows partial retry.
      ehFail = true;
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      expect(find.text('JM 最新列表漫'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      ehFail = false;
      ehCompleter = Completer<ResponseBody>()
        ..complete(
          ResponseBody.fromString(
            ehHtml('3910002', 'EH 重试恢复本'),
            200,
            headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
          ),
        );
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('EH 重试恢复本'), findsOneWidget);
      expect(find.text('重试'), findsNothing);

      // 4. Switch to JMComic -> promote tab, verify card size responds to 2 vs 5 cols,
      //    open '连载更新' sub-page, and smoke-test QuickSettings EH toggle + CDN probe dialog.
      await tester.tap(find.text('JMComic'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('排版与线路设置').first);
      await tester.pumpAndSettle();
      expect(find.text('E-Hentai 网络加速'), findsOneWidget);
      expect(find.text('图片 CDN 测速与择优'), findsOneWidget);

      await tester.ensureVisible(find.text('E-Hentai 网络加速'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('E-Hentai 网络加速'));
      await tester.pumpAndSettle();
      expect(deps.store.ehEnableAcceleration, isTrue);

      await tester.ensureVisible(find.text('2 列'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2 列'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      final width2Cols = tester
          .getSize(
            find.ancestor(
              of: find.text('JM 首发测试本'),
              matching: find.byType(ComicCard),
            ).first,
          )
          .width;

      await tester.tap(find.byTooltip('排版与线路设置').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('5 列'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      final width5Cols = tester
          .getSize(
            find.ancestor(
              of: find.text('JM 首发测试本'),
              matching: find.byType(ComicCard),
            ).first,
          )
          .width;
      expect(width2Cols, greaterThan(width5Cols));

      expect(find.text('连载更新'), findsOneWidget);
      expect(find.text('查看更多'), findsWidgets);
      await tester.tap(find.text('连载更新'));
      await tester.pumpAndSettle();

      expect(find.byType(JmPromoteListScreen), findsOneWidget);
      expect(find.text('周一'), findsOneWidget);
      expect(find.text('JM 连载星期一'), findsOneWidget);

      await tester.tap(find.byType(BackButton).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('排版与线路设置').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('图片 CDN 测速与择优'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('图片 CDN 测速与择优'));
      await tester.pumpAndSettle();
      expect(find.text('JMComic 图片 CDN 测速'), findsOneWidget);
      expect(find.textContaining('一键切换最优图源'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );
}

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options, Stream<Uint8List>? stream) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options, requestStream);
  }

  @override
  void close({bool force = false}) {}
}
