# Master Engineering & Product Specification: ODOT (Cross-Platform Flutter)

> **Target Execution Engine:** Antigravity Agentic IDE
> **App Name:** ODOT (Stylized lowercase `odot` in UI & icon; Store Listing: `ODOT: One Note at a Time`)
> **Studio:** AllDotStudios (`com.alldotstudios.odot`)
> **Platforms:** iOS (`15.0+`) & Android (`API 24+` / Android 7.0 Nougat+)
> **Core Philosophy:** *"One note at a time."* A distraction-free, transparency-first frosted glass single-card note app with native Lock Screen persistence, Home Screen widgets, swappable translucent themes, and a 100% offline/local Siri-style voice-to-logical-note agent.

## 1. Agent Execution Rules & Constraints (Read First)

Before generating files or writing code, Antigravity must adhere strictly to these architectural guardrails:

1. **Zero Cloud Dependency:** Every feature—note persistence, archive search, Home Screen widget updates, Lock Screen pinning, speech-to-text, and logical text cleanup—must operate **100% locally on-device** with zero external API keys or network calls.

2. **Legacy OS Compatibility Mandate:**

   * **Android:** `minSdk = 24`, `targetSdk = 35`.

   * **iOS:** `IPHONEOS_DEPLOYMENT_TARGET = 15.0`.

   * Modern OS features (iOS `ActivityKit` Live Activities on iOS `16.1+`, live GPU `BackdropFilter` shaders) **must never crash or block builds on older OS versions**. Every advanced capability must route through `DeviceCapabilities` with an automatic runtime fallback.

3. **Strict Single-Note Domain Rule:** The primary screen never renders a scrolling list of tasks. There is exactly **one active note** per profile at any moment. Completing or deleting the active note moves it to the Archive table and resets the card to an empty state.

4. **Strict Transparency-First Visual Rule:** Never use solid opaque colored cards or buttons. Every foreground surface must use frosted `BackdropFilter` glass (`sigma: 18–22` on modern GPUs) with `1px` specular gradient borders, and never nest `BackdropFilter` inside another `BackdropFilter`. On low-RAM (`< 3 GB`) or legacy OS devices, automatically downgrade live blur to pre-blurred translucent assets to lock in 60 FPS.

## 2. Exact UX Flow & State Machine (Pixel-Level Specification)

The primary screen (`OdotScreen`) operates as a deterministic **3-State UI Machine**:

### State 1: Empty / Edit Mode (`1. Write a note`)

* **Top Header (`height: 48`):**

  * **Left:** Subtle translucent **Voice Orb Trigger** button (`36x36` circle, soft Electric Violet pulse ring) to invoke the local voice agent.

  * **Center:** Stylized lowercase **`odot`** title or active Profile name (`16sp`, SemiBold, Frost White).

  * **Right:** Circular translucent glass menu button (`36x36`, `...` horizontal icon) opening the **Settings, Themes & Archive Sheet** (with a subtle `"by AllDotStudios"` footer inside the sheet).

* **Center Hero Card (`Expanded`):**

  * Rounded container (`borderRadius: 28`), frosted translucent glass fill, `1.1px` diagonal specular border (Frost White top-left $\rightarrow$ Orchid Magenta bottom-right).

  * Multi-line borderless `TextField` (`19sp`, line-height `1.45`, hint text: `"Start typing..."`).

  * **Bottom-Right Micro-Indicator:** An `18x18` circular progress ring (`strokeWidth: 2.0`) tracking character count against a soft limit (`280` characters). Empty = `22%` opacity full ring (`○`); typing = proportional Electric Violet/White arc fill; `>= 280` chars = subtle Studio Crimson warning tint.

* **Bottom Action Bar (Keyboard Open):**

  * Full-width smoked-glass pill button (`height: 52`, `borderRadius: 999`) labeled **`Done`**, pinned `12px` above the system keyboard (`MediaQuery.viewInsets.bottom`).

### State 2: Committed / Action Mode (`2. Tap here`)

* **Trigger:** User taps **`Done`** (when text is non-empty) or finishes a local voice capture.

* **Transition:** Keyboard dismisses smoothly (`250ms`, `Curves.easeOutCubic`). The `TextField` switches to read-only display typography (tapping anywhere inside the card re-enters **State 1** for inline editing).

* **Bottom Action Bar Morphs into 3 Controls:**

  1. **Left (`52x52` Circular Glass Button):** **Archive Icon** (tray/box icon). Tapping moves the current note to the Archive database with `status = archived`, clears the active card, ends any active Lock Screen session, and returns to **State 1**.

  2. **Center (`Expanded` Pill Button, `height: 52`, `borderRadius: 999`):** **`○ Go Live` / `● Live` Toggle**.

     * **Inactive (`isLive == false`):** Clear frosted glass fill (`9%` white), hollow ring icon (`○`) + `"Go Live"`.

     * **Active (`isLive == true`):** Smoked obsidian-violet glass fill (`72%` opacity), glowing **Studio Crimson (`#E12222`)** indicator dot (`●`) + `"Live"`, Orchid Magenta specular rim glow, and haptic feedback (`HapticFeedback.mediumImpact()`).

  3. **Right (`52x52` Circular Glass Button):** **Trash Icon**. Tapping moves the note to `status = deleted` (soft-deleted for 7 days in Archive/Trash), clears the card, ends any active Lock Screen session, and returns to **State 1**.

### State 3: Lock Screen & Home Screen Glance (`3. Check lock screen`)

* **Trigger:** User toggles **`○ Go Live`** $\rightarrow$ **`● Live`**.

* **iOS `16.1+` Behavior:** Launches/updates an `ActivityKit` Live Activity displaying a dark frosted translucent banner at the bottom of the Lock Screen (above Flashlight & Camera) with a subtle **`●`** Studio Crimson live dot and in the Dynamic Island compact/expanded views.

* **iOS `15.0–16.0` Fallback Behavior:** Schedules a high-priority local notification (`UNNotificationRequest`) pinned to Notification Center / Lock Screen and updates the `WidgetKit` Home Screen / Lock Screen widget.

* **Android `7.0+` (`API 24+`) Behavior:** Starts a lightweight Foreground Service posting a silent, `ongoing: true`, `VISIBILITY_PUBLIC` custom-styled translucent notification card on the Lock Screen + updates the Android `AppWidget` Home Screen card.

## 3. AllDotStudios Brand Palette & Translucent Theme Engine (`ThemeExtension`)

All colors are derived from the **AllDotStudios** brand mark and engineered exclusively as **transparent glass layers** inside `OdotGlassTheme`.

### Exact Color Tokens (`lib/core/theme/odot_palette.dart`)

* `canvasBase`: `Color(0xFF0E1324)` — Obsidian Navy deep backdrop base (`100%`)

* `auroraPurple`: `Color(0xFF581DB8)` — Royal Purple diffused background orb (`0.22` opacity)

* `auroraMagenta`: `Color(0xFFEC72F7)` — Orchid Magenta ambient orb (`0.14` opacity) & bottom-right specular rim (`0.26` opacity)

* `glassVioletTint`: `Color(0xFF8A38D9)` — Electric Violet glass tint (`0.05` opacity) & active focus ring (`0.55` opacity)

* `glassFrostWhite`: `Color(0xFFFFFFFF)` — Pure Frost White glass base (`0.08` opacity), top-left specular border (`0.28` opacity), and primary text ink

* `smokedPillFill`: `Color(0xFF0E1324)` — Smoked Obsidian glass fill for `Done` & active `● Live` pills (`0.70` opacity)

* `liveDotCrimson`: `Color(0xFFE12222)` — Studio Crimson exclusively for the glowing `● Live` dot and Lock Screen live badge

### Swappable Translucent Theme Presets

1. **`Studio Obsidian` (Default — Signature AllDotStudios Dark Glass):**

   * Backdrop: `Obsidian Navy (#0E1324)` with soft blurred `Royal Purple (#581DB8)` (top-left) and `Orchid Magenta (#EC72F7)` (bottom-right) light orbs.

   * Card Surface: `8%` Frost White + `5%` Electric Violet, `sigma: 22` blur, `1.1px` diagonal Frost-to-Magenta specular border.

   * `Done` / `● Live` Pills: Smoked Obsidian glass (`70%` alpha) + `Studio Crimson (#E12222)` active dot.

2. **`Studio Frost` (Daylight Translucent Glass):**

   * Backdrop: Soft lavender-silver mist (`#F3EFFB` $\rightarrow$ `#E6DDF7`) with low-opacity violet/magenta glow.

   * Card Surface: `36%` Pure Frost White, `sigma: 20` blur, `1.1px` crisp white-to-magenta specular rim, `Obsidian Navy (#0E1324)` text ink.

3. **`Pure Stealth` (Minimal Monochrome Glass):**

   * Backdrop: Deep charcoal (`#0A0C10`) with subtle cool-grey ambient light.

   * Card Surface: `7%` Frost White, `sigma: 20` blur, neutral white specular border, `Studio Crimson` `● Live` dot.

4. **`Wallpaper Glass` (Custom Photo Backdrop):**

   * User selects any local gallery photo (`image_picker`), blurred at `sigma: 28` behind the UI, paired with an adaptive dark/light frosted card overlay.

### Legacy GPU Fallback Rule (`GlassSurface` Widget)

```
// Pseudocode rule Antigravity must implement in lib/core/theme/glass_surface.dart
if (DeviceCapabilities.supportsLiveBlur) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
      child: decoratedGlassContainer,
    ),
  );
} else {
  // Legacy iOS 15 / Android 7-10 low-RAM path: zero BackdropFilter cost, 60 FPS guaranteed
  return Container(
    decoration: highContrastTranslucentGradientDecoration,
    child: child,
  );
}

```

## 4. 100% Local "Siri-Style" Voice-to-Logical-Note Architecture

The voice agent acts as a local spoken-thought cleaner: the user speaks naturally, and the system converts raw speech into a concise, logical, actionable note without internet access.

### 4.1 Trigger Mechanisms & Phonetic Aliases

* **In-App Voice Orb:** Tapping the top-left orb (or long-pressing the empty note card) opens `VoiceOrbOverlay` with a smooth 60 FPS Electric Violet & Orchid Magenta audio-amplitude ring.

* **iOS Siri Integration (`AppIntents`):** Register an iOS `AppIntent` (`CaptureOdotIntent`) and `AppShortcutsProvider` with phonetic synonyms **`"ODOT"`**, **`"Odot"`**, **`"O dot"`**, and **`"Oh dot"`** so users can say *"Hey Siri, add a note in Odot"* even when the phone is locked. Siri captures the phrase via Apple's on-device speech engine and writes it directly into the shared App Group SQLite database.

* **Android Quick Entry:** Provide an Android `TileService` (Quick Settings tile) and Home Screen 1x1 mic shortcut widget that launches `MainActivity` straight into `VoiceOrbOverlay`.

### 4.2 Local Speech-to-Text (`LocalSttService`)

* **Primary Engine:** `speech_to_text` package initialized with `onDevice: true` and `listenMode: ListenMode.dictation`. Uses native Apple Speech (`SFSpeechRecognizer` on-device) and Android `SpeechRecognizer` offline language packs (`0 MB` app bloat, works on older devices).

* **Auto-Silence Detection:** Automatically stops listening after `1.8 seconds` of silence and passes the raw transcript to `LogicalNoteCleaner`.

### 4.3 Local Logical Text Processor (`LogicalNoteCleaner`)

Must transform rambling speech into a clean, logical note card:

* **Input Example:** *"Um hey odot remind me to uh collect my parcel from the post office right after lunch today please"*

* **Output Example:** `"Collect my parcel from the post office after lunch"`

Implement a **Two-Tier Local Engine**:

1. **Tier 1 (Default — Runs on 100% of Devices in `< 2ms`, `0 MB`):** Deterministic Pure-Dart NLP Pipeline:

   * **Wake & Filler Removal:** Regex strip for `"odot"`, `"o dot"`, `"oh dot"`, `"um"`, `"uh"`, `"er"`, `"like"`, `"you know"`, `"basically"`, `"actually"`.

   * **Command Prefix Stripping:** Strip conversational openers (`"hey"`, `"can you"`, `"please"`, `"remind me to"`, `"make a note to"`, `"add a note"`, `"i need to"`, `"don't forget to"`, `"note to self"`).

   * **Pronoun & Grammar Normalization:** Convert `"remind me to check my..."` $\rightarrow$ `"Check my..."`; collapse repeated adjacent words (`"to to"` $\rightarrow$ `"to"`); trim trailing politeness fillers (`"please"`, `"thanks"`, `"thank you"`).

   * **Smart Formatting:** Capitalize sentence start, normalize whitespace, and enforce clean punctuation.

   * **Voice Command Detection:** If the user says *"Go live"* or *"Put this on my lock screen"* at the end of their sentence, strip the command phrase and automatically set `isLive = true` upon completion.

2. **Tier 2 (Optional Enhancement for `4 GB+` RAM Devices):**

   * Allow an optional in-app download of a quantized tiny SLM (e.g., `Qwen-0.6B-Q4` via `flutter_gemma` or `llamadart`) running in a background Dart `Isolate` for complex multi-clause restructuring, automatically falling back to Tier 1 on devices with `< 4 GB` RAM.

## 5. Technical Stack & Directory Structure

### Verified Flutter Packages (`pubspec.yaml`)

```
dependencies:
  flutter:
    sdk: flutter
  flutter_riverpod: ^2.6.1
  drift: ^2.24.0
  sqlite3_flutter_libs: ^0.5.30
  path_provider: ^2.1.5
  path: ^1.9.1
  home_widget: ^0.7.0
  live_activities: ^2.2.0
  flutter_local_notifications: ^18.0.1
  speech_to_text: ^7.0.0
  device_info_plus: ^11.3.0
  image_picker: ^1.1.2
  intl: ^0.20.2

dev_dependencies:
  drift_dev: ^2.24.0
  build_runner: ^2.4.14

```

### Canonical Project Tree

```
lib/
├── main.dart
├── app.dart
├── core/
│   ├── capabilities/
│   │   └── device_capabilities.dart      # OS version, RAM check, LiveActivity & blur flags
│   └── theme/
│       ├── odot_palette.dart             # AllDotStudios extracted hex tokens
│       ├── odot_theme_ext.dart           # ThemeExtension (Studio Obsidian, Frost, Stealth, Wallpaper)
│       └── glass_surface.dart            # Adaptive BackdropFilter vs legacy fallback widget
├── data/
│   ├── database/
│   │   ├── app_database.dart             # Drift SQLite schema (Notes + Profiles + Settings)
│   │   └── app_database.g.dart
│   └── repositories/
│       └── note_repository.dart          # Single active note CRUD, archive, restore, profiles
├── domain/
│   ├── models/
│   │   ├── note_model.dart
│   │   └── profile_model.dart
│   └── voice/
│       ├── local_stt_service.dart        # On-device speech_to_text wrapper
│       └── logical_note_cleaner.dart     # Deterministic NLP + voice command parser
├── platform/
│   ├── lock_screen_service.dart          # Routes iOS 16.1+ ActivityKit vs iOS 15 / Android ongoing banner
│   └── home_widget_service.dart          # Syncs active note & theme tokens to WidgetKit / AppWidget
└── presentation/
    ├── providers/
    │   ├── note_providers.dart
    │   └── theme_provider.dart
    ├── screens/
    │   └── odot_screen.dart              # Main single-card screen + 3-state bottom bar
    └── widgets/
        ├── voice_orb_overlay.dart        # Local Siri-style listening modal + live transcript
        ├── menu_bottom_sheet.dart        # Top-right '...' sheet (Themes, Profiles, Archive, Studio credit)
        └── archive_view.dart             # Searchable list of completed/archived notes with Restore

```

## 6. Database Schema (Drift / SQLite)

```
class Profiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 32)(); // e.g., "Personal", "Work"
  TextColumn get themeId => text().withDefault(const Constant('studio_obsidian'))();
  DateTimeColumn get createdAt => dateTime().defaultValue(currentDateAndTime)();
}

class Notes extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId => integer().references(Profiles, #id)();
  TextColumn get content => text()();
  // 'active' (max 1 per profile), 'archived', or 'deleted'
  TextColumn get status => text().withDefault(const Constant('active'))();
  BoolColumn get isLive => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().defaultValue(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().defaultValue(currentDateAndTime)();
}

```

## 7. Native Platform Configuration Checklist

Antigravity must generate and configure the following native extensions alongside the Dart codebase:

### 7.1 iOS Native Setup (`ios/`)

1. **Bundle ID & App Group:** Configure `com.alldotstudios.odot` and enable App Group `group.com.alldotstudios.odot` on both `Runner` and `OdotWidgetExtension` targets so SQLite/UserDefaults share the active note and theme tokens.

2. **`Info.plist` Keys:**

   * `NSSupportsLiveActivities = YES`

   * `NSSpeechRecognitionUsageDescription`

   * `NSMicrophoneUsageDescription`

   * `NSPhotoLibraryUsageDescription`

3. **WidgetKit & Live Activity Extension (`ios/OdotWidget/`):**

   * Implement `OdotHomeWidget` (Small, Medium, and Lock Screen `accessoryRectangular` widgets) rendering the active note on a translucent frosted card with the `Studio Crimson` dot when live.

   * Guard `OdotLiveActivity` with `@available(iOS 16.1, *)` using `ActivityConfiguration(for: OdotAttributes.self)` so iOS `15.0` devices compile and run without symbol errors.

4. **Siri App Intent (`ios/Runner/CaptureOdotIntent.swift`):**

   * Guard with `@available(iOS 16.0, *)` and register `AppShortcutsProvider` with phonetic synonyms (`"Odot"`, `"O dot"`, `"Oh dot"`) to capture spoken text, run cleanup, save to the App Group container, and refresh `WidgetCenter`.

### 7.2 Android Native Setup (`android/`)

1. **Application ID & Manifest (`com.alldotstudios.odot`):**

   * Declare `RECORD_AUDIO`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_SPECIAL_USE`, and `POST_NOTIFICATIONS` (Android 13+ runtime prompt when user first taps `○ Go Live`).

2. **Home Screen AppWidget (`android/app/src/main/res/layout/odot_widget.xml`):**

   * Rounded translucent frosted card layout (`24dp` corner radius) with subtle Orchid Magenta border synced via `HomeWidgetProvider`.

   * Tapping the widget launches `MainActivity` directly into Edit Mode.

3. **Lock Screen Ongoing Notification (`LockScreenService`):**

   * Create a silent, low-importance notification channel (`odot_live_channel`, `IMPORTANCE_LOW`, `lockscreenVisibility = Notification.VISIBILITY_PUBLIC`) styled with a clean title (`odot`) and the active note body so it remains visible on the Lock Screen without ringing or vibrating.

## 8. Step-by-Step Build Milestones for Antigravity

Execute in this exact sequence, verifying compilation and tests after each milestone:

* **Milestone 1 — Core Project, Palette & Drift DB:**
  Initialize `com.alldotstudios.odot` with `minSdk 24` and `iOS 15.0`. Implement `DeviceCapabilities`, `OdotPalette`, `OdotThemeExtension` (4 translucent themes), `GlassSurface` (live blur + legacy fallback), and Drift database with single-active-note enforcement.

* **Milestone 2 — ODOT 3-State UI & Archive Sheet:**
  Build `OdotScreen` with the exact `Done` $\rightarrow$ `[Archive | ○ Go Live / ● Live | Trash]` animated transition, bottom-right character ring, and the top-right `...` bottom sheet (Theme switcher, Profile switcher, Font style toggle, Archive restore list, and `by AllDotStudios` footer).

* **Milestone 3 — Local Voice-to-Logical-Note Agent:**
  Build `LocalSttService`, `LogicalNoteCleaner` (with unit tests covering wake-word/filler stripping, command prefixes, and *"go live"* voice triggers), and `VoiceOrbOverlay`.

* **Milestone 4 — Home Screen Widgets (`home_widget`):**
  Generate SwiftUI `WidgetKit` extension (iOS) and XML `AppWidgetProvider` (Android) synced automatically whenever a note is saved, edited, archived, or re-themed.

* **Milestone 5 — Lock Screen `● Live` Bridge & Siri Intent:**
  Implement iOS `16.1+` `ActivityKit` Live Activity, iOS `15.0` local notification fallback, Android `7.0+` persistent Lock Screen card, and iOS `AppIntent` Siri shortcut with phonetic aliases.

* **Milestone 6 — Verification & Edge-Case Audit:**
  Verify empty-note guards, keyboard inset animations, text contrast across all 4 transparent glass themes, offline airplane-mode voice dictation, and graceful degradation when notification/microphone permissions are denied.