# UI/UX Design System & Component Specification: ODOT

> **Product:** ODOT (`odot` — *One Note at a Time*)
> **Studio:** AllDotStudios
> **Design Direction:** Exact Mononote spatial layout & 3-state interaction choreography, rendered in a **strict transparency-first frosted glass system** driven by the AllDotStudios brand palette.
> **Target Devices:** iOS (`15.0+`, Dynamic Island & Home-button form factors) & Android (`API 24+`, gesture & 3-button nav form factors).

---

## 1. Visual Philosophy & Spatial Geometry

ODOT preserves **100% of Mononote's minimalist spatial discipline**—one floating hero card centered on an open canvas with zero toolbars, zero sidebars, and zero task lists—while replacing opaque flat surfaces with **refractive translucent glass** inspired by your AllDotStudios controller mark:

1. **Same Skeleton, Transparent Skin:** Every padding ratio, corner radius, typography hierarchy, and button position matches the Mononote reference screens and video flow (`Write` $\rightarrow$ `Done` $\rightarrow$ `Go Live` $\rightarrow$ `Lock Screen`).
2. **Logo-Driven Transparent Buttons:** Instead of plain flat black/white buttons, ODOT's interactive pills and circular triggers use **translucent smoked-violet and frosted glass** framed by `1px` **Orchid Magenta (`#EC72F7`)** and **Electric Violet (`#8A38D9`)** specular rims, with **Studio Crimson (`#E12222`)** illuminating the **`● Live`** indicator.
3. **Depth Behind Glass:** Because transparent glass needs soft light behind it to look genuinely translucent, the backdrop features subtle, slow-breathing ambient light orbs in **Royal Purple (`#581DB8`)** and **Orchid Magenta (`#EC72F7`)** over an **Obsidian Navy (`#0E1324`)** void (or soft lavender mist in Daylight mode).

---

## 2. Color System & Transparency Tokens

Every color in ODOT is sampled directly from the **AllDotStudios** logo and expressed as **alpha-blended glass layers** (never solid flat fills on foreground controls).

### 2.1 Core Brand Swatches
| Token Name | Hex | Logo Origin | Alpha Usage Rules |
| :--- | :--- | :--- | :--- |
| `obsidianNavy` | `#0E1324` | Controller eyes & mouth | `100%` deep backdrop canvas; `68%–74%` smoked glass fill for primary action pills |
| `royalPurple` | `#581DB8` | Lower-left shadow contour | `22%` top-left ambient aurora orb; `18%` pressed button glow |
| `electricViolet` | `#8A38D9` | Mid-body gradient | `6%` card glass tint; `48%` active button border & voice orb aura |
| `orchidMagenta` | `#EC72F7` | Top-right specular highlight | `14%` bottom-right ambient orb; `28%–45%` diagonal `1px` specular glass rim |
| `studioCrimson` | `#E12222` | Controller tongue accent | `100%` `● Live` active indicator dot + `35%` radial outer bloom |
| `pureFrostWhite` | `#FFFFFF` | D-pad, eye catchlight & buttons | `8%` card glass base; `28%` top-left specular border; `95%` primary ink |

### 2.2 Theme Presets (Swappable from `...` Menu)
1. **`Studio Obsidian` (Signature Default):** Deep `#0E1324` canvas + blurred `#581DB8` & `#EC72F7` light orbs + dark smoked-violet glass buttons + crisp white text.
2. **`Studio Frost` (Daylight Translucent):** Soft translucent lavender-white mist (`#F4F0FC`) + high-clarity white frosted card (`34%` alpha) + smoked-violet logo-tinted buttons + `#0E1324` ink.
3. **`Stealth Glass` (Ultra-Minimal):** Near-black `#090B11` backdrop + subtle neutral frost glass + `Studio Crimson` `● Live` dot.
4. **`Wallpaper Glass`:** User's blurred gallery image (`sigma: 28`) behind the standard translucent glass card and logo-themed buttons.

---

## 3. Typography & Iconography

* **Primary UI Font:** `SF Pro Display` / `SF Pro Text` on iOS; `Inter` / `Roboto` on Android (configurable in `...` menu to **Sans**, **Monospace**, or **Serif**, matching Mononote's Pro typography options).
* **Type Scale:**
  * **Header Wordmark (`odot`):** `16sp`, `FontWeight.w600`, tracking `+0.3`, lowercase `odot`.
  * **Note Body Text:** `19sp`, `FontWeight.w400`, line-height `1.45` (`27.5sp`), left-aligned, top-anchored inside the card.
  * **Placeholder Text (`Start typing...`):** `19sp`, `FontWeight.w400`, `Pure Frost White` at `34%` opacity.
  * **Button Labels (`Done`, `Go Live`, `Live`):** `15.5sp`, `FontWeight.w600`, tracking `+0.1`.
  * **Lock Screen Banner Text:** `14.5sp`, `FontWeight.w500`, max 2 lines (`TextOverflow.ellipsis`).
* **Icon Style:** Rounded `1.75px` stroke minimalist icons (matching the soft rounded geometry of the AllDotStudios controller D-pad and buttons):
  * **Voice Trigger:** Concentric glowing orb icon (`20dp`).
  * **Menu Trigger:** Three horizontal dots `•••` (`20dp`).
  * **Archive Button:** Minimalist inbox/archive box (`20dp`).
  * **Trash Button:** Minimalist bin (`20dp`).

---

## 4. Screen-by-Screen Blueprint & Exact Measurements

### 4.1 Screen A: Edit Mode (`1. Write a note`)
Replicates Frame `0:04–0:06` of the Mononote video with transparent glass styling:

* **SafeArea Padding:** `horizontal: 20dp`, `top: 8dp`, `bottom: 12dp` above keyboard.
* **Top Navigation Bar (`height: 44dp`):**
  * **Left Slot (`36x36dp` Circle):** Translucent Voice Orb button (`8%` white fill, `1px` Electric Violet border). Subtle breathing pulse when idle.
  * **Center Slot:** Lowercase **`odot`** title (or active profile pill if multiple profiles exist).
  * **Right Slot (`36x36dp` Circle):** Translucent `•••` menu button (`8%` white fill, `1px` Frost-to-Magenta border).
* **Gap (`16dp`):** Vertical breathing space below header.
* **Hero Frosted Note Card (`Expanded`, fills space between header and `Done` button):**
  * **Corner Radius:** `28dp` (continuous smooth curve / squircle feel).
  * **Surface Fill:** `BackdropFilter(sigmaX: 22, sigmaY: 22)` over linear gradient: `Pure Frost White (10%)` + `Electric Violet (5%)` at top-left $\rightarrow$ `Pure Frost White (5%)` at bottom-right.
  * **Specular Border (`1.1dp`):** Diagonal linear gradient from `Pure Frost White (30%)` at top-left to `Orchid Magenta (26%)` at bottom-right.
  * **Inner Padding:** `22dp` left/right/top, `18dp` bottom.
  * **Bottom-Right Progress Ring (`18x18dp`):**
    * Empty state: Hollow ring (`strokeWidth: 2.0`, `Pure Frost White` at `22%`).
    * Typing state: Fills clockwise in `Electric Violet (#8A38D9)` $\rightarrow$ `Orchid Magenta (#EC72F7)` up to `280` characters.
* **Gap (`14dp`):** Vertical space between card and bottom button.
* **Primary `Done` Button (Logo-Themed Transparent Pill):**
  * **Dimensions:** Full width (`double.infinity`), `height: 52dp`, `borderRadius: 999dp` (full stadium pill).
  * **Logo-Themed Transparent Styling:**
    * **Backdrop Blur:** `sigma: 18`.
    * **Fill:** Translucent smoked-violet glass — linear gradient from `Royal Purple (#581DB8)` at `42%` opacity (left) to `Electric Violet (#8A38D9)` at `34%` opacity (right) layered over `Obsidian Navy (#0E1324)` at `55%` opacity.
    * **Rim Border (`1.2dp`):** Crisp diagonal specular border from `Pure Frost White (32%)` to `Orchid Magenta (48%)`.
    * **Label:** `"Done"` centered in `Pure Frost White (96%)`.
    * **Tap Micro-Interaction:** Scales down to `0.97` (`90ms`), flashes `Orchid Magenta` rim to `75%` opacity, triggers `HapticFeedback.lightImpact()`, and dismisses the keyboard.

---

### 4.2 Screen B: Committed Action Mode (`2. Tap here`)
Replicates Frame `0:07–0:08` of the Mononote video once `Done` is tapped and the keyboard slides down:

* **Hero Card State:** Expands smoothly (`250ms`, `Curves.easeOutCubic`) to fill the vertical space freed by the keyboard. Text remains crisp and centered/top-aligned; tapping the card returns smoothly to **Screen A (Edit Mode)**.
* **Bottom 3-Control Action Bar (`height: 54dp`, `12dp` gap between controls):**
  1. **Left Control — Archive Button (`54x54dp` Circle):**
     * **Style:** Transparent smoked-indigo glass (`Obsidian Navy 45%` + `Royal Purple 22%`, `sigma: 18` blur), `1.1dp` `Electric Violet (38%)` border, `Pure Frost White (88%)` archive tray icon.
     * **Action:** Slides card upward into archive (`220ms`), resets card to empty, ends Live Activity if active.
  2. **Center Control — `○ Go Live` / `● Live` Pill (`Expanded`, `height: 54dp`, `borderRadius: 999dp`):**
     * **State 1 — Inactive (`○ Go Live`):**
       * **Fill:** Translucent frosted glass (`Pure Frost White 9%` + `Electric Violet 12%`, `sigma: 18` blur).
       * **Border (`1.1dp`):** `Pure Frost White (24%)` $\rightarrow$ `Orchid Magenta (32%)`.
       * **Content:** `10x10dp` hollow ring (`1.8dp` white stroke) + `8dp` gap + `"Go Live"` (`Pure Frost White 92%`).
     * **State 2 — Active (`● Live`):**
       * **Fill:** Deep logo-themed smoked-violet glass (`Obsidian Navy 68%` + `Royal Purple 36%` $\rightarrow$ `Electric Violet 28%`, `sigma: 20` blur).
       * **Border (`1.3dp`):** Glowing `Orchid Magenta (#EC72F7)` at `55%` opacity with a soft outer ambient shadow (`Orchid Magenta 20%`, `blurRadius: 14`).
       * **Content:** `10x10dp` solid **Studio Crimson (`#E12222`)** dot with a `4dp` crimson outer glow + `8dp` gap + `"Live"` (`Pure Frost White 100%`).
  3. **Right Control — Trash Button (`54x54dp` Circle):**
     * **Style:** Transparent smoked-indigo glass (`Obsidian Navy 45%` + `Royal Purple 22%`, `sigma: 18` blur), `1.1dp` `Orchid Magenta (32%)` border, `Pure Frost White (88%)` trash icon (tints subtle `Studio Crimson 80%` on press).

---

### 4.3 Screen C: Lock Screen & Home Screen Mirrors (`3. Check lock screen`)
Replicates Frame `0:00–0:03` & `0:09–0:10` of the Mononote video:

* **iOS Lock Screen Live Activity Banner (Bottom of Lock Screen, above Flashlight & Camera):**
  * **Container:** Rounded translucent dark frosted glass card (`cornerRadius: 22dp`), `Obsidian Navy (#0E1324)` tinted material (`ultraThinMaterialDark`), `1px` `Orchid Magenta (28%)` inner highlight border.
  * **Content:** Left-aligned active note text (`2 lines max`, `Pure Frost White 95%`) paired with a subtle `6x6dp` **Studio Crimson (`#E12222`)** live status dot in the top-right corner of the banner.
  * **Dynamic Island (iPhone 14 Pro / 15 / 16 / 17):**
    * **Compact Leading:** `6dp` `Studio Crimson` dot.
    * **Compact Trailing:** Lowercase `odot` in `Orchid Magenta` tint.
    * **Expanded:** Full translucent note preview + quick `Done` action button.
* **Android Lock Screen & Home Screen Widget:**
  * **Lock Screen Ongoing Banner:** Silent low-priority translucent dark notification card displaying `odot ● Live` header and the active note body.
  * **Home Screen Widget (2x2 & 4x2):** Mirrors the exact rounded glass card (`24dp` radius), gradient purple-magenta border, and note text on the user's home screen wallpaper.

---

### 4.4 Screen D: Local Voice Agent Overlay (`VoiceOrbOverlay`)
Triggered by tapping the top-left Voice Orb or saying *"Hey Siri, add a note in Odot"*:

* **Presentation:** Translucent bottom sheet (`borderRadius: vertical(top: 32dp)`, `sigma: 26` blur, `Obsidian Navy 78%` + `Royal Purple 24%` fill, `1.2dp` `Orchid Magenta 40%` top rim).
* **Center Visual:** `76x76dp` **Logo-Themed Voice Orb**—a frosted glass sphere with concentric animated rings in **Royal Purple (`#581DB8`)**, **Electric Violet (`#8A38D9`)**, and **Orchid Magenta (`#EC72F7`)** that expand proportionally to microphone decibels.
* **Live Readout:** Shows raw spoken words in `Pure Frost White (55%)` morphing in real time into the cleaned logical note in `Pure Frost White (100%)`, then auto-commits into the main card after `1.8s` of silence.

---

### 4.5 Screen E: `•••` Settings, Themes & Archive Bottom Sheet
Triggered by tapping the top-right `•••` glass circle:

* **Surface:** Same frosted Obsidian-Violet glass sheet (`32dp` top radius, `1.2dp` specular rim).
* **Sections (Top to Bottom):**
  1. **Active Profile Selector:** Horizontal translucent pills (`Personal`, `Work`, `+ New`)—active pill uses the logo's purple-magenta transparent fill.
  2. **Glass Theme Switcher:** 4 circular glass swatches (`Studio Obsidian`, `Studio Frost`, `Stealth Glass`, `Wallpaper Glass`).
  3. **Typography Toggle:** Segmented translucent glass bar (`Sans` | `Mono` | `Serif`).
  4. **Archive History:** Clean list of completed notes rendered as mini frosted glass rows with one-tap **Restore to Active Card** and **Delete**.
  5. **Studio Footer:** Centered `12sp` watermark in `Pure Frost White (38%)`: **`odot • Crafted by AllDotStudios`**.

---

## 5. Motion & Micro-Interaction Specs

| Interaction | Duration | Curve | Visual & Haptic Behavior |
| :--- | :--- | :--- | :--- |
| **`Done` $\rightarrow$ 3-Button Bar Morph** | `240ms` | `Curves.easeOutCubic` | `Done` pill cross-fades & splits horizontally into `[Archive]` + `[○ Go Live]` + `[Trash]` as keyboard retracts |
| **`○ Go Live` $\rightarrow$ `● Live` Toggle** | `200ms` | `Curves.easeOutBack` | Hollow ring morphs into glowing `Studio Crimson` dot; pill fill deepens to smoked violet; `mediumImpact` haptic |
| **Card Tap (Action $\rightarrow$ Edit Mode)** | `180ms` | `Curves.easeOut` | Focus ring lights up in `Electric Violet (45%)`; keyboard rises smoothly with `Done` pill attached |
| **Archive / Trash Swipe or Tap** | `260ms` | `Curves.easeInOutCubic` | Card slides gently upward (`-24dp`) and fades (`opacity 1 -> 0`), replaced by fresh empty glass card |
| **Legacy Device Degradation** | Instant | N/A | On devices with `< 3 GB` RAM or `iOS 15 / Android 7–10`, `BackdropFilter` switches off automatically while keeping identical logo-tinted alpha gradients and specular borders at 60 FPS |