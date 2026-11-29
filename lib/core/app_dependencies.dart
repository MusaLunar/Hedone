import 'network/app_http_client.dart';
import 'security/app_lock_service.dart';
import 'storage/local_store.dart';
import 'theme/dynamic_theme_service.dart';
import 'utils/eh_tag_translator.dart';
import 'utils/image_saver_service.dart';
import '../data/bika/bika_api_service.dart';
import '../data/bika/bika_repository.dart';
import '../data/ehentai/eh_api_service.dart';
import '../data/ehentai/eh_repository.dart';
import '../data/jmcomic/jm_api_service.dart';
import '../data/jmcomic/jm_repository.dart';
import '../data/services/download_service.dart';

/// Application-wide dependency container following layered Repository pattern.
class AppDependencies {
  AppDependencies._({
    required this.store,
    required this.httpClient,
    required this.tagTranslator,
    required this.dynamicTheme,
    required this.appLock,
    required this.appLockController,
    required this.imageSaver,
    required this.jmApi,
    required this.jmRepo,
    required this.bikaApi,
    required this.bikaRepo,
    required this.ehApi,
    required this.ehRepo,
    required this.downloadService,
  }) {
    store.addListener(_syncHttpConfig);
  }

  final LocalStore store;
  final AppHttpClient httpClient;
  final EhTagTranslator tagTranslator;
  final DynamicThemeService dynamicTheme;
  final AppLockService appLock;
  final AppLockController appLockController;
  final ImageSaverService imageSaver;
  final JmApiService jmApi;
  final JmRepository jmRepo;
  final BikaApiService bikaApi;
  final BikaRepository bikaRepo;
  final EhApiService ehApi;
  final EhRepository ehRepo;
  final DownloadService downloadService;

  void _syncHttpConfig() {
    httpClient.ehAccelerator.loadPinnedIps(store.ehPreferredHosts);
    httpClient.updateConfig(
      proxyAddress: store.proxyAddress,
      allowBadCertificates: store.allowBadCertificates,
      ehEnableAcceleration: store.ehEnableAcceleration,
      ehDomainFronting: store.ehDomainFronting,
      ehEnableDoh: store.ehEnableDoh,
      bikaChannel: store.bikaChannel,
    );
  }

  static Future<AppDependencies> create({
    bool inMemoryOnly = false,
    AppLockService? appLockOverride,
    ImageSaverService? imageSaverOverride,
  }) async {
    final store = LocalStore(inMemoryOnly: inMemoryOnly);
    await store.init();

    final httpClient = AppHttpClient(
      proxyAddress: store.proxyAddress,
      allowBadCertificates: store.allowBadCertificates,
      ehEnableAcceleration: store.ehEnableAcceleration,
      ehDomainFronting: store.ehDomainFronting,
      ehEnableDoh: store.ehEnableDoh,
      bikaChannel: store.bikaChannel,
    );
    httpClient.ehAccelerator.loadPinnedIps(store.ehPreferredHosts);
    final tagTranslator = EhTagTranslator();
    if (!inMemoryOnly) {
      await tagTranslator.initFromDisk();
    }

    final dynamicTheme = DynamicThemeService();
    await dynamicTheme.init(skipPlatformChannel: inMemoryOnly);
    final appLock = appLockOverride ?? AppLockService();
    final appLockController = AppLockController(
      initialLocked: store.appLockEnabled && store.hasAppLockPin,
    );
    final imageSaver = imageSaverOverride ?? ImageSaverService();

    final jmApi = JmApiService(httpClient: httpClient, store: store);
    final jmRepo = JmRepository(api: jmApi, store: store);
    final bikaApi = BikaApiService(httpClient: httpClient, store: store);
    final bikaRepo = BikaRepository(api: bikaApi, store: store);
    final ehApi = EhApiService(httpClient: httpClient, store: store);
    final ehRepo = EhRepository(api: ehApi, store: store);
    final downloadService = DownloadService(
      store: store,
      httpClient: httpClient,
      jmRepo: jmRepo,
      bikaRepo: bikaRepo,
      ehRepo: ehRepo,
      ehApi: ehApi,
    );

    return AppDependencies._(
      store: store,
      httpClient: httpClient,
      tagTranslator: tagTranslator,
      dynamicTheme: dynamicTheme,
      appLock: appLock,
      appLockController: appLockController,
      imageSaver: imageSaver,
      jmApi: jmApi,
      jmRepo: jmRepo,
      bikaApi: bikaApi,
      bikaRepo: bikaRepo,
      ehApi: ehApi,
      ehRepo: ehRepo,
      downloadService: downloadService,
    );
  }

  void dispose() {
    store.removeListener(_syncHttpConfig);
    store.dispose();
    tagTranslator.dispose();
    dynamicTheme.dispose();
    appLockController.dispose();
    downloadService.dispose();
  }
}
