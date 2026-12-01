import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/ads/ad_service.dart';
import 'core/analytics/analytics.dart';
import 'core/share_intent.dart';
import 'data/store_import/stores.dart';
import 'features/store_import/store_import_screens.dart';
import 'core/prefs/app_prefs.dart';
import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/community/community_api.dart';
import 'data/community/supabase_community_api.dart';
import 'data/db/app_database.dart';
import 'features/community/community_providers.dart';
import 'data/repositories/repositories.dart';
import 'data/storage/image_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final f in ['Fraunces', 'Manrope']) {
      yield LicenseEntryWithLineBreaks([f], await rootBundle.loadString('assets/fonts/OFL-$f.txt'));
    }
  });
  final prefs = await SharedPreferences.getInstance();
  final docs = await getApplicationDocumentsDirectory();
  final db = AppDatabase();

  // v1.0 ships without ads. Build with --dart-define=ENABLE_ADS=true to turn AdMob back on later.
  const adsEnabled = bool.fromEnvironment('ENABLE_ADS');
  final adConfig = adsEnabled ? AdConfig.resolve() : null;
  final AdService ads = adConfig == null ? const NoopAdService() : AdMobService(adConfig);

  // Online community is optional: without SUPABASE_ANON_KEY (or if init fails) the app stays fully offline.
  CommunityApi community = const DisabledCommunityApi();
  if (CommunityConfig.enabled) {
    try {
      community = await SupabaseCommunityApi.initialize();
    } catch (e) {
      debugPrint('Community disabled: $e');
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        appDirProvider.overrideWithValue(docs.path),
        adServiceProvider.overrideWithValue(ads),
        communityApiProvider.overrideWithValue(community),
      ],
      child: const OutfitlyApp(),
    ),
  );

  // Non-blocking startup chores.
  ads.init();
  final images = ImageStore(docs.path);
  WardrobeRepository(db, images).purgeDeleted();
  OutfitRepository(db).purgeDeleted();
}

class OutfitlyApp extends ConsumerStatefulWidget {
  const OutfitlyApp({super.key});

  @override
  ConsumerState<OutfitlyApp> createState() => _OutfitlyAppState();
}

class _OutfitlyAppState extends ConsumerState<OutfitlyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final analytics = ref.read(analyticsProvider);
    analytics.start().then((_) => analytics.track(AEvent.appOpen));
    ShareIntent.listen(_onShared);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) ref.read(analyticsProvider).flush();
  }

  /// A product link shared from a store app → straight to the import screen for that store.
  void _onShared(String text) {
    final links = extractLinks(text);
    if (links.isEmpty) return;
    final stores = ref.read(storesProvider).value ?? mergeStores(const []);
    final store = storeForUri(stores, links.first)?.id ?? 'other';
    final prefs = ref.read(appPrefsProvider);
    if (!prefs.onboardingDone) return; // finish onboarding first
    ref.read(routerProvider).push('/wardrobe/import/$store', extra: text);
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(appPrefsProvider.select((p) => p.themeMode));
    return MaterialApp.router(
      title: 'Outfitly',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: mode,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
