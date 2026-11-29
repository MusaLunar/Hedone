import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/app.dart';
import 'package:hedone/core/app_dependencies.dart';
import 'package:hedone/core/update/github_release_checker.dart';
import 'package:hedone/domain/models/comic_source.dart';
import 'package:hedone/ui/prism/aura_components.dart';

void main() {
  testWidgets(
    'Mobile 390x844 (5-column grid & 2x text scale) renders all destinations without overflow',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);
      await deps.store.setExploreScope(SourceScope.ehentai);
      await deps.store.setGridColumns(5);

      deps.httpClient.dio.httpClientAdapter = _FakeHttpAdapter((options, _) async {
        return ResponseBody.fromString(
          '''
          <html><body>
            <table class="itg gltc"><tbody>
              <tr>
                <td class="gl1c glcat"><div class="cn">Doujinshi</div></td>
                <td class="gl2c"><div class="glthumb"><div><img src="" /></div></div></td>
                <td class="gl3c glname">
                  <a href="https://e-hentai.org/g/3900001/abcdef1234/">
                    <div class="glink">Very Long Comic Title That Must Truncate Gracefully Inside Narrow Five Column Grid Card</div>
                  </a>
                </td>
              </tr>
              <tr>
                <td class="gl1c glcat"><div class="cn">Non-H</div></td>
                <td class="gl2c"><div class="glthumb"><div><img src="" /></div></div></td>
                <td class="gl3c glname">
                  <a href="https://e-hentai.org/g/3900002/abcdef1234/">
                    <div class="glink">Second Narrow Mobile Card</div>
                  </a>
                </td>
              </tr>
            </tbody></table>
          </body></html>
          ''',
          200,
          headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
        );
      });

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();

      void expectNoLayoutErrors(String stage) {
        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: err is FlutterError ? '$stage: ${err.toStringDeep()}' : '$stage: $err',
        );
      }

      expect(
        find.text('Very Long Comic Title That Must Truncate Gracefully Inside Narrow Five Column Grid Card'),
        findsOneWidget,
      );
      expectNoLayoutErrors('Explore');

      // Traverse all primary destinations in mobile 390x844 under 2.0x text scale.
      await tester.tap(find.byIcon(Icons.search_outlined));
      await tester.pumpAndSettle();
      expectNoLayoutErrors('Search');

      await tester.tap(find.byIcon(Icons.bookmarks_outlined));
      await tester.pumpAndSettle();
      expectNoLayoutErrors('Library');

      await tester.tap(find.byIcon(Icons.download_outlined));
      await tester.pumpAndSettle();
      expectNoLayoutErrors('Downloads');

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expectNoLayoutErrors('Settings');
    },
  );

  testWidgets(
    'Desktop 1280x800 enforces GlassBudgetScope, TickerMode throttling, and disableAnimations',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();

      expect(
        MediaQuery.disableAnimationsOf(tester.element(find.byType(IndexedStack))),
        isTrue,
      );
      expect(find.byType(GlassBudgetScope), findsWidgets);

      final stackTickers = tester.widgetList<TickerMode>(
        find.descendant(
          of: find.byType(IndexedStack),
          matching: find.byType(TickerMode, skipOffstage: false),
          skipOffstage: false,
        ),
      );
      expect(stackTickers.any((t) => t.enabled), isTrue);
      expect(stackTickers.any((t) => !t.enabled), isTrue);

      final stackExcludeFocus = tester.widgetList<ExcludeFocus>(
        find.descendant(
          of: find.byType(IndexedStack),
          matching: find.byType(ExcludeFocus, skipOffstage: false),
          skipOffstage: false,
        ),
      );
      expect(stackExcludeFocus.any((e) => !e.excluding), isTrue);
      expect(stackExcludeFocus.any((e) => e.excluding), isTrue);

      // Switch destination with disableAnimations: true and verify immediate settle.
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('设置与账号'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Unified top-right quick settings sheet works across Explore, Search, and Library',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);

      deps.httpClient.dio.httpClientAdapter = _FakeHttpAdapter((options, _) async {
        return ResponseBody.fromString('{"code":200,"data":{}}', 200);
      });

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();

      // Separate layout / DNS buttons are consolidated into a single tune button,
      // while the single dark/light toggle remains independent.
      expect(find.byIcon(Icons.grid_view_rounded), findsNothing);
      expect(find.byIcon(Icons.dns_outlined), findsNothing);
      expect(find.byKey(const Key('theme_mode_toggle_button')), findsOneWidget);

      await tester.tap(find.byTooltip('排版与线路设置').first);
      await tester.pumpAndSettle();

      expect(find.text('快捷排版与线路设置'), findsOneWidget);
      expect(find.text('网格排版列数'), findsOneWidget);
      expect(find.text('JMComic API 线路测速'), findsOneWidget);
      expect(find.text('JMComic 图片 CDN 分流'), findsOneWidget);
      expect(find.text('使用 ExHentai 里站'), findsOneWidget);

      await tester.tap(find.text('4 列'));
      await tester.pumpAndSettle();
      expect(deps.store.gridColumns, 4);

      await tester.tap(find.text('图源3'));
      await tester.pumpAndSettle();
      expect(deps.store.jmImgShunt, 3);

      // Dismiss sheet cleanly and verify Search & Library expose the unified button.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.search_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('排版与线路设置').first);
      await tester.pumpAndSettle();
      expect(find.text('快捷排版与线路设置'), findsOneWidget);
      await tester.tap(find.text('5 列'));
      await tester.pumpAndSettle();
      expect(deps.store.gridColumns, 5);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.bookmarks_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('排版与线路设置').first);
      await tester.pumpAndSettle();
      expect(find.text('快捷排版与线路设置'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'About settings page displays project metadata and handles all GitHub update states',
    (tester) async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);

      var mode = '404';
      deps.httpClient.dio.httpClientAdapter = _FakeHttpAdapter((options, _) async {
        if (options.uri.toString() == kGithubLatestReleaseApiUrl) {
          if (mode == '404') {
            return ResponseBody.fromString('{"message":"Not Found"}', 404);
          }
          if (mode == '500') {
            return ResponseBody.fromString('{"message":"Server Error"}', 500);
          }
          if (mode == 'same') {
            return ResponseBody.fromString(
              jsonEncode({
                'tag_name': 'v$kAppVersionName',
                'name': 'Hedone v$kAppVersionName',
                'body': 'Current',
                'html_url': kGithubReleasesPageUrl,
                'assets': [],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json; charset=utf-8'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'tag_name': 'v2.0.0',
              'name': 'Hedone v2.0.0',
              'body': '新增内容与视觉打磨',
              'html_url': '$kGithubReleasesPageUrl/tag/v2.0.0',
              'assets': [
                {
                  'name': 'hedone-v2.0.0-release.apk',
                  'browser_download_url': 'https://example.com/hedone-v2.0.0.apk',
                  'size': 26214400,
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        return ResponseBody.fromString('', 200);
      });

      await tester.pumpWidget(HedoneApp(deps: deps));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('关于'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('关于'));
      await tester.pumpAndSettle();

      expect(find.text('v$kAppVersion'), findsWidgets);
      expect(find.text(kAppLicense), findsWidgets);
      expect(find.text(kGithubRepoUrl), findsOneWidget);

      // 1. 404 No release yet
      await tester.tap(find.byKey(const Key('about_check_update_button')));
      await tester.pumpAndSettle();
      expect(find.text('暂无正式 Release'), findsOneWidget);

      // 2. Network / server error -> Retry state
      mode = '500';
      await tester.tap(find.byKey(const Key('about_check_update_button')));
      await tester.pumpAndSettle();
      expect(find.text('检查失败'), findsOneWidget);
      expect(find.text('重新检查'), findsOneWidget);

      // 3. New release available -> changelog & APK download CTA
      mode = 'update';
      await tester.tap(find.byKey(const Key('about_check_update_button')));
      await tester.pumpAndSettle();
      expect(find.text('发现新版本 v2.0.0'), findsOneWidget);
      expect(find.text('新增内容与视觉打磨'), findsOneWidget);
      expect(
        find.byKey(const Key('about_download_update_button')),
        findsOneWidget,
      );

      // 4. Up to date
      mode = 'same';
      await tester.tap(find.byKey(const Key('about_check_update_button')));
      await tester.pumpAndSettle();
      expect(find.text('已是最新版本'), findsOneWidget);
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
