# Outfitly — Backend Schema, Data & Permissions Plan

**Last updated:** 1 Dec 2026
**Sources of truth:** local DB `lib/data/db/app_database.dart` (schema v2) · server `supabase/schema.sql` (applied to project `hvebjndsvsoabnnhufnt`, ap-southeast-1) · RLS tests `supabase/tests/rls_test.sql` (15/15 pass)

---

## 1. Data architecture at a glance

| Data | Where it lives | Leaves the device? |
|---|---|---|
| Wardrobe items, outfits, calendar, wear history | SQLite on device (Drift) | Only in a user-exported backup ZIP |
| Item photos, thumbnails, cut-outs | App-private files (`appDocs/images`, `thumbs`, `cutouts`) | Only in backup, PNG share, or Community share |
| Preferences (theme, styles, colours, units, weather, flags) | SharedPreferences | Never |
| Account (Google identity or email + password hash; anonymous for guests) | Supabase Auth | Yes — at sign-in |
| Account settings (analytics consent) | `profiles` | Yes |
| Store list and parser rules | `stores` (server → device) | Read only |
| Product analytics events (no PII) | `analytics_events` | Only with consent |
| Store product pages | Fetched by the device from the store | Only the link the user imports |
| Community profile, posts, likes, views, reports, blocks | Supabase Postgres | Yes — user opted in |
| Shared post images | Supabase Storage bucket `wardrobe` | Yes — public URLs |
| Ad identifiers / consent | Google AdMob + UMP SDK | Yes — per consent |

Design principle: **the backend only sees the account, consented analytics, and what the user deliberately shares.** There is no wardrobe sync table on the server; imported items (with their source link) stay local.

---

## 2. Local schema (Drift / SQLite, `schemaVersion = 2`)

### 2.1 Tables

**`clothing_items`**
| Column | Type | Notes |
|---|---|---|
| id | TEXT PK | UUID v4 |
| name | TEXT | 1–80 chars |
| category | TEXT | enum `ClothingCategory`: tops, bottoms, dresses, outerwear, shoes, accessories, bags |
| subcategory | TEXT? | |
| color_hex, color_name | TEXT | auto-detected, editable |
| brand | TEXT? | |
| seasons | INT | bitmask spring 1, summer 2, autumn 4, winter 8 |
| occasions | INT | bitmask casual 1, work 2, formal 4, party 8, sport 16, date 32, travel 64 |
| style | TEXT? | enum `ClothingStyle` |
| is_favorite | BOOL | default false |
| purchase_date | DATETIME? | |
| notes | TEXT? | |
| image_path, thumb_path | TEXT | **relative** paths |
| phash | TEXT? | 64-bit dHash hex |
| cutout_path | TEXT? | added in v2 |
| source_store | TEXT? | v3 — store id from `stores` (e.g. `myntra`) or `other` |
| source_url | TEXT? | v3 — product link used for import |
| price | REAL? | v3 — from import or manual entry (cost-per-wear) |
| currency | TEXT? | v3 — ISO 4217 |
| wear_count | INT | default 0 |
| last_worn | DATETIME? | |
| created_at, updated_at | DATETIME | |
| deleted_at | DATETIME? | soft delete |

**`outfits`** — id PK, name (1–80), description?, occasions INT, seasons INT, style?, is_favorite, created_at, updated_at, deleted_at?

**`outfit_items`** — outfit_id FK→outfits (cascade), item_id FK→clothing_items (cascade), position INT; PK (outfit_id, item_id)

**`calendar_entries`** — id PK, date (local midnight), outfit_id FK→outfits (cascade), worn BOOL; UNIQUE (date, outfit_id)

**`wear_logs`** — id INT autoincrement PK, item_id FK→clothing_items (cascade), outfit_id?, calendar_entry_id?, date

**`recent_views`** — item_id PK FK→clothing_items (cascade), viewed_at

Analytics queue: kept in SharedPreferences (`pendingEvents`), not SQLite; cleared after upload or when consent is turned off.

Wheel locks and the last spin result are UI state (not persisted); "Wear this" uses the existing calendar + wear-log path.

### 2.2 Relationships
```
clothing_items 1──* outfit_items *──1 outfits 1──* calendar_entries
clothing_items 1──* wear_logs           (calendar_entry_id links a log to its entry)
clothing_items 1──1 recent_views
```

### 2.3 Indexes and integrity
- `idx_items_category`, `idx_items_created`, `idx_calendar_date`, `idx_wear_item_date (item_id, date)`.
- `PRAGMA foreign_keys = ON` on every open.
- All multi-row writes (save outfit + items, mark worn + logs, restore) run in a transaction.

### 2.4 Lifecycle rules
| Event | Effect |
|---|---|
| Delete item/outfit | `deleted_at = now`; hidden from all queries; Undo within 5 s clears it |
| App start | `purgeDeleted(7 days)` hard-deletes rows + image files; cascades remove joins, logs, entries |
| Mark worn | Insert `wear_logs` per item, `wear_count += 1`, `last_worn = date`, entry `worn = true` |
| Unmark worn | Delete that entry's logs, recompute `wear_count`/`last_worn` |
| Clear all data | Wipe all tables and image dirs (prefs kept) |

### 2.5 Migrations
| From → To | Change |
|---|---|
| 1 → 2 | `addColumn(clothing_items.cutout_path)` |
| 2 → 3 | add `source_store`, `source_url`, `price`, `currency` to `clothing_items` |
Rule: every schema change bumps `schemaVersion`, adds an `onUpgrade` step, a migration test, and is reflected in backup import (older backups must still restore; newer ones are rejected).

---

## 3. Server schema (Supabase Postgres)

### 3.1 Entity diagram
```
auth.users 1──1 profiles 1──* posts 1──* likes
                   │            ├──* post_views
                   │            └──* reports
                   └──* blocks (blocker, blocked)
storage.objects  wardrobe/{user_id}/…  ←  posts.image_paths
```
Every FK cascades from `auth.users`, so deleting the auth user removes everything they own.

### 3.2 Tables

**`profiles`** (changed: one row for every account, created by trigger on sign-up)
| Column | Type | Constraint |
|---|---|---|
| id | uuid PK | → auth.users, cascade |
| username | text unique, **nullable** | `^[a-z0-9_]{3,24}$`; null until the user joins Community |
| display_name | text, **nullable** | 1–40 chars; prefilled from Google name |
| bio | text? | ≤ 160 |
| is_public | bool | default true |
| analytics_consent | bool | default false |
| consent_updated_at | timestamptz? | |
| created_at | timestamptz | |

Trigger `on_auth_user_created` (security definer) inserts `profiles(id, display_name)` for every new `auth.users` row, including anonymous ones. A profile counts as a **community member** when `username is not null`.

**`stores`** (new — public catalogue for store import)
| Column | Type | Constraint |
|---|---|---|
| id | text PK | slug, e.g. `myntra` |
| name | text | display name |
| domains | text[] | e.g. `{myntra.com, www.myntra.com}` |
| logo_path | text | public path in bucket `store-logos` |
| country | text[] | e.g. `{IN}`; orders the grid |
| parse_rules | jsonb | optional CSS selectors / JSON-LD hints per field |
| sort_order | int | |
| enabled | bool | default true |
| updated_at | timestamptz | |

**`analytics_events`** (new — product analytics, insert-only from the app)
| Column | Type | Constraint |
|---|---|---|
| id | bigint identity PK | |
| user_id | uuid | → auth.users, **on delete cascade** |
| session_id | uuid | per app launch |
| name | text | must exist in `allowed_events` |
| props | jsonb | ≤ 1 KB, flat, no free text |
| app_version, platform | text | |
| ts | timestamptz | client time; `received_at` default now() |

Indexes `(name, received_at)`, `(user_id, received_at)`. Retention job deletes rows older than 180 days. Insert trigger rejects unknown names, oversized props and > 500 events per user per day.

**`allowed_events`** — name text PK, description. Seed: `app_open`, `screen_view`, `sign_in{method}`, `onboarding_step{step}`, `item_added{source}`, `import_started{store}`, `import_succeeded{store}`, `import_failed{store,reason}`, `wheel_spin{method}`, `wheel_result_action{action}`, `reel_swap{slot}`, `outfit_saved`, `wear_logged`, `backup_exported`, `community_post`, `error{code}`.

Dashboard views (owner only, no grants to app roles): `v_dau`, `v_wau`, `v_retention_cohorts`, `v_funnel_onboarding` (intro → auth → prefs → first item), `v_import_success_by_store`, `v_wheel_usage`.

**`posts`**
| Column | Type | Constraint |
|---|---|---|
| id | uuid PK | `gen_random_uuid()` |
| owner | uuid | → profiles, cascade |
| kind | text | `item` \| `outfit` |
| local_ref | text | local item/outfit id |
| title | text | 1–80 |
| caption | text? | ≤ 300 |
| category, color_name | text? | denormalised for display/filter |
| image_paths | text[] | 1–4 storage paths |
| like_count, view_count | int | default 0, server-maintained |
| hidden | bool | set after 3 reports |
| created_at | timestamptz | |
UNIQUE (owner, kind, local_ref). Indexes: `posts_feed_idx (created_at desc) where not hidden`, `posts_owner_idx (owner, created_at desc)`.

**`likes`** — PK (post_id, user_id), created_at. Trigger `likes_count` keeps `posts.like_count` in sync.

**`post_views`** — PK (post_id, user_id, day). Written only through `record_view()`; owner views not counted; max one per user per post per day.

**`reports`** — id PK, post_id, reporter, reason ∈ {spam, nudity, harassment, hate, other}, details ≤ 300, UNIQUE (post_id, reporter). Trigger `reports_autohide` sets `posts.hidden = true` at 3 reports.

**`blocks`** — PK (blocker, blocked), CHECK blocker ≠ blocked.

### 3.3 Server functions (all `security definer`, `search_path` pinned)
| Function | Purpose | Callable by |
|---|---|---|
| `bump_like_count()` | Trigger: ±1 like_count (never below 0) | trigger only |
| `auto_hide_reported()` | Trigger: hide at ≥ 3 reports | trigger only |
| `record_view(p_post uuid)` | Dedupe view, increment view_count | authenticated |
| `my_stats()` | posts, likes, views, likes_7d, views_7d for `auth.uid()` | authenticated |
| `delete_my_account()` | Deletes `auth.users` row for caller → cascades (incl. analytics events) | authenticated |
| `handle_new_user()` | Trigger on `auth.users` insert → create profile | trigger only |
| `check_event()` | Trigger on `analytics_events`: allow-list, size, daily rate limit | trigger only |
| `is_guest()` | `coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false)` | used in policies |

### 3.4 Storage
- Bucket `wardrobe`: **public read**, 2 MB limit, `image/jpeg` and `image/png` only.
- Path convention: `wardrobe/{auth.uid()}/{post or uuid}.jpg`.
- Bucket `store-logos`: public read; write by `service_role` only.

---

## 4. Permissions model

### 4.1 Roles
| Role | Who | Access |
|---|---|---|
| `anon` | App with no session (offline first launch) | Read `stores` only; Auth endpoints |
| `authenticated` + guest (`is_anonymous = true`) | Continue as guest | Own profile (consent), insert own analytics events, read `stores`. **No Community** (blocked in RLS) |
| `authenticated` + full account | Google or email | Everything below, filtered by RLS; Community once `username` is set |
| `service_role` | Owner only, never shipped in app | Admin/moderation from dashboard or scripts |
| security-definer functions | Server | Only path that can change counters, `hidden`, or `post_views` |

### 4.2 Table grants (authenticated)
| Table | SELECT | INSERT | UPDATE | DELETE |
|---|---|---|---|---|
| profiles | ✓ | ✓ | ✓ | — (via account deletion) |
| posts | ✓ | ✓ | **—** | ✓ |
| likes | ✓ | ✓ | — | ✓ |
| reports | ✓ | ✓ | — | — |
| blocks | ✓ | ✓ | — | ✓ |
| post_views | — | — | — | — |
| stores | ✓ (also `anon`) | — | — | — |
| analytics_events | — | ✓ | — | — |
| allowed_events | — | — | — | — |

### 4.3 Row-level security policies
| Table | Policy | Rule |
|---|---|---|
| profiles | read | `is_public or id = auth.uid()` |
| profiles | insert / update | `id = auth.uid()`; setting `username` requires `not is_guest()` |
| posts | read | own posts, **or** not hidden **and** owner profile public **and** no block in either direction |
| posts | insert | `owner = auth.uid()` and `not is_guest()` and owner has a username and `like_count = 0` and `view_count = 0` and `not hidden` |
| posts | delete | `owner = auth.uid()` |
| posts | update | **none** — counters and `hidden` can't be forged |
| likes | read | all authenticated |
| likes / reports / blocks | insert | additionally `not is_guest()` |
| likes | insert / delete | `user_id = auth.uid()` |
| reports | insert / read | `reporter = auth.uid()` (users only see their own reports) |
| blocks | all | `blocker = auth.uid()` |
| post_views | — | no direct access |
| stores | read | `enabled` (anon + authenticated) |
| analytics_events | insert | `user_id = auth.uid()` and the caller's `profiles.analytics_consent` is true |
| analytics_events | select / update / delete | **none** for app roles (owner reads via dashboard) |
| storage.objects (`wardrobe`) | insert / delete / list | first folder = `auth.uid()` |
| storage.objects (`wardrobe`) | public GET | anyone with the URL (bucket is public) |

### 4.4 Permission matrix — what a user can do
| Action | Self | Other user (public, not blocked) | Other user (private or blocked) | Guest / no session |
|---|---|---|---|---|
| Use wardrobe, wheel, calendar, insights (local) | ✓ | — | — | ✓ |
| Import from store | ✓ | — | — | ✓ |
| Send analytics | ✓ if consent | — | — | guest ✓ if consent; no session ✗ |
| View profile | ✓ | ✓ | ✗ | ✗ |
| Edit profile | ✓ | ✗ | ✗ | ✗ |
| View posts | ✓ (incl. hidden) | ✓ (not hidden) | ✗ | ✗ |
| Create post | ✓ | ✗ | ✗ | ✗ |
| Delete post | ✓ | ✗ | ✗ | ✗ |
| Like / unlike | ✓ | ✓ | ✗ (can't see) | ✗ |
| Report | — | ✓ (once per post) | ✗ | ✗ |
| Block / unblock | — | ✓ | ✓ | ✗ |
| See stats | own only (`my_stats`) | ✗ | ✗ | ✗ |
| Delete account | ✓ | ✗ | ✗ | guest: "Reset guest" clears local data + anonymous user |

### 4.5 Android permissions (device)
| Permission | Declared | Why |
|---|---|---|
| INTERNET, ACCESS_NETWORK_STATE | ✓ | Ads and Community only |
| AD_ID | ✗ in v1.0 (removed via manifest merge) | Returns when ads ship; then declare in Data safety |
| CAMERA | ✗ | System camera intent via `image_picker` |
| READ_MEDIA_IMAGES / storage | ✗ | Android Photo Picker + app-private storage |
| POST_NOTIFICATIONS | ✗ | No notifications in v1.0 |
| VIBRATE | ✓ (normal, auto-granted) | Haptics on buttons and the wheel |
| Accelerometer | none needed | Optional shake-to-spin |
| Share intent | intent filter, not a permission | Receive product links from store apps |

### 4.6 Client-side entitlements (not security, product limits)
`FreeEntitlements`: 150 items, 50 outfits, basic stats, ads on. Enforced in repositories (throws `LimitReached`). A Play Billing–backed implementation replaces it in v1.1; server never depends on it.

---

## 5. Data flows

**Sign-up / sign-in** — Google ID token or email/password → Supabase Auth → `handle_new_user` creates profile → app reads `analytics_consent`. Guest: `signInAnonymously` → same trigger. Upgrade: `linkIdentity` / `updateUser` keeps the same uid.

**Store import** — device reads `stores` (cached) → user picks store + link → device fetches the public page → parses → downloads image locally → item saved locally with `source_store/url/price`. The server never sees the link; analytics records only `{store, success, reason}`.

**Analytics** — app queues events in `pending_events` → batch insert to `analytics_events` (RLS checks consent) → dashboard views. Consent off → queue cleared, nothing sent (RLS would reject it anyway).

**Share to Community**
1. Client compresses image(s) → uploads to `wardrobe/{uid}/…` (storage RLS checks folder).
2. Inserts `posts` row with storage paths (RLS forces owner = uid, zero counters).
3. On insert failure, client deletes the uploaded files (no orphans).

**Delete post** — delete row (RLS) → delete storage files by path.

**Delete account** — list + delete `wardrobe/{uid}/*` → `rpc('delete_my_account')` → cascades remove profile, posts, likes, views, reports, blocks → sign out → local wardrobe untouched.

**Feed** — `select posts … where created_at < :before order by created_at desc limit 20`; RLS hides blocked/private/hidden. Then `likedPostIds(ids)` for heart state.

---

## 6. Privacy, retention, compliance
| Data | Retention |
|---|---|
| Local wardrobe | Until user deletes, clears data, or uninstalls |
| Soft-deleted local rows | 7 days |
| Community data | Until post/account deletion; deletion is immediate and cascading |
| Reports | Deleted with the post or reporter account |
| Analytics events | 180 days, or immediately on account deletion |
| Guest (anonymous) accounts | Purged after 90 days of inactivity |
| Supabase auth logs | Per Supabase platform retention |

- Play Data safety: email and name (account, from Google or sign-up), photos (user content, shared only when posted), app interactions (analytics with consent; likes/views). Device ID only once ads ship. Not sold; deletion available in-app and via URL.
- UGC policy: guidelines at sign-up, report, block, auto-hide, account deletion — all present.
- Privacy policy: `docs/privacy-policy.html` (kept in sync with this doc).

## 7. Security checklist
- [x] RLS enabled on every public table; `anon` has no table access.
- [x] No UPDATE on posts; counters/hidden only via definer functions with pinned `search_path`.
- [x] Storage writes scoped to the caller's folder; size and MIME limits.
- [x] `delete_my_account` granted to `authenticated` only.
- [x] 15/15 RLS tests pass (`supabase/tests/rls_test.sql`).
- [x] Anon key only via `--dart-define`/CI secret; no keys in repo.
- [ ] Rotate Supabase secret key and DB password (were shared in chat).
- [ ] Custom SMTP for Auth emails before launch.
- [ ] Migration `supabase/migrations/002_auth_import_analytics.sql`: nullable username/display_name, consent columns, `handle_new_user`, `stores`, `analytics_events`, `allowed_events`, `is_guest()` in Community policies; extend `rls_test.sql` (guest can't post/like/report; events rejected without consent; events unreadable by app roles).
- [ ] Enable Google and anonymous providers in Supabase Auth; CAPTCHA / rate limits for anonymous sign-ins.
- [ ] Rate-limit posting/reporting (e.g. ≤ 20 posts/day) via insert trigger — v1.1.
- [ ] Moderator review queue for hidden posts (service_role dashboard view) — v1.1.
- [ ] Reports on a post can't be withdrawn by the reporter; consider allowing delete of own report — v1.1.

## 8. Future schema (v1.1+, not built)
| Feature | Change |
|---|---|
| Premium | `entitlements` table keyed by user (if account) + Play purchase token verification Edge Function |
| Comments | `comments (id, post_id, author, body ≤ 300, created_at)` with same block/hidden RLS as posts |
| Follow | `follows (follower, followee)` + "Following" feed |
| Moderation | `moderation_actions` (service_role only), `posts.hidden_reason` |
| Optional wardrobe sync | Separate private bucket + `items` mirror table with owner-only RLS; opt-in only |
