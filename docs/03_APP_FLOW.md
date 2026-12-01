# Outfitly — App Flow

**Last updated:** 1 Dec 2026 · Source of truth for routes: `lib/core/router/app_router.dart`

---

## 1. Navigation map

```
                         ┌──────────────┐
          first launch → │ /onboarding  │ ── intro ──▶ /auth ── signed in / guest ──▶ /onboarding/prefs ──┐
                         └──────────────┘   (Google · Email · Continue as guest)                         ▼
┌─────────────────────────── Bottom nav shell (5 tabs) ───────────────────────────┐
│  Home          Wardrobe          Create          Community         Profile      │
│  /home         /wardrobe         /create         /community        /profile     │
└──┬──────────────┬─────────────────┬────────────────┬──────────────────┬─────────┘
   │              │                 │                │                  │
   ├ suggestions  ├ add             │ (save) ──────▶ /outfit/:id        ├ analytics
   ├→ /calendar   ├ item/:id        │                └ edit             ├ settings
   ├→ /try-on     │  └ edit         │                                   ├ preferences
   └→ /outfit/:id │                 │                                   ├ backup
                  │                 │               ├ me                ├ premium
                  │                 │               ├ account           ├ privacy
                  │                 │               ├ profile           ├ about
                  │                 │               ├ user/:id          └→ /calendar
                  │                 │               └ post
Wardrobe also has `import` → `import/:store` (store import); Profile also has `account`.
Full-screen (outside tabs): /auth · /auth/email · /calendar · /try-on · /outfit/:id · /outfit/:id/edit
```

All child routes open above the tab bar (`parentNavigatorKey: _rootKey`).

## 2. Route table

| Route | Screen | Entry points | Notes |
|---|---|---|---|
| `/onboarding` | OnboardingScreen | First launch | Redirect until `onboardingDone` |
| `/auth` | AuthScreen | After onboarding intro; Profile → Sign in; Community when guest | Google, email, guest |
| `/auth/email` | EmailAuthScreen | "Continue with email" | Sign up / sign in / forgot password |
| `/onboarding/prefs` | Preferences step | After auth | Styles, colours, categories, units, analytics consent |
| `/home` | HomeScreen | Tab 1, default | Today's suggestion, recent items, backup nudge |
| `/home/wheel` | OutfitWheelScreen | Home wheel card → expand; "What to wear?" | Full-screen wheel + slot reels |
| `/home/suggestions` | SuggestionsScreen | "More ideas" | Weather + occasion pickers, top 5 |
| `/wardrobe` | WardrobeScreen | Tab 2 | Grid, search, filters, sort, FAB add |
| `/wardrobe/add` | ItemFormScreen | FAB after picking photos | Redirects to `/wardrobe` if no photos passed |
| `/wardrobe/import` | StorePickerScreen | Add sheet → "Import from store"; Android share intent | Store logo grid + search; share intent skips to link step with store auto-detected |
| `/wardrobe/import/:store` | ImportLinkScreen | Tap a store | Paste link(s), clipboard chip, "Open store" button; Import → item form pre-filled |
| `/wardrobe/item/:id` | ItemDetailScreen | Tap tile (`?h=` Hero tag) | |
| `/wardrobe/item/:id/edit` | ItemFormScreen (edit) | Detail → Edit | |
| `/create` | CreateTab | Tab 3, "Create outfit with this" | Accepts preselected item ids |
| `/outfit/:id` | OutfitDetailScreen | Save, outfits list, Home | Share PNG, plan, mark worn |
| `/outfit/:id/edit` | EditOutfitScreen | Detail → Edit | |
| `/calendar` | CalendarScreen | Home, Profile | Month/week |
| `/try-on` | TryOnScreen | Home, item/outfit detail | Accepts item ids |
| `/community` | CommunityTab | Tab 4 | Feed or sign-in prompt |
| `/community/account` | CommunityAccountScreen | "Join" / "Sign in" | Sign up / sign in / reset |
| `/community/profile` | ProfileEditScreen | After sign-up, My community | Username, display name, bio, public |
| `/community/me` | MyCommunityScreen | Tab header | My posts + stats |
| `/community/user/:id` | UserWardrobeScreen | Tap author | That user's shared items |
| `/community/post` | PostViewerScreen | Tap post | Like, report, block |
| `/profile` | ProfileScreen | Tab 5 | Hub |
| `/profile/analytics` | AnalyticsScreen | Profile | Interstitial may follow on leave |
| `/profile/settings` | SettingsScreen | Profile | Theme, backup, clear, privacy, feedback |
| `/profile/preferences` | PreferencesScreen | Profile | Same fields as onboarding |
| `/profile/backup` | BackupScreen | Settings | Export / restore |
| `/profile/premium` | PremiumScreen | Profile, limit reached | Info only |
| `/profile/privacy` | PrivacyScreen | Settings | Policy link, analytics consent toggle |
| `/profile/account` | AccountScreen | Profile header | Email/Google shown, upgrade guest, sign out, delete account |
| `/profile/about` | AboutScreen | Settings | Version, licences |

**Back button:** pops inside the current tab; on a tab root other than Home it returns to Home; on Home it exits.

## 3. Core user flows

### 3.1 First launch and sign-in
```
Launch → splash → intro p1 → p2 → p3 → "Make it yours" prefs (styles, colours, categories, units,
  "Help improve Outfitly" analytics switch). Skip jumps ahead.
  → /auth   (only when the build has the Supabase key; offline builds go straight to /home)
     ├ [Continue with Google] → account picker → signed in
     ├ [Continue with email] → /auth/email
     │     ├ Sign up: email, password (strength hint), agree to terms → "Check your email" → verify → signed in
     │     ├ Sign in: email, password → signed in   (wrong password → inline error)
     │     └ Forgot password → email link
     └ [Continue as guest] → anonymous session (or local guest if offline)
  ──▶ /home (empty state: "Start your wardrobe" → [Add your first item] / [Import from store])
Returning user with a valid session → straight to /home. Expired session offline → cached session, refresh when online.
```

### 3.1a Guest → account
```
Guest taps Community / Profile → "Create account to save your profile and join Community"
  → /auth (link mode) → Google or email → same user id, nothing lost → back where they were
```

### 3.2 Add item(s)
```
Wardrobe FAB / Home CTA → sheet: Camera | Gallery (multi)
  → photos picked → /wardrobe/add
     ├ compress + thumbnail (progress)
     ├ colour auto-filled, name suggested from category
     ├ dHash check → if similar: inline "Looks similar to <item>" (can still save)
     ├ entitlements check → at 150 items: block with message → Premium info
     └ Save → success toast → back to Wardrobe (new tile animates in)
Multi-select: one form per photo with "Save & next"; Skip drops that photo.
Cancel → confirm discard if anything was edited.
```

### 3.2a Import from a store
```
Wardrobe FAB / Home CTA → sheet: Camera | Gallery | Import from store
  → /wardrobe/import: store grid (Myntra, Ajio, Amazon, Flipkart, H&M, Zara, Uniqlo, Nykaa Fashion, Other) + search
  → tap store → /wardrobe/import/:store
       ├ clipboard has a link from this store → chip "Paste link from clipboard"
       ├ paste one or many links (one per line)
       ├ [Open <store>] → leaves to store app/site → user taps Share → Outfitly → returns here with link
       └ [Import] (loading: "Reading product…" per link)
            ├ success → item form pre-filled (photo, name, brand, colour, category, price) → review → Save
            ├ link from another store → "This looks like an Ajio link" → continue anyway
            └ failure → "Couldn't read this page" → [Add a photo instead] (Camera/Gallery)
Share intent from any app with a product link → /wardrobe/import/:detectedStore with link filled → Import
Item detail of an imported item shows "From Myntra · View in store".
```

### 3.3 Browse and manage wardrobe
```
Wardrobe → search / filter chips / sort
  → tap tile → item detail (Hero)
      ├ Edit → form → Save
      ├ Favourite toggle
      ├ Create outfit with this → /create (preselected)
      ├ Try on → /try-on
      ├ Share to community (if signed in)
      └ Delete → back to grid + Undo snackbar (5 s)
```

### 3.4 Create outfit
```
/create → slots (Top, Bottom, Dress, Shoes, Outerwear, Accessory, Bag)
  → tap slot → bottom sheet picker filtered to that category
  → name (+ optional occasion/season/style)
  → Save → /outfit/:id → (maybe interstitial, capped)
  Outfit detail: Share PNG · Plan on calendar · Mark worn · Duplicate · Edit · Delete
At 50 outfits: limit message → Premium info.
```

### 3.5 Daily suggestion
```
Home → today card (uses last weather) → [Mark worn] or [More ideas]
More ideas → pick Weather + Occasion → top 5 with reasons
  → Save as outfit / Plan / Mark worn / Try on
Missing slot → "Add shoes to get suggestions" with [Add item]
```

### 3.5a "What to wear" wheel
```
Home → wheel card (weather + occasion chips above, Spin in centre)
  → flick / tap Spin / shake (if enabled) → ticks + haptics → settles on a segment
  → result card slides up: outfit + reason
       ├ [Wear this] → wear logged for today → success pop → Home shows "Today: <outfit>"
       ├ [Spin again] → re-spins (locked pieces stay)
       ├ [Tweak] → slot reels: swipe Top / Bottom / Shoes …, tap 🔒 to lock a piece → [Wear this] / [Save]
       ├ [Save as outfit] → name prefilled → /outfit/:id
       └ [Try on] → /try-on with the pieces
  Change weather/occasion chip → wheel re-fills with a quick fade
  Expand icon → /home/wheel (full screen, bigger wheel, reels always visible)
  < 3 outfits possible → card shows what's missing + [Add item] / [Import from store]
  Reduce motion on, or [Pick for me] → result card appears directly
```

### 3.6 Plan and log wear
```
/calendar → tap date → choose outfit → entry created
  → on/after the date: [Mark worn] → wear_logs per item, wear_count++, last_worn set
Unmark → reverses the logs for that entry.
```

### 3.7 Try-on
```
/try-on → avatar (body shape, skin tone) → add items
  → no cut-out yet → generate on device (spinner) → layer on avatar
  → segmentation fails → fall back to the rectangular photo with a note
```

### 3.8 Community
```
Community tab
 ├ Disabled build → explainer card
 ├ Guest → value prop + [Create account] → /auth (link mode)
 ├ Signed in, no username yet → /community/profile (pick username, display name, public) + agree to guidelines → feed
 └ Signed in → feed (paged)
      ├ tap post → viewer: like/unlike, view counted, ⋯ Report (reason) / Block user
      ├ tap author → /community/user/:id
      └ My community → stats, my posts (delete), edit profile, blocked users
Account actions live in Profile → Account: sign out, delete account (double confirm, then
"Also clear wardrobe on this device?")
Share from item/outfit detail → title + caption → upload (progress) → posted
   Already shared → "Already shared" with option to view or delete
```

### 3.9 Backup, restore, clear
```
Settings → Backup & restore
  Export → build ZIP (progress) → share sheet (Drive, Files, etc.)
  Restore → pick ZIP → validate → "Restore this backup?" (replaces current data) → done
Settings → Clear all data → "Delete everything?" → "Are you sure?" → wipe DB + files
  → "All data cleared" snackbar (prefs and onboarding are kept)
Home shows "Back up your wardrobe" after 20 items until done or dismissed.
```

### 3.10 Analytics consent
```
Asked once in /onboarding/prefs (default off until chosen) → change any time in Settings → Privacy.
Off → no events leave the device; pending queue cleared.
```

### 3.11 Ads (later release)
Not in v1.0. When added: banner slots on Wardrobe, Analytics, Calendar, Community; capped interstitial after saving an outfit or leaving Analytics; UMP consent prompt on first launch after the update.

## 4. Screen states (every list/data screen)

| State | Behaviour |
|---|---|
| Loading | Skeleton shimmer matching final layout |
| Empty | Illustration/icon + one-line explanation + single primary CTA |
| Error | Friendly message + Retry; never raw exception text |
| Offline (Community) | Cached content if any + "You're offline" banner; local features unaffected |
| Limit reached | Explains the free limit, links to Premium info (no purchase) |
| Needs account | Guest hitting Community: explains why, one button to create an account |
| Importing | Per-link progress row; Cancel available; failed links listed with reason and retry |

## 5. System dialogs and confirmations
- Sign out ("Your wardrobe stays on this device") · Discard unsaved changes · Delete item/outfit (Undo instead of dialog) · Restore backup · Clear all data (×2) · Delete community account (×2) · Report reason sheet · Block user.

## 6. Notifications and deep links
- None in v1.0. Reserved: `outfitly://item/:id`, `outfitly://outfit/:id` (go_router paths already match).
