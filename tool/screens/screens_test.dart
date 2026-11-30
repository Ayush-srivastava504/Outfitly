// ignore_for_file: invalid_use_of_visible_for_testing_member
// Renders the main screens to PNGs for visual review (not part of the normal test run).
//   flutter test tool/screens/screens_test.dart --update-goldens
// Output: tool/screens/out/<theme>_<screen>.png
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:outfitly/core/prefs/app_prefs.dart';
import 'package:outfitly/core/providers.dart';
import 'package:outfitly/data/db/app_database.dart';
import 'package:outfitly/data/repositories/repositories.dart';
import 'package:outfitly/data/storage/image_store.dart';
import 'package:outfitly/domain/wardrobe_enums.dart';
import 'package:outfitly/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  const fonts = 'assets/fonts';
  await load('Fraunces', ['$fonts/Fraunces-500.ttf', '$fonts/Fraunces-600.ttf']);
  await load('Manrope', [for (final w in [400, 500, 600, 700, 800]) '$fonts/Manrope-$w.ttf']);
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? 'D:/flutter';
  await load('MaterialIcons', ['$sdk/bin/cache/artifacts/material_fonts/materialicons-regular.otf']);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 150));
  }
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(_loadFonts);

  testWidgets('onboarding', timeout: const Timeout(Duration(minutes: 3)), (tester) async {
    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({'onboardingDone': false, 'themeMode': 'light'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db), appDirProvider.overrideWithValue(Directory.systemTemp.path)],
        child: const OutfitlyApp(),
      ),
    );
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/onboarding_1.png'));
    await tester.drag(find.byType(PageView), const Offset(-180, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/onboarding_mid_swipe.png'));
    await _settle(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Next'));
      await _settle(tester);
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/onboarding_3.png'));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(seconds: 1));
    addTearDown(db.close);
  });

  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    for (final withData in [true, false]) {
      testWidgets('$theme ${withData ? 'data' : 'empty'}', timeout: const Timeout(Duration(minutes: 3)), (tester) async {
        tester.view.physicalSize = const Size(412 * 2, 915 * 2);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        final dir = Directory.systemTemp.createTempSync('outfitly_shots');
        debugPrint('SEED');
        if (withData) {
          final repo = WardrobeRepository(db, ImageStore(dir.path));
          final outfits = OutfitRepository(db);
          await tester.runAsync(() async {
            final ids = <String>[];
            for (final (n, c, color, hex, fav) in [
              ('Navy oxford shirt', ClothingCategory.tops, 'Navy', '#192350', true),
              ('Beige chinos', ClothingCategory.bottoms, 'Beige', '#D7C3A0', false),
              ('White sneakers', ClothingCategory.shoes, 'White', '#F5F5F5', true),
              ('Camel coat', ClothingCategory.outerwear, 'Camel', '#BE8C55', false),
              ('Olive tee', ClothingCategory.tops, 'Olive', '#6B7040', false),
              ('Black jeans', ClothingCategory.bottoms, 'Black', '#222222', false),
            ]) {
              ids.add(
                await repo.addItem(
                  ItemDraft(name: n, category: c, colorHex: hex, colorName: color, isFavorite: fav),
                  StoredImage(imagePath: 'images/$n.jpg', thumbPath: 'thumbs/$n.jpg', colorHex: hex, colorName: color, phash: '0'),
                ),
              );
            }
            final o = await outfits.save(OutfitDraft(name: 'Monday office look', itemIds: ids.take(3).toList()));
            await CalendarRepository(db, outfits).wearOn(DateTime.now(), o);
          });
        }
        SharedPreferences.setMockInitialValues({'onboardingDone': true, 'themeMode': dark ? 'dark' : 'light'});
        final prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db), appDirProvider.overrideWithValue(dir.path)],
            child: const OutfitlyApp(),
          ),
        );
        debugPrint('PUMPED');
        await _settle(tester);
        debugPrint('SETTLED');

        Future<void> shot(String name) {
          debugPrint('SHOT $name');
          return expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${theme}_${withData ? '' : 'empty_'}$name.png'));
        }

        await shot('home');
        for (final tab in ['Wardrobe', 'Create', 'Community', 'Profile']) {
          await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
          await _settle(tester);
          await shot(tab.toLowerCase());
        }
        if (withData) {
          await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Wardrobe')));
          await _settle(tester);
          await tester.tap(find.text('Black jeans'));
          await _settle(tester);
          await shot('item_detail');
        }

        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(seconds: 1));
        addTearDown(() async {
          await db.close();
          dir.deleteSync(recursive: true);
        });
      });
    }
  }
}
