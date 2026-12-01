# Outfitly — Technical Requirements Document (TRD)

**Last updated:** 1 Dec 2026 · Implements [01_PRD](01_PRD.md)
Supersedes the stack and design details in `ARCHITECTURE.md` where they differ (that file is the original day-1 plan).

---

## 1. System overview

```
┌──────────────────────── Android device (Flutter app) ────────────────────────┐
│  features/*  (screens)  ──watch──▶  Riverpod providers / notifiers            │
│        │                                                                      │
│  domain/*  pure Dart: enums, RecommendationEngine, ColorAnalyzer,             │
│            DuplicateDetector, BackgroundRemover interface                     │
│        │                                                                      │
│  data/*    Drift (SQLite) · ImageStore · CutoutService (ML Kit) ·             │
│            BackupService (ZIP) · CommunityApi                                 │
│  core/*    GoRouter · theme/tokens · AppPrefs · AdService · Entitlements      │
└────────────────────────────────┬─────────────────────────────────────────────┘
                                 │ HTTPS (only for Community + ads)
           ┌─────────────────────┴─────────────────────┐
           ▼                    ▼                      ▼
   Supabase (ap-southeast-1)   Store product pages    Google AdMob + UMP
   Auth · Postgres + RLS ·     (public HTML, on        (later release)
   Storage · Edge Functions     user import only)
```

The private wardrobe is **local only**. Supabase holds the account, what the user explicitly shares in Community, the store list, and consented analytics events. Store product pages are fetched directly from the device when the user imports a link.

## 2. Tech stack

| Concern | Choice | Notes |
|---|---|---|
| Language / UI | Dart 3.13, Flutter stable, Material 3 | |
| State | `flutter_riverpod` 3 | Providers at root; overridden in tests |
| Routing | `go_router` 18, `StatefulShellRoute.indexedStack` | 5 tabs keep their own stacks |
| Local DB | `drift` 2.35 + `drift_flutter` (SQLite) | Schema v2, reactive `watch()` streams |
| Prefs | `shared_preferences` | `AppPrefs` value object |
| Images | `image_picker`, `flutter_image_compress`, `image` | Android Photo Picker — no storage permission |
| Background removal | `google_mlkit_subject_segmentation` | On-device, no network |
| Charts / calendar | `fl_chart`, `table_calendar` | |
| Backup | `archive`, `file_picker`, `share_plus` | ZIP of JSON + images |
| Auth | Supabase Auth via `supabase_flutter`; `google_sign_in` (native) → `signInWithIdToken` | Google, email/password, anonymous (guest) |
| Store import | `http`, `html` (parser), `receive_sharing_intent` | Reads Open Graph / JSON-LD from product pages; receives shared links |
| Product analytics | In-house `AnalyticsService` → Supabase `analytics_events` | Consent-gated, batched, no PII |
| Community | `supabase_flutter` 2, `cached_network_image` | Needs a full (non-guest) account |
| Ads | `google_mobile_ads` 9 (includes UMP) | **Off at launch**: `NoopAdService` bound; AdMob enabled in a later release |
| Motion | `animations` + in-house `shared/motion.dart` | |
| Fonts | Fraunces (display), Manrope (body) — bundled OFL | Works offline |
| Tests | `flutter_test`, `mocktail`, `sqlite3` (in-memory) | 69 tests |

## 3. Module responsibilities

| Path | Responsibility |
|---|---|
| `lib/main.dart` | Bootstrap: prefs, DB, Supabase init (if key defined), ads init (guarded), ProviderScope |
| `core/router/app_router.dart` | Routes, onboarding redirect, tab shell, back-to-Home behaviour |
| `core/theme/` | `AppColors`, `AppTheme` (light/dark), `tokens.dart` (Space, Radii, Motion, Fonts) |
| `core/auth/` (new) | `AuthService` interface, `SupabaseAuthService`; session stream provider; guest → account linking; router guard |
| `core/analytics/` (new) | `AnalyticsService` interface, `SupabaseAnalytics` (queue + batch), `NoopAnalytics` when consent off; typed event names |
| `data/store_import/` (new) | `StoreCatalog` (cached list from server + bundled fallback), `ProductPageParser` (JSON-LD → Open Graph → store-specific rules), `StoreImportService` (fetch, parse, download image into ImageStore) |
| `features/auth/`, `features/store_import/` (new) | Sign-in screens; store picker, link input, import review |
| `core/prefs/app_prefs.dart` | Onboarding flag, theme, preferred styles/colours/categories, units, last weather, backup nudge |
| `core/ads/ad_service.dart` | `AdService` interface; AdMob and Noop implementations; frequency caps |
| `core/premium/entitlements.dart` | `Entitlements` interface; `FreeEntitlements` (150 items / 50 outfits) |
| `domain/services/recommendation_engine.dart` | Candidate templates, scoring, MMR diversity, explanations |
| `domain/services/color_analyzer.dart` | k-means in Lab on 64×64 thumb → nearest of ~24 named colours |
| `domain/services/duplicate_detector.dart` | 64-bit dHash, Hamming ≤ 6 = similar |
| `data/db/app_database.dart` | Tables, indexes, migrations |
| `data/repositories/repositories.dart` | Wardrobe, Outfit, Calendar, Stats repos; soft delete + purge |
| `data/storage/image_store.dart` | Save/compress/thumbnail/delete; relative paths |
| `data/storage/cutout_service.dart` | Generate and cache PNG cut-outs for try-on |
| `data/backup/backup_service.dart` | Versioned export/import; rejects corrupt or newer-schema ZIPs |
| `data/community/` | `CommunityApi` interface, `SupabaseCommunityApi`, `DisabledCommunityApi` |

**Layering rules**
- `domain/` imports no Flutter or Drift.
- Widgets never touch Drift or Supabase directly — only through providers/repositories.
- Errors are mapped to friendly messages at the repository/API boundary; no raw exception text in the UI.

## 4. Functional technical requirements

### 4.1 Image pipeline
1. Pick (camera intent / Photo Picker; multi-select supported).
2. Compress in an isolate: full ≤ 1600 px JPEG q82; thumb 300 px.
3. Store under `appDocs/images/{uuid}.jpg`, `appDocs/thumbs/{uuid}.jpg`; DB stores **relative** paths.
4. Compute colour (ColorAnalyzer) and dHash on the thumb.
5. Cut-out (try-on) generated lazily and cached; path saved in `clothing_items.cutout_path`.

### 4.1a Authentication
- Providers: Google (native account picker → ID token → `auth.signInWithIdToken(provider: google)`), email/password (verify email, reset password), **anonymous** for guests (`signInAnonymously`) when online; fully offline first launch runs as local guest with no session and signs in anonymously later.
- Upgrade guest → account with `linkIdentity` (Google) or `updateUser(email, password)`, keeping the same user id, so analytics history and settings carry over.
- Session: persisted by `supabase_flutter` (secure storage), auto-refresh; app works offline with the cached session.
- Router: `/auth` sits between onboarding intro and Home; redirect if no session and user hasn't chosen guest. Community routes require a non-anonymous user (`is_anonymous = false`), else show "Create an account to join".
- On sign-up a database trigger creates the `profiles` row (username empty until joining Community).
- Sign out keeps the local wardrobe (it belongs to the device). Delete account removes server data only; the app then offers "Also clear wardrobe on this device?".
- Google OAuth clients: Android client per signing SHA-1 (debug, upload key, Play app signing key) + web client id passed to `google_sign_in` as `serverClientId`. IDs via `--dart-define`.

### 4.1b Store import
1. Store list: `select * from stores where enabled` (public read), cached 24 h in prefs; bundled JSON fallback offline.
2. Input: pasted link(s), clipboard detection on screen open, or Android share intent (`text/plain` with URL) routed to `/wardrobe/import`.
3. Validation: URL must be http(s); store detected by domain match (`stores.domains`); unknown domain → "Other".
4. Fetch on device with a normal mobile user agent, 10 s timeout, ≤ 3 MB HTML, one request per link (no crawling).
5. Parse priority: JSON-LD `Product` (name, brand, image, offers.price/currency, color) → Open Graph (`og:title`, `og:image`, `product:price:amount`) → store `parse_rules` (CSS selectors from server). Map title keywords to `ClothingCategory`.
6. Download the main image (≤ 5 MB) → normal pipeline (compress, thumb, colour, dHash, optional cut-out).
7. Open item form pre-filled; nothing is saved until the user taps Save.
8. Saved item stores `source_store`, `source_url`, `price`, `currency`.
9. Errors are typed: `NotAProductPage`, `Blocked`, `Timeout`, `NoImage`, `Offline` → each has a friendly message and a photo fallback.
10. Analytics: `import_started/succeeded/failed{store, reason}` (no URL).

### 4.1c Product analytics
- `AnalyticsService.track(event, props)`; allow-listed event names and prop keys (enum + int/bool/short enum strings only) — anything else is dropped at compile time.
- Queue in SharedPreferences (`pendingEvents`, capped at 300); flush every 30 s or 20 events and on app pause, only with consent and a session. A rejected upload stays queued for retry.
- Each event: `user_id` (auth uid, anonymous allowed), `session_id`, `name`, `props jsonb`, `app_version`, `platform`, `ts`.
- Consent off → queue cleared, `NoopAnalytics` bound. Changing consent is itself not tracked.
- Dashboard: SQL views over `analytics_events` (DAU/WAU, funnels, import success by store), viewed in Supabase dashboard; 180-day retention job.

### 4.2 Recommendation engine
- Templates: `Top + Bottom + Shoes [+Outerwear if Cold/Rainy] [+Accessory]` and `Dress + Shoes [+Outerwear] [+Accessory]`.
- Filter by season/occasion bitmasks; sample ≤ 15 items per slot (favourites and least recently worn first).
- Score: colour harmony, style coherence, preference match, favourites, freshness penalty (worn ≤ 3 days, combo ≤ 14 days), rotation bonus.
- Pick top 5 with Maximal Marginal Relevance; attach top reasons as text.
- Missing slot → typed `InsufficientWardrobe(missing: …)`.
- Budget: < 150 ms for 500 items on a mid-range device.

### 4.2a Outfit wheel
- Data: `wheelProvider(context)` asks the engine for top N = 8 (min 3) diverse outfits with scores; segment sweep angle ∝ `0.7 + 0.3 × normalisedScore`.
- Widget: `CustomPainter` wheel (segments, thumbnail collages cached as `ui.Image`), fixed pointer at top, centre Spin button. Painted once per frame; thumbnails decoded at segment size.
- Physics: `GestureDetector` pan → angular velocity; `FrictionSimulation` (drag ≈ 0.15) for flicks, tap-to-spin uses 3–5 full turns + target segment chosen up front (weighted random by sweep) and an `easeOutBack`-style settle so the pointer lands mid-segment.
- Haptics: `HapticFeedback.selectionClick()` when a boundary crosses the pointer, throttled to ≥ 35 ms; `mediumImpact` on stop. Optional sound off by default.
- Shake to spin: not built in v1.0 (optional idea; would use `sensors_plus`).
- Slot reels (Tweak): `ListWheelScrollView`/`PageView` per slot with snapping; candidates per slot ranked by pairwise score against the locked pieces; re-rank on every change (< 16 ms for 200 items/slot).
- State: locks and current pick kept in a Notifier; "Spin again" respects locks by only re-sampling unlocked slots.
- Reduce motion / "Pick for me": skip animation, select via the same weighted pick.
- Semantics: wheel exposes "Spin, button"; result announced via `SemanticsService.announce`.
- Analytics: `wheel_spin{method: flick|tap|shake}`, `wheel_result_action{action}`, `reel_swap{slot}`.
- Perf budget: 60 fps on Galaxy A36 during spin; no layout during animation (transform only).

### 4.3 Soft delete and purge
- Delete sets `deleted_at`; Undo clears it within 5 s.
- `purgeDeleted(olderThan: 7 days)` on startup removes rows and image files.

### 4.4 Backup format
- ZIP: `outfitly.json` (manifest with `schemaVersion` and all table rows), plus `images/`, `thumbs/`, `cutouts/`.
- Import: validate manifest → reject if newer schema or corrupt → replace in a transaction → copy files.

### 4.5 Community
- Enabled only when built with `--dart-define=SUPABASE_ANON_KEY=…`; otherwise `DisabledCommunityApi` and the tab explains it is unavailable.
- Auth: email + password (Supabase Auth), email confirmation, password reset.
- Share: upload 1–4 JPEGs (≤ 2 MB each) to `wardrobe/{uid}/…`, then insert `posts` row. One post per local item/outfit (`unique(owner, kind, local_ref)`).
- Feed pagination: keyset on `created_at` (`before`, `limit = 20`).
- Views via `record_view()` RPC (one per user per post per day); stats via `my_stats()` RPC.
- Delete account: delete own storage folder → `delete_my_account()` RPC → sign out.
- Details in [05_BACKEND_SCHEMA](05_BACKEND_SCHEMA.md).

### 4.6 Ads (later release — not enabled in v1.0)
- v1.0 binds `NoopAdService`; no ad requests, no UMP prompt, and `AD_ID` permission removed from the manifest.
- When enabled: debug builds use Google test IDs; release IDs via `--dart-define`, never committed.
- UMP consent before any request; "Ad privacy choices" in Settings when required.
- Interstitial caps: min gap 3 min, ≤ 3/day, none in first session or within 60 s of launch.

## 5. Non-functional requirements

| Area | Requirement |
|---|---|
| Performance | Cold start < 2 s on Galaxy A36; 60 fps scrolling grid of 500 items; thumbnails with `cacheWidth` |
| Offline | Every non-Community feature works in airplane mode |
| Storage | ~250 KB per item (full + thumb); warn under 200 MB free |
| Accessibility | Contrast ≥ 4.5:1; 48 dp targets; semantics labels on image tiles; text scale up to 200% without overflow (covered by `landscape_test.dart`) |
| Orientation | Portrait and landscape on all screens |
| Security | No secrets in repo; Supabase anon key via dart-define; RLS on every table; keystore outside repo |
| Privacy | No third-party analytics SDK; first-party analytics only with consent; no PII in events |
| Interaction | Every tappable control gives visual feedback within 100 ms; async buttons show loading and block double taps |
| Reliability | Crash-free ≥ 99.5%; DB writes in transactions; migrations tested |
| Size | AAB < 40 MB; R8 + obfuscation with split debug info |

## 6. Android configuration
- `applicationId com.outfitly.outfitly` (confirm before first Play upload), `minSdk 24`, `compileSdk/targetSdk 36`.
- Permissions: `INTERNET`, `ACCESS_NETWORK_STATE`. `AD_ID` removed with `tools:node="remove"` until ads ship. No camera or storage permission declared.
- Share intent filter (`ACTION_SEND`, `text/plain`) on MainActivity for store links.
- R8 keep rules in `android/app/proguard-rules.pro` (WorkManager/Room classes).
- Gradle: `kotlin.incremental=false`; local heap 2560m, CI 6g.

## 7. Build and release
- CI: GitHub Actions `build-android.yml` builds signed APK/AAB with secrets (`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD`, `KEY_ALIAS`, `SUPABASE_ANON_KEY`); runs `flutter analyze`.
- Command: `flutter build appbundle --release --obfuscate --split-debug-info=build/symbols --dart-define=SUPABASE_ANON_KEY=…`
- Checklist: `docs/RELEASE.md`.

## 8. Testing strategy

| Layer | Coverage |
|---|---|
| Unit | Engine scoring/templates/insufficient wardrobe, ColorAnalyzer, dHash, bitmasks, entitlements, background remover |
| Data | CRUD, soft delete/undo/purge, cascades, migration v1→v2, backup round trip, corrupt ZIP |
| Widget | App flow, auth (fake AuthService: Google, email, guest, upgrade), store import (fixture HTML pages per store), community (fake API), try-on, landscape + large text on every screen; button press/loading/disabled states |
| Parser | Saved product-page fixtures for each supported store + generic OG/JSON-LD pages |
| Visual | Golden screenshots: `flutter test tool/screens/screens_test.dart --update-goldens` |
| Backend | `supabase/tests/rls_test.sql` — 15 RLS checks, run in a rolled-back transaction |
| Manual | `docs/QA_CHECKLIST.md` on a real device |

Rules: run test files one at a time on this PC; never `db.close()` inside `runAsync` (use `addTearDown`).

## 9. Open technical items
1. Rotate Supabase secret key + DB password (shared in chat earlier).
2. Custom SMTP for Supabase Auth before launch.
3. Play Billing implementation of `Entitlements` (v1.1).
4. Moderator review flow for auto-hidden posts (v1.1).
5. Profile-mode 60 fps check on device.
6. Google OAuth client ids for debug, upload and Play signing keys.
7. Decide store list for launch and collect fixture pages for parser tests.
8. Ads integration (later release).
