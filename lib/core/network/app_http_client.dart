import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'eh_network_accelerator.dart';

/// Shared Dio HTTP client supporting optional proxy, TLS compatibility,
/// E-Hentai/ExHentai built-in hosts + Domain Fronting + DoH acceleration,
/// and PicACG (Bika) direct shunt IP routing.
class AppHttpClient {
  AppHttpClient({
    String? proxyAddress,
    bool allowBadCertificates = true,
    bool ehEnableAcceleration = false,
    bool ehDomainFronting = true,
    bool ehEnableDoh = true,
    String bikaChannel = '2',
    EhNetworkAccelerator? ehAccelerator,
  }) : _proxyAddress = proxyAddress?.trim() ?? '',
       _allowBadCertificates = allowBadCertificates,
       _ehEnableAcceleration = ehEnableAcceleration,
       _ehDomainFronting = ehDomainFronting,
       _ehEnableDoh = ehEnableDoh,
       _bikaChannel = bikaChannel.trim().isEmpty ? '2' : bikaChannel.trim(),
       ehAccelerator = ehAccelerator ?? EhNetworkAccelerator() {
    _dio = _createDio();
  }

  final EhNetworkAccelerator ehAccelerator;

  static const List<String> defaultBikaShuntIps = [
    '104.21.235.3',
    '104.21.235.4',
    '172.67.194.19',
    '172.67.80.1',
    '104.19.53.76',
    '104.21.91.145',
    '172.67.7.24',
    '104.20.180.50',
    '104.20.181.50',
    '104.22.64.159',
  ];

  late Dio _dio;
  String _proxyAddress;
  bool _allowBadCertificates;
  bool _ehEnableAcceleration;
  bool _ehDomainFronting;
  bool _ehEnableDoh;
  String _bikaChannel;
  List<String> _bikaShuntIps = List<String>.from(defaultBikaShuntIps);
  String? _preferredBikaShuntIp;
  final Map<String, DateTime> _failedBikaShuntIps = {};

  Dio get dio => _dio;
  String get proxyAddress => _proxyAddress;
  bool get allowBadCertificates => _allowBadCertificates;
  bool get ehEnableAcceleration => _ehEnableAcceleration;
  bool get ehDomainFronting => _ehDomainFronting;
  bool get ehEnableDoh => _ehEnableDoh;
  String get bikaChannel => _bikaChannel;
  List<String> get bikaShuntIps => List.unmodifiable(_bikaShuntIps);

  EhNetworkMode get effectiveEhNetworkMode =>
      EhNetworkAccelerator.resolveEffectiveMode(
        proxyAddress: _proxyAddress,
        enableAcceleration: _ehEnableAcceleration,
      );

  static bool isBikaHost(String host) {
    final normalized = host.trim().toLowerCase();
    return normalized == 'picacomic.com' ||
        normalized.endsWith('.picacomic.com') ||
        normalized == 'wikawika.xyz' ||
        normalized.endsWith('.wikawika.xyz') ||
        normalized == 'tipatipa.xyz' ||
        normalized.endsWith('.tipatipa.xyz') ||
        normalized == 'diwodiwo.xyz' ||
        normalized.endsWith('.diwodiwo.xyz');
  }

  void updateBikaShuntIps(List<String> ips) {
    final clean = <String>[];
    final seen = <String>{};
    for (final raw in [...ips, ...defaultBikaShuntIps]) {
      final ip = raw.trim();
      if (ip.isEmpty) continue;
      if (InternetAddress.tryParse(ip) != null && seen.add(ip)) {
        clean.add(ip);
      }
    }
    if (clean.isNotEmpty) {
      _bikaShuntIps = clean;
      _failedBikaShuntIps.clear();
    }
  }

  void updateConfig({
    String? proxyAddress,
    bool? allowBadCertificates,
    bool? ehEnableAcceleration,
    bool? ehDomainFronting,
    bool? ehEnableDoh,
    String? bikaChannel,
  }) {
    final nextProxy = proxyAddress?.trim() ?? _proxyAddress;
    final nextBadCert = allowBadCertificates ?? _allowBadCertificates;
    final nextAccel = ehEnableAcceleration ?? _ehEnableAcceleration;
    final nextFronting = ehDomainFronting ?? _ehDomainFronting;
    final nextDoh = ehEnableDoh ?? _ehEnableDoh;
    final nextBikaChannel = (bikaChannel != null && bikaChannel.trim().isNotEmpty)
        ? bikaChannel.trim()
        : _bikaChannel;

    if (nextProxy == _proxyAddress &&
        nextBadCert == _allowBadCertificates &&
        nextAccel == _ehEnableAcceleration &&
        nextFronting == _ehDomainFronting &&
        nextDoh == _ehEnableDoh &&
        nextBikaChannel == _bikaChannel) {
      return;
    }

    final adapterNeedsRebuild =
        nextProxy != _proxyAddress || nextBadCert != _allowBadCertificates;

    _proxyAddress = nextProxy;
    _allowBadCertificates = nextBadCert;
    _ehEnableAcceleration = nextAccel;
    _ehDomainFronting = nextFronting;
    _ehEnableDoh = nextDoh;
    _bikaChannel = nextBikaChannel;

    // Only replace IOHttpClientAdapter when proxy or certificate policy changes;
    // dynamic connectionFactory already reads acceleration/fronting/DoH/Bika channel
    // per connection, and leaving in-flight HttpClient instances untouched prevents
    // `StateError: Client is closed` / aborted response headers on concurrent image loads.
    if (adapterNeedsRebuild && _dio.httpClientAdapter is IOHttpClientAdapter) {
      _dio.httpClientAdapter = _buildIoAdapter();
    }
  }

  Future<List<EhAccelerationProbeResult>> probeEhAcceleration({
    void Function(EhAccelerationProbeResult result)? onProgress,
  }) {
    return ehAccelerator.probeCoreDomains(
      proxyAddress: _proxyAddress,
      enableAcceleration: _ehEnableAcceleration,
      domainFronting: _ehDomainFronting,
      enableDoh: _ehEnableDoh,
      dio: null,
      onProgress: onProgress,
    );
  }

  Dio _createDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 15),
        validateStatus: (status) => status != null && status < 500,
      ),
    );

    dio.httpClientAdapter = _buildIoAdapter();
    return dio;
  }

  IOHttpClientAdapter _buildIoAdapter() {
    return IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.idleTimeout = const Duration(seconds: 15);
        if (_allowBadCertificates) {
          client.badCertificateCallback = (cert, host, port) => true;
        }
        if (_proxyAddress.isNotEmpty) {
          final normalized = _normalizeProxy(_proxyAddress);
          client.findProxy = (uri) => 'PROXY $normalized; DIRECT';
        } else {
          client.findProxy = (uri) => 'DIRECT';
          client.connectionFactory = _customConnectionFactory;
        }
        return client;
      },
    );
  }

  ConnectionTask<Socket> _startCancellableConnection(
    Future<Socket> Function(bool Function() isCancelled) connect,
  ) {
    var cancelled = false;
    final socketFuture = () async {
      final socket = await connect(() => cancelled);
      if (cancelled) {
        socket.destroy();
        throw const SocketException('Connection cancelled');
      }
      return socket;
    }();
    return ConnectionTask.fromSocket(socketFuture, () {
      cancelled = true;
    });
  }

  Future<ConnectionTask<Socket>> _customConnectionFactory(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) {
    final port = uri.port > 0
        ? uri.port
        : (uri.scheme == 'https' ? 443 : 80);

    if (proxyHost != null && proxyHost.isNotEmpty) {
      return Socket.startConnect(proxyHost, proxyPort ?? port);
    }

    if (isBikaHost(uri.host)) {
      return Future.value(
        _startCancellableConnection(
          (isCancelled) => _connectBikaSocket(
            uri,
            port,
            isCancelled: isCancelled,
          ),
        ),
      );
    }

    if (_ehEnableAcceleration &&
        EhNetworkAccelerator.isAcceleratedHost(uri.host)) {
      return Future.value(
        _startCancellableConnection(
          (isCancelled) => _connectAcceleratedSocket(
            uri,
            port,
            isCancelled: isCancelled,
          ),
        ),
      );
    }

    if (_ehEnableAcceleration &&
        _ehEnableDoh &&
        EhNetworkAccelerator.isHathHost(uri.host)) {
      return Future.value(
        _startCancellableConnection(
          (isCancelled) => _connectHathSocket(
            uri,
            port,
            isCancelled: isCancelled,
          ),
        ),
      );
    }

    if (uri.scheme == 'https') {
      return SecureSocket.startConnect(
        uri.host,
        port,
        onBadCertificate: _allowBadCertificates ? (_) => true : null,
      );
    }
    return Socket.startConnect(uri.host, port);
  }

  List<String> _orderedBikaShuntCandidates() {
    final now = DateTime.now();
    _failedBikaShuntIps.removeWhere((_, exp) => !exp.isAfter(now));
    final seen = <String>{};
    final ordered = <String>[];
    void add(String? ip) {
      if (ip == null || ip.isEmpty) return;
      if (seen.add(ip)) ordered.add(ip);
    }

    final preferred = _preferredBikaShuntIp;
    if (preferred != null && !_failedBikaShuntIps.containsKey(preferred)) {
      add(preferred);
    }
    for (final ip in _bikaShuntIps) {
      if (!_failedBikaShuntIps.containsKey(ip)) {
        add(ip);
      }
    }
    for (final ip in _bikaShuntIps) {
      add(ip);
    }
    return ordered;
  }

  Future<Socket> _connectBikaSocket(
    Uri uri,
    int port, {
    bool Function()? isCancelled,
  }) async {
    final host = uri.host;
    final preferShuntFirst = _bikaChannel != '1';
    Object? lastError;

    Future<Socket> connectDirectHost() async {
      if (isCancelled?.call() == true) {
        throw const SocketException('Connection cancelled');
      }
      if (uri.scheme == 'https') {
        return SecureSocket.connect(
          host,
          port,
          onBadCertificate: _allowBadCertificates ? (_) => true : null,
          timeout: const Duration(seconds: 6),
        ).timeout(const Duration(seconds: 6));
      }
      return Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 6),
      ).timeout(const Duration(seconds: 6));
    }

    Future<Socket?> tryShunts() async {
      for (final ip in _orderedBikaShuntCandidates()) {
        if (isCancelled?.call() == true) {
          throw const SocketException('Connection cancelled');
        }
        Socket? raw;
        try {
          raw = await Socket.connect(
            ip,
            port,
            timeout: const Duration(seconds: 4),
          ).timeout(const Duration(seconds: 4));
          if (isCancelled?.call() == true) {
            raw.destroy();
            throw const SocketException('Connection cancelled');
          }
          if (uri.scheme == 'https') {
            final sec = await SecureSocket.secure(
              raw,
              host: host,
              onBadCertificate: _allowBadCertificates ? (_) => true : null,
            ).timeout(const Duration(seconds: 5));
            _preferredBikaShuntIp = ip;
            _failedBikaShuntIps.remove(ip);
            return sec;
          }
          _preferredBikaShuntIp = ip;
          _failedBikaShuntIps.remove(ip);
          return raw;
        } catch (e) {
          lastError = e;
          raw?.destroy();
          if (isCancelled?.call() == true) {
            throw const SocketException('Connection cancelled');
          }
          if (_preferredBikaShuntIp == ip) {
            _preferredBikaShuntIp = null;
          }
          _failedBikaShuntIps[ip] = DateTime.now().add(
            const Duration(minutes: 5),
          );
        }
      }
      return null;
    }

    if (!preferShuntFirst) {
      try {
        return await connectDirectHost();
      } catch (e) {
        lastError = e;
        if (isCancelled?.call() == true) rethrow;
        final shunted = await tryShunts();
        if (shunted != null) return shunted;
        rethrow;
      }
    }

    final shunted = await tryShunts();
    if (shunted != null) return shunted;

    try {
      return await connectDirectHost();
    } catch (e) {
      throw lastError ?? e;
    }
  }

  Future<Socket> _connectHathSocket(
    Uri uri,
    int port, {
    bool Function()? isCancelled,
  }) async {
    final host = uri.host;
    final dohIps = await ehAccelerator.resolveViaDoh(host);
    for (final ip in dohIps) {
      if (isCancelled?.call() == true) {
        throw const SocketException('Connection cancelled');
      }
      Socket? raw;
      try {
        raw = await Socket.connect(
          ip,
          port,
          timeout: const Duration(seconds: 5),
        ).timeout(const Duration(seconds: 5));
        if (isCancelled?.call() == true) {
          raw.destroy();
          throw const SocketException('Connection cancelled');
        }
        if (uri.scheme == 'https') {
          return await SecureSocket.secure(
            raw,
            host: host,
            onBadCertificate: _allowBadCertificates ? (_) => true : null,
          ).timeout(const Duration(seconds: 5));
        }
        return raw;
      } catch (_) {
        raw?.destroy();
      }
    }

    if (isCancelled?.call() == true) {
      throw const SocketException('Connection cancelled');
    }
    if (uri.scheme == 'https') {
      return SecureSocket.connect(
        host,
        port,
        onBadCertificate: _allowBadCertificates ? (_) => true : null,
        timeout: const Duration(seconds: 8),
      ).timeout(const Duration(seconds: 8));
    }
    return Socket.connect(
      host,
      port,
      timeout: const Duration(seconds: 8),
    ).timeout(const Duration(seconds: 8));
  }

  Future<Socket> _connectAcceleratedSocket(
    Uri uri,
    int port, {
    bool Function()? isCancelled,
  }) async {
    final host = uri.host;
    final candidates = await ehAccelerator.resolveCandidates(
      host,
      allowDoh: _ehEnableDoh,
    );

    Object? lastError;
    for (final ip in candidates) {
      if (isCancelled?.call() == true) {
        throw const SocketException('Connection cancelled');
      }
      try {
        if (uri.scheme == 'https') {
          if (_ehDomainFronting) {
            try {
              final addr = InternetAddress.tryParse(ip);
              final socket = await SecureSocket.connect(
                addr ?? ip,
                port,
                onBadCertificate: (_) => true,
                timeout: const Duration(seconds: 5),
              ).timeout(const Duration(seconds: 5));
              ehAccelerator.setPreferredIp(host, ip);
              return socket;
            } on HandshakeException {
              if (isCancelled?.call() == true) {
                throw const SocketException('Connection cancelled');
              }
              // Some CDN nodes reject an empty SNI ClientHello; retry the same
              // optimized IP with host SNI before marking it unreachable.
              Socket? raw;
              try {
                raw = await Socket.connect(
                  ip,
                  port,
                  timeout: const Duration(seconds: 5),
                ).timeout(const Duration(seconds: 5));
                final secure = await SecureSocket.secure(
                  raw,
                  host: host,
                  onBadCertificate: (_) => true,
                ).timeout(const Duration(seconds: 5));
                ehAccelerator.setPreferredIp(host, ip);
                return secure;
              } catch (e) {
                raw?.destroy();
                rethrow;
              }
            }
          } else {
            Socket? raw;
            try {
              raw = await Socket.connect(
                ip,
                port,
                timeout: const Duration(seconds: 5),
              ).timeout(const Duration(seconds: 5));
              final secure = await SecureSocket.secure(
                raw,
                host: host,
                onBadCertificate: _allowBadCertificates ? (_) => true : null,
              ).timeout(const Duration(seconds: 5));
              ehAccelerator.setPreferredIp(host, ip);
              return secure;
            } catch (_) {
              raw?.destroy();
              rethrow;
            }
          }
        } else {
          final socket = await Socket.connect(
            ip,
            port,
            timeout: const Duration(seconds: 5),
          ).timeout(const Duration(seconds: 5));
          ehAccelerator.setPreferredIp(host, ip);
          return socket;
        }
      } catch (e) {
        lastError = e;
        if (isCancelled?.call() == true) rethrow;
        ehAccelerator.recordFailure(host, ip);
      }
    }

    if (isCancelled?.call() == true) {
      throw const SocketException('Connection cancelled');
    }

    // Fallback to standard host connection if all accelerated IPs fail.
    try {
      if (uri.scheme == 'https') {
        return await SecureSocket.connect(
          host,
          port,
          onBadCertificate: _allowBadCertificates ? (_) => true : null,
          timeout: const Duration(seconds: 8),
        ).timeout(const Duration(seconds: 8));
      }
      return await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 8),
      ).timeout(const Duration(seconds: 8));
    } catch (e) {
      throw lastError ?? e;
    }
  }

  static String _normalizeProxy(String raw) {
    var clean = raw.trim();
    clean = clean.replaceFirst(
      RegExp(r'^(?:https?|socks[45]?h?)://', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(RegExp(r'/+$'), '');
    return clean;
  }

  Future<Response<T>> getWithRetry<T>(
    String url, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    int maxRetries = 2,
    CancelToken? cancelToken,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        return await _dio.get<T>(
          url,
          queryParameters: queryParameters,
          options: options,
          cancelToken: cancelToken,
        );
      } catch (e) {
        lastError = e;
        if (cancelToken?.isCancelled == true || attempt == maxRetries) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
      }
    }
    throw lastError ??
        DioException(
          requestOptions: RequestOptions(path: url),
          error: 'Unknown network error',
        );
  }
}
