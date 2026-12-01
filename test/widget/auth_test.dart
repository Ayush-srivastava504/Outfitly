import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:outfitly/core/prefs/app_prefs.dart';
import 'package:outfitly/core/providers.dart';
import 'package:outfitly/data/db/app_database.dart';
import 'package:outfitly/features/community/community_providers.dart';
import 'package:outfitly/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_community_api.dart';
import 'community_test.dart' show settle, unmount, tapVisible;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dir = Directory.systemTemp.createTempSync('outfitly_auth');
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<SharedPreferences> pump(WidgetTester tester, FakeCommunityApi api, {Map<String, Object> prefs = const {'onboardingDone': true}}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(prefs);
    final sp = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(sp),
          databaseProvider.overrideWithValue(db),
          appDirProvider.overrideWithValue(dir.path),
          communityApiProvider.overrideWithValue(api),
        ],
        child: const OutfitlyApp(),
      ),
    );
    await settle(tester);
    return sp;
  }

  testWidgets('after onboarding the sign-in screen appears; guest goes to Home', (tester) async {
    final api = FakeCommunityApi();
    final sp = await pump(tester, api);
    expect(find.text('Your wardrobe, with you'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tapVisible(tester, find.text('Continue as guest'));
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(api.currentAuth!.isGuest, isTrue);
    expect(sp.getBool('authStepDone'), isTrue);
    await unmount(tester);
  });

  testWidgets('Google sign-in goes Home; closing the picker stays quietly', (tester) async {
    final api = FakeCommunityApi()..cancelGoogle = true;
    await pump(tester, api);
    await tapVisible(tester, find.text('Continue with Google'));
    await settle(tester);
    expect(find.text('Your wardrobe, with you'), findsOneWidget);
    expect(find.textContaining('went wrong'), findsNothing);

    api.cancelGoogle = false;
    await tapVisible(tester, find.text('Continue with Google'));
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(api.currentAuth!.provider, 'email'); // fake reports non-guest provider
    expect(api.currentAuth!.isGuest, isFalse);
    await unmount(tester);
  });

  testWidgets('email sign-in validates, shows wrong-password error, then succeeds', (tester) async {
    final api = FakeCommunityApi();
    await api.signUp('me@test.dev', 'supersecret');
    await api.signOut();
    await pump(tester, api);
    await tapVisible(tester, find.text('Continue with email'));
    await settle(tester);

    await tapVisible(tester, find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text('Enter a valid email'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'me@test.dev');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'wrongpass1');
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text("That email and password don't match."), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'supersecret');
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Account: analytics consent toggles and sign-out returns to sign-in', (tester) async {
    final api = FakeCommunityApi();
    await api.signUp('me@test.dev', 'supersecret');
    final sp = await pump(tester, api, prefs: const {'onboardingDone': true, 'authStepDone': true});
    GoRouter.of(tester.element(find.byType(NavigationBar))).push('/profile/account');
    await settle(tester);
    expect(find.text('me@test.dev'), findsOneWidget);

    await tester.tap(find.text('Help improve Outfitly'));
    await settle(tester);
    expect(sp.getBool('analyticsConsent'), isTrue);
    expect(api.consent[api.currentUserId], isTrue);

    await tester.tap(find.text('Sign out'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await settle(tester);
    expect(api.currentUserId, isNull);
    expect(find.text('Your wardrobe, with you'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('offline builds skip the sign-in step entirely', (tester) async {
    SharedPreferences.setMockInitialValues({'onboardingDone': true});
    final sp = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(sp), databaseProvider.overrideWithValue(db), appDirProvider.overrideWithValue(dir.path)],
        child: const OutfitlyApp(),
      ),
    );
    await settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Your wardrobe, with you'), findsNothing);
    await unmount(tester);
  });
}
