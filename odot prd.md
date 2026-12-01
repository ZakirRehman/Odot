# Product Requirements Document (PRD): ODOT

> **Document Version:** 1.0  
> **Product Name:** ODOT (`odot` — *One Note at a Time*)  
> **Studio / Publisher:** AllDotStudios (`com.alldotstudios.odot`)  
> **Platforms:** iOS (`15.0+`) & Android (`API 24+` / Android 7.0+)  
> **Related Specs:** `ANTIGRAVITY_BUILD_PLAN.md` (Engineering Blueprint), `ODOT_DESIGN_SYSTEM.md` (UI/UX Design System)  

---

## 1. Executive Summary & Product Vision

**ODOT** is a cross-platform minimalist focus and capture app built around a radical constraint: **one active note at a time**. While traditional to-do apps overwhelm users with endless lists, folders, and notifications, ODOT gives the user a single frosted-glass card that mirrors directly onto their **Home Screen** and **Lock Screen (`● Live`)**, transforming their phone's lock screen into an effortless memory anchor.

By pairing Mononote's proven single-card interaction model with **100% local Siri-style voice-to-logical-note capture**, **full Android + legacy iOS/Android support**, and **AllDotStudios' signature transparent glass theme**, ODOT solves two major market gaps:
1. **Platform & Legacy Exclusion:** Mononote is iOS-only and locks modern features behind recent OS versions; ODOT brings the experience to both Android and iPhones down to `iOS 15.0` and `Android 7.0`.
2. **Capture Friction:** Typing a reminder while walking or driving breaks focus; ODOT's local voice agent turns messy spoken thoughts into crisp, logical notes offline in milliseconds.

---

## 2. Target Audience & User Personas

| Persona | Core Pain Point | How ODOT Solves It |
| :--- | :--- | :--- |
| **The Distracted Doer (Primary)** | Writes 20 tasks in a to-do app, feels overwhelmed, and forgets the single thing they actually needed to do after lunch. | Enforces one active card at a time and pins it directly to the Lock Screen so it is seen on every glance. |
| **The Hands-Free Commuter** | Thinks of urgent errands while driving, walking, or carrying groceries, and doesn't want cloud AI latency or subscriptions. | Captures natural speech locally (*"Hey Siri, add a note in Odot..."* or in-app orb) and cleans it into a sharp note offline. |
| **The Minimalist Aesthetic Lover** | Dislikes cluttered utility apps and wants their phone's Home Screen and Lock Screen to look clean, transparent, and cohesive. | Delivers a pure translucent glass UI powered by AllDotStudios' palette with swappable frost/wallpaper themes. |
| **The Legacy / Budget Device User** | Uses an older iPhone (6s/7/8/X) or mid-range Android phone that lags with heavy animations or is excluded from iOS 16+ exclusive apps. | Runs smoothly at 60 FPS via automatic GPU capability fallbacks and graceful Lock Screen degradation. |

---

## 3. Product Scope & Release Phases

### Phase 1: MVP Launch (v1.0 — Core Single-Note + Local Voice + Glass UI)
* Single active note card per profile with inline editing and 280-character soft progress ring.
* 3-State interaction flow (`Write` $\rightarrow$ `Done` $\rightarrow$ `[Archive | ○ Go Live / ● Live | Trash]`).
* 4 transparent glass themes derived from the AllDotStudios logo (`Studio Obsidian`, `Studio Frost`, `Stealth Glass`, `Wallpaper Glass`).
* Local SQLite Archive history with search, restore-to-active, and soft-delete recovery.
* Native Home Screen Widgets (iOS `WidgetKit` & Android `AppWidget`).
* Native Lock Screen `● Live` persistence (iOS `16.1+` Live Activities, iOS `15.0` pinned notification fallback, Android `7.0+` persistent Lock Screen card).
* 100% local voice capture (In-App Voice Orb + iOS Siri App Intent with phonetic aliases) and deterministic logical text cleanup.

### Phase 2: Fast-Follow Enhancements (v1.1)
* Multiple Profiles (`Personal`, `Work`, custom profiles) with independent active notes and per-profile themes.
* Optional downloadable on-device tiny SLM (`Qwen-0.6B-Q4`) for `4 GB+` RAM devices to handle complex multi-sentence voice restructuring.
* Android Quick Settings Tile and Lock Screen shortcut integration.

---

## 4. Functional Requirements & User Stories

### Epic 1: Single-Card Capture & 3-State Lifecycle
* **FR-1.1 (Instant Focus Launch):** Launching the app opens directly onto the single active note card. If the card is empty, the keyboard opens automatically (configurable via Quick Start setting).
* **FR-1.2 (Soft Character Guidance):** As the user types, the bottom-right circular progress ring fills proportionally up to `280` characters without hard-blocking longer text.
* **FR-1.3 (Commit to Action Mode):** Tapping the full-width **`Done`** pill dismisses the keyboard and transitions the bottom bar into three controls: **Archive**, **`○ Go Live`**, and **Trash**.
* **FR-1.4 (Inline Re-Editing):** Tapping anywhere inside a committed note card returns it to Edit Mode with the `Done` pill restored.
* **FR-1.5 (Archive & Trash):** Tapping **Archive** saves the note to history and clears the active card; tapping **Trash** moves it to soft-deleted history (7-day retention) and clears the active card. Both actions automatically turn off **`● Live`**.

### Epic 2: Lock Screen (`● Live`) & Home Screen Presence
* **FR-2.1 (One-Tap Lock Screen Pinning):** Tapping **`○ Go Live`** toggles the button to **`● Live`** (illuminating the Studio Crimson dot) and displays the active note on the device Lock Screen.
* **FR-2.2 (Live Synchronization):** Editing the text of a note while **`● Live`** is active immediately updates the Lock Screen banner and Home Screen widget without requiring the user to toggle `Go Live` off and on.
* **FR-2.3 (Cross-Version Lock Screen Compatibility):**
  * On `iOS 16.1+`, render a native `ActivityKit` Lock Screen banner and Dynamic Island view.
  * On `iOS 15.0–16.0`, automatically fall back to a persistent local notification banner + `WidgetKit` widget.
  * On `Android 7.0+ (API 24+)`, render a silent, ongoing Lock Screen notification card (`VISIBILITY_PUBLIC`).
* **FR-2.4 (Always-On Home Screen Widget):** Provide Small and Medium Home Screen widgets on both iOS and Android that mirror the active note and match the user's selected transparent glass theme.

### Epic 3: 100% Local Voice-to-Logical-Note Agent
* **FR-3.1 (Zero-Network Voice Capture):** All speech recognition and text cleanup must execute strictly on-device with airplane mode enabled.
* **FR-3.2 (Siri & In-App Triggers):**
  * Users can tap the in-app **Voice Orb** to dictate a note with real-time visual amplitude feedback.
  * iOS users can invoke Siri (*"Hey Siri, add a note in Odot"*, recognizing `"Odot"`, `"O dot"`, and `"Oh dot"`) to capture a note hands-free even while locked.
* **FR-3.3 (Logical Text Cleanup):** Raw spoken transcripts must pass through `LogicalNoteCleaner` to strip filler words (*"um"*, *"uh"*, *"like"*), remove conversational prefixes (*"remind me to"*, *"make a note to"*), capitalize cleanly, and output a concise action statement.
* **FR-3.4 (Voice-Triggered Lock Screen Pinning):** Speaking *"go live"* or *"put this on my lock screen"* at the end of dictation automatically strips the command phrase and activates **`● Live`**.

### Epic 4: Transparent Glass Theme Engine & Archive Management
* **FR-4.1 (Strict Transparency Aesthetic):** All cards, pills, circular buttons, and modal sheets must render as translucent glass surfaces using AllDotStudios' extracted brand palette (`Obsidian Navy`, `Royal Purple`, `Electric Violet`, `Orchid Magenta`, `Studio Crimson`, `Pure Frost White`).
* **FR-4.2 (Theme & Typography Customization):** From the top-right **`•••`** menu sheet, users can switch between 4 glass themes (`Studio Obsidian`, `Studio Frost`, `Stealth Glass`, `Wallpaper Glass`) and 3 font styles (`Sans`, `Monospace`, `Serif`).
* **FR-4.3 (Archive Search & Restore):** Users can browse, keyword-search, permanently delete, or **Restore** any archived note back into the active slot with one tap.

---

## 5. Non-Functional Requirements (NFRs)

| Category | Requirement & Target Metric |
| :--- | :--- |
| **Cold Start Latency** | App launches to interactive note card in `< 600ms` on mid-range devices (`iPhone 11` / `Pixel 6a`). |
| **Frame Rate & GPU Budget** | Locked `60 FPS` (or `120 FPS` on ProMotion/LTPO displays). Automatically disables live `BackdropFilter` on `< 3 GB` RAM or legacy OS devices in favor of pre-blurred translucent assets. |
| **Voice Cleanup Latency** | Tier 1 deterministic logical text cleanup completes in `< 5ms` after speech-to-text finalization. |
| **Privacy & Data Ownership** | `0` analytics trackers, `0` cloud servers, `0` user accounts required. All notes reside strictly in local encrypted-at-rest OS storage (`SQLite` + App Group). |
| **Battery Impact** | Background battery consumption `< 1%` per 24 hours while **`● Live`** is active (leveraging OS-native `ActivityKit` / `WidgetKit` / low-priority Android `ForegroundService`). |
| **Accessibility** | Full VoiceOver (iOS) and TalkBack (Android) labels on all icon buttons (`Voice`, `•••`, `Archive`, `Go Live`, `Trash`), Dynamic Type scaling support, and automatic high-contrast tint adjustment when OS *"Reduce Transparency"* is enabled. |

---

## 6. Permissions & App Store / Play Store Compliance

* **Microphone & Speech Recognition (`RECORD_AUDIO`, `NSSpeechRecognitionUsageDescription`):** Requested *only* when the user first taps the Voice Orb or invokes Siri—never on cold launch. Denying permission gracefully hides/disables voice features while keeping manual typing 100% functional.
* **Notifications (`POST_NOTIFICATIONS` on Android 13+, `UNUserNotificationCenter` on iOS 15 fallback):** Requested *only* when the user first taps **`○ Go Live`**.
* **Photo Library (`NSPhotoLibraryUsageDescription` / Android Photo Picker):** Requested *only* when selecting a custom image for the `Wallpaper Glass` theme.
* **Store Listing Metadata:**
  * **Title:** `ODOT: One Note at a Time`
  * **Subtitle / Short Description:** `Minimalist Glass Note & Lock Screen Pin`
  * **Privacy Nutrition Label:** *"Data Not Collected"* (100% on-device storage).

---

## 7. Success Metrics (Post-Launch KPIs)

1. **Time-to-First-Note (`TTFN`):** `> 85%` of new installs create and commit (`Done`) their first note within `30 seconds` of opening the app.
2. **`● Live` Adoption Rate:** `> 60%` of daily active users pin at least one note to their Lock Screen per day.
3. **Voice Capture Conversion:** `> 30%` of notes created via the Voice Orb or Siri Shortcut are committed without requiring manual keyboard edits afterward.
4. **Crash-Free Sessions:** `>= 99.8%` across both modern (`iOS 16–19`, `Android 12–16`) and legacy (`iOS 15`, `Android 7–11`) device cohorts.