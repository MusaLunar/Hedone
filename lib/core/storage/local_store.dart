import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/comic_item.dart';
import '../../domain/models/comic_source.dart';
import '../../domain/models/download_task.dart';
import '../../domain/models/reader_models.dart';

/// Persistent local store for Hedone preferences, auth credentials,
/// multi-folder favorites, reading progress history, search history, and downloads.
class LocalStore extends ChangeNotifier {
  LocalStore({bool inMemoryOnly = false}) : _inMemoryOnly = inMemoryOnly;

  final bool _inMemoryOnly;
  SharedPreferences? _prefs;
  Directory? _supportDir;

  // Theme & UI preferences
  ThemeMode _themeMode = ThemeMode.dark;
  String _themeSeedId = 'celestial_lavender';
  bool _useDynamicColor = false;
  bool _amoledBlack = false;
  double _contrastLevel = 0.0; // 0.0 Standard, 0.5 Medium, 1.0 High
  bool _floatingNavBar = true;
  int _gridColumns = 0; // 0 = Auto, 2..5 = Fixed columns
  SourceScope _exploreScope = SourceScope.all;
  bool _translateEhTags = true;

  // Update & App Lock preferences
  bool _autoCheckUpdate = true;
  String _ignoredUpdateVersion = '';
  bool _appLockEnabled = false;
  String _appLockPinHash = '';
  String _appLockPinSalt = '';
  bool _appLockUseBiometrics = false;
  int _appLockTimeoutSeconds = 0;

  // Reader preferences
  ReaderMode _defaultReaderMode = ReaderMode.webtoon;
  double _readerBrightness = 1.0; // 0.2..1.0 (dimming overlay below 1.0)
  int _readerPreloadCount = 4; // 3..5 upcoming pages
  bool _readerVolumeKeyTurn = true;
  bool _readerEyeCareEnabled = false;
  double _readerEyeCareStrength = 0.35; // 0.1..0.85 warm tint strength
  bool _keepHistory = true;

  // Network & Proxy
  String _proxyAddress = '';
  bool _allowBadCertificates = true;
  bool _ehEnableAcceleration = false;
  bool _ehDomainFronting = true;
  bool _ehEnableDoh = true;
  String _sauceNaoApiKey = '';

  // JMComic settings & auth
  String _jmApiHost = 'www.cdnbtd.cc';
  int _jmImgShunt = 1;
  String _jmImgHost = 'https://cdn-msp.jmapiproxy3.cc';
  String _jmJwtToken = '';
  String _jmAvsCookie = '';
  String _jmUsername = '';

  // Bika (PicACG) settings & auth
  String _bikaToken = '';
  String _bikaEmail = '';
  String _bikaNickname = '';
  String _bikaChannel = '2';
  String _bikaImageQuality = 'original';
  String _bikaApiHost = 'https://picaapi.picacomic.com';
  String _bikaImageHost = '';

  // E-Hentai / ExHentai settings & auth
  bool _ehUseExHentai = false;
  String _ehMemberId = '';
  String _ehPassHash = '';
  String _ehIgneous = '';
  String _ehSk = '';
  int _ehCategoryMask = 0x3ff; // All 10 categories enabled by default
  Map<String, String> _ehPreferredHosts = {};

  // Collections & History
  final List<FavoriteFolder> _folders = [
    const FavoriteFolder(id: 'default', name: '默认收藏', createdAtMs: 0),
  ];
  final List<FavoriteEntry> _favorites = [];
  final Map<String, ReadingProgress> _history = {};
  final List<String> _searchHistory = [];
  final List<DownloadTask> _downloads = [];

  // Getters
  bool get inMemoryOnly => _inMemoryOnly;
  ThemeMode get themeMode => _themeMode;
  String get themeSeedId => _themeSeedId;
  bool get useDynamicColor => _useDynamicColor;
  bool get amoledBlack => _amoledBlack;
  double get contrastLevel => _contrastLevel;
  bool get floatingNavBar => _floatingNavBar;
  int get gridColumns => _gridColumns;
  SourceScope get exploreScope => _exploreScope;
  bool get translateEhTags => _translateEhTags;

  bool get autoCheckUpdate => _autoCheckUpdate;
  String get ignoredUpdateVersion => _ignoredUpdateVersion;
  bool get appLockEnabled => _appLockEnabled;
  bool get hasAppLockPin => _appLockPinHash.isNotEmpty;
  bool get appLockUseBiometrics => _appLockUseBiometrics;
  int get appLockTimeoutSeconds => _appLockTimeoutSeconds;

  ReaderMode get defaultReaderMode => _defaultReaderMode;
  double get readerBrightness => _readerBrightness;
  int get readerPreloadCount => _readerPreloadCount;
  bool get readerVolumeKeyTurn => _readerVolumeKeyTurn;
  bool get readerEyeCareEnabled => _readerEyeCareEnabled;
  double get readerEyeCareStrength => _readerEyeCareStrength;
  bool get keepHistory => _keepHistory;

  String get proxyAddress => _proxyAddress;
  bool get allowBadCertificates => _allowBadCertificates;
  bool get ehEnableAcceleration => _ehEnableAcceleration;
  bool get ehDomainFronting => _ehDomainFronting;
  bool get ehEnableDoh => _ehEnableDoh;
  String get sauceNaoApiKey => _sauceNaoApiKey;

  String get jmApiHost => _jmApiHost;
  int get jmImgShunt => _jmImgShunt;
  String get jmImgHost => _jmImgHost;
  String get jmJwtToken => _jmJwtToken;
  String get jmAvsCookie => _jmAvsCookie;
  String get jmUsername => _jmUsername;
  bool get isJmLoggedIn => _jmJwtToken.isNotEmpty || _jmAvsCookie.isNotEmpty;

  String get bikaToken => _bikaToken;
  String get bikaEmail => _bikaEmail;
  String get bikaNickname => _bikaNickname;
  String get bikaChannel => _bikaChannel;
  String get bikaImageQuality => _bikaImageQuality;
  String get bikaApiHost => _bikaApiHost;
  String get bikaImageHost => _bikaImageHost;
  bool get isBikaLoggedIn => _bikaToken.isNotEmpty;

  bool get ehUseExHentai => _ehUseExHentai;
  String get ehMemberId => _ehMemberId;
  String get ehPassHash => _ehPassHash;
  String get ehIgneous => _ehIgneous;
  String get ehSk => _ehSk;
  int get ehCategoryMask => _ehCategoryMask;
  Map<String, String> get ehPreferredHosts => Map.unmodifiable(_ehPreferredHosts);
  bool get isEhLoggedIn => _ehMemberId.isNotEmpty && _ehPassHash.isNotEmpty;

  List<FavoriteFolder> get folders => List.unmodifiable(_folders);
  List<FavoriteEntry> get favorites => List.unmodifiable(_favorites);
  List<ReadingProgress> get historyList {
    final items = _history.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return items;
  }

  List<String> get searchHistory => List.unmodifiable(_searchHistory);
  List<DownloadTask> get downloads {
    final items = List<DownloadTask>.from(_downloads)
      ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    return items;
  }

  Future<void> init() async {
    if (_inMemoryOnly) return;
    _prefs = await SharedPreferences.getInstance();
    _supportDir = await getApplicationSupportDirectory();

    _themeMode = ThemeMode.values.firstWhere(
      (e) => e.name == _prefs?.getString('themeMode'),
      orElse: () => ThemeMode.dark,
    );
    _themeSeedId = _prefs?.getString('themeSeedId') ?? 'celestial_lavender';
    _useDynamicColor = _prefs?.getBool('useDynamicColor') ?? false;
    _amoledBlack = _prefs?.getBool('amoledBlack') ?? false;
    _contrastLevel = (_prefs?.getDouble('contrastLevel') ?? 0.0).clamp(0.0, 1.0);
    _floatingNavBar = _prefs?.getBool('floatingNavBar') ?? true;
    final storedCols = _prefs?.getInt('gridColumns') ?? 0;
    _gridColumns = (storedCols >= 2 && storedCols <= 5) ? storedCols : 0;
    _exploreScope = SourceScope.values.firstWhere(
      (e) => e.name == _prefs?.getString('exploreScope'),
      orElse: () => SourceScope.all,
    );
    _translateEhTags = _prefs?.getBool('translateEhTags') ?? true;

    _autoCheckUpdate = _prefs?.getBool('autoCheckUpdate') ?? true;
    _ignoredUpdateVersion = _prefs?.getString('ignoredUpdateVersion') ?? '';
    _appLockEnabled = _prefs?.getBool('appLockEnabled') ?? false;
    _appLockPinHash = _prefs?.getString('appLockPinHash') ?? '';
    _appLockPinSalt = _prefs?.getString('appLockPinSalt') ?? '';
    _appLockUseBiometrics = _prefs?.getBool('appLockUseBiometrics') ?? false;
    _appLockTimeoutSeconds =
        (_prefs?.getInt('appLockTimeoutSeconds') ?? 0).clamp(0, 3600);

    _defaultReaderMode = ReaderMode.fromString(
      _prefs?.getString('defaultReaderMode'),
    );
    _readerBrightness = _prefs?.getDouble('readerBrightness') ?? 1.0;
    _readerPreloadCount = (_prefs?.getInt('readerPreloadCount') ?? 4).clamp(3, 5);
    _readerVolumeKeyTurn = _prefs?.getBool('readerVolumeKeyTurn') ?? true;
    _readerEyeCareEnabled = _prefs?.getBool('readerEyeCareEnabled') ?? false;
    _readerEyeCareStrength =
        (_prefs?.getDouble('readerEyeCareStrength') ?? 0.35).clamp(0.1, 0.85);
    _keepHistory = _prefs?.getBool('keepHistory') ?? true;

    _proxyAddress = _prefs?.getString('proxyAddress') ?? '';
    _allowBadCertificates = _prefs?.getBool('allowBadCertificates') ?? true;
    _ehEnableAcceleration = _prefs?.getBool('ehEnableAcceleration') ?? false;
    _ehDomainFronting = _prefs?.getBool('ehDomainFronting') ?? true;
    _ehEnableDoh = _prefs?.getBool('ehEnableDoh') ?? true;
    _sauceNaoApiKey = _prefs?.getString('sauceNaoApiKey') ?? '';

    _jmApiHost = _prefs?.getString('jmApiHost') ?? 'www.cdnbtd.cc';
    _jmImgShunt = _prefs?.getInt('jmImgShunt') ?? 1;
    _jmImgHost =
        _prefs?.getString('jmImgHost') ?? 'https://cdn-msp.jmapiproxy3.cc';
    _jmJwtToken = _prefs?.getString('jmJwtToken') ?? '';
    _jmAvsCookie = _prefs?.getString('jmAvsCookie') ?? '';
    _jmUsername = _prefs?.getString('jmUsername') ?? '';

    _bikaToken = _prefs?.getString('bikaToken') ?? '';
    _bikaEmail = _prefs?.getString('bikaEmail') ?? '';
    _bikaNickname = _prefs?.getString('bikaNickname') ?? '';
    _bikaChannel = _prefs?.getString('bikaChannel') ?? '2';
    _bikaImageQuality = _prefs?.getString('bikaImageQuality') ?? 'original';
    _bikaApiHost =
        _prefs?.getString('bikaApiHost') ?? 'https://picaapi.picacomic.com';
    _bikaImageHost = _prefs?.getString('bikaImageHost') ?? '';

    _ehUseExHentai = _prefs?.getBool('ehUseExHentai') ?? false;
    _ehMemberId = _prefs?.getString('ehMemberId') ?? '';
    _ehPassHash = _prefs?.getString('ehPassHash') ?? '';
    _ehIgneous = _prefs?.getString('ehIgneous') ?? '';
    _ehSk = _prefs?.getString('ehSk') ?? '';
    _ehCategoryMask = _prefs?.getInt('ehCategoryMask') ?? 0x3ff;
    final rawPreferredHosts = _prefs?.getString('ehPreferredHosts') ?? '';
    if (rawPreferredHosts.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPreferredHosts);
        if (decoded is Map) {
          _ehPreferredHosts = {
            for (final entry in decoded.entries)
              if (entry.key.toString().trim().isNotEmpty &&
                  entry.value.toString().trim().isNotEmpty)
                entry.key.toString().trim().toLowerCase():
                    entry.value.toString().trim(),
          };
        }
      } catch (_) {
        _ehPreferredHosts = {};
      }
    }

    final searchList = _prefs?.getStringList('searchHistory');
    if (searchList != null) {
      _searchHistory
        ..clear()
        ..addAll(searchList);
    }

    await _loadCollectionsFromDisk();
    notifyListeners();
  }

  Future<void> _loadCollectionsFromDisk() async {
    final dir = _supportDir;
    if (dir == null) return;
    final file = File(p.join(dir.path, 'hedone_data.json'));
    if (!await file.exists()) return;
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;

      final loadedFolders = (decoded['folders'] as List?)
          ?.map((e) => FavoriteFolder.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (loadedFolders != null && loadedFolders.isNotEmpty) {
        _folders
          ..clear()
          ..addAll(loadedFolders);
      }

      final loadedFavs = (decoded['favorites'] as List?)
          ?.map((e) => FavoriteEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (loadedFavs != null) {
        _favorites
          ..clear()
          ..addAll(loadedFavs);
      }

      final loadedHistory = (decoded['history'] as List?)
          ?.map((e) => ReadingProgress.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (loadedHistory != null) {
        _history.clear();
        for (final h in loadedHistory) {
          _history[h.uniqueKey] = h;
        }
      }

      final loadedDownloads = (decoded['downloads'] as List?)
          ?.map((e) => DownloadTask.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (loadedDownloads != null) {
        _downloads
          ..clear()
          ..addAll(loadedDownloads.map((t) => t.status == DownloadStatus.downloading
              ? t.copyWith(status: DownloadStatus.paused)
              : t));
      }
    } catch (_) {
      // Ignore corrupt store file.
    }
  }

  Future<void> _saveCollectionsToDisk() async {
    if (_inMemoryOnly || _supportDir == null) return;
    final file = File(p.join(_supportDir!.path, 'hedone_data.json'));
    final payload = {
      'folders': _folders.map((e) => e.toJson()).toList(),
      'favorites': _favorites.map((e) => e.toJson()).toList(),
      'history': _history.values.map((e) => e.toJson()).toList(),
      'downloads': _downloads.map((e) => e.toJson()).toList(),
    };
    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  // Settings setters
  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _prefs?.setString('themeMode', mode.name);
    notifyListeners();
  }

  Future<void> toggleDarkLightMode(Brightness currentBrightness) async {
    await setThemeMode(
      currentBrightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  Future<void> setThemeSeedId(String id) async {
    _themeSeedId = id;
    await _prefs?.setString('themeSeedId', id);
    notifyListeners();
  }

  Future<void> setUseDynamicColor(bool value) async {
    _useDynamicColor = value;
    await _prefs?.setBool('useDynamicColor', value);
    notifyListeners();
  }

  Future<void> setAutoCheckUpdate(bool value) async {
    _autoCheckUpdate = value;
    await _prefs?.setBool('autoCheckUpdate', value);
    notifyListeners();
  }

  Future<void> setIgnoredUpdateVersion(String version) async {
    final normalized = version.trim().replaceFirst(RegExp(r'^[vV]'), '');
    _ignoredUpdateVersion = normalized;
    if (normalized.isEmpty) {
      await _prefs?.remove('ignoredUpdateVersion');
    } else {
      await _prefs?.setString('ignoredUpdateVersion', normalized);
    }
    notifyListeners();
  }

  Future<void> setAppLockEnabled(bool value) async {
    _appLockEnabled = value;
    await _prefs?.setBool('appLockEnabled', value);
    notifyListeners();
  }

  Future<void> setAppLockUseBiometrics(bool value) async {
    _appLockUseBiometrics = value;
    await _prefs?.setBool('appLockUseBiometrics', value);
    notifyListeners();
  }

  Future<void> setAppLockTimeoutSeconds(int seconds) async {
    _appLockTimeoutSeconds = seconds.clamp(0, 3600);
    await _prefs?.setInt('appLockTimeoutSeconds', _appLockTimeoutSeconds);
    notifyListeners();
  }

  Future<void> setAppLockPin(String pin) async {
    final trimmed = pin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(trimmed)) {
      throw ArgumentError('应用锁密码必须为 4 到 8 位数字');
    }
    final rng = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final salt = saltBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final digest = sha256.convert(utf8.encode('$salt:$trimmed')).toString();
    _appLockPinSalt = salt;
    _appLockPinHash = digest;
    await _prefs?.setString('appLockPinSalt', salt);
    await _prefs?.setString('appLockPinHash', digest);
    notifyListeners();
  }

  bool verifyAppLockPin(String pin) {
    if (_appLockPinHash.isEmpty) return false;
    final trimmed = pin.trim();
    final candidate = sha256
        .convert(utf8.encode('$_appLockPinSalt:$trimmed'))
        .toString();
    if (candidate.length != _appLockPinHash.length) return false;
    var diff = 0;
    for (var i = 0; i < candidate.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ _appLockPinHash.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> clearAppLock() async {
    _appLockEnabled = false;
    _appLockPinHash = '';
    _appLockPinSalt = '';
    _appLockUseBiometrics = false;
    await _prefs?.setBool('appLockEnabled', false);
    await _prefs?.remove('appLockPinHash');
    await _prefs?.remove('appLockPinSalt');
    await _prefs?.setBool('appLockUseBiometrics', false);
    notifyListeners();
  }

  Future<void> setAmoledBlack(bool value) async {
    _amoledBlack = value;
    await _prefs?.setBool('amoledBlack', value);
    notifyListeners();
  }

  Future<void> setContrastLevel(double value) async {
    _contrastLevel = value.clamp(0.0, 1.0);
    await _prefs?.setDouble('contrastLevel', _contrastLevel);
    notifyListeners();
  }

  Future<void> setFloatingNavBar(bool value) async {
    _floatingNavBar = value;
    await _prefs?.setBool('floatingNavBar', value);
    notifyListeners();
  }

  Future<void> setGridColumns(int value) async {
    final normalized = (value >= 2 && value <= 5) ? value : 0;
    _gridColumns = normalized;
    await _prefs?.setInt('gridColumns', normalized);
    notifyListeners();
  }

  Future<void> setExploreScope(SourceScope scope) async {
    _exploreScope = scope;
    await _prefs?.setString('exploreScope', scope.name);
    notifyListeners();
  }

  Future<void> setTranslateEhTags(bool value) async {
    _translateEhTags = value;
    await _prefs?.setBool('translateEhTags', value);
    notifyListeners();
  }

  Future<void> setDefaultReaderMode(ReaderMode mode) async {
    _defaultReaderMode = mode;
    await _prefs?.setString('defaultReaderMode', mode.name);
    notifyListeners();
  }

  Future<void> setReaderBrightness(double value) async {
    _readerBrightness = value.clamp(0.2, 1.0);
    await _prefs?.setDouble('readerBrightness', _readerBrightness);
    notifyListeners();
  }

  Future<void> setReaderPreloadCount(int count) async {
    _readerPreloadCount = count.clamp(3, 5);
    await _prefs?.setInt('readerPreloadCount', _readerPreloadCount);
    notifyListeners();
  }

  Future<void> setReaderVolumeKeyTurn(bool value) async {
    _readerVolumeKeyTurn = value;
    await _prefs?.setBool('readerVolumeKeyTurn', value);
    notifyListeners();
  }

  Future<void> setReaderEyeCareEnabled(bool value) async {
    _readerEyeCareEnabled = value;
    await _prefs?.setBool('readerEyeCareEnabled', value);
    notifyListeners();
  }

  Future<void> setReaderEyeCareStrength(double value) async {
    _readerEyeCareStrength = value.clamp(0.1, 0.85);
    await _prefs?.setDouble('readerEyeCareStrength', _readerEyeCareStrength);
    notifyListeners();
  }

  Future<void> setKeepHistory(bool value) async {
    _keepHistory = value;
    await _prefs?.setBool('keepHistory', value);
    notifyListeners();
  }

  Future<void> setNetworkConfig({
    String? proxyAddress,
    bool? allowBadCertificates,
  }) async {
    if (proxyAddress != null) {
      _proxyAddress = proxyAddress.trim();
      await _prefs?.setString('proxyAddress', _proxyAddress);
    }
    if (allowBadCertificates != null) {
      _allowBadCertificates = allowBadCertificates;
      await _prefs?.setBool('allowBadCertificates', _allowBadCertificates);
    }
    notifyListeners();
  }

  Future<void> setEhAccelerationConfig({
    bool? enableAcceleration,
    bool? domainFronting,
    bool? enableDoh,
  }) async {
    if (enableAcceleration != null) {
      _ehEnableAcceleration = enableAcceleration;
      await _prefs?.setBool('ehEnableAcceleration', _ehEnableAcceleration);
    }
    if (domainFronting != null) {
      _ehDomainFronting = domainFronting;
      await _prefs?.setBool('ehDomainFronting', _ehDomainFronting);
    }
    if (enableDoh != null) {
      _ehEnableDoh = enableDoh;
      await _prefs?.setBool('ehEnableDoh', _ehEnableDoh);
    }
    notifyListeners();
  }

  Future<void> setSauceNaoApiKey(String value) async {
    _sauceNaoApiKey = value.trim();
    await _prefs?.setString('sauceNaoApiKey', _sauceNaoApiKey);
    notifyListeners();
  }

  Future<void> setJmNetwork({
    String? apiHost,
    int? imgShunt,
    String? imgHost,
  }) async {
    if (apiHost != null && apiHost.isNotEmpty) {
      _jmApiHost = apiHost;
      await _prefs?.setString('jmApiHost', apiHost);
    }
    if (imgShunt != null) {
      _jmImgShunt = imgShunt;
      await _prefs?.setInt('jmImgShunt', imgShunt);
    }
    if (imgHost != null && imgHost.isNotEmpty) {
      _jmImgHost = imgHost;
      await _prefs?.setString('jmImgHost', imgHost);
    }
    notifyListeners();
  }

  Future<void> setJmAuth({
    required String jwtToken,
    required String avsCookie,
    required String username,
  }) async {
    _jmJwtToken = jwtToken;
    _jmAvsCookie = avsCookie;
    _jmUsername = username;
    await _prefs?.setString('jmJwtToken', jwtToken);
    await _prefs?.setString('jmAvsCookie', avsCookie);
    await _prefs?.setString('jmUsername', username);
    notifyListeners();
  }

  Future<void> clearJmAuth() async {
    await setJmAuth(jwtToken: '', avsCookie: '', username: '');
  }

  Future<void> setBikaAuth({
    required String token,
    required String email,
    String? nickname,
  }) async {
    _bikaToken = token.trim();
    _bikaEmail = email.trim();
    if (nickname != null) {
      _bikaNickname = nickname.trim();
    }
    await _prefs?.setString('bikaToken', _bikaToken);
    await _prefs?.setString('bikaEmail', _bikaEmail);
    await _prefs?.setString('bikaNickname', _bikaNickname);
    notifyListeners();
  }

  Future<void> clearBikaAuth() async {
    _bikaToken = '';
    _bikaEmail = '';
    _bikaNickname = '';
    await _prefs?.remove('bikaToken');
    await _prefs?.remove('bikaEmail');
    await _prefs?.remove('bikaNickname');
    notifyListeners();
  }

  Future<void> setBikaNetwork({
    String? channel,
    String? imageQuality,
    String? apiHost,
    String? imageHost,
  }) async {
    if (channel != null && channel.trim().isNotEmpty) {
      _bikaChannel = channel.trim();
      await _prefs?.setString('bikaChannel', _bikaChannel);
    }
    if (imageQuality != null && imageQuality.trim().isNotEmpty) {
      _bikaImageQuality = imageQuality.trim();
      await _prefs?.setString('bikaImageQuality', _bikaImageQuality);
    }
    if (apiHost != null && apiHost.trim().isNotEmpty) {
      _bikaApiHost = apiHost.trim().replaceAll(RegExp(r'/+$'), '');
      await _prefs?.setString('bikaApiHost', _bikaApiHost);
    }
    if (imageHost != null) {
      _bikaImageHost = imageHost.trim().replaceAll(RegExp(r'/+$'), '');
      await _prefs?.setString('bikaImageHost', _bikaImageHost);
    }
    notifyListeners();
  }

  Future<void> setEhPreferredHost(String host, String? ip) async {
    final normalizedHost = host.trim().toLowerCase();
    if (normalizedHost.isEmpty) return;
    final cleanIp = ip?.trim() ?? '';
    if (cleanIp.isEmpty) {
      _ehPreferredHosts.remove(normalizedHost);
    } else {
      _ehPreferredHosts[normalizedHost] = cleanIp;
    }
    await _prefs?.setString('ehPreferredHosts', jsonEncode(_ehPreferredHosts));
    notifyListeners();
  }

  Future<void> setEhPreferredHosts(Map<String, String> hosts) async {
    final next = <String, String>{};
    for (final entry in hosts.entries) {
      final h = entry.key.trim().toLowerCase();
      final ip = entry.value.trim();
      if (h.isNotEmpty && ip.isNotEmpty) {
        next[h] = ip;
      }
    }
    _ehPreferredHosts = next;
    await _prefs?.setString('ehPreferredHosts', jsonEncode(_ehPreferredHosts));
    notifyListeners();
  }

  Future<void> clearEhPreferredHosts() async {
    if (_ehPreferredHosts.isEmpty) return;
    _ehPreferredHosts = {};
    await _prefs?.remove('ehPreferredHosts');
    notifyListeners();
  }

  Future<void> setEhUseExHentai(bool value) async {
    _ehUseExHentai = value;
    await _prefs?.setBool('ehUseExHentai', value);
    notifyListeners();
  }

  Future<void> setEhCookies({
    required String memberId,
    required String passHash,
    String igneous = '',
    String sk = '',
  }) async {
    _ehMemberId = memberId.trim();
    _ehPassHash = passHash.trim();
    _ehIgneous = igneous.trim();
    if (sk.isNotEmpty) _ehSk = sk.trim();
    await _prefs?.setString('ehMemberId', _ehMemberId);
    await _prefs?.setString('ehPassHash', _ehPassHash);
    await _prefs?.setString('ehIgneous', _ehIgneous);
    await _prefs?.setString('ehSk', _ehSk);
    notifyListeners();
  }

  Future<void> clearEhCookies() async {
    _ehMemberId = '';
    _ehPassHash = '';
    _ehIgneous = '';
    _ehSk = '';
    _ehUseExHentai = false;
    await _prefs?.remove('ehMemberId');
    await _prefs?.remove('ehPassHash');
    await _prefs?.remove('ehIgneous');
    await _prefs?.remove('ehSk');
    await _prefs?.setBool('ehUseExHentai', false);
    notifyListeners();
  }

  Future<void> setEhCategoryMask(int mask) async {
    _ehCategoryMask = mask & 0x3ff;
    await _prefs?.setInt('ehCategoryMask', _ehCategoryMask);
    notifyListeners();
  }

  // Favorites management
  bool isFavorite(ComicSource source, String comicId) {
    final key = '${source.name}:$comicId';
    return _favorites.any((e) => e.summary.uniqueKey == key);
  }

  String? favoriteFolderFor(ComicSource source, String comicId) {
    final key = '${source.name}:$comicId';
    for (final f in _favorites) {
      if (f.summary.uniqueKey == key) return f.folderId;
    }
    return null;
  }

  Future<void> createFavoriteFolder(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    _folders.add(
      FavoriteFolder(
        id: 'folder_${DateTime.now().millisecondsSinceEpoch}',
        name: clean,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  Future<void> deleteFavoriteFolder(String folderId) async {
    if (folderId == 'default') return;
    _folders.removeWhere((f) => f.id == folderId);
    _favorites.removeWhere((e) => e.folderId == folderId);
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  Future<void> saveFavorite(ComicSummary summary, {String folderId = 'default'}) async {
    _favorites.removeWhere((e) => e.summary.uniqueKey == summary.uniqueKey);
    _favorites.insert(
      0,
      FavoriteEntry(
        folderId: folderId,
        addedAtMs: DateTime.now().millisecondsSinceEpoch,
        summary: summary,
      ),
    );
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  Future<void> removeFavorite(ComicSource source, String comicId) async {
    final key = '${source.name}:$comicId';
    _favorites.removeWhere((e) => e.summary.uniqueKey == key);
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  // Reading progress history
  ReadingProgress? getProgress(ComicSource source, String comicId) {
    return _history['${source.name}:$comicId'];
  }

  Future<void> updateProgress(ReadingProgress progress) async {
    if (!_keepHistory) return;
    _history[progress.uniqueKey] = progress;
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  Future<void> removeHistoryItem(String uniqueKey) async {
    _history.remove(uniqueKey);
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  // Search history
  Future<void> addSearchQuery(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    _searchHistory.remove(q);
    _searchHistory.insert(0, q);
    if (_searchHistory.length > 30) {
      _searchHistory.removeRange(30, _searchHistory.length);
    }
    await _prefs?.setStringList('searchHistory', _searchHistory);
    notifyListeners();
  }

  Future<void> removeSearchQuery(String query) async {
    _searchHistory.remove(query);
    await _prefs?.setStringList('searchHistory', _searchHistory);
    notifyListeners();
  }

  Future<void> clearSearchHistory() async {
    _searchHistory.clear();
    await _prefs?.setStringList('searchHistory', _searchHistory);
    notifyListeners();
  }

  // Download tasks persistence
  DownloadTask? findDownloadTask(String taskId) {
    for (final t in _downloads) {
      if (t.id == taskId) return t;
    }
    return null;
  }

  DownloadTask? findCompletedDownload(ComicSource source, String chapterId) {
    for (final t in _downloads) {
      if (t.source == source &&
          t.chapterId == chapterId &&
          t.status == DownloadStatus.completed) {
        return t;
      }
    }
    return null;
  }

  Future<void> upsertDownloadTask(DownloadTask task) async {
    final idx = _downloads.indexWhere((e) => e.id == task.id);
    if (idx >= 0) {
      _downloads[idx] = task;
    } else {
      _downloads.insert(0, task);
    }
    notifyListeners();
    await _saveCollectionsToDisk();
  }

  Future<void> removeDownloadTask(String taskId) async {
    _downloads.removeWhere((e) => e.id == taskId);
    notifyListeners();
    await _saveCollectionsToDisk();
  }
}
