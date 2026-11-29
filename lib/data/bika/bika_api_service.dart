import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../../core/network/app_http_client.dart';
import '../../core/storage/local_store.dart';

class BikaApiException implements Exception {
  const BikaApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class BikaUserProfile {
  const BikaUserProfile({
    required this.id,
    required this.name,
    this.email = '',
    this.level = 0,
    this.exp = 0,
    this.slogan = '',
    this.isPunched = false,
    this.avatarUrl = '',
  });

  final String id;
  final String name;
  final String email;
  final int level;
  final int exp;
  final String slogan;
  final bool isPunched;
  final String avatarUrl;
}

/// PicACG (哔咔漫画) API client following ComicSparks/pikapika request signing & channels.
class BikaApiService {
  BikaApiService({
    required AppHttpClient httpClient,
    required LocalStore store,
  }) : _http = httpClient,
       _store = store;

  static const String defaultApiHost = 'https://picaapi.picacomic.com';
  static const String defaultStorageHost = 'https://storage1.picacomic.com';
  static const String _shuntDiscoveryUrl = 'http://68.183.234.72/init';
  static const String apiKey = 'C69BAF41DA5ABD1FFEDC6D2FEA56B';
  static const String hmacSecret =
      r'~d}$Q7$eIni=V)9\RK/P.RM4;9[7|@/CA}b~OW!3?EV`:<>M7pddUBL5n|0/*Cn';
  static const String appVersion = '2.2.1.3.3.4';
  static const String appBuildVersion = '45';
  static const String appPlatform = 'android';
  static const String appUuid = 'defaultUuid';
  static const String acceptHeader = 'application/vnd.picacomic.com.v1+json';
  static const String userAgent = 'okhttp/3.8.1';

  static const List<(String code, String label)> channels = [
    ('1', '分流 1'),
    ('2', '分流 2'),
    ('3', '分流 3'),
  ];

  static const List<(String host, String label)> imageSwitchHosts = [
    ('', '自动'),
    ('https://storage1.picacomic.com', '图床 1'),
    ('https://s2.picacomic.com', '图床 2'),
    ('https://s3.picacomic.com', '图床 3'),
    ('https://storage.tipatipa.xyz', '图床 4'),
    ('https://storage-b.picacomic.com', '图床 5'),
    ('https://storage.wikawika.xyz', '图床 6'),
  ];

  static const List<(String code, String label)> imageQualities = [
    ('original', '原图'),
    ('high', '高'),
    ('medium', '中'),
    ('low', '低'),
  ];

  final AppHttpClient _http;
  final LocalStore _store;
  bool _shuntDiscovered = false;
  Future<void>? _shuntDiscoveryFuture;

  static final Random _rng = _createRandom();

  static Random _createRandom() {
    try {
      return Random.secure();
    } catch (_) {
      return Random();
    }
  }

  String get baseUrl {
    var raw = _store.bikaApiHost.trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return defaultApiHost;
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      raw = 'https://$raw';
    }
    return raw;
  }

  static String generateNonce() {
    const hex = '0123456789abcdef';
    final buf = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buf.write(hex[_rng.nextInt(16)]);
    }
    return buf.toString();
  }

  static String buildRelativePath(
    String path, [
    Map<String, dynamic>? queryParameters,
  ]) {
    var cleanPath = path.trim();
    while (cleanPath.startsWith('/')) {
      cleanPath = cleanPath.substring(1);
    }
    if (queryParameters == null || queryParameters.isEmpty) {
      return cleanPath;
    }
    final queryParts = <String>[];
    for (final entry in queryParameters.entries) {
      if (entry.value == null) continue;
      final k = Uri.encodeQueryComponent(entry.key).replaceAll('+', '%20');
      final v =
          Uri.encodeQueryComponent(entry.value.toString()).replaceAll('+', '%20');
      queryParts.add('$k=$v');
    }
    if (queryParts.isEmpty) return cleanPath;
    return '$cleanPath?${queryParts.join('&')}';
  }

  static String computeSignature({
    required String pathWithQuery,
    required String timestamp,
    required String nonce,
    required String method,
  }) {
    var cleanPath = pathWithQuery.trim();
    while (cleanPath.startsWith('/')) {
      cleanPath = cleanPath.substring(1);
    }
    final raw =
        '$cleanPath$timestamp$nonce${method.toUpperCase()}$apiKey'.toLowerCase();
    final digest = Hmac(sha256, utf8.encode(hmacSecret)).convert(
      utf8.encode(raw),
    );
    return digest.toString();
  }

  static String resolveImageUrl(
    String? fileServer,
    String? path, {
    String? imageHostOverride,
  }) {
    final rawPath = (path ?? '').trim();
    if (rawPath.isEmpty) return '';
    if (rawPath.startsWith('http://') || rawPath.startsWith('https://')) {
      return rawPath;
    }

    var server = (imageHostOverride ?? '').trim();
    if (server.isEmpty) {
      server = (fileServer ?? '').trim();
    }
    if (server.isEmpty || server.toLowerCase().contains('wakamoment.tk')) {
      server = defaultStorageHost;
    }
    if (server.startsWith('http://') &&
        (server.contains('picacomic.com') ||
            server.contains('wikawika.xyz') ||
            server.contains('tipatipa.xyz') ||
            server.contains('diwodiwo.xyz'))) {
      server = server.replaceFirst('http://', 'https://');
    } else if (!server.startsWith('http://') &&
        !server.startsWith('https://')) {
      server = 'https://$server';
    }
    server = server.replaceAll(RegExp(r'/+$'), '');

    var cleanPath = rawPath;
    while (cleanPath.startsWith('/')) {
      cleanPath = cleanPath.substring(1);
    }
    if (cleanPath.startsWith('static/') || server.endsWith('/static')) {
      return '$server/$cleanPath';
    }
    return '$server/static/$cleanPath';
  }

  String resolveConfiguredImageUrl(String? fileServer, String? path) {
    return resolveImageUrl(
      fileServer,
      path,
      imageHostOverride: _store.bikaImageHost,
    );
  }

  static bool isBikaImageUrl(String url) {
    final host = (Uri.tryParse(url.trim())?.host ?? '').toLowerCase();
    if (host.isEmpty) return false;
    return host == 'picacomic.com' ||
        host.endsWith('.picacomic.com') ||
        host == 'wikawika.xyz' ||
        host.endsWith('.wikawika.xyz') ||
        host == 'tipatipa.xyz' ||
        host.endsWith('.tipatipa.xyz') ||
        host == 'diwodiwo.xyz' ||
        host.endsWith('.diwodiwo.xyz') ||
        host.contains('wakamoment.tk');
  }

  static List<String> buildFallbackImageUrls(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !isBikaImageUrl(url)) return const [];
    var pathPart = uri.path;
    while (pathPart.startsWith('/')) {
      pathPart = pathPart.substring(1);
    }
    if (pathPart.isEmpty) return const [];
    final isStaticPrefixed = pathPart.startsWith('static/');
    final rel = isStaticPrefixed ? pathPart.substring('static/'.length) : pathPart;
    if (rel.isEmpty) return const [];

    final currentOrigin = '${uri.scheme}://${uri.host}';
    const candidateHosts = <String>[
      'https://storage1.picacomic.com',
      'https://s3.picacomic.com',
      'https://s2.picacomic.com',
      'https://storage.tipatipa.xyz',
      'https://storage-b.picacomic.com',
      'https://storage.wikawika.xyz',
    ];
    final out = <String>[];
    final seen = <String>{url.trim()};
    for (final host in candidateHosts) {
      if (host == currentOrigin) continue;
      final candidate = '$host/static/$rel';
      if (seen.add(candidate)) {
        out.add(candidate);
      }
    }
    if (rel.startsWith('tobeimg/') || rel.startsWith('tobs/')) {
      for (final host in candidateHosts) {
        final direct = '$host/$rel';
        if (seen.add(direct)) {
          out.add(direct);
        }
      }
    }
    return out;
  }

  static Map<String, String> buildImageHeaders() => const {
    'User-Agent': userAgent,
    'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  };

  Map<String, String> buildHeaders({
    required String pathWithQuery,
    required String method,
    String? timestamp,
    String? nonce,
    String? tokenOverride,
  }) {
    final ts = timestamp ??
        (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000).toString();
    final n = nonce ?? generateNonce();
    final normalizedMethod = method.toUpperCase();
    final signature = computeSignature(
      pathWithQuery: pathWithQuery,
      timestamp: ts,
      nonce: n,
      method: normalizedMethod,
    );
    final token = (tokenOverride ?? _store.bikaToken).trim();

    return {
      'api-key': apiKey,
      'accept': acceptHeader,
      'app-channel': _store.bikaChannel,
      'app-version': appVersion,
      'app-uuid': appUuid,
      'app-platform': appPlatform,
      'app-build-version': appBuildVersion,
      'time': ts,
      'nonce': n,
      'signature': signature,
      'image-quality': _store.bikaImageQuality,
      'User-Agent': userAgent,
      if (normalizedMethod != 'GET')
        'Content-Type': 'application/json; charset=UTF-8',
      if (token.isNotEmpty) 'authorization': token,
    };
  }

  Future<void> _ensureShuntBootstrapped() async {
    if (_shuntDiscovered ||
        _store.proxyAddress.trim().isNotEmpty ||
        _store.bikaChannel == '1' ||
        _http.dio.httpClientAdapter is! IOHttpClientAdapter) {
      return;
    }
    if (_shuntDiscoveryFuture != null) {
      await _shuntDiscoveryFuture;
      return;
    }

    _shuntDiscoveryFuture = () async {
      final probeDio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 3),
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      try {
        final resp = await probeDio.get<dynamic>(_shuntDiscoveryUrl);
        final decoded = resp.data is Map
            ? Map<String, dynamic>.from(resp.data as Map)
            : (resp.data is String
                  ? jsonDecode(resp.data as String)
                  : null);
        if (decoded is Map) {
          final addrs = (decoded['addresses'] as List? ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (addrs.isNotEmpty) {
            _http.updateBikaShuntIps(addrs);
          }
        }
      } catch (_) {
        // Keep built-in shunt fallback IPs when bootstrap node is unreachable.
      } finally {
        probeDio.close(force: false);
        _shuntDiscovered = true;
        _shuntDiscoveryFuture = null;
      }
    }();

    await _shuntDiscoveryFuture;
  }

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    return _sendRequest('GET', path, queryParameters: queryParameters);
  }

  Future<dynamic> post(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? body,
  }) async {
    return _sendRequest(
      'POST',
      path,
      queryParameters: queryParameters,
      body: body ?? const <String, dynamic>{},
    );
  }

  Future<dynamic> _sendRequest(
    String method,
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? body,
  }) async {
    await _ensureShuntBootstrapped();
    final relativePath = buildRelativePath(path, queryParameters);
    final url = '$baseUrl/$relativePath';

    DioException? lastNetError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final headers = buildHeaders(pathWithQuery: relativePath, method: method);
      final options = Options(
        responseType: ResponseType.plain,
        validateStatus: (s) => s != null && s < 600,
        headers: headers,
      );
      try {
        final Response<dynamic> resp = method == 'GET'
            ? await _http.dio.get<dynamic>(url, options: options)
            : await _http.dio.post<dynamic>(url, data: body, options: options);
        return _unwrapResponse(resp.data, statusCode: resp.statusCode);
      } on DioException catch (e) {
        lastNetError = e;
        if (attempt == 1) break;
      }
    }

    final modeHint = _store.proxyAddress.trim().isNotEmpty
        ? '（代理 ${_store.proxyAddress}）'
        : '（分流 ${_store.bikaChannel}）';
    throw BikaApiException(
      '哔咔网络连接失败$modeHint：${lastNetError?.message ?? lastNetError?.type.name ?? "未知错误"}',
    );
  }

  /// Probes connectivity to PicACG API server via current proxy or shunt route.
  Future<({bool ok, int? latencyMs, String message})> probeConnectivity() async {
    final sw = Stopwatch()..start();
    try {
      await _ensureShuntBootstrapped();
      final rel = buildRelativePath('auth/sign-in');
      final headers = buildHeaders(pathWithQuery: rel, method: 'POST');
      final resp = await _http.dio.post<dynamic>(
        '$baseUrl/$rel',
        data: const {'email': 'probe@hedone.invalid', 'password': 'probe'},
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 600,
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 8),
          headers: headers,
        ),
      );
      sw.stop();
      final status = resp.statusCode ?? 0;
      if (status >= 200 && status < 500) {
        final modeLabel = _store.proxyAddress.trim().isNotEmpty
            ? '代理 (${_store.proxyAddress})'
            : '分流 ${_store.bikaChannel}';
        return (
          ok: true,
          latencyMs: sw.elapsedMilliseconds,
          message: '哔咔服务器连通正常 · $modeLabel · ${sw.elapsedMilliseconds} ms',
        );
      }
      return (
        ok: false,
        latencyMs: null,
        message: '哔咔服务器响应异常 (HTTP $status)',
      );
    } catch (e) {
      return (
        ok: false,
        latencyMs: null,
        message: '哔咔连通性检测失败：$e',
      );
    }
  }

  dynamic _unwrapResponse(dynamic rawBody, {int? statusCode}) {
    final Map<String, dynamic> envelope;
    if (rawBody is Map<String, dynamic>) {
      envelope = rawBody;
    } else if (rawBody is Map) {
      envelope = Map<String, dynamic>.from(rawBody);
    } else if (rawBody is String) {
      final trimmed = rawBody.trim();
      if (trimmed.isEmpty) {
        if (statusCode == 401) {
          throw const BikaApiException('哔咔登录已失效，请重新登录', statusCode: 401);
        }
        throw BikaApiException('哔咔接口返回为空 (HTTP ${statusCode ?? 0})', statusCode: statusCode);
      }
      final dynamic decoded;
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        throw BikaApiException(
          '哔咔接口返回非 JSON 响应 (HTTP ${statusCode ?? 0})',
          statusCode: statusCode,
        );
      }
      if (decoded is Map) {
        envelope = Map<String, dynamic>.from(decoded);
      } else {
        throw BikaApiException('哔咔接口返回格式异常', statusCode: statusCode);
      }
    } else {
      if (statusCode == 401) {
        throw const BikaApiException('哔咔登录已失效，请重新登录', statusCode: 401);
      }
      throw BikaApiException('哔咔接口返回为空', statusCode: statusCode);
    }

    final code = (envelope['code'] as num?)?.toInt() ?? statusCode ?? 0;
    if (code == 401) {
      throw const BikaApiException('哔咔登录已失效，请重新登录', statusCode: 401);
    }
    if (code != 200) {
      final msg = envelope['message']?.toString() ??
          envelope['error']?.toString() ??
          '哔咔请求失败 (code: $code)';
      throw BikaApiException(msg, statusCode: code);
    }

    return envelope['data'];
  }

  Future<String> signIn({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || password.isEmpty) {
      throw const BikaApiException('请输入哔咔账号与密码');
    }
    final data = await post(
      'auth/sign-in',
      body: {
        'email': trimmedEmail,
        'password': password,
      },
    );
    final token = data is Map ? (data['token'] ?? '').toString().trim() : '';
    if (token.isEmpty) {
      throw const BikaApiException('哔咔登录失败：未返回 Token');
    }
    await _store.setBikaAuth(token: token, email: trimmedEmail);
    try {
      await fetchProfile();
    } catch (_) {
      // Login token already succeeded; profile display name can refresh later.
    }
    return token;
  }

  Future<BikaUserProfile> fetchProfile() async {
    final data = await get('users/profile');
    final rawUser = data is Map ? data['user'] : null;
    if (rawUser is! Map) {
      throw const BikaApiException('无法解析哔咔用户信息');
    }
    final user = Map<String, dynamic>.from(rawUser);
    final avatar = user['avatar'] is Map
        ? Map<String, dynamic>.from(user['avatar'] as Map)
        : const <String, dynamic>{};
    final name = (user['name'] ?? '').toString().trim();
    final email = (user['email'] ?? _store.bikaEmail).toString().trim();
    if (name.isNotEmpty) {
      await _store.setBikaAuth(
        token: _store.bikaToken,
        email: email,
        nickname: name,
      );
    }
    return BikaUserProfile(
      id: (user['_id'] ?? '').toString(),
      name: name.isNotEmpty ? name : email,
      email: email,
      level: (user['level'] as num?)?.toInt() ?? 0,
      exp: (user['exp'] as num?)?.toInt() ?? 0,
      slogan: (user['slogan'] ?? '').toString(),
      isPunched: user['isPunched'] == true,
      avatarUrl: resolveConfiguredImageUrl(
        avatar['fileServer']?.toString(),
        avatar['path']?.toString(),
      ),
    );
  }

  Future<String> punchIn() async {
    final data = await post('users/punch-in');
    final res = data is Map && data['res'] is Map
        ? Map<String, dynamic>.from(data['res'] as Map)
        : const <String, dynamic>{};
    final status = (res['status'] ?? '').toString().toLowerCase();
    if (status == 'ok') {
      return '每日打卡成功';
    }
    if (status == 'already') {
      return '今日已完成打卡';
    }
    return '打卡请求已提交';
  }

  Future<void> signOut() async {
    await _store.clearBikaAuth();
  }
}
