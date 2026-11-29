import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

enum EhNetworkMode {
  proxy('代理优先'),
  accelerated('直连加速'),
  direct('系统直连');

  const EhNetworkMode(this.label);
  final String label;
}

class EhAccelerationProbeResult {
  const EhAccelerationProbeResult({
    required this.host,
    required this.label,
    required this.mode,
    this.resolvedIp,
    this.latencyMs,
    this.errorMessage,
  });

  final String host;
  final String label;
  final EhNetworkMode mode;
  final String? resolvedIp;
  final int? latencyMs;
  final String? errorMessage;

  bool get isReachable => latencyMs != null;
}

class _DohCacheEntry {
  const _DohCacheEntry({
    required this.ips,
    required this.expiresAt,
  });

  final List<String> ips;
  final DateTime expiresAt;
}

class _FailedIpEntry {
  const _FailedIpEntry({
    required this.expiresAt,
  });

  final DateTime expiresAt;
}

/// Built-in optimized IP mapping, Domain Fronting, and DoH fallback resolver
/// for E-Hentai / ExHentai / Forums / Thumbnail CDN domains.
class EhNetworkAccelerator {
  static const Map<String, List<String>> builtInHosts = {
    'e-hentai.org': [
      '172.66.132.196',
      '172.66.140.62',
      '104.20.18.168',
      '104.20.19.168',
      '172.67.2.238',
    ],
    'api.e-hentai.org': [
      '172.66.132.196',
      '172.66.140.62',
      '104.20.18.168',
      '104.20.19.168',
      '172.67.2.238',
    ],
    'repo.e-hentai.org': [
      '172.66.132.196',
      '172.66.140.62',
      '104.20.18.168',
      '104.20.19.168',
      '172.67.2.238',
    ],
    'forums.e-hentai.org': [
      '172.66.132.196',
      '172.66.140.62',
      '104.20.18.168',
      '104.20.19.168',
    ],
    'ehgt.org': [
      '185.132.132.79',
      '62.112.8.152',
      '185.132.132.76',
    ],
    'ul.ehgt.org': [
      '94.100.24.82',
      '94.100.24.72',
    ],
    'upld.e-hentai.org': [
      '89.149.221.236',
      '95.211.208.236',
    ],
    'exhentai.org': [
      '178.175.128.251',
      '178.175.128.252',
      '178.175.128.253',
      '178.175.128.254',
      '178.175.129.251',
      '178.175.129.252',
      '178.175.129.253',
      '178.175.129.254',
      '178.175.132.19',
      '178.175.132.20',
      '178.175.132.21',
      '178.175.132.22',
    ],
    's.exhentai.org': [
      '178.175.129.253',
      '178.175.129.254',
      '178.175.128.253',
      '178.175.128.254',
      '178.175.132.21',
      '178.175.132.22',
    ],
    'upld.exhentai.org': [
      '178.175.132.22',
      '178.175.129.254',
      '178.175.128.254',
    ],
  };

  static const List<(String host, String label)> coreProbeTargets = [
    ('e-hentai.org', 'E-Hentai 主站'),
    ('exhentai.org', 'ExHentai 里站'),
    ('forums.e-hentai.org', '论坛登录'),
    ('ehgt.org', '缩略图 CDN'),
    ('api.e-hentai.org', 'E-Hentai API'),
  ];

  static const List<String> _dohEndpoints = [
    'https://223.5.5.5/resolve',
    'https://1.1.1.1/dns-query',
  ];

  static const Duration _dohTtl = Duration(minutes: 10);
  static const Duration _failureTtl = Duration(minutes: 5);

  final Map<String, String> _pinnedIps = {};
  final Map<String, String> _preferredIps = {};
  final Map<String, _DohCacheEntry> _dohCache = {};
  final Map<String, Map<String, _FailedIpEntry>> _failedIps = {};
  Dio? _ownedDohDio;

  static bool isAcceleratedHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    if (builtInHosts.containsKey(normalized)) return true;
    return normalized.endsWith('.e-hentai.org') ||
        normalized.endsWith('.exhentai.org') ||
        normalized.endsWith('.ehgt.org');
  }

  static bool isHathHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return normalized == 'hath.network' || normalized.endsWith('.hath.network');
  }

  static EhNetworkMode resolveEffectiveMode({
    required String proxyAddress,
    required bool enableAcceleration,
  }) {
    if (proxyAddress.trim().isNotEmpty) {
      return EhNetworkMode.proxy;
    }
    return enableAcceleration
        ? EhNetworkMode.accelerated
        : EhNetworkMode.direct;
  }

  static List<String> lookupBuiltInIps(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return const [];
    final exact = builtInHosts[normalized];
    if (exact != null) return List<String>.unmodifiable(exact);
    if (normalized.endsWith('.exhentai.org')) {
      return List<String>.unmodifiable(builtInHosts['exhentai.org']!);
    }
    if (normalized.endsWith('.ehgt.org')) {
      return List<String>.unmodifiable(builtInHosts['ehgt.org']!);
    }
    if (normalized.endsWith('.e-hentai.org')) {
      return List<String>.unmodifiable(builtInHosts['e-hentai.org']!);
    }
    return const [];
  }

  static List<String> parseDohJson(dynamic raw) {
    Map<String, dynamic>? root;
    if (raw is Map<String, dynamic>) {
      root = raw;
    } else if (raw is Map) {
      root = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        root = decoded is Map ? Map<String, dynamic>.from(decoded) : null;
      } catch (_) {
        root = null;
      }
    } else {
      root = null;
    }
    if (root == null) return const [];

    final answers = root['Answer'];
    if (answers is! List) return const [];

    final seen = <String>{};
    final result = <String>[];
    for (final entry in answers) {
      if (entry is! Map) continue;
      final type = entry['type'];
      final typeInt = type is int ? type : int.tryParse('$type');
      if (typeInt != 1) continue;
      final data = (entry['data'] ?? '').toString().trim();
      final parsed = InternetAddress.tryParse(data);
      if (parsed == null || parsed.type != InternetAddressType.IPv4) continue;
      if (seen.add(data)) {
        result.add(data);
      }
    }
    return result;
  }

  String? pinnedIpFor(String host) => _pinnedIps[host.trim().toLowerCase()];

  Map<String, String> get pinnedIps =>
      Map<String, String>.unmodifiable(_pinnedIps);

  void setPinnedIp(String host, String? ip) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return;
    final cleanIp = ip?.trim() ?? '';
    if (cleanIp.isEmpty) {
      _pinnedIps.remove(normalized);
      return;
    }
    _pinnedIps[normalized] = cleanIp;
    _preferredIps[normalized] = cleanIp;
    _failedIps[normalized]?.remove(cleanIp);
  }

  void loadPinnedIps(Map<String, String> pinned) {
    _pinnedIps.clear();
    for (final entry in pinned.entries) {
      final h = entry.key.trim().toLowerCase();
      final ip = entry.value.trim();
      if (h.isNotEmpty && ip.isNotEmpty) {
        _pinnedIps[h] = ip;
      }
    }
  }

  String? preferredIpFor(String host) =>
      _pinnedIps[host.trim().toLowerCase()] ??
      _preferredIps[host.trim().toLowerCase()];

  void setPreferredIp(String host, String ip) {
    final normalized = host.trim().toLowerCase();
    final trimmedIp = ip.trim();
    if (normalized.isEmpty || trimmedIp.isEmpty) return;
    _preferredIps[normalized] = trimmedIp;
    _failedIps[normalized]?.remove(trimmedIp);
  }

  void recordFailure(String host, String ip) {
    final normalized = host.trim().toLowerCase();
    final trimmedIp = ip.trim();
    if (normalized.isEmpty || trimmedIp.isEmpty) return;
    if (_preferredIps[normalized] == trimmedIp) {
      _preferredIps.remove(normalized);
    }
    final bucket = _failedIps.putIfAbsent(normalized, () => {});
    bucket[trimmedIp] = _FailedIpEntry(expiresAt: DateTime.now().add(_failureTtl));
  }

  void clearCache() {
    _preferredIps.clear();
    _dohCache.clear();
    _failedIps.clear();
  }

  Future<List<String>> resolveViaDoh(String host, {Dio? dio}) async {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return const [];

    final now = DateTime.now();
    final cached = _dohCache[normalized];
    if (cached != null && cached.expiresAt.isAfter(now)) {
      return cached.ips;
    }

    final client =
        dio ??
        (_ownedDohDio ??= Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 4),
            receiveTimeout: const Duration(seconds: 4),
            sendTimeout: const Duration(seconds: 4),
            validateStatus: (s) => s != null && s < 500,
          ),
        ));

    for (final endpoint in _dohEndpoints) {
      try {
        final resp = await client.get<dynamic>(
          endpoint,
          queryParameters: {
            'name': normalized,
            'type': 'A',
          },
          options: Options(
            headers: const {'Accept': 'application/dns-json'},
          ),
        );
        if ((resp.statusCode ?? 0) >= 200 && (resp.statusCode ?? 0) < 300) {
          final ips = parseDohJson(resp.data);
          if (ips.isNotEmpty) {
            _dohCache[normalized] = _DohCacheEntry(
              ips: ips,
              expiresAt: now.add(_dohTtl),
            );
            return ips;
          }
        }
      } catch (_) {
        // Try next DoH resolver.
      }
    }
    return const [];
  }

  Future<List<String>> resolveCandidates(
    String host, {
    bool allowDoh = true,
    Dio? dio,
  }) async {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return const [];

    final now = DateTime.now();
    final failedMap = _failedIps[normalized];
    failedMap?.removeWhere((_, entry) => !entry.expiresAt.isAfter(now));

    bool isFailed(String ip) => failedMap?.containsKey(ip) ?? false;

    final pinned = _pinnedIps[normalized];
    final preferred = _preferredIps[normalized];
    final builtIn = lookupBuiltInIps(normalized);
    final healthyBuiltIn = builtIn.where((ip) => !isFailed(ip)).toList();
    final failedBuiltIn = builtIn.where(isFailed).toList();

    var dohIps = const <String>[];
    if (allowDoh && (healthyBuiltIn.isEmpty || (preferred == null && pinned == null))) {
      dohIps = await resolveViaDoh(normalized, dio: dio);
    }
    final healthyDoh = dohIps.where((ip) => !isFailed(ip)).toList();
    final failedDoh = dohIps.where(isFailed).toList();

    final seen = <String>{};
    final ordered = <String>[];
    void addUnique(String? ip) {
      if (ip == null || ip.isEmpty) return;
      if (seen.add(ip)) ordered.add(ip);
    }

    if (pinned != null && !isFailed(pinned)) {
      addUnique(pinned);
    }
    if (preferred != null && !isFailed(preferred)) {
      addUnique(preferred);
    }
    for (final ip in healthyBuiltIn) {
      addUnique(ip);
    }
    for (final ip in healthyDoh) {
      addUnique(ip);
    }
    if (pinned != null && isFailed(pinned)) {
      addUnique(pinned);
    }
    for (final ip in failedBuiltIn) {
      addUnique(ip);
    }
    for (final ip in failedDoh) {
      addUnique(ip);
    }
    return ordered;
  }

  Future<({String ip, int? ms, String? err})> _probeSingleIp(
    String host,
    String ip, {
    required bool domainFronting,
  }) async {
    final sw = Stopwatch()..start();
    try {
      if (domainFronting) {
        try {
          final addr = InternetAddress.tryParse(ip) ?? ip;
          final sock = await SecureSocket.connect(
            addr,
            443,
            onBadCertificate: (_) => true,
            timeout: const Duration(seconds: 4),
          ).timeout(const Duration(seconds: 4));
          sock.destroy();
        } on HandshakeException {
          Socket? raw;
          try {
            raw = await Socket.connect(
              ip,
              443,
              timeout: const Duration(seconds: 4),
            ).timeout(const Duration(seconds: 4));
            final sec = await SecureSocket.secure(
              raw,
              host: host,
              onBadCertificate: (_) => true,
            ).timeout(const Duration(seconds: 4));
            sec.destroy();
          } catch (_) {
            raw?.destroy();
            rethrow;
          }
        }
      } else {
        Socket? raw;
        try {
          raw = await Socket.connect(
            ip,
            443,
            timeout: const Duration(seconds: 4),
          ).timeout(const Duration(seconds: 4));
          final sec = await SecureSocket.secure(
            raw,
            host: host,
            onBadCertificate: (_) => true,
          ).timeout(const Duration(seconds: 4));
          sec.destroy();
        } catch (_) {
          raw?.destroy();
          rethrow;
        }
      }
      sw.stop();
      return (ip: ip, ms: sw.elapsedMilliseconds, err: null as String?);
    } catch (e) {
      recordFailure(host, ip);
      return (ip: ip, ms: null as int?, err: e.toString());
    }
  }

  Future<
    List<({String ip, int? latencyMs, String source, String? errorMessage})>
  >
  probeHostCandidates(
    String host, {
    required bool domainFronting,
    required bool enableDoh,
    Dio? dio,
    void Function(
      ({String ip, int? latencyMs, String source, String? errorMessage}) result,
    )?
    onProgress,
  }) async {
    final normalized = host.trim().toLowerCase();
    final builtInSet = lookupBuiltInIps(normalized).toSet();
    final pinned = _pinnedIps[normalized];
    final candidates = await resolveCandidates(
      normalized,
      allowDoh: enableDoh,
      dio: dio,
    );
    if (candidates.isEmpty) return const [];

    String sourceFor(String ip) {
      if (pinned == ip) return '手动固定';
      if (builtInSet.contains(ip)) return '内置优选';
      return 'DoH 解析';
    }

    final results = List<
      ({String ip, int? latencyMs, String source, String? errorMessage})?
    >.filled(candidates.length, null);

    await Future.wait([
      for (var i = 0; i < candidates.length; i++)
        () async {
          final ip = candidates[i];
          final outcome = await _probeSingleIp(
            normalized,
            ip,
            domainFronting: domainFronting,
          );
          final entry = (
            ip: outcome.ip,
            latencyMs: outcome.ms,
            source: sourceFor(ip),
            errorMessage: outcome.err,
          );
          results[i] = entry;
          onProgress?.call(entry);
        }(),
    ]);

    return results
        .whereType<
          ({String ip, int? latencyMs, String source, String? errorMessage})
        >()
        .toList();
  }

  Future<EhAccelerationProbeResult> probeHost(
    String host, {
    required String label,
    required String proxyAddress,
    required bool enableAcceleration,
    required bool domainFronting,
    required bool enableDoh,
    Dio? dio,
  }) async {
    final mode = resolveEffectiveMode(
      proxyAddress: proxyAddress,
      enableAcceleration: enableAcceleration,
    );

    if (mode != EhNetworkMode.accelerated) {
      final sw = Stopwatch()..start();
      try {
        if (dio != null) {
          await dio.head<void>(
            'https://$host/',
            options: Options(
              sendTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
              followRedirects: false,
              validateStatus: (s) => s != null && s < 500,
            ),
          );
        } else {
          final sock = await SecureSocket.connect(
            host,
            443,
            timeout: const Duration(seconds: 5),
          ).timeout(const Duration(seconds: 5));
          sock.destroy();
        }
        sw.stop();
        return EhAccelerationProbeResult(
          host: host,
          label: label,
          mode: mode,
          latencyMs: sw.elapsedMilliseconds,
        );
      } catch (e) {
        return EhAccelerationProbeResult(
          host: host,
          label: label,
          mode: mode,
          errorMessage: e.toString(),
        );
      }
    }

    final candidates = await resolveCandidates(
      host,
      allowDoh: enableDoh,
      dio: dio,
    );
    if (candidates.isEmpty) {
      return EhAccelerationProbeResult(
        host: host,
        label: label,
        mode: mode,
        errorMessage: '暂无可用候选节点',
      );
    }

    // Probe up to 4 candidate IPs concurrently to find the fastest reachable node.
    final probeSubset = candidates.take(4).toList();
    final outcomes = await Future.wait(
      probeSubset.map(
        (ip) => _probeSingleIp(
          host,
          ip,
          domainFronting: domainFronting,
        ),
      ),
    );

    ({String ip, int? ms, String? err})? best;
    for (final item in outcomes) {
      if (item.ms == null) continue;
      if (best == null || item.ms! < best.ms!) {
        best = item;
      }
    }

    if (best != null && best.ms != null) {
      setPreferredIp(host, best.ip);
      return EhAccelerationProbeResult(
        host: host,
        label: label,
        mode: mode,
        resolvedIp: best.ip,
        latencyMs: best.ms,
      );
    }

    return EhAccelerationProbeResult(
      host: host,
      label: label,
      mode: mode,
      errorMessage: outcomes.isNotEmpty
          ? (outcomes.first.err ?? '连接超时')
          : '连接超时',
    );
  }

  Future<List<EhAccelerationProbeResult>> probeCoreDomains({
    required String proxyAddress,
    required bool enableAcceleration,
    required bool domainFronting,
    required bool enableDoh,
    Dio? dio,
    void Function(EhAccelerationProbeResult result)? onProgress,
  }) async {
    final results = List<EhAccelerationProbeResult?>.filled(
      coreProbeTargets.length,
      null,
    );
    await Future.wait([
      for (var i = 0; i < coreProbeTargets.length; i++)
        () async {
          final target = coreProbeTargets[i];
          final res = await probeHost(
            target.$1,
            label: target.$2,
            proxyAddress: proxyAddress,
            enableAcceleration: enableAcceleration,
            domainFronting: domainFronting,
            enableDoh: enableDoh,
            dio: dio,
          );
          results[i] = res;
          onProgress?.call(res);
        }(),
    ]);
    return results.whereType<EhAccelerationProbeResult>().toList();
  }
}
