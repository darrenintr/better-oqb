# Better OQB

Better OQB is a Flutter study client for the Hong Kong Education City Online
Question Bank (`oqb.edcity.hk`). The real OQB website runs inside an embedded
browser and stays responsible for login, permissions and authentication;
Better OQB uses OQB's JSON API from that same authenticated page and renders
a responsive study interface for phones, tablets and desktops.

It does not bypass permissions, mirror the question database, or store your
OQB password, token or trial session keys.

## How it works

```text
Flutter UI (CatalogView, StudyView, review)
        │
StudyController / CatalogController      lib/src/controllers/
        │
OqbRepository + typed models             lib/src/services/, lib/src/models/
        │
OqbRequests → OqbWebViewApiClient        endpoint layouts, request ids, timeouts
        │
window.betterOqbApi (assets/oqb_api_client.js)
        │  same-origin fetch, token + sesskey stay in this closure
https://oqb.edcity.hk/api/...
```

- **Login** happens on the real OQB page. If you are not signed in, Better OQB
  shows the original page automatically and switches back once OQB has an
  authenticated session.
- **Home** is built from `get_usable_packages` (banks the account can use,
  with topic/difficulty counts), `load_papers` (papers to start/resume, preset
  papers), `load_submitted_papers` and `/public/meta.json` labels.
- **Studying** calls `start_trial` and renders each `trial_question` directly
  from API data (HTML, tables and images preserved). Navigation, jumping and
  answer selection are local and immediate; answers are saved with
  `save_trial` using the trial-question id, with a visible
  saved / unsaved / saving / not-saved state, automatic retry and manual retry.
  Answers are never discarded until OQB accepts them.
- **Exercise papers** have a "Show answer" button, like OQB's own Show:
  it checks the question (`status=submitted`), marks the correct choice and
  locks that answer. Test papers do not have it.
- **Ask ChatGPT why**: when an answer is wrong (after "Show answer" on an
  exercise, or in review), a button opens ChatGPT with the question, all
  options, your answer and the correct answer already in the chat box. The
  same text is copied to the clipboard in case the box is not pre-filled.
  Signed image URLs are never included; image questions say so, so you can
  attach a screenshot.
- **Submitting** is only possible from a confirmation dialog. It first saves
  any pending answers and refuses to submit if they cannot be saved.
- **Review** uses `start_trial(opts[review]=1)` and a detailed `load_paper`
  to show score, per-question correctness, suggested/model answers and
  topic/difficulty breakdowns.
- **Original OQB** is always one tap away (app bar or the study ⋮ menu). During
  an attempt it opens at the same question. If you open a paper in the
  original page, Better OQB picks up its `/paper/{id}/do/{n}` route and opens
  the same attempt at the same question through the API.
- **Compatibility fallback**: if the API cannot load a paper that OQB is
  showing, the older DOM-scraped question view (`assets/oqb_bridge.js`) is
  shown with a "compatibility mode" banner.

The observed API is documented in [`docs/OQB_API_MAP.md`](docs/OQB_API_MAP.md),
including which request/response details are still assumptions.

### Layouts

- Phone: single column, bottom Previous / question grid / Next bar, submit in
  the header.
- Tablet (≥1000 px wide): permanent question navigator panel with
  filters (to do / done / pending or wrong).
- Wide desktop: question and answers side by side so the answers stay visible
  next to long questions and diagrams.
- Images can be tapped to zoom. Keyboard: ←/→ to navigate, A–H or 1–8 to answer.

### Look and feel

The interface uses the Kiln design system (`lib/src/theme/kiln_theme.dart`):
Ivory light and Slate dark themes, serif type for questions and answers, sans
for controls, and one clay accent per screen. Correct and incorrect are always
shown with an icon and a word as well as colour. Fonts (Newsreader, Instrument
Sans, JetBrains Mono) are bundled in `assets/fonts/` under the SIL Open Font
License.

### Privacy and security

- The OQB token is learned inside the page from OQB's own requests and never
  leaves it; Flutter only learns whether a token is available.
- Trial sesskeys are captured from `start_trial` inside the page and never
  leave it.
- Requests are only made to same-origin `/api/` paths on `oqb.edcity.hk`, from
  an allow-list of commands.
- Payloads passed to Flutter have tokens, sesskeys and personal identifiers
  removed. Signed asset URLs are used for rendering only and kept in memory.
- The API inspector (heart-monitor icon) shows redacted traffic and a
  non-sensitive client log (commands, outcomes and payload shapes).

## Platforms

- `flutter_inappwebview` on Android, iOS/iPadOS, macOS and Windows.
- CEF Chromium through `webview_cef` on Linux.

## Bootstrap

Generate Flutter's native runner projects on a machine with Flutter installed:

```bash
flutter create --platforms=android,ios,linux,macos,windows .
python3 scripts/configure_apple_platforms.py
flutter pub get
flutter run -d macos   # or an attached iPhone/iPad/Android device (flutter devices)
```

## App icons

The app icon sources are in [assets/icon/](assets/icon/). They use Material You
colors and a simple question-card/checkmark motif. Because this repository does
not track Flutter-generated native runner directories, the Apple platform
configuration and icon generator run **after flutter create** in the Android,
iOS, macOS and Pencil preview GitHub Actions build jobs.

- **Android:** square and round legacy launcher icons; adaptive foreground and
  background for Android 8+; monochrome foreground for Material You themed icons
  on supported Android 13+ launchers. Android's system chooses the mask and,
  when themed icons are enabled, the wallpaper-derived color.
- **iPhone/iPad:** opaque 1024px universal Light icon, a Dark appearance, and a
  grayscale Tinted appearance for iOS/iPadOS 18+ system icon customization.
  Older OS versions continue using the standard icon.
- **Mac:** the same rounded question-card artwork is rendered into every macOS
  icon size instead of using Flutter's default icon.

To regenerate native assets locally (on macOS, install Cairo with
`brew install cairo` first):

```bash
flutter create --platforms=android,ios,macos .
python3 -m venv .icon-venv
.icon-venv/bin/python -m pip install 'CairoSVG>=2.7,<3' 'Pillow>=11,<13'
.icon-venv/bin/python scripts/generate_app_icons.py --platform all
```

For a single platform, use `--platform android`,
`--platform ios` or `--platform macos`. Do not run `flutter create` again
without regenerating the app icons afterward.

## Development

```bash
flutter analyze
flutter test
```

Tests cover request layouts (including MC answer serialization and the
trial-question vs question id distinction), `start_trial`/review parsing,
malformed payloads, the WebView client protocol, save state and retry,
submission rules, route detection, and phone/tablet/desktop layouts.
