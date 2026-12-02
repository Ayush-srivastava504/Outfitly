# Outfitly — Product Requirements Document (PRD)

**Product:** Outfitly, a smart digital wardrobe and outfit planner
**Platform:** Android (Flutter), phone-first, portrait and landscape
**Version:** 1.0 (built), 1.1 planned
**Owner:** Ayush Srivastava · **Last updated:** 1 Dec 2026
**Related docs:** [02_TRD](02_TRD.md) · [03_APP_FLOW](03_APP_FLOW.md) · [04_UI_UX_DESIGN_BRIEF](04_UI_UX_DESIGN_BRIEF.md) · [05_BACKEND_SCHEMA](05_BACKEND_SCHEMA.md)

---

## 1. Problem

People own more clothes than they wear. They forget what they have, buy near-duplicates, and lose time every morning deciding what to wear. Existing wardrobe apps either require an account and cloud upload of every photo, push paid AI features, or are cluttered with ads.

## 2. Vision

A private, fast wardrobe that lives on the phone. Snap your clothes once, then get daily outfit ideas, plan the week, see what you actually wear, and optionally share looks with a small community — without being forced to sign up or upload anything.

## 3. Goals and non-goals

### Goals (v1.0)
| # | Goal | Measure |
|---|---|---|
| G1 | Cataloguing a wardrobe is quick | Add an item (photo → saved) in under 20 s; multi-select import |
| G2 | Daily decision is easy | A suggestion with a reason is on Home on first open after ≥ 3 items in the needed slots |
| G3 | Users wear more of what they own | Analytics shows unused items; the engine favours rarely worn pieces |
| G4 | Privacy by default, with an account | Sign in with Google or email (or continue as guest); wardrobe still works offline and photos stay on device unless the user shares |
| G6 | Filling the wardrobe is effortless | Import an item from a supported store in ≤ 3 taps from a product link |
| G7 | We learn what to improve | Consent-based product analytics show feature use and drop-off |
| G5 | Zero recurring cost to run | No paid APIs; the only server is the free-tier Supabase for the optional Community |

### Non-goals (v1.0)
- iOS and web builds
- Cloud sync of the private wardrobe between devices (backup ZIP covers moving phones)
- Shopping links, affiliate commerce
- Generative AI styling or paid vision APIs
- Live weather (manual weather picker instead)
- Logging in to a store account or reading order history (import works from public product links only)
- Ads at launch (planned for a later release; see §5.10)

## 4. Target users

| Persona | Need | What they use most |
|---|---|---|
| **Busy professional** (24–35) | Decide quickly on workdays, avoid repeats in meetings | Home suggestion, calendar, "Mark worn" |
| **Student / budget-conscious** (18–24) | Get more outfits out of fewer clothes, avoid duplicate buys | Duplicate warning, outfit creator, analytics |
| **Fashion enthusiast** | Curate looks, try combos, share them | Outfit creator, 2D try-on, Community |

## 5. Scope — features and requirements

Priority: **P0** must ship · **P1** ships in v1.0 if stable · **P2** later.

### 5.0 Authentication — P0
- Sign-in screen right after onboarding intro: **Continue with Google**, **Email + password** (sign up / sign in / forgot password), and **Continue as guest**.
- Guest = anonymous session; every local feature works. Guest can upgrade to a full account later without losing anything (identity linking).
- One account covers Community, store import history and analytics consent. Community still needs a public username on first use.
- Session persists across restarts; sign out and **delete account** in Profile → Account.
- Email verification for email sign-ups; friendly errors for wrong password, no network, email already used.
- Works offline after first sign-in (cached session); sign-in itself needs network — offline first launch falls back to guest.

### 5.1 Onboarding — P0
- 3 intro pages + "Make it yours" preferences: styles, favourite colours, categories, units (metric/imperial).
- Skippable at every step. Shown once; redirect guards ensure it never shows again.

### 5.2 Wardrobe — P0
- Add from camera, gallery, or multi-select gallery import.
- Images compressed (1600 px / thumb 300 px) and stored privately.
- Metadata: name, category, subcategory, colour (auto-detected, editable), brand, seasons, occasions, style, favourite, purchase date, notes.
- Grid view, search, filters (category, colour, season, occasion, favourites), sort (recent, category, favourites).
- Edit; delete with 5-second Undo (soft delete, purged after 7 days).
- Duplicate warning ("Looks similar to …") via perceptual hash — warns, never blocks.

### 5.2a Import from a store — P0
- **"Import from store"** option on the add-item sheet (next to Camera and Gallery).
- **Select a store** from a logo grid: Myntra, Ajio, Amazon, Flipkart, H&M, Zara, Uniqlo, Nykaa Fashion, plus **Other (any link)**. Searchable; the list comes from the server so stores can be added without an app update.
- After choosing a store: paste a product link (clipboard link auto-detected) or open the store's app/site and **Share → Outfitly**.
- The app reads the public product page (title, brand, image, price, colour, category hints) and opens the normal item form pre-filled; the user reviews and saves. Background removal and colour detection run as usual.
- Bulk: paste several links at once, one form per item with "Save & next".
- Failure handling: unsupported/blocked page → "Couldn't read this page — add a photo instead" with Camera/Gallery shortcuts. Never saves without review.
- Imported items remember the source store and link (shown on item detail, "View in store").
- No store login, no order-history scraping, no affiliate links in v1.0.
- Item detail: photo, metadata, wear count, last worn, outfits that use it.

### 5.3 Outfits — P0
- Slot-based creator: Top / Bottom / Dress / Shoes / Outerwear / Accessory / Bag.
- Save, edit, duplicate, favourite, delete.
- Share outfit as a PNG image via the system share sheet.

### 5.4 Daily suggestions — P0
- Inputs: manual weather (Cold/Mild/Warm/Hot/Rainy), occasion, season, preferences, wear history, favourites.
- Top 5 diverse suggestions, each with a plain-language reason.
- If the wardrobe is missing a required slot, show what is missing — never invent an outfit.

### 5.4a "What to wear" wheel — P0
The playful, one-thumb way to decide. Lives on Home (hero) and as a full screen.
- **Outfit wheel:** a circular wheel with 6–8 segments; each segment is a real suggestion from the engine (thumbnail collage), filtered by today's weather and occasion chips above it.
- **Spin:** flick the wheel (speed follows the flick), tap the centre **Spin** button, or shake the phone (optional, off by default). Haptic tick each time a segment passes the pointer; the wheel eases to a stop with a slight bounce.
- **Result card** slides up: the outfit, its reason ("Navy + beige classic · fits Work · shirt not worn in 12 days"), and actions **Wear this** (logs wear today), **Spin again**, **Tweak**, **Save as outfit**, **Try on**.
- **Tweak = slot dials:** horizontal reels for Top / Bottom / Shoes (+ Outerwear / Accessory when relevant). Swipe a reel to change just that piece; tap the lock icon to keep a piece while re-spinning the rest. Matching pieces are ordered by score so the next swipe is still a good match.
- **Smart, not random:** segments are weighted by score (better outfits get slightly larger segments); items worn in the last 3 days are excluded; "Surprise me" toggle widens the pool.
- **Few items:** with < 3 valid outfits the wheel shows what's missing ("Add shoes to unlock the wheel") instead of a half-empty wheel.
- **Accessible:** "Pick for me" button gives the same result without the spin; reduce-motion shows the result instantly; screen readers announce the chosen outfit.

### 5.5 Calendar — P0
- Month/week view; assign an outfit to a date; mark as worn (logs wear for each item).
- Reached from Home and Profile (not a tab).

### 5.6 Insights / analytics — P0
- Totals, category breakdown chart, colour palette, most and least worn, items never worn.
- Adds: items by source store, cost-per-wear when price is known (from store import or manual entry).

### 5.6a Product analytics — P0
- Consent screen at first launch (after sign-in): "Help improve Outfitly" on/off; changeable in Settings → Privacy.
- Track only app events (screen views, feature use, funnel steps such as import started/succeeded/failed, errors). No photos, item names, links or free text.
- Owner dashboard: DAU/WAU, retention, onboarding and sign-in funnel, import success rate per store, top screens, crash/error counts.
- Events batched and sent when online; dropped if consent is off.

### 5.7 2D avatar try-on — P1
- On-device background removal (ML Kit subject segmentation) creates cut-outs.
- Layer cut-outs on a stylised avatar with adjustable body shape and skin tone.

### 5.8 Community — P1 (optional, needs account)
- Email + password sign-up with terms agreement; password reset.
- Profile: username, display name, bio, public/private.
- Share an item or outfit (1–4 images) with title and caption; delete own posts.
- Feed, like/unlike, view other users' shared wardrobes.
- Own stats: posts, likes, views (all-time and 7 days).
- Safety: report (spam, nudity, harassment, hate, other), auto-hide after 3 reports, block/unblock, community guidelines.
- Delete account in-app (Play requirement) — removes all server data and uploaded photos.

### 5.9 Settings and data — P0
- Theme: system / light / dark.
- Backup: export ZIP (DB JSON + images) via share sheet; restore with confirmation.
- Clear all data (double confirm).
- Privacy screen + full privacy policy link; ad privacy choices (UMP).
- Send feedback, About.

### 5.10 Monetisation — later (ads P2) / P2 (premium)
- **v1.0 ships with no ads.** The `AdService` stays on its no-op implementation; layouts do not reserve banner space.
- Later release: AdMob banners on Wardrobe, Analytics, Calendar, Community (never on creation flows, sign-in or onboarding); interstitials only after saving an outfit or leaving Analytics, ≥ 3 min apart, ≤ 3/day, not in first session. Needs UMP consent and a Data safety update.
- Premium screen describes the upcoming plan; **no buy button** until Play Billing is real. Free limits: 150 items, 50 outfits.

### 5.10a Interactive controls — P0
Every button and tappable element gives immediate feedback: pressed state (scale + ripple), haptic tick on key actions, loading state for async actions, clear disabled state, and a success or error result. Spec in [04_UI_UX_DESIGN_BRIEF](04_UI_UX_DESIGN_BRIEF.md) §4.1.

### 5.11 Deferred (v1.1+)
Ads (see §5.10) · Play Billing subscriptions · live weather (Open-Meteo, opt-in) · free-form drag/rotate canvas · packing lists · comments on posts · follow graph · moderator dashboard.

## 6. User stories (key)

1. As a new user, I can sign in with Google in one tap, or continue as a guest, and add my first item within a minute.
1d. As a user who can't decide, I spin the wheel on Home, it lands on an outfit with a reason, and I tap Wear this — or swipe just the shoes reel to change them.
1a. As a user, I pick Myntra, paste a product link, and the item is filled in with its photo, brand and colour.
1b. As a guest, I can create an account later and keep everything.
1c. As a user, I can say no to analytics and the app works the same.
2. As a user, I photograph a shirt and the app suggests its colour and warns me if I already own something similar.
3. As a user, I open the app in the morning, pick "Rainy" and "Work", and see an outfit with a reason I can trust.
4. As a user, I tap "Mark worn" so my stats and future suggestions stay accurate.
5. As a user, I plan outfits for the week on the calendar.
6. As a user, I see which clothes I never wear so I can wear or donate them.
7. As a user switching phones, I export a backup and restore it on the new device.
8. As a community member, I share an outfit, see likes and views, and can report or block anyone abusive.
9. As a community member, I can delete my account and all my shared data from inside the app.

## 7. Success metrics (post-launch)

| Metric | Target (first 90 days) |
|---|---|
| D1 / D7 / D30 retention | 40% / 20% / 10% |
| Items added per active user (week 1) | ≥ 15 |
| Users who mark ≥ 1 outfit worn per week | ≥ 30% of WAU |
| Crash-free sessions | ≥ 99.5% |
| Community opt-in rate | 10–20% of users (it is optional by design) |
| Sign-in completion (non-guest) | ≥ 60% of new users |
| Wheel spins per active user per week | ≥ 3; ≥ 40% of spins end in Wear this / Save |
| Store import success rate | ≥ 85% of attempted links on supported stores |
| Analytics consent rate | tracked; no target (must stay a free choice) |
| Reported posts auto-hidden that are later confirmed bad | tracked; aim to add human review in v1.1 |

## 8. Constraints and assumptions
- Device: Android 7.0+ (minSdk 24), tested on Galaxy A36.
- Must run with no network; only ads and Community use it.
- Developer account is personal → 12 testers × 14 days closed test before production.
- Supabase free tier limits (500 MB DB, 1 GB storage, built-in email rate limits → custom SMTP before launch).

## 9. Risks
| Risk | Mitigation |
|---|---|
| Data loss on uninstall | Backup nudge on Home after 20 items; ZIP export |
| Store pages change or block reading | Server-side store list with per-store parser rules; generic Open Graph/JSON-LD fallback; photo fallback |
| Store terms / copyright on product images | User-initiated import of a single public page for personal use; images stored only on device; no bulk crawling |
| Auth adds friction | Google one-tap + guest mode; never block local features on sign-in |
| UGC abuse in Community | Report + auto-hide + block + guidelines; account required to post |
| Image memory pressure | Thumbnails in grids, `cacheWidth`, isolate compression |
| Ads policy strikes | Test IDs in debug, frequency caps, no ads near tap-heavy flows |
| Scope creep | §5.11 parking lot |

## 10. Release criteria
- All tests green, `flutter analyze` clean, QA checklist (`docs/QA_CHECKLIST.md`) passed on device.
- Signed AAB from the cloud build; R8 rules verified (no startup crash).
- Privacy policy live, Data safety form filled (email and name from sign-in, user photos for Community, app interactions for analytics), account-deletion URL provided.
- Google sign-in OAuth client set up for the release signing key (SHA-1) and Play app signing key.
