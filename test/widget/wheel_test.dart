import 'dart:async';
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
import 'package:outfitly/data/repositories/repositories.dart';
import 'package:outfitly/data/storage/image_store.dart';
import 'package:outfitly/domain/wardrobe_enums.dart';
import 'package:outfitly/features/wheel/outfit_wheel.dart';
import 'package:outfitly/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'community_test.dart' show settle, unmount, tapVisible;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dir = Directory.systemTemp.createTempSync('outfitly_wheel');
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> seed(WidgetTester tester) async {
    final repo = WardrobeRepository(db, ImageStore(dir.path));
    await tester.runAsync(() async {
      for (final (n, c, color, hex) in [
        ('Navy shirt', ClothingCategory.tops, 'Navy', '#192350'),
        ('White tee', ClothingCategory.tops, 'White', '#F5F5F5'),
        ('Olive polo', ClothingCategory.tops, 'Olive', '#6B7036'),
        ('Beige chinos', ClothingCategory.bottoms, 'Beige', '#D7C3A0'),
        ('Black jeans', ClothingCategory.bottoms, 'Black', '#1A1A1A'),
        ('Grey trousers', ClothingCategory.bottoms, 'Grey', '#8A8A8A'),
        ('White sneakers', ClothingCategory.shoes, 'White', '#FAFAFA'),
        ('Brown loafers', ClothingCategory.shoes, 'Brown', '#6B4226'),
      ]) {
        await repo.addItem(
          ItemDraft(name: n, category: c, colorHex: hex, colorName: color),
          StoredImage(imagePath: 'images/$n.jpg', thumbPath: 'thumbs/$n.jpg', colorHex: hex, colorName: color, phash: '0'),
        );
      }
    });
  }

  Future<void> openWheel(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'onboardingDone': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db), appDirProvider.overrideWithValue(dir.path)],
        child: const OutfitlyApp(),
      ),
    );
    await settle(tester);
    GoRouter.of(tester.element(find.byType(NavigationBar))).push('/home/wheel');
    await settle(tester);
  }

  testWidgets('tap Spin: the wheel turns, lands, and shows an outfit with actions', (tester) async {
    await seed(tester);
    await openWheel(tester);
    expect(find.byType(OutfitWheel), findsOneWidget);
    expect(find.text('Pick for me'), findsOneWidget);

    await tester.tap(find.text('Spin'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Your outfit'), findsNothing, reason: 'still spinning');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await settle(tester);
    expect(find.text('Your outfit'), findsOneWidget);
    expect(find.text('Wear this'), findsOneWidget);
    expect(find.text('Spin again'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Pick for me lands instantly; Wear this logs today; Tweak shows slot reels with locks', (tester) async {
    await seed(tester);
    await openWheel(tester);
    await tapVisible(tester, find.text('Pick for me'));
    await settle(tester);
    expect(find.text('Your outfit'), findsOneWidget);

    await tapVisible(tester, find.text('Tweak'));
    await settle(tester);
    expect(find.text('swipe to change'), findsWidgets);
    expect(find.byTooltip('Keep this tops when re-spinning'), findsOneWidget);
    await tapVisible(tester, find.byTooltip('Keep this tops when re-spinning'));
    await settle(tester);
    expect(find.byTooltip('Unlock Tops'), findsOneWidget);

    // A swipe on a reel is a hand-picked mix: the engine's reasons no longer apply.
    await tester.fling(find.byType(PageView).first, const Offset(-400, 0), 1500);
    await settle(tester);
    expect(find.text('Your own mix'), findsOneWidget);

    await tapVisible(tester, find.text('Wear this'));
    await settle(tester);
    final entries = await tester.runAsync(() => db.select(db.calendarEntries).get());
    expect(entries, hasLength(1));
    expect(entries!.single.worn, isTrue);
    await unmount(tester);
  });

  testWidgets('flicking the wheel spins it too', (tester) async {
    await seed(tester);
    await openWheel(tester);
    final wheel = find.byType(OutfitWheel);
    final box = tester.getRect(wheel);
    // Fast horizontal throw across the top half = clockwise flick.
    await tester.flingFrom(Offset(box.center.dx - 100, box.top + 70), const Offset(220, 0), 2500);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await settle(tester);
    expect(find.text('Your outfit'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('one top + one bottom is enough: the wheel unlocks and lands', (tester) async {
    final repo = WardrobeRepository(db, ImageStore(dir.path));
    await tester.runAsync(() async {
      for (final (n, c) in [('Navy shirt', ClothingCategory.tops), ('Black jeans', ClothingCategory.bottoms)]) {
        await repo.addItem(ItemDraft(name: n, category: c, colorHex: '#192350', colorName: 'Navy'),
            StoredImage(imagePath: 'images/$n.jpg', thumbPath: 'thumbs/$n.jpg', colorHex: '#192350', colorName: 'Navy', phash: '0'));
      }
    });
    await openWheel(tester);
    expect(find.text('Unlock the outfit wheel'), findsNothing);
    expect(find.byType(OutfitWheel), findsOneWidget);
    await tapVisible(tester, find.text('Pick for me'));
    await settle(tester);
    expect(find.text('Your outfit'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('deleting a piece of the shown outfit clears the stale result', (tester) async {
    await seed(tester);
    await openWheel(tester);
    await tapVisible(tester, find.text('Pick for me'));
    await settle(tester);
    expect(find.text('Your outfit'), findsOneWidget);
    final repo = WardrobeRepository(db, ImageStore(dir.path));
    final tops = await tester.runAsync(() => (db.select(db.clothingItems)..where((t) => t.category.equals(ClothingCategory.tops.name))).get());
    // Delete every top (whichever top is in the result is now gone). Started in the test zone and
    // pumped by settle(): awaiting drift writes inside runAsync deadlocks with live stream queries.
    for (final r in tops!) {
      unawaited(repo.softDelete(r.id));
    }
    await settle(tester);
    expect(find.text('Your outfit'), findsNothing);
    await unmount(tester);
  });
}
