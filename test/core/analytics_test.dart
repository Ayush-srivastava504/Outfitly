import 'package:flutter_test/flutter_test.dart';
import 'package:outfitly/core/analytics/analytics.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_community_api.dart';

void main() {
  test('nothing is queued or sent without consent', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = FakeCommunityApi();
    await api.continueAsGuest();
    final a = AnalyticsService(api: api, prefs: prefs, consent: () => false);
    a.track(AEvent.appOpen);
    await a.flush();
    expect(prefs.getStringList('pendingEvents'), isNull);
    expect(api.events, isEmpty);
  });

  test('with consent events are queued, sanitised and uploaded in a batch', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = FakeCommunityApi();
    await api.continueAsGuest();
    await api.setAnalyticsConsent(true);
    final a = AnalyticsService(api: api, prefs: prefs, consent: () => true);
    a.track(AEvent.wheelSpin, {'method': 'flick', 'secret': 'x' * 200, 'n': 3});
    a.track(AEvent.importFailed, {'store': 'myntra', 'reason': 'blocked'});
    expect(prefs.getStringList('pendingEvents'), hasLength(2));
    await a.flush();
    expect(api.events, hasLength(2));
    expect(api.events.first['name'], 'wheel_spin');
    expect(api.events.first['props'], {'method': 'flick', 'n': 3}, reason: 'long free text dropped');
    expect(prefs.getStringList('pendingEvents'), isEmpty);
  });

  test('a rejected upload keeps the queue for a retry; turning consent off clears it', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = FakeCommunityApi();
    await api.continueAsGuest(); // server-side consent not set → fake rejects like RLS does
    final a = AnalyticsService(api: api, prefs: prefs, consent: () => true);
    a.track(AEvent.appOpen);
    await a.flush();
    expect(prefs.getStringList('pendingEvents'), hasLength(1));
    await a.clearQueue();
    expect(prefs.getStringList('pendingEvents'), isNull);
  });
}
