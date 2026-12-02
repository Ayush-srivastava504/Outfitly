import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../data/community/community_api.dart';
import '../../features/community/community_providers.dart';
import '../prefs/app_prefs.dart';

/// Allow-listed product events. Must match `allowed_events` on the server
/// (supabase/migrations/002_auth_import_analytics.sql). Props are short enums/ints/bools only — never
/// names, links, photos or free text.
enum AEvent {
  appOpen('app_open'),
  screenView('screen_view'),
  signIn('sign_in'),
  onboardingStep('onboarding_step'),
  itemAdded('item_added'),
  importStarted('import_started'),
  importSucceeded('import_succeeded'),
  importFailed('import_failed'),
  wheelSpin('wheel_spin'),
  wheelResultAction('wheel_result_action'),
  reelSwap('reel_swap'),
  outfitSaved('outfit_saved'),
  wearLogged('wear_logged'),
  backupExported('backup_exported'),
  communityPost('community_post'),
  error('error');

  const AEvent(this.wire);
  final String wire;
}

/// Queues events locally and uploads them in batches — only with consent and a signed-in (or guest) session.
class AnalyticsService {
  AnalyticsService({required this.api, required this.prefs, required this.consent});

  final CommunityApi api;
  final SharedPreferences prefs;
  final bool Function() consent;

  static const _key = 'pendingEvents';
  static const _maxQueue = 300;
  static const _batch = 20;
  final String _session = const Uuid().v4();
  String _version = '';
  Timer? _timer;
  bool _flushing = false;

  Future<void> start() async {
    try {
      _version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => flush());
  }

  void dispose() => _timer?.cancel();

  List<String> get _queue => prefs.getStringList(_key) ?? const [];

  void track(AEvent event, [Map<String, Object> props = const {}]) {
    if (!consent() || !api.isConfigured) return;
    final clean = <String, Object>{
      for (final e in props.entries)
        if (e.value is num || e.value is bool || (e.value is String && (e.value as String).length <= 40)) e.key: e.value,
    };
    final row = {
      'session_id': _session,
      'name': event.wire,
      'props': clean,
      'app_version': _version,
      'platform': defaultTargetPlatform.name,
      'ts': DateTime.now().toUtc().toIso8601String(),
    };
    final q = [..._queue, jsonEncode(row)];
    prefs.setStringList(_key, q.length > _maxQueue ? q.sublist(q.length - _maxQueue) : q);
    if (q.length >= _batch) flush();
  }

  /// Called when consent is turned off: nothing queued may leave the device.
  Future<void> clearQueue() => prefs.remove(_key);

  Future<void> flush() async {
    if (_flushing || !consent() || api.currentUserId == null) return;
    final q = _queue;
    if (q.isEmpty) return;
    _flushing = true;
    try {
      final take = q.take(100).toList();
      await api.sendEvents([for (final s in take) jsonDecode(s) as Map<String, dynamic>]);
      final rest = _queue.skip(take.length).toList();
      await prefs.setStringList(_key, rest);
    } catch (e) {
      debugPrint('Analytics flush failed (will retry): $e');
    } finally {
      _flushing = false;
    }
  }
}

final analyticsProvider = Provider<AnalyticsService>((ref) {
  final s = AnalyticsService(
    api: ref.watch(communityApiProvider),
    prefs: ref.watch(sharedPrefsProvider),
    consent: () => ref.read(appPrefsProvider).analyticsConsent,
  );
  ref.onDispose(s.dispose);
  return s;
});

/// Updates consent locally, on the server profile, and clears the queue when turned off.
Future<void> setAnalyticsConsent(WidgetRef ref, bool value) async {
  await ref.read(appPrefsProvider.notifier).update((p) => p.copyWith(analyticsConsent: value));
  final a = ref.read(analyticsProvider);
  if (!value) await a.clearQueue();
  try {
    await ref.read(communityApiProvider).setAnalyticsConsent(value);
  } catch (_) {
    // Offline or guest without session: the local flag still governs sending.
  }
}
