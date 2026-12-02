# Outfitly — UI/UX Design Brief

**Last updated:** 1 Dec 2026 · Code source of truth: `lib/core/theme/app_theme.dart`, `lib/core/theme/tokens.dart`, `lib/shared/motion.dart`
Supersedes §11 of `ARCHITECTURE.md` (old Playfair/Inter plan).

---

## 1. Brand personality

**Calm, editorial, personal.** Outfitly should feel like a well-kept boutique closet, not a social network or a fitness tracker. The clothes are the colour; the interface stays warm and quiet around them.

| We are | We are not |
|---|---|
| Warm, tactile, considered | Loud, neon, gamified |
| Editorial (magazine headings) | Corporate dashboard |
| Encouraging ("You haven't worn this in 12 days") | Judgemental ("You wasted money") |
| Private and trustworthy | Growth-hacky, pushy upsells |

**Voice:** short, friendly, second person. Sentence case everywhere. Explain *why* (suggestion reasons, empty states, limit messages). Never blame the user in errors.

## 2. Design principles
1. **Photos first.** Item imagery gets the space; chrome is minimal and neutral.
2. **One primary action per screen.** Filled terracotta button or FAB; everything else is tonal or text.
3. **Fast paths for daily use.** Home answers "what do I wear today?" in one glance and one spin.
6. **Everything you touch answers back.** Every button, chip, tile and wheel reacts the moment it's pressed (see §4.1).
4. **Honest states.** Real loading skeletons, helpful empty states, no fake features or locked teasers.
5. **Motion explains, never decorates.** Transitions show where things came from (Hero, reveal), and respect reduced-motion settings.

## 3. Visual system

### 3.1 Colour
| Token | Light | Dark | Use |
|---|---|---|---|
| Accent / primary | `#C2643C` terracotta | `#E59670` | Primary buttons, selected nav, key highlights |
| Background | `#F8F5F0` | `#141210` | Scaffold, app bar |
| Surface | `#FFFFFF` | `#1F1C19` | Cards, sheets |
| Sunken | `#F0EBE3` | `#2A2622` | Inputs, chips, image placeholders |
| Ink | `#2A2724` | on-surface | Text |
| Ink soft | `#6E665E` | on-surface-variant | Secondary text |
| Error | M3 error from seed | | Destructive actions only |

- Scheme generated with `ColorScheme.fromSeed(seed: accent)` and the overrides above.
- Hairline borders (`outlineVariant` at 35–55% alpha) instead of shadows; elevation 0.
- Accent covers < 10% of any screen. Item colours (swatches) are shown true, never tinted.
- Launcher icon background `#B85A33`; splash `#FAF8F5` / `#121212`.

### 3.2 Typography
| Role | Font | Sizes |
|---|---|---|
| Display / headlines / titleLarge | **Fraunces** 500–600, tight tracking (−0.2 to −1.5) | 52 / 42 / 34 / 30 / 26 / 22 / 20 |
| Titles, body, labels | **Manrope** 400–800 | M3 defaults; titles 700, body 500, labels 700 with slight positive tracking |

Fraunces gives the editorial, fashion-magazine feel; Manrope keeps UI text clear at small sizes. Both bundled (OFL) — no runtime download. Max two weights per screen besides labels.

### 3.3 Spacing, radius, layout
- 4-pt grid: `Space` 4 / 8 / 12 / 16 / **20 (screen gutter)** / 24 / 32 / 48.
- `Radii`: 10 (chips, small), 14 (inputs, buttons), 20 (cards, tiles), 28 (sheets, hero cards).
- Item tiles 4:5 aspect; grid 2 columns portrait, 3–4 landscape/tablet.
- Bottom navigation: 5 destinations, outlined → filled rounded icons when selected.

### 3.4 Iconography and imagery
- Material Symbols, rounded variants for selected states.
- Item photos: rounded 20, `BoxFit.cover`, sunken placeholder while loading.
- Cut-outs (try-on) on transparent background over a soft sunken stage.
- No stock photography; empty states use a single icon in an accent-tinted circle.

## 4. Components

| Component | Spec |
|---|---|
| Primary button | Filled accent, radius 14, height 52, label Manrope 700; `AsyncButton` shows inline spinner and disables while busy |
| Secondary | Tonal (sunken fill) or outlined hairline |
| FAB | Wardrobe add; extended "Add" on first scroll position |
| Item tile | Photo 4:5, favourite heart top-right, name + category below; `Pressable` scale 0.97 on press |
| Filter chips | Sunken fill, accent when selected, horizontal scroll row |
| Outfit slot | Dashed outline empty slot with category icon + label; filled slot shows cut-out/thumb |
| Suggestion card | Large card with item collage, reason line(s) in ink-soft, actions: Mark worn · More |
| Bottom sheet | Radius 28 top, drag handle, used for pickers, filters, add-photo source |
| Snackbar | Floating, ink background; Undo action for deletes |
| Success | `showSuccess` checkmark pop (spring) for saves |
| Stat tile | `AnimatedCount` number in Fraunces + label; charts via fl_chart using item colours or accent ramp |
| Empty state | Icon circle, headline (Fraunces 22), one sentence, one button |
| Skeleton | `Skeleton` shimmer shaped like the final content |
| Dialogs | Title in Fraunces, destructive action in error colour, cancel left |

### 4.1 Interactive buttons and controls (applies to every tappable element)
| State | Behaviour |
|---|---|
| Rest | Clear affordance: filled/tonal/outlined; icon + label where space allows |
| Pressed | Within 100 ms: scale to 0.96 (`Pressable`, Motion.fast), ink ripple in accent at 12% alpha, filled buttons darken 8% |
| Released | Spring back with `Motion.spring` (slight overshoot) |
| Haptic | `selectionClick` on chips, toggles, tabs, reel snaps; `lightImpact` on primary actions (Save, Wear this, Spin); `mediumImpact` on wheel stop; none on plain navigation rows |
| Loading | `AsyncButton`: label cross-fades to a spinner, width stays fixed, further taps ignored (no double submit) |
| Success | Spinner morphs to ✓ for 600 ms, then `showSuccess` pop or navigation |
| Error | Button shakes once (6 px, 300 ms), returns to rest; message shown in snackbar or inline |
| Disabled | 38% opacity, no ripple; tapping shows a tooltip/snackbar saying *why* ("Add a name to save") |
| Focus (keyboard/TalkBack) | 2 px accent focus ring, radius matches control |
| Toggle / favourite | Heart fills with a 1.2× pop and colour sweep; un-favourite shrinks back |
| Chips | Selected chip animates fill from the tap point; check icon slides in |
| FAB | Rotates + to × when the add sheet opens; sheet options stagger in |
| Long press | Item tiles: lift (scale 1.03 + shadow) and show quick actions (Favourite, Wear, Delete) |
| Swipe | Wardrobe list rows: swipe to favourite/delete with colour reveal and haptic at threshold |

Checklist for every new screen: each control has pressed, disabled and (if async) loading states; no dead taps; tap target ≥ 48 dp even when the visual is smaller.

### 4.2 "What to wear" wheel
- **Look:** a warm, physical dial — surface-coloured disc with hairline segment dividers, each segment a rounded collage of the outfit's 2–3 thumbnails, segment edge tinted with the outfit's dominant item colour at 15%. Terracotta pointer (teardrop) at 12 o'clock; centre hub is a 72 dp accent **Spin** button with Fraunces label.
- **Size:** Home card wheel 280 dp; full screen up to 90% of width (max 420 dp). Above: weather + occasion chips. Below: result card / slot reels.
- **Feel:** flick to spin (follows finger speed), ticks + haptics as segments pass the pointer, decelerates with friction, small overshoot and settle. Pointer wiggles on each tick. Idle wheel breathes (very slow 2° sway) to invite a spin — stops after first use and under reduce motion.
- **Landing:** winning segment lifts and scales 1.08, others dim to 60%; result card slides up (Motion.medium) with the outfit, reason line and buttons: **Wear this** (filled), Spin again (tonal), Tweak, Save, Try on (icon buttons with labels).
- **Slot reels (Tweak):** one horizontal reel per slot, item thumbnails 4:5 on rounded cards, centre item enlarged, snap with haptic tick; lock icon top-right of the centre card (locked = accent outline + filled lock). Reels animate in a stagger under the wheel.
- **First-time hint:** a one-time coach mark "Flick to spin, or tap Spin" with a hand gesture animation.
- **Empty/low wardrobe:** greyed wheel outline with missing slot icons and a friendly CTA.
- **Accessibility:** "Pick for me" text button beside the wheel; result announced; reels operable with TalkBack swipe actions; all motion off under reduce motion.

### 4.3 Sign-in screen
- Full-bleed warm background, Fraunces headline "Your wardrobe, with you", short line on privacy ("Your photos stay on this phone").
- Buttons stacked, full width, 52 dp: **Continue with Google** (white surface, Google mark per brand rules), **Continue with email** (filled accent), **Continue as guest** (text button). Terms + privacy links in small text.
- Email screen: segmented Sign in / Sign up, inline validation as you type, password show/hide, strength hint on sign-up, "Forgot password?" link. Errors inline under the field, never as dialogs.

### 4.4 Store import screens
- **Store picker:** search field + 3-column grid of store tiles (coloured monogram badge — no third-party logos bundled — on surface card, store name below, radius 20); "Other (any link)" tile last. Tap = §4.1 press + navigate with shared-axis transition. Recently used stores pinned on top.
- **Link screen:** store logo + name header, large multiline link field, clipboard chip ("Paste link from Myntra") that pops in when detected, secondary "Open Myntra" button, primary **Import**. Each link becomes a row with a progress shimmer → thumbnail + title on success, or a reason + retry on failure.
- Store logos are used only to identify where the link comes from; no partnership implied (small "Not affiliated" note).

## 5. Motion

| Token | Value | Use |
|---|---|---|
| fast | 120 ms | Press feedback, chip toggle |
| short | 200 ms | Fades, icon swaps |
| medium | 320 ms | Page transitions, sheet open |
| long | 480 ms | Hero, success pop |
| stagger | 45 ms | Grid/list `Reveal` entrance |
| Curves | standard = easeInOutCubicEmphasized, enter = easeOutCubic, exit = easeInCubic, spring = easeOutBack | |

- Hero from grid tile → item detail (tag via `?h=`).
- Shared-axis/fade-through between tabs (`animations`).
- Haptic tick on tab change and favourite.
- If the OS "remove animations" setting is on, durations drop to zero and reveals render instantly.
- Target 60 fps on mid-range devices; no animation on scroll-driven layout.

## 6. Key screens — intent and layout

| Screen | Must communicate | Layout notes |
|---|---|---|
| Onboarding | "Your wardrobe, private and organised" | 3 full-bleed pages with large Fraunces headline; prefs page with chip groups; Skip always top-right |
| Home | Today's outfit + why | Greeting + date; **"What to wear" wheel card** with weather/occasion chips (hero); recent items row; backup nudge card when due |
| Outfit wheel (full) | Deciding is fun and fast | Big wheel, chips above, result card / slot reels below |
| Sign-in | Quick, trustworthy | See §4.3 |
| Store picker / import | Pick a store, paste, done | See §4.4 |
| Wardrobe | Everything I own, findable | Search bar, filter chip row, sort menu, 2-col grid, FAB (add sheet: Camera · Gallery · Import from store) |
| Item form | Quick, forgiving entry | Photo on top, colour swatch auto-filled, category chips, collapsible "More details" |
| Item detail | The piece and its history | Large photo (Hero), favourite, metadata rows, wear stats, actions row |
| Create | Building a look is fun | Slot board centred; save bar pinned; no ads |
| Outfit detail | The look, ready to use | Collage, actions: Share · Plan · Mark worn |
| Suggestions | Choices with reasons | Weather + occasion segmented pickers, vertical list of 5 cards |
| Calendar | My week at a glance | table_calendar with outfit dot markers; selected day card below |
| Try-on | Playful preview | Avatar stage, item tray at bottom, avatar settings sheet |
| Analytics | What I actually wear | Stat tiles row, category donut, colour palette strip, most/least worn lists, unused items |
| Community feed | Inspiration, safely | Post cards with photo carousel, author, like count; overflow ⋯ for Report/Block |
| Profile | Hub | Header card (accent) with counts; list of destinations |

## 7. Accessibility and inclusivity
- Contrast ≥ 4.5:1 for text (accent on background checked for buttons with white text).
- Touch targets ≥ 48 dp; semantics labels on every image tile ("Navy shirt, Tops, favourite").
- Text scale to 200% and landscape without overflow (tested).
- Colour names always shown with swatches — colour is never the only signal.
- Avatar offers multiple body shapes and skin tones; neutral default; no gendered assumptions in copy.

## 8. Content guidelines
- Buttons are verbs: "Add item", "Save outfit", "Mark worn", "Export backup".
- Errors: what happened + what to do ("Couldn't save the photo. Check storage space and try again.").
- Limits: "Free plan holds 150 items. Premium is coming soon." — no fake purchase.
- Community: guidelines link at sign-up; report reasons in plain words.

## 9. Ads in the UI (later release)
- **v1.0 has no ads** and reserves no space for them.
- When added: banners only at the bottom of Wardrobe, Analytics, Calendar, Community; reserved height so content doesn't jump.
- Never on onboarding, item form, outfit creator, try-on, or dialogs.

## 10. Deliverables and review
- Golden screenshots: `flutter test tool/screens/screens_test.dart --update-goldens` → `tool/screens/out/` for review in light and dark.
- Remaining design pass: outfit wheel (new), sign-in, store import, item detail, try-on, calendar, analytics, community screens; button-state audit (§4.1) on every screen.
- Play Store assets per `docs/STORE_LISTING.md` (8 screenshots, feature graphic) should reuse the same palette and Fraunces headlines.
