import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/core/app_dependencies.dart';
import 'package:hedone/core/network/app_http_client.dart';
import 'package:hedone/core/network/eh_network_accelerator.dart';
import 'package:hedone/core/network/source_route_models.dart';
import 'package:hedone/core/storage/local_store.dart';
import 'package:hedone/core/update/github_release_checker.dart';
import 'package:hedone/core/utils/eh_tag_translator.dart';
import 'package:hedone/core/utils/jm_image_descrambler.dart';
import 'package:hedone/data/bika/bika_api_service.dart';
import 'package:hedone/data/bika/bika_repository.dart';
import 'package:hedone/data/ehentai/eh_api_service.dart';
import 'package:hedone/data/ehentai/eh_parser.dart';
import 'package:hedone/data/ehentai/eh_url.dart';
import 'package:hedone/data/jmcomic/jm_api_service.dart';
import 'package:hedone/data/jmcomic/jm_crypto.dart';
import 'package:hedone/data/jmcomic/jm_repository.dart';
import 'package:hedone/domain/models/comic_item.dart';
import 'package:hedone/domain/models/comic_source.dart';
import 'package:hedone/ui/features/reader/reader_view_model.dart';
import 'package:hedone/ui/widgets/comic_grid_layout.dart';
import 'package:image/image.dart' as img;

void main() {
  group('JMComic3 Crypto & Host Discovery', () {
    test('decryptHostTxt decrypts real JMComic3 backupHostCode', () {
      final decoded = JmCrypto.decryptHostTxt(JmApiService.backupHostCode);
      expect(decoded['Server'], isA<List>());
      expect(decoded['Server'], contains('www.cdnaspa.vip'));
      expect(decoded['jm3_Server'], isA<List>());
    });

    test('decryptApiPayload decrypts primary and secondary secrets with timestamp', () {
      const ts = 1795276590;
      const sampleObj = {'id': '1216570', 'scramble_id': 220980};
      final plainJson = jsonEncode(sampleObj);

      for (final secret in [
        JmCrypto.primarySecret,
        JmCrypto.secondarySecret,
      ]) {
        final keyHex = md5.convert(utf8.encode('$ts$secret')).toString();
        final encrypter = enc.Encrypter(
          enc.AES(enc.Key.fromUtf8(keyHex), mode: enc.AESMode.ecb, padding: 'PKCS7'),
        );
        final encrypted = encrypter.encrypt(plainJson).base64;
        final result = JmCrypto.decryptApiPayload(encrypted, ts);
        expect(result, equals(sampleObj));
      }

      final headers = JmCrypto.buildHeaders(ts, jwtToken: 'jwt123', avsCookie: 'avs456');
      expect(headers['Tokenparam'], '$ts,2.1.9');
      expect(headers['Token'], md5.convert(utf8.encode('${ts}185Hcomic3PAPP7R')).toString());
      expect(headers['Authorization'], 'Bearer jwt123');
      expect(headers['Cookie'], 'AVS=avs456');
    });
  });

  group('JMComic3 Image Descrambler', () {
    test('calculateSliceCount matches JMComic3 Function.js across all aid ranges', () {
      // Below scramble_id -> 0
      expect(
        JmImageDescrambler.calculateSliceCount(
          '220979',
          'https://cdn/media/photos/220979/00001.webp',
          scrambleId: 220980,
        ),
        0,
      );

      // GIF -> 0
      expect(
        JmImageDescrambler.calculateSliceCount(
          '500000',
          'https://cdn/media/photos/500000/00001.gif?t=123',
        ),
        0,
      );

      // aid < 268850 -> always 10
      expect(
        JmImageDescrambler.calculateSliceCount(
          '250000',
          'https://cdn/media/photos/250000/00001.webp',
        ),
        10,
      );

      // 268850 <= aid <= 421925 -> (lastCharCode % 10) * 2 + 2
      const aidMid = '300000';
      const pageMid = '00005';
      final md5Mid = md5.convert(utf8.encode('$aidMid$pageMid')).toString();
      final expectedMid = (md5Mid.codeUnitAt(md5Mid.length - 1) % 10) * 2 + 2;
      expect(
        JmImageDescrambler.calculateSliceCount(
          aidMid,
          'https://cdn/media/photos/$aidMid/$pageMid.webp?t=999',
        ),
        expectedMid,
      );

      // aid >= 421926 -> (lastCharCode % 8) * 2 + 2
      const aidNew = '1216570';
      const pageNew = '00001';
      final md5New = md5.convert(utf8.encode('$aidNew$pageNew')).toString();
      final expectedNew = (md5New.codeUnitAt(md5New.length - 1) % 8) * 2 + 2;
      expect(
        JmImageDescrambler.calculateSliceCount(
          aidNew,
          'https://cdn-msp.jmapiproxy3.cc/media/photos/$aidNew/$pageNew.webp?t=1795276590',
        ),
        expectedNew,
      );
    });

    test('descrambleBytesSync restores scrambled slices including uneven remainder', () {
      const w = 12;
      const h = 107; // 107 % 6 == 5 remainder
      const numSlices = 6;

      // Build original unscrambled image where row y has unique RGB signature (y, 255-y, 128)
      final original = img.Image(width: w, height: h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          original.setPixelRgb(x, y, y, 255 - y, 128);
        }
      }

      // Forward-scramble using inverse of Function.js slice mapping
      final scrambled = img.Image(width: w, height: h);
      final remainder = h % numSlices;
      final baseH = h ~/ numSlices;
      for (var i = 0; i < numSlices; i++) {
        var copyH = baseH;
        var py = baseH * i;
        final y = h - baseH * (i + 1) - remainder;
        if (i == 0) {
          copyH += remainder;
        } else {
          py += remainder;
        }
        img.compositeImage(
          scrambled,
          original,
          dstX: 0,
          dstY: y,
          dstW: w,
          dstH: copyH,
          srcX: 0,
          srcY: py,
          srcW: w,
          srcH: copyH,
          blend: img.BlendMode.direct,
        );
      }

      final scrambledPng = Uint8List.fromList(img.encodePng(scrambled));
      final restoredPng =
          JmImageDescrambler.descrambleBytesSync(scrambledPng, numSlices);
      final restored = img.decodeImage(restoredPng)!;

      expect(restored.width, w);
      expect(restored.height, h);
      for (var y = 0; y < h; y++) {
        final px = restored.getPixel(0, y);
        expect(px.r.toInt(), y, reason: 'Row $y red channel mismatch');
        expect(px.g.toInt(), 255 - y, reason: 'Row $y green channel mismatch');
      }
    });
  });

  group('E-Hentai URL & HTML Parsers', () {
    test('f_cats inverted bitmask and ehgt thumb normalization', () {
      // Enabling only Doujinshi (0x2) & Manga (0x4) => mask = 0x6 => excluded = 0x3f9
      expect(EhUrl.encodeExcludedCats(0x6), 0x3f9);
      expect(EhUrl.encodeExcludedCats(EhUrl.allCategoryMask), 0);

      final url = EhUrl.buildGalleryListUrl(
        useExHentai: false,
        enabledCategoryMask: 0x6,
        searchQuery: 'blue archive',
        nextCursor: '3001234',
      );
      expect(url, contains('f_cats=1017'));
      expect(url, contains('f_search=blue+archive'));
      expect(url, contains('next=3001234'));

      expect(
        EhUrl.getFixedThumbUrl('https://exhentai.org/t/ab/cd/123456_250.jpg'),
        'https://ehgt.org/ab/cd/123456_250.jpg',
      );
    });

    test('parseGalleryList parses rows, rating, cursor, and tags', () {
      const sampleHtml = '''
      <html><body>
        <p class="searchtext">Found about 1,234 results.</p>
        <div class="searchnav">
          <a id="uprev" href="https://e-hentai.org/?prev=999">Prev</a>
          <a id="unext" href="https://e-hentai.org/?next=123456">Next</a>
        </div>
        <table class="itg gltc"><tbody>
          <tr>
            <td class="gl1c glcat"><div class="cn">Doujinshi</div></td>
            <td class="gl2c">
              <div class="glthumb">
                <div><img data-src="https://exhentai.org/t/aa/bb/cover_250.jpg" /></div>
              </div>
              <div id="posted_3100001">2026-11-20 12:00</div>
              <div class="ir" style="background-position:-16px -21px"></div>
            </td>
            <td class="gl3c glname">
              <a href="https://e-hentai.org/g/3100001/abcdef1234/">
                <div class="glink">[Sample Artist] Test Gallery [Chinese]</div>
              </a>
              <div class="gt" title="language:chinese">chinese</div>
              <div class="gtl" title="female:maid">maid</div>
            </td>
            <td class="gl4c glhide">
              <div><a href="#">uploader1</a></div>
              <div>42 pages</div>
            </td>
          </tr>
        </tbody></table>
      </body></html>
      ''';

      final res = EhParser.parseGalleryList(sampleHtml, isExHentai: false);
      expect(res.totalText, 'Found about 1,234 results.');
      expect(res.nextCursor, '123456');
      expect(res.prevCursor, '999');
      expect(res.hasMore, isTrue);
      expect(res.items, hasLength(1));

      final g = res.items.first;
      expect(g.id, '3100001');
      expect(g.token, 'abcdef1234');
      expect(g.title, '[Sample Artist] Test Gallery [Chinese]');
      expect(g.category, 'Doujinshi');
      expect(g.coverUrl, 'https://ehgt.org/aa/bb/cover_250.jpg');
      expect(g.posted, '2026-11-20 12:00');
      expect(g.rating, 3.5); // 5 - (16/16) - 0.5 = 3.5
      expect(g.uploaderSafe, 'uploader1');
      expect(g.pageCount, 42);
      expect(g.tags, ['language:chinese', 'female:maid']);
    });

    test('parseGalleryDetail and parseGalleryPage extract tags, previews, and image URL', () {
      const detailHtml = '''
      <html><body>
        <div id="gd1"><div style="width:250px; height:350px; background:transparent url(https://exhentai.org/t/11/22/cov.jpg)"></div></div>
        <h1 id="gn">English Title</h1>
        <h1 id="gj">日本語タイトル</h1>
        <div id="gdc"><div class="cs">Manga</div></div>
        <div id="gdn"><a>TestUploader</a></div>
        <div id="gdd"><table>
          <tr><td class="gdt1">Posted:</td><td class="gdt2">2026-11-20 10:00</td></tr>
          <tr><td class="gdt1">Language:</td><td class="gdt2">Chinese</td></tr>
          <tr><td class="gdt1">Length:</td><td class="gdt2">24 pages</td></tr>
        </table></div>
        <span id="rating_count">18</span>
        <div id="rating_label">Average: 4.82</div>
        <div id="gdf">Add to Favorites</div>
        <div id="taglist"><table>
          <tr><td>language:</td><td><div>chinese</div><div>translated</div></td></tr>
          <tr><td>female:</td><td><div>maid | 女仆</div></td></tr>
        </table></div>
        <div id="gdt">
          <a href="https://e-hentai.org/s/1122334455/3100001-1">
            <div style="width:100px; height:140px; background:transparent url(https://ehgt.org/m/001/sprite.jpg) -100px 0 no-repeat"></div>
          </a>
        </div>
        <table class="ptt"><tr><td>1</td><td>2</td><td>&gt;</td></tr></table>
      </body></html>
      ''';

      final detail = EhParser.parseGalleryDetail(
        detailHtml,
        gid: '3100001',
        token: 'abcdef1234',
        isExHentai: false,
      );
      expect(detail.summary.title, 'English Title');
      expect(detail.titleJpn, '日本語タイトル');
      expect(detail.summary.coverUrl, 'https://ehgt.org/11/22/cov.jpg');
      expect(detail.summary.pageCount, 24);
      expect(detail.summary.rating, 4.82);
      expect(detail.ratingCount, 18);
      expect(detail.totalPreviewPages, 2);
      expect(detail.tagGroups['language'], ['chinese', 'translated']);
      expect(detail.tagGroups['female'], ['maid']);
      expect(detail.previews, hasLength(1));
      expect(detail.previews.first.pageToken, '1122334455');
      expect(detail.previews.first.isSprite, isTrue);
      expect(detail.previews.first.xOffset, 100);

      const pageHtml = '''
      <html><body>
        <script>var showkey="abc987xyz";</script>
        <img id="img" src="https://hath.network/h/12345/image.jpg?nl=1" style="max-width:1280px" />
        <a id="loadfail" onclick="return nl('54321-98765')">Reload</a>
      </body></html>
      ''';
      final pageRes = EhParser.parseGalleryPage(pageHtml);
      expect(pageRes.imageUrl, 'https://hath.network/h/12345/image.jpg?nl=1');
      expect(pageRes.skipHathKey, '54321-98765');
      expect(pageRes.showKey, 'abc987xyz');
      expect(pageRes.is509, isFalse);
    });
  });

  group('EhTagTranslator', () {
    test('parses Mapaler binary tag database and suggests bilingual tags', () {
      final translator = EhTagTranslator();
      expect(translator.translateTag('language', 'chinese'), '中文');
      expect(translator.formatTagDisplay('female', 'maid'), '女仆 (maid)');

      final lines = [
        'f:tsundere\r${base64Encode(utf8.encode('傲娇'))}',
        'p:test work\r${base64Encode(utf8.encode('测试作品'))}',
      ].join('\n');
      final contentBytes = utf8.encode(lines);
      final header = ByteData(4)..setInt32(0, contentBytes.length, Endian.big);
      final fullBytes = Uint8List.fromList([
        ...header.buffer.asUint8List(),
        ...contentBytes,
      ]);

      final parsed = EhTagTranslator.parseBinaryDatabase(fullBytes);
      expect(parsed['f:tsundere'], '傲娇');
      expect(parsed['p:test work'], '测试作品');

      final suggestions = translator.suggest('女仆');
      expect(suggestions.any((s) => s.fullTag.contains('maid')), isTrue);
    });
  });

  group('Cloud Favorites Folders & E-Hentai Sign-In Parsers', () {
    test('JmRepository parses cloud folder_list and items cleanly', () {
      final store = LocalStore(inMemoryOnly: true);
      final httpClient = AppHttpClient();
      final repo = JmRepository(
        api: JmApiService(httpClient: httpClient, store: store),
        store: store,
      );

      final res = repo.parseCloudFavoritesResponse({
        'total': '25',
        'folder_list': [
          {'FID': 101, 'UID': 9, 'name': '纯爱收藏'},
          {'FID': '202', 'UID': 9, 'name': '短篇精选'},
        ],
        'list': [
          {
            'id': 422866,
            'name': 'Sample Comic',
            'author': ['AuthorA'],
            'category': {'title': '同人'},
            'category_sub': {'title': '汉化'},
          },
        ],
      }, page: 1);

      expect(res.total, 25);
      expect(res.hasMore, isTrue);
      expect(res.items, hasLength(1));
      expect(res.items.first.id, '422866');
      expect(res.folders, hasLength(2));
      expect(res.folders[0].id, '101');
      expect(res.folders[0].name, '纯爱收藏');
      expect(res.folders[1].id, '202');
      expect(res.folders[1].name, '短篇精选');
    });

    test('EhParser.parseFavoritesPage extracts 10 favcats and gallery list', () {
      final favHtml = '''
      <html><body>
        <div class="ido">
          <div class="fp"><div>12</div><div></div><div>FavZero</div></div>
          <div class="fp"><div>5</div><div></div><div>Manga</div></div>
          <div class="fp"><div>0</div><div></div><div>Favorites 2</div></div>
          <div class="fp"><div>3</div><div></div><div>Artist CG</div></div>
          <div class="fp"><div>0</div><div></div><div>Favorites 4</div></div>
          <div class="fp"><div>8</div><div></div><div>Doujin</div></div>
          <div class="fp"><div>0</div><div></div><div>Favorites 6</div></div>
          <div class="fp"><div>0</div><div></div><div>Favorites 7</div></div>
          <div class="fp"><div>0</div><div></div><div>Favorites 8</div></div>
          <div class="fp"><div>1</div><div></div><div>Read Later</div></div>
          <div class="fp fps">Show All Favorites</div>
        </div>
        <table class="itg gltc"><tbody>
          <tr>
            <td class="gl1c glcat"><div class="cn">Manga</div></td>
            <td class="gl2c">
              <div class="glthumb"><div><img src="https://ehgt.org/t/cov.jpg" /></div></div>
            </td>
            <td class="gl3c glname">
              <a href="https://e-hentai.org/g/3200001/0123456789/">
                <div class="glink">Fav Gallery Title</div>
              </a>
            </td>
          </tr>
        </tbody></table>
      </body></html>
      ''';

      final res = EhParser.parseFavoritesPage(favHtml, isExHentai: false);
      expect(res.folders, hasLength(10));
      expect(res.folders[0].id, '0');
      expect(res.folders[0].name, 'FavZero');
      expect(res.folders[0].count, 12);
      expect(res.folders[9].id, '9');
      expect(res.folders[9].name, 'Read Later');
      expect(res.folders[9].count, 1);
      expect(res.items, hasLength(1));
      expect(res.items.first.id, '3200001');
    });

    test('EhParser.parseSignInHtml and EhApiService.harvestCookies work cleanly', () {
      final ok = EhParser.parseSignInHtml(
        '<p>You are now logged in as: TestUser<br />Please wait...</p>',
      );
      expect(ok.success, isTrue);
      expect(ok.username, 'TestUser');

      final bad = EhParser.parseSignInHtml(
        '<div class="errorwrap"><h4>The error returned was:</h4><p>Username or password incorrect</p></div>',
      );
      expect(bad.success, isFalse);
      expect(bad.errorMessage, 'Username or password incorrect');

      final captcha = EhParser.parseSignInHtml(
        '<form><div class="g-recaptcha" data-sitekey="abc"></div></form>',
      );
      expect(captcha.success, isFalse);
      expect(captcha.errorMessage, contains('CAPTCHA'));

      final jar = <String, String>{'nw': '1', 'stale': 'old'};
      EhApiService.harvestCookies([
        'ipb_member_id=987654; path=/; domain=.e-hentai.org; HttpOnly',
        'ipb_pass_hash=0123456789abcdef0123456789abcdef; expires=Tue, 23-Nov-2027 00:00:00 GMT',
        'stale=deleted; Max-Age=0',
      ], jar);
      expect(jar['ipb_member_id'], '987654');
      expect(jar['ipb_pass_hash'], '0123456789abcdef0123456789abcdef');
      expect(jar.containsKey('stale'), isFalse);
    });

    test('JmRepository.parseToggleFavoriteResponse and EhParser.parseAddFavPopup support folder selection and removal', () {
      final addRes = JmRepository.parseToggleFavoriteResponse({
        'status': 'ok',
        'type': 'add',
        'msg': '收藏成功',
      });
      expect(addRes.isFavorited, isTrue);

      final removeRes = JmRepository.parseToggleFavoriteResponse({
        'status': 'ok',
        'type': 'remove',
        'msg': '已取消收藏',
      });
      expect(removeRes.isFavorited, isFalse);

      final popupHtml = '''
      <html><body>
        <form>
          <div><input type="radio" name="favcat" id="fav0" value="0" /><label for="fav0">Default</label></div>
          <div><input type="radio" name="favcat" id="fav1" value="1" checked="checked" /><label for="fav1">Pure Love</label></div>
          <div><input type="radio" name="favcat" id="fav2" value="2" /><label for="fav2">Archive</label></div>
        </form>
      </body></html>
      ''';
      final info = EhParser.parseAddFavPopup(popupHtml);
      expect(info.folders, hasLength(3));
      expect(info.selectedFavCat, '1');
      expect(info.folders[1].name, 'Pure Love');
    });
  });

  group('App Version & GitHub Release Checker', () {
    test('kAppVersion matches pubspec.yaml version', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(
        r'^version:\s*([^\s#]+)',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(match?.group(1), kAppVersion);
    });

    test('AppSemanticVersion compares core, pre-release, and build metadata accurately', () {
      final local = AppSemanticVersion.tryParse('1.0.0+1')!;
      expect(
        AppSemanticVersion.isRemoteNewer(
          current: local,
          remote: AppSemanticVersion.tryParse('v1.0.0')!,
        ),
        isFalse,
      );
      expect(
        AppSemanticVersion.isRemoteNewer(
          current: local,
          remote: AppSemanticVersion.tryParse('v1.0.0+2')!,
        ),
        isTrue,
      );
      expect(
        AppSemanticVersion.isRemoteNewer(
          current: local,
          remote: AppSemanticVersion.tryParse('v1.0.1')!,
        ),
        isTrue,
      );
      expect(
        AppSemanticVersion.isRemoteNewer(
          current: local,
          remote: AppSemanticVersion.tryParse('v1.0.0-beta.1')!,
        ),
        isFalse,
      );
      expect(
        AppSemanticVersion.tryParse('v1.0.1-beta.2')!.compareTo(
          AppSemanticVersion.tryParse('v1.0.1-beta.10')!,
        ),
        lessThan(0),
      );
    });

    test('GithubReleaseChecker parses latest release, APK asset, 404, and HTTP errors', () async {
      final httpClient = AppHttpClient();
      var mode = 'update';
      httpClient.dio.httpClientAdapter = _ProtocolFakeAdapter((options) async {
        expect(
          options.uri.toString(),
          kGithubLatestReleaseApiUrl,
        );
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
              'body': 'Current release',
              'html_url': 'https://github.com/MusaLunar/Hedone/releases/tag/v$kAppVersionName',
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
            'tag_name': 'v1.2.0',
            'name': 'Hedone 1.2.0',
            'body': '1. 新增关于页面\n2. 修复图标白边',
            'html_url': 'https://github.com/MusaLunar/Hedone/releases/tag/v1.2.0',
            'assets': [
              {
                'name': 'Hedone-v1.2.0-windows.zip',
                'browser_download_url': 'https://example.com/Hedone.zip',
                'size': 20971520,
              },
              {
                'name': 'Hedone-v1.2.0-android.apk',
                'browser_download_url': 'https://example.com/Hedone.apk',
                'size': 31457280,
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json; charset=utf-8'],
          },
        );
      });

      final checker = GithubReleaseChecker(httpClient.dio);

      final updateRes = await checker.checkLatestRelease();
      expect(updateRes.status, UpdateCheckStatus.updateAvailable);
      expect(updateRes.release?.tagName, 'v1.2.0');
      expect(updateRes.release?.apkFileName, 'Hedone-v1.2.0-android.apk');
      expect(
        updateRes.release?.apkDownloadUrl,
        'https://example.com/Hedone.apk',
      );
      expect(updateRes.release?.apkSizeBytes, 31457280);

      mode = 'same';
      final sameRes = await checker.checkLatestRelease();
      expect(sameRes.status, UpdateCheckStatus.upToDate);

      mode = '404';
      final noneRes = await checker.checkLatestRelease();
      expect(noneRes.status, UpdateCheckStatus.noRelease);

      mode = '500';
      final errRes = await checker.checkLatestRelease();
      expect(errRes.status, UpdateCheckStatus.error);
      expect(errRes.errorMessage, contains('500'));
    });
  });

  group('E-Hentai Accelerator, JM Image CDN Probe & Promote Protocol', () {
    test('EhNetworkAccelerator resolves mode priority, built-in hosts, and DoH JSON', () async {
      final accelerator = EhNetworkAccelerator();
      accelerator.setPreferredIp('e-hentai.org', '104.20.19.168');
      expect(accelerator.preferredIpFor('e-hentai.org'), '104.20.19.168');
      expect(EhNetworkAccelerator.isAcceleratedHost('e-hentai.org'), isTrue);
      expect(EhNetworkAccelerator.isAcceleratedHost('exhentai.org'), isTrue);
      expect(EhNetworkAccelerator.isAcceleratedHost('ehgt.org'), isTrue);
      expect(EhNetworkAccelerator.isAcceleratedHost('18comic.vip'), isFalse);

      expect(
        EhNetworkAccelerator.resolveEffectiveMode(
          proxyAddress: '127.0.0.1:7890',
          enableAcceleration: true,
        ),
        EhNetworkMode.proxy,
      );
      expect(
        EhNetworkAccelerator.resolveEffectiveMode(
          proxyAddress: '',
          enableAcceleration: true,
        ),
        EhNetworkMode.accelerated,
      );
      expect(
        EhNetworkAccelerator.resolveEffectiveMode(
          proxyAddress: '',
          enableAcceleration: false,
        ),
        EhNetworkMode.direct,
      );

      final ips = EhNetworkAccelerator.parseDohJson({
        'Status': 0,
        'Answer': [
          {'name': 'exhentai.org', 'type': 5, 'data': 'cname.example.com'},
          {'name': 'exhentai.org', 'type': 1, 'data': '178.175.129.254'},
          {'name': 'exhentai.org', 'type': 1, 'data': '178.175.128.252'},
          {'name': 'exhentai.org', 'type': 28, 'data': '2001:db8::1'},
        ],
      });
      expect(ips, ['178.175.129.254', '178.175.128.252']);

      final store = LocalStore(inMemoryOnly: true);
      await store.init();
      expect(store.ehEnableAcceleration, isFalse);
      expect(store.ehDomainFronting, isTrue);
      expect(store.ehEnableDoh, isTrue);

      await store.setEhAccelerationConfig(
        enableAcceleration: true,
        domainFronting: false,
        enableDoh: false,
      );
      expect(store.ehEnableAcceleration, isTrue);
      expect(store.ehDomainFronting, isFalse);
      expect(store.ehEnableDoh, isFalse);
    });

    test('JmApiService image CDN probe discovers shunts and picks fastest host', () async {
      final store = LocalStore(inMemoryOnly: true);
      await store.init();
      final httpClient = AppHttpClient();
      httpClient.dio.httpClientAdapter = _ProtocolFakeAdapter((options) async {
        final uri = options.uri.toString();
        if (uri.contains('/setting')) {
          final shunt = options.queryParameters['app_img_shunt']?.toString();
          final host = switch (shunt) {
            '1' => 'https://cdn-msp.jmapiproxy1.cc',
            '2' => 'https://cdn-msp2.jmapiproxy2.cc',
            '3' => 'https://cdn-msp3.jmapiproxy3.cc',
            _ => 'https://cdn-msp.jmapinodeud2.cc',
          };
          return ResponseBody.fromString(
            jsonEncode({'code': 200, 'data': {'img_host': host}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (options.method == 'HEAD') {
          if (uri.contains('jmapiproxy2.cc')) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
            return ResponseBody.fromString('', 200);
          }
          if (uri.contains('jmapiproxy1.cc')) {
            await Future<void>.delayed(const Duration(milliseconds: 35));
            return ResponseBody.fromString('', 200);
          }
          return ResponseBody.fromString('', 503);
        }
        return ResponseBody.fromString('', 404);
      });

      final jmApi = JmApiService(httpClient: httpClient, store: store);
      expect(JmApiService.normalizeImgHost('cdn-msp.test.cc/'), 'https://cdn-msp.test.cc');

      final progressEvents = <JmImgSpeedResult>[];
      final results = await jmApi.probeAllImgHosts(onProgress: progressEvents.add);
      expect(progressEvents.length, results.length);
      final fastest = JmApiService.pickFastestImgHost(results);
      expect(fastest, isNotNull);
      expect(fastest!.imgHost, 'https://cdn-msp2.jmapiproxy2.cc');
      expect(fastest.shunt, 2);
    });

    test('JmRepository parses promote/serialization metadata and fetches sub-lists', () async {
      final store = LocalStore(inMemoryOnly: true);
      await store.init();
      final httpClient = AppHttpClient();
      final capturedUris = <Uri>[];
      httpClient.dio.httpClientAdapter = _ProtocolFakeAdapter((options) async {
        capturedUris.add(options.uri);
        final path = options.uri.path;
        if (path.endsWith('/promote_list') || path.endsWith('/serialization')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'list': [
                  {'id': '600001', 'name': '子页面作品 A', 'author': '画师甲'},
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
        return ResponseBody.fromString(jsonEncode({'code': 200, 'data': []}), 200);
      });

      final jmApi = JmApiService(httpClient: httpClient, store: store);
      final jmRepo = JmRepository(api: jmApi, store: store);

      final sections = jmRepo.parsePromoteSections([
        {
          'id': 26,
          'title': '连载更新',
          'type': 'promote',
          'slug': '',
          'content': [
            {'id': '1001', 'name': '连载第一话', 'author': 'A'},
          ],
        },
        {
          'id': 42,
          'title': '单行本精选',
          'type': 'category_id',
          'slug': 'single',
          'filter_val': 'latest',
          'content': [
            {'id': '1002', 'name': '单行本卷一', 'author': 'B'},
          ],
        },
      ]);

      expect(sections.length, 2);
      expect(sections[0].isSerialization, isTrue);
      expect(sections[0].canOpenMore, isTrue);
      expect(sections[1].isCategorySection, isTrue);
      expect(sections[1].slug, 'single');

      final promoRes = await jmRepo.fetchPromoteList(promoteId: '15', page: 0);
      expect(promoRes.items.single.title, '子页面作品 A');
      expect(capturedUris.last.path, endsWith('/promote_list'));
      expect(capturedUris.last.queryParameters['id'], '15');
      expect(capturedUris.last.queryParameters['page'], '0');

      final serialRes = await jmRepo.fetchSerializationList(
        type: 'hanman',
        date: 5,
        page: 1,
      );
      expect(serialRes.items.single.id, '600001');
      expect(capturedUris.last.path, endsWith('/serialization'));
      expect(capturedUris.last.queryParameters['type'], 'hanman');
      expect(capturedUris.last.queryParameters['date'], '5');
      expect(capturedUris.last.queryParameters['page'], '1');
    });

    test('computeComicCardMetrics tracks column counts and 2.0x textScale safely', () {
      final wide2 = computeComicCardMetrics(
        availableWidth: 360,
        gridColumns: 2,
        textScale: 1.0,
      );
      final dense5 = computeComicCardMetrics(
        availableWidth: 360,
        gridColumns: 5,
        textScale: 2.0,
      );
      expect(wide2.columnCount, 2);
      expect(dense5.columnCount, 5);
      expect(wide2.width, greaterThan(dense5.width));
      expect(dense5.height, greaterThanOrEqualTo(176.0));
    });
  });

  group('Bika / PicACG Protocol, Repository & Multi-Source Ordering', () {
    test('ComicSource and SourceScope maintain JM -> Bika -> EH ordering', () {
      expect(ComicSource.values, [
        ComicSource.jmcomic,
        ComicSource.bika,
        ComicSource.ehentai,
      ]);
      expect(SourceScope.values, [
        SourceScope.all,
        SourceScope.jmcomic,
        SourceScope.bika,
        SourceScope.ehentai,
      ]);
      expect(ComicSource.fromString('bika'), ComicSource.bika);
      expect(ComicSource.bika.shortLabel, 'Bika');
      expect(SourceScope.all.label, '多源聚合');
    });

    test('BikaApiService signing, headers, image URL resolution, auth and punch-in', () async {
      final path = BikaApiService.buildRelativePath('/comics/leaderboard', {
        'tt': 'H24',
        'ct': 'VC',
      });
      expect(path, 'comics/leaderboard?tt=H24&ct=VC');

      const ts = '1795276590';
      const nonce = '0123456789abcdef0123456789abcdef';
      final sig = BikaApiService.computeSignature(
        pathWithQuery: path,
        timestamp: ts,
        nonce: nonce,
        method: 'get',
      );
      final expectedRaw =
          '$path$ts$nonce${'GET'}${BikaApiService.apiKey}'.toLowerCase();
      final expectedSig = Hmac(
        sha256,
        utf8.encode(BikaApiService.hmacSecret),
      ).convert(utf8.encode(expectedRaw)).toString();
      expect(sig, expectedSig);

      expect(
        BikaApiService.resolveImageUrl(
          'http://storage1.picacomic.com/',
          'abc/cover.jpg',
        ),
        'https://storage1.picacomic.com/static/abc/cover.jpg',
      );
      expect(
        BikaApiService.resolveImageUrl(
          'https://storage-b.picacomic.com',
          '/tobeimg/img001.jpg',
        ),
        'https://storage-b.picacomic.com/static/tobeimg/img001.jpg',
      );
      expect(
        BikaApiService.resolveImageUrl(
          'https://wakamoment.tk',
          'tobeimg/thumb.jpg',
        ),
        'https://storage1.picacomic.com/static/tobeimg/thumb.jpg',
      );
      expect(
        BikaApiService.resolveImageUrl(
          'https://storage-b.picacomic.com',
          'cover.jpg',
          imageHostOverride: 'https://s3.picacomic.com',
        ),
        'https://s3.picacomic.com/static/cover.jpg',
      );

      final store = LocalStore(inMemoryOnly: true);
      await store.init();
      await store.setBikaNetwork(channel: '3', imageQuality: 'high');
      expect(store.bikaChannel, '3');
      expect(store.bikaImageQuality, 'high');

      final httpClient = AppHttpClient();
      final capturedHeaders = <Map<String, dynamic>>[];
      httpClient.dio.httpClientAdapter = _ProtocolFakeAdapter((options) async {
        capturedHeaders.add(Map<String, dynamic>.from(options.headers));
        final p = options.uri.path;
        if (p.endsWith('/auth/sign-in')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'message': 'success',
              'data': {'token': 'bika-jwt-token'},
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/users/profile')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'message': 'success',
              'data': {
                'user': {
                  '_id': 'u1',
                  'name': '哔咔骑士',
                  'email': 'knight@bika.test',
                  'level': 9,
                  'exp': 420,
                  'isPunched': true,
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/users/punch-in')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'message': 'success',
              'data': {
                'res': {'status': 'ok'},
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        return ResponseBody.fromString('{"code":200,"data":{}}', 200);
      });

      final api = BikaApiService(httpClient: httpClient, store: store);
      final token = await api.signIn(
        email: 'knight@bika.test',
        password: 'secret',
      );
      expect(token, 'bika-jwt-token');
      expect(store.isBikaLoggedIn, isTrue);
      expect(store.bikaNickname, '哔咔骑士');
      expect(capturedHeaders.first['app-channel'], '3');
      expect(capturedHeaders.first['image-quality'], 'high');
      expect(capturedHeaders.first['api-key'], BikaApiService.apiKey);
      expect(capturedHeaders[1]['authorization'], 'bika-jwt-token');

      final punchMsg = await api.punchIn();
      expect(punchMsg, '每日打卡成功');

      await api.signOut();
      expect(store.isBikaLoggedIn, isFalse);
    });

    test('BikaRepository parses categories, searches, details, pages, favorites, and comments', () async {
      final store = LocalStore(inMemoryOnly: true);
      await store.init();
      await store.setBikaAuth(token: 'jwt', email: 'u@bika.test');
      final httpClient = AppHttpClient();
      final requestedPaths = <String>[];

      Map<String, dynamic> sampleComic(String id, String title) => {
        '_id': id,
        'title': title,
        'author': '画师Z',
        'pagesCount': 18,
        'categories': ['全彩'],
        'tags': ['纯爱', '校园'],
        'thumb': {
          'fileServer': 'https://storage1.picacomic.com',
          'path': '$id.jpg',
        },
        'isFavourite': false,
      };

      httpClient.dio.httpClientAdapter = _ProtocolFakeAdapter((options) async {
        requestedPaths.add('${options.method}:${options.uri.path}?${options.uri.query}');
        final p = options.uri.path;
        if (p.endsWith('/categories')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'categories': [
                  {'title': '纯爱', 'isWeb': false},
                  {'title': '外站跳转', 'isWeb': true},
                ],
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/comics/leaderboard')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'comics': [sampleComic('b1', '日榜第一')],
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/comics/random')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'comics': [sampleComic('b2', '随机推荐')],
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/comics/advanced-search')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'comics': {
                  'docs': [sampleComic('b3', '高级检索本')],
                  'total': 1,
                  'page': 1,
                  'pages': 1,
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/eps')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'eps': {
                  'docs': [
                    {'_id': 'e2', 'title': '第二话', 'order': 2},
                    {'_id': 'e1', 'title': '第一话', 'order': 1},
                  ],
                  'page': 1,
                  'pages': 1,
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/pages')) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'pages': {
                  'docs': [
                    {
                      '_id': 'p1',
                      'media': {
                        'fileServer': 'https://storage1.picacomic.com',
                        'path': 'pages/001.jpg',
                      },
                    },
                  ],
                  'page': 1,
                  'pages': 1,
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/comments')) {
          if (options.method == 'POST') {
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'data': {}}),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json; charset=utf-8'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'comments': {
                  'docs': [
                    {
                      '_id': 'cm1',
                      'content': '好看极了',
                      'created_at': '2026-11-28',
                      '_user': {'name': '读者乙', 'level': 5},
                    },
                  ],
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/recommendation')) {
          return ResponseBody.fromString(
            jsonEncode({'code': 200, 'data': {'comics': []}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (p.endsWith('/favourite')) {
          if (options.method == 'POST') {
            return ResponseBody.fromString(
              jsonEncode({'code': 200, 'data': {'action': 'favourite'}}),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json; charset=utf-8'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {
                'comics': {
                  'docs': [sampleComic('b4', '云端收藏作品')],
                  'total': 1,
                  'page': 1,
                  'pages': 1,
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        if (RegExp(r'/comics/[^/]+$').hasMatch(p)) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 200,
              'data': {'comic': sampleComic('b10', '详情标题')},
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        }
        return ResponseBody.fromString('{"code":200,"data":{}}', 200);
      });

      final api = BikaApiService(httpClient: httpClient, store: store);
      final repo = BikaRepository(api: api, store: store);

      final cats = await repo.fetchCategories();
      expect(cats.map((e) => e.title), ['纯爱']);

      final rank = await repo.fetchLeaderboard(tt: 'D7');
      expect(rank.items.single.id, 'b1');
      expect(requestedPaths.last, contains('tt=D7'));

      final rand = await repo.fetchRandom();
      expect(rand.items.single.id, 'b2');

      final search = await repo.advancedSearch(keyword: '纯爱', sort: 'ld');
      expect(search.items.single.title, '高级检索本');

      final detail = await repo.fetchDetail('b10');
      expect(detail.summary.source, ComicSource.bika);
      expect(detail.chapters.map((c) => c.title), ['第一话', '第二话']);
      expect(detail.comments.single.content, '好看极了');

      final pages = await repo.fetchChapterPages(comicId: 'b10', order: 1);
      expect(
        pages.single.imageUrl,
        'https://storage1.picacomic.com/static/pages/001.jpg',
      );

      final favs = await repo.fetchCloudFavorites();
      expect(favs.items.single.title, '云端收藏作品');

      final toggled = await repo.toggleCloudFavorite('b10');
      expect(toggled.isFavorited, isTrue);

      await repo.sendComment('b10', '好评');
      expect(requestedPaths.last, contains('POST:/comics/b10/comments'));
    });

    test('AppHttpClient.updateConfig swaps IOHttpClientAdapter cleanly without Bad state, and BikaApiService encodes GET/POST properly', () async {
      final client = AppHttpClient(ehEnableAcceleration: false, bikaChannel: '2');
      // Rapid toggles across direct, EH acceleration, and proxy must not close
      // an in-use adapter with `Bad state`.
      client.updateConfig(ehEnableAcceleration: true);
      client.updateConfig(ehDomainFronting: false, ehEnableDoh: false);
      client.updateConfig(proxyAddress: 'http://127.0.0.1:7890/');
      expect(client.effectiveEhNetworkMode, EhNetworkMode.proxy);
      client.updateConfig(proxyAddress: '');
      expect(client.effectiveEhNetworkMode, EhNetworkMode.accelerated);
      client.updateBikaShuntIps(['104.19.53.76', 'invalid-ip']);
      expect(client.bikaShuntIps.first, '104.19.53.76');
      expect(client.bikaShuntIps.contains('invalid-ip'), isFalse);

      expect(
        EhNetworkAccelerator.builtInHosts['e-hentai.org']!.first,
        '172.66.132.196',
      );

      final store = LocalStore(inMemoryOnly: true);
      await store.init();
      final api = BikaApiService(httpClient: client, store: store);
      expect(
        BikaApiService.buildRelativePath('comics', {'c': '全彩 中文', 'page': 1}),
        'comics?c=%E5%85%A8%E5%BD%A9%20%E4%B8%AD%E6%96%87&page=1',
      );
      final getHeaders = api.buildHeaders(pathWithQuery: 'categories', method: 'GET');
      expect(getHeaders.containsKey('Content-Type'), isFalse);
      final postHeaders = api.buildHeaders(pathWithQuery: 'auth/sign-in', method: 'POST');
      expect(postHeaders['Content-Type'], 'application/json; charset=UTF-8');

      // Bika image mirror fallbacks & host classification
      expect(AppHttpClient.isBikaHost('storage.wikawika.xyz'), isTrue);
      expect(AppHttpClient.isBikaHost('storage.tipatipa.xyz'), isTrue);
      expect(AppHttpClient.isBikaHost('storage.diwodiwo.xyz'), isTrue);
      final bikaFallbacks = BikaApiService.buildFallbackImageUrls(
        'https://storage-b.picacomic.com/static/tobeimg/sample.jpg',
      );
      expect(
        bikaFallbacks,
        contains('https://storage1.picacomic.com/static/tobeimg/sample.jpg'),
      );
      expect(
        bikaFallbacks,
        contains('https://s3.picacomic.com/static/tobeimg/sample.jpg'),
      );
      expect(
        bikaFallbacks,
        contains('https://storage1.picacomic.com/tobeimg/sample.jpg'),
      );

      // Toggling EH acceleration / Bika channel preserves existing IOHttpClientAdapter;
      // only proxy or certificate changes rebuild it.
      final adapterBeforeToggle = client.dio.httpClientAdapter;
      client.updateConfig(ehEnableAcceleration: false, bikaChannel: '3');
      expect(identical(client.dio.httpClientAdapter, adapterBeforeToggle), isTrue);

      // EH pinned IP priority, hath detection, 5 core probe targets, and cookie isolation
      expect(
        EhNetworkAccelerator.coreProbeTargets.map((e) => e.$1),
        contains('api.e-hentai.org'),
      );
      expect(EhNetworkAccelerator.isHathHost('node1.hath.network'), isTrue);
      final accel = EhNetworkAccelerator()..setPinnedIp('e-hentai.org', '172.66.140.62');
      final candidates = await accel.resolveCandidates('e-hentai.org', allowDoh: false);
      expect(candidates.first, '172.66.140.62');

      await store.setEhCookies(memberId: '12345', passHash: 'abcdef');
      final ehApi = EhApiService(httpClient: client, store: store);
      final hathHeaders = ehApi.buildImageHeaders(
        'https://abcd.hath.network/h/1/1.webp',
      );
      expect(hathHeaders.containsKey('Cookie'), isFalse);
      final ehSiteHeaders = ehApi.buildImageHeaders('https://e-hentai.org/g/1/a/');
      expect(ehSiteHeaders['Cookie'], contains('ipb_member_id=12345'));

      // Unified route sorting and fastest-node picking
      final sortedRoutes = sortRouteNodes([
        const RouteNodeOption(id: 'slow', title: 'slow', subtitle: '', latencyMs: 900),
        const RouteNodeOption(id: 'down', title: 'down', subtitle: ''),
        const RouteNodeOption(id: 'fast', title: 'fast', subtitle: '', latencyMs: 120),
      ]);
      expect(sortedRoutes.map((e) => e.id).toList(), ['fast', 'slow', 'down']);
      expect(pickFastestRouteNode(sortedRoutes)?.id, 'fast');
      expect(
        JmApiService.pickFastestApiHost([
          const JmHostSpeedResult(host: 'a', label: 'a', latencyMs: null),
          const JmHostSpeedResult(host: 'b', label: 'b', latencyMs: 320),
          const JmHostSpeedResult(host: 'c', label: 'c', latencyMs: 180),
        ])?.host,
        'c',
      );
    });

    test('ReaderViewModel serializes concurrent EH preview page loads across page 21 boundary', () async {
      final deps = await AppDependencies.create(inMemoryOnly: true);
      addTearDown(deps.dispose);

      var previewPage1Calls = 0;
      deps.httpClient.dio.httpClientAdapter = _ProtocolFakeAdapter((options) async {
        final uri = options.uri;
        if (uri.path.startsWith('/g/9001/')) {
          final pParam = uri.queryParameters['p'];
          if (pParam == '1') {
            previewPage1Calls++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return ResponseBody.fromString(
              '''
              <html><body><div id="gdt">
                <a href="https://e-hentai.org/s/abcdef0021/9001-21"><img src="" /></a>
                <a href="https://e-hentai.org/s/abcdef0022/9001-22"><img src="" /></a>
              </div></body></html>
              ''',
              200,
              headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
            );
          }
          final links = List.generate(
            20,
            (i) => '<a href="https://e-hentai.org/s/abcdef00${(i + 1).toString().padLeft(2, '0')}/9001-${i + 1}"><img src="" /></a>',
          ).join();
          return ResponseBody.fromString(
            '''
            <html><body>
              <h1 id="gn">Preview Boundary Test</h1>
              <div id="gdd"><table><tr><td>Length:</td><td>22 pages</td></tr></table></div>
              <div id="gdt">$links</div>
            </body></html>
            ''',
            200,
            headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
          );
        }
        if (uri.path.startsWith('/s/')) {
          return ResponseBody.fromString(
            '<html><body><img id="img" src="https://node1.hath.network/h/test.webp" /></body></html>',
            200,
            headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
          );
        }
        return ResponseBody.fromString('', 404);
      });

      const summary = ComicSummary(
        id: '9001',
        source: ComicSource.ehentai,
        token: 'abcdef1234',
        title: 'Preview Boundary Test',
        coverUrl: '',
      );
      final vm = ReaderViewModel(deps: deps, summary: summary);
      addTearDown(vm.dispose);

      await vm.init();
      // Concurrently resolve pages 21 & 22 (indices 20 & 21) both needing preview page 1.
      await Future.wait([
        vm.ensureEhPageResolved(20),
        vm.ensureEhPageResolved(21),
      ]);

      expect(previewPage1Calls, 1);
      expect(vm.pages[20].errorMessage, isNull);
      expect(vm.pages[21].errorMessage, isNull);
      expect(vm.pages[20].imageUrl, 'https://node1.hath.network/h/test.webp');
      expect(vm.pages[21].imageUrl, 'https://node1.hath.network/h/test.webp');
    });
  });
}

class _ProtocolFakeAdapter implements HttpClientAdapter {
  _ProtocolFakeAdapter(this._handler);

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

extension on dynamic {
  String get uploaderSafe => (this.author as String?) ?? '';
}
