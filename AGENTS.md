# One Launcher — agent guide

For coding agents. Dense on purpose; read this before exploring. **Keep it current:** when you
add a feature, file, channel, pref or gotcha, update the matching section in the same change.

## What it is
Flutter Android launcher, two flavours from one codebase:
- **phone** (`lib/main.dart`, package `com.kirtanya.one_launcher`): home screen with 3 home views
  (= 3 design languages), app drawer, search, settings, TV remote, notification centre.
- **tv** (`lib/main_tv.dart`, `lib/tv/*`, Android `src/tv/`): Google TV launcher. Separate UI
  (`TvDS` in `lib/tv/tv_ds.dart`); shares prefs/palette code. Treat as its own app.
  Search (`tv/tv_search.dart`): left icon sidebar (All · One Stream · YouTube · Netflix · Prime Video · JioHotstar · Crunchyroll, installed ones only); All =
  a row per source, One Stream + YouTube first. YouTube via `tv/youtube_search.dart` (youtubei
  search endpoint, no key; POST through TvActivity "httpGet" with a body); opens in the YouTube TV app.
  **TV Customise = one page per thing** (first row: System settings = the TV's own Settings via
  `TvApps.openSettings`; then `tv_settings.dart` tvSections: Background, Clock,
  Continue watching, Quick actions, Your apps, Jump back in, Streaming apps' rows, Cards & focus,
  Remote & behaviour; then Search, System). `tvSectionsFor(view)` keeps each view's own options;
  the home adds rows to a page via `TvExtras` (page name → actions; '' = Customise itself);
  Hold OK → "Customise …" opens that row's page (`showTvSection`).
  **Show details** (`tv/tv_title.dart`): pure black; backdrop faded by a page-local `_BlackFade`; ONE
  horizontal options line: One Stream logo first (+ "More in One Stream" pill), each other app as just
  its round logo (white ring on focus, RENT/BUY tag when WatchHub lists it only as rent/buy), then
  Trailer + Search everywhere pills; seasons/episodes, reviews, cast right below.
  **TV focus never scales** (user, 2026-10-31: scaling breaks the layout): show focus with an outline,
  fill or glow only. Backdrop Ken Burns zooms are fine.
  **Spotlight** (`tv/tv_spotlight.dart`, part of tv_home; homeView 'spotlight', shares Classic's
  look/prefs): pure black, focused item's picture full screen, title bottom-left (display only),
  one column on the right (Classic's content rows on their side; Your apps first, then Continue
  watching); ↑↓ in it, ←→ columns, ↑ top bar.
  **Google TV** (`tv/tv_google.dart`, part of tv_home; homeView 'googletv', own Customise pages via
  `tvSectionsFor` → `_googleReads`; reference scan in docs/GOOGLE_TV_VIEW.md + docs/google_tv_scan/):
  top bar = pill tabs (Home · Apps · One Stream) + Search / Settings icons + clock; hero carousel =
  Continue watching (max 2) + `Catalog.trending` (≤5 in all, auto-advance 12 s, not in the grid / reduced
  motion); focused it grows (description + "Watch on <app>" pill) and the apps slide down; "Your apps"
  = 5-col grid of 16:9 banners (no banner → icon/letter on a tvTint card), label under the focused
  tile only; in the grid the top bar hides and the grid moves row by row (200 ms). Focus = TvRing
  outline + glow, never scale (test checks the size). Focus labels 'gtv top <id>' / 'gtv hero' / 'gtv app <i>'.
  Google TV's Settings icon opens the side Customise panel, like every view.
  **Tiles** (`tv/tv_tiles.dart`, homeView 'tiles'): Metro Start packed column by column, scrolls sideways.
  "Rows of tiles" sets the tile SIZE; `tvTilesFit` packs into fewer rows when that many would leave the
  screen's right side empty (never below the tallest tile). Test: `test/tv_tiles_fit_test.dart`.
  Tiles draw through `TvTileSurface` (NOT the phone's `TileSurface`, which clips each tile and blurs
  Glass): the fill / Glass tint, edge and sheen are one baked rounded picture (`_RoundFill`), pictures
  are `TvRoundImage`, shading `_shade`; Glass frost is off on TV; no perspective transform unless tilted.
  Background "Focused artwork" (`TvArtWash`): 350 ms crossfade, 450 ms settle, bilinear, dim + both
  shadings one baked layer (`_WashShade`). R4 Tiles route (2026-11-28): raster p50 ~19 → ~10 ms,
  SF p50 33 → 16 ms, frames over 33 ms 32% → 17%; held-key moves still ~20 ms raster.
  **Quick settings — PARKED** (user, 2026-11-06: "don't delete, might use it elsewhere"):
  `tv/tv_quick_settings.dart` + `QuickSettings.kt` (Sony-style bottom band, picker grows up out of an
  item; volume/mute, sleep timer → `SleepTimerReceiver`, screensaver, inputs, network, Bluetooth,
  links only when they resolve; channel qsState / qsVolume / qsMute / qsSleep / qsOpen) still build
  and are tested, but nothing in the launcher opens them (no Settings-key handler either).
  **Default home on Google TV (Sony BRAVIA)**: setting us as Home gives us the HOME role, but
  `launcherx` HomeActivity declares priority 2 (ours 0), so the Home key still opens Google TV.
  Fix (user chose it, 2026-11-06): `ShowNameService.takeHome` — when launcherx's HomeActivity comes
  up (TYPE_WINDOW_STATE_CHANGED) and we hold ROLE_HOME, it starts TvActivity with CATEGORY_HOME
  (→ onNewIntent → homePressed). Needs that accessibility service on (permissions panel lists it as
  "Accessibility: show names & Home"); Google TV flashes briefly first. Dashboard/settings untouched.
  Debug on the TV (hot reload, data kept): debug builds are signed with the release key, so
  `flutter build apk --debug --flavor tv -t lib/main_tv.dart --build-number=<above installed>` →
  `adb install -r` (never let flutter install: a failed install uninstalls = data wiped) →
  start the app → `flutter attach -d <tv> --app-id com.kirtanya.one_launcher.tv -t lib/main_tv.dart
  --pid-file <f>` (flutter run can't read the TV launcher activity). If attach keeps losing the
  TV, pass `--debug-url` from logcat's "Dart VM service is listening on". SIGUSR1 = hot reload,
  SIGUSR2 = hot restart.
  **TV performance** (Impeller/Vulkan on a Mali-G31: the flat TV's Acer R4 and the Sony BRAVIA's
  rtd2885m have the same GPU, so the Sony is a fair test bed). Measure with `TV=ip:port
  tool/tv_jank.sh <label>` (cold start, a fixed D-pad route's fps/p50/p90/p99 from SurfaceFlinger
  `--timestats` — Flutter draws into a SurfaceView, `dumpsys gfxinfo` sees nothing — then 10 s idle,
  which must print "no frames", and PSS). Cold start comes from the system's "Displayed" log line:
  the launcher is the TV's home, so Android can restart it before the script's `am start`, which then
  reports 0. Compare runs by p50: "over 33 ms" and p99 also count the pauses between scripted key
  presses. Run only with the launcher in front (no player, screensaver or system dialog). `--dart-define=PERF_LOG=true` logs build vs raster
  p50/p90 to logcat (`PERF`) every 2 s. `cmd package compile -m speed -f` after installing.
  The cost is all GPU raster (Dart build ~3 ms). On this Mali each multi-stop gradient over a big
  area costs ~10 ms a frame and each ClipRRect/ClipOval is a stencil pass of about the same, and
  Impeller keeps nothing between frames (a RepaintBoundary saves rebuilds, not raster). Rules:
  smooth shading = `TvBaked` / `TvBaked.gradient` (tv_parts: painted once into a full-DPR image,
  32 MB LRU — a smaller bake scaled up shows Impeller's gradient dither as dots); rounded pictures
  = `TvRoundImage` (one drawRRect with an ImageShader) or `TvAppIcon(round: true)`, never a clip;
  no blur, shadows, `Opacity`/ShaderMask layers; images through `tvSized` (decoded at slot size).
  Nothing may animate while idle: a 450 ms settle then still; key repeat jumps focus instead of
  queueing animations; timers (Google hero, trending) stop when the app isn't resumed. Backdrop
  crossfade 350 ms, `FilterQuality.low`, image cache 48 MB / 60, media updates rebuild the home only
  when more than the position changed. Sony, Spotlight route (2026-11-06): 14.7 fps p50 66 ms
  before → 32.8 fps p50 17 ms after (cold start ~1.2 s, PSS ~83 MB, 0 frames idle).
  **App widgets scroll inside**: every `AndroidView` of `one_launcher/appwidget` (top page, today panel, Pixel home)
  passes `gestureRecognizers: appWidgetGestures` (widgets.dart, a vertical drag), or the page around it takes every
  up/down drag and a calendar/list widget can't scroll. **Installing an update resets the default home** on the Pixels
  (the chooser shows): put it back with `adb shell cmd package set-home-activity com.kirtanya.one_launcher/.MainActivity`,
  never by tapping the chooser.
  **Coming back home** must not flash: Android drops a SurfaceView's surface while another app
  covers the launcher, so home used to show only the wallpaper until Flutter drew again.
  `MainActivity.keepSurfaceWhileHidden` sets `SURFACE_LIFECYCLE_FOLLOWS_ATTACHMENT` (Android 14+)
  so the last frame is still there. Don't replay the home landing (zoom + dark veil) on resume:
  over that kept frame it reads as home vanishing and coming back. Check with a Perfetto
  `android.surfaceflinger.layers` trace: the launcher's `VRI-` and `SurfaceView…(BLAST)` layers
  must turn visible in the same snapshot.
  **Phone performance** (Pixel 10a, 2026-11-25). Route: `PHONE=<serial> tool/phone_jank.sh <label>`
  (same SurfaceFlinger stats as tv_jank.sh, plus PERF lines and 10 s idle). To find what rebuilds,
  build `--profile --dart-define=TRACE_WIDGETS=true` (every build/layout/paint becomes a timeline
  event; re-sign with the release key to install over it), record with `perfetto ... gfx view -a
  <pkg>` after `am start ... --ez trace-systrace true`, and query the trace with trace_processor.
  Jank was all in the search and lights open/close animations, from whole subtrees rebuilt each
  frame. Rules: read `MediaQuery.viewPaddingOf` (not `paddingOf`) in big widgets, since padding
  shrinks under the rising keyboard and rebuilt the whole drawer (~8 ms a frame); an
  AnimatedBuilder's builder only moves/fades a prebuilt `child` (search cards in home.dart, the
  TextField in the search dock's morph). A third-party accessibility service makes Flutter build
  semantics every frame (~2.7 ms on the 10a). Before: search open 16.7% and lights 19.4% of frames
  over 20 ms, lists ~2%.
  **Backdrop picture** (`_Wide`, Cinematic + Spotlight): the whole picture, its own shape, as big as fits
  in 75% × 75% (top-left; posters / 4:3 / 21:9 never cropped) + flipped copies tiled out to fill; `_MirrorShade` darkens them 35%, clear at the picture's edge and
  full 7% of the width out; Spotlight's own shading at 95% (one layer, so the corner isn't darker). Mockup the user tuned:
  claude.ai/artifact/SJRv1UZt2X55XkkvCNqEs6.
  Flipped left↔right by default (Customise → Flip picture, `artFlip`): most artwork puts its subject on
  the right, under the rows/column; the picture stays top-left, only its content mirrors, and every copy flips with it.
  Google TV view: `_Backdrop(cover: true)` → one picture edge to edge (BoxFit.cover, top kept), no copies or mirror shade.
  `io.flutter.embedding.android.ImpellerBackend=opengles` had no effect on Flutter 3.47.
  **Alexa** ("Alexa, ask One TV to search … / to open …"): skill in `alexa/` (Alexa-hosted; setup
  in alexa/README.md) posts to a secret ntfy.sh topic (`./alexa.topic`, gitignored, Gradle →
  `R.string.alexa_topic`; empty = off); `AlexaRelay.kt` streams that topic (started by TvActivity
  and ShowNameService, which keeps the process up) → search via TvActivity EXTRA_SEARCH, open =
  best label match (+ ALIASES). Search goes inside the named app ("… on YouTube") or the app on
  screen (`ShowNameService.onScreen`) when it really takes searches: only YouTube (search link) on
  this TV — Netflix closes on links, Prime ignores them, JioHotstar's ACTION_SEARCH drops the words
  (`IGNORES_WORDS`); those land in our search. Cold start: TvActivity holds EXTRA_SEARCH for Dart's `takeSearch` (the channel
  exists before Dart listens). Incoming searches hide the keyboard.
  **Remote's mic → our search** (`ShowNameService.takeVoiceSearch`, setting `remoteMic` ours|google):
  the mic still goes to Google; on any com.google.android.katniss event the service reads the results
  page's headline (`id/super_header` = what was said; a single title's page: `entity_row_header_title`) and opens our search on top (never Back: it
  hit our search on slow starts). Can't disable Google's search app: it does the speech-to-text.
  Hands off while Google's VoicePlateActivity listens. Missed presses (2026-10-31 logs) are the TV's:
  one press starts Google's voice twice — key 219 via the vendor's RtkKeyInterceptService and the
  remote's BLE PTT via AtvRemote. Same interactionId → works; two ids → the second closes the
  first's audio pipe ("Pipe was closed by the consumer") → "no recognized speech". Firmware race;
  batteries fine; no app can catch 219 (it never reaches accessibility key filters).
  `googleUntil` (set by TvActivity "searchEverywhere") leaves Google alone when we sent the user there.
  **TV voice key** (tested 2026-10-31, RC710): the remote's mic button never reaches apps — an
  accessibility key filter saw every other key but no 219/231/84; com.google.android.tv.remote.service
  opens Google search itself. In-app mic on the TV = phone-as-mic. Gboard's voice typing crashes that
  remote service ("Failed to register audio policy").
  TV build numbers run ahead of the phone's (TV had 5730 when the phone was 5709): check before installing.
  **TV keyboard** (1.47.0, `android/app/src/tv/kotlin/.../keyboard/`): a system keyboard (IME) for every
  app, chosen by the user in Settings → System → Keyboard. Native Canvas view, own process `:keyboard`
  (no Flutter engine: every app's text field binds it). A small solid panel (#21242C, keys #353641) flush in the
  bottom-right corner; it reports no insets, so the app keeps its full screen. `KeyGrid` = alphabetical 6×5 square keys (123/abc
  ends the bottom row); right column = Delete over the top two rows, Space over the bottom three, so
  Left/Right off any row's edge reach one; below, a full-width Done bar (icon + the app's label, "Search"). No Shift (lowercase only). Focus starts on "o", all
  four directions wrap (through the strip). `Suggest` = strip above: typed history (prefs "keyboard",
  never from password fields) → One Stream continue/watchlist titles → popular films + shows (Cinemeta
  "top", ~700, prefs, refetched daily) → One Stream `/search` (2+ letters, 300 ms debounce) → app names;
  ranked exact title → starts with → word starts with. A suggestion replaces the whole field. The same
  candidates outline the 3 likeliest next keys (`Suggest.nextKeys`).
  Netflix / YouTube / Prime draw their own keyboards, so it never shows there.
Companion apps elsewhere: One Stream (`~/torrent_app`), One Watch (`~/one_watch`).

## Build · install · test (phone)
- Another session may have **uncommitted WIP** in this checkout (recently: `lib/apps.dart`,
  `lib/sheets.dart` showAppSheet hunk, `MainActivity.kt`, `AndroidManifest.xml`,
  `PinnedShortcuts.kt`, `pubspec.yaml`). Never revert or commit their hunks. Build from a clean
  worktree with your files copied in (strip their hunks), or stage only your hunks
  (`git hash-object -w` + `git update-index --cacheinfo`).
- Release build: `flutter build apk --release --flavor phone --split-debug-info=symbols --obfuscate
  --target-platform android-arm64 --build-name=<x> --build-number=<installed>` plus
  `--dart-define=OMDB_KEY/TMDB_TOKEN` from `omdb.key` / `tmdb.key` (gitignored; never print).
  The installed build number must be ≥ the phone's or install fails (downgrade).
- `tool/build_release.sh` makes share APKs (no keys) → `~/Desktop/APKs`.
- Device: `~/Library/Android/sdk/platform-tools/adb`, phone serial contains `47041VDJH00305`
  (wireless: `adb-47041VDJH00305-…_adb-tls-connect._tcp`); TV `192.168.1.128:5555`.
- Check lock first: `dumpsys window | grep mDreamingLockscreen` (true = locked → ask to unlock).
- Visual checks: `adb exec-out screencap -p`, `screenrecord` + frame extraction
  (`/private/tmp/claude-502/rec/frames.swift`, `montage.swift`). screenrecord's t=0 is the
  first changed frame.
- **TV: install only**; never send keys or drive it unless asked. On the phone remote page,
  don't press buttons while a TV is connected.
- Commits: only when the user says so; by path; identity `-c user.name="Kirtanya K"
  -c user.email="kirtanya.k@peepal.co"`.

## Architecture: one system, four languages
`prefs.homeView` ∈ `classic` | `tiles` | `third` (UI name **Real**) | `pixel` → `DesignLanguage`
(`lib/ui/ds.dart`) → `DS.lang`, read through `DS.metro` / `DS.third` / `DS.pixel`.

**Google Play build** (`tool/build_play.sh <name> <code>`, branch `play-store`; `ONLY_ABI=arm64-v8a` env +
`--target-platform android-arm64` makes a ~21 MB arm64-only bundle; without ONLY_ABI the datastore plugin leaves
engine-less 32-bit/x86 folders that would crash those phones): `lib/play_build.dart`'s
`playBuild` (dart-define) hides Play Store results, Google suggestions, Smart home and One Stream, and
Mindful open's (was App lock) background-guard settings; Gradle's `PLAY_BUILD=true` drops the Home
SDK and uses `android/app/src/play/AndroidManifest.xml` (removes LockService, its FGS permissions
and the One Stream query), and sets the package to `zero.one.two.launcher` (all our Play apps use
`zero.one.two.*`; sideloaded APKs stay `com.kirtanya.one_launcher`). Why: `store/PLAY_REVIEW.md`. Views other than Classic carry a Beta tag.

**Rename app** (not in the Play build): Rename in the app sheet (Classic), the Pixel popup and the Tiles
menus → `showRenameApp` (sheets.dart). Names live in `prefs.appNames` (package → name); `main.dart`
hands them to `Apps.instance.names` and `Apps.list()` uses them as the label, so every view and
search shows and finds the new name. `Apps.ownLabel` is the app's own name (empty name = back to it).
Custom icons: not yet.

**Dev badge** (sideloaded phone builds): Gradle adds `android/app/src/dev/res` to the phone flavour
unless `PLAY_BUILD=true`, which overrides `@string/app_name` ("One Launcher (Dev)") and the
`ic_launcher` / `ic_launcher_foreground` mipmaps (amber DEV pill; the monochrome/themed icon has no
badge). Play and TV keep "One Launcher" and the plain icon. The manifest label is `@string/app_name`.

**Classic first run**: `Prefs.seedPins` pins the phone's default dialer, WhatsApp, its default SMS
app and Chrome (native `defaultPins`, only launchable ones) once, when `favourites` was never set.
Top part defaults to 40% (`topShare`). The pinned card has a Settings button beside ⋯
(`AppDrawer.onSettings` → home `_settings`). A "Pull down to search apps" line sits above the card
until a pull opens search or the user closes it (`prefs.pullHintSeen`).

**Pixel view** (`lib/pixel/`, spec + file map in `docs/PIXEL_VIEW.md`): Pixel Launcher end to end
(grid pages, dock, At a Glance, search pill, swipe-up drawer, anchored icon popup, drag-to-folder)
plus more settings. Uses Classic's Material You palette (`DesignLanguage.pixel`); no glass setting (its
frosted drawer/menu/folder surfaces copy Pixel's). Its Home settings page also switches the home view. Its
own data: `prefs.pixelSettings` / `prefs.pixelLayout` (JSON; `PixelSettings` / `PixelLayout` in
`pixel_model.dart`); icons through `PixelIcon` (shape clip). Shared features (hidden apps, App
lock gate, themed icons, Today panel, search) are reused, not copied.

`OneTheme._apply` (`lib/ui/theme.dart`) runs on every pref change. It sets `DS.lang`,
`DS.palette` (Classic: Material You scheme → `OnePalette.fromSchemes`; Tiles:
`OnePalette.metro(accent)`; Real: `Tactile.palette(...)`) and `forceDark` (Remote tab). The
cache key must include every input, or changes won't apply.

**Rule: screens never hard-code a look.** They ask for a role and the language draws it:
| Layer | Where | Use |
|---|---|---|
| Colour roles | `OnePalette` (`ui/palette.dart`): canvas, sheet, base, card, cardMuted, hero, heroInk, ink, inkMuted, inkFaint, hairline | `DS.card`, `DS.ink`… never raw colours |
| Type | `DS.title/eyebrow/rowTitle/rowSub/meta/pill/iconLabel`, `DS.face` (per-language font), `DS.cased()` (Metro lower / Real UPPER) | Never `fontFamily: DS.font` in shared UI (it's the const Classic font, kept for const/TV code) |
| Surfaces | `RoleSurface(role: raised/key/recessed, color:, shape:)` (`ui/components.dart`), `OneCard` | Instead of `Material(color: …)` |
| Stock widgets | `ThemeData` in `main.dart`: per-language input fields, filled buttons, menus, switches, tooltips, sliders (Real: faders), progress, dividers, snackbars, dialogs; `splashFactory` (Real: none) | Use stock widgets; the theme restyles them |
| Shared components | `widgets.dart` (sheets, `SheetHeader`, `SheetSearchField`, `AppIcon`), `sheets.dart` (`_Group`, `_NavRow`, `_SwitchRow`, `_ChoiceRow`, `_Chip`, `_IconDisc`), `search_dock.dart` (nav + search bar morph), `components.dart` (`OneCard`, `CircleButton`, `Pressable`) | Each branches on `DS.metro` / `DS.third` internally |
Docs: `docs/DESIGN_LANGUAGES.md`, `docs/DESIGN_STYLE.md` (Classic),
`docs/TACTILE_LANGUAGE.md` (Real), `docs/tactile/specimen.html` (interactive Real pattern library).

### Real (Tactile)
- `lib/third/tactile/tactile.dart`: finishes (porcelain/concrete/graphite), lightness, light
  (LED colour), cap; depth recipes (`raised`, `plateShadow`, `proud`); `WellPainter` (inner
  shadows); type (`faces`, `font`, `legendFont`, `monoFont`, `emboss`); `TactileFeel`
  (haptics + click, throttled); `Tactile.palette()` maps roles (theme colour = light only).
- `parts.dart`: `TPlate`, `TWell`, `TTray`, `TKey` (travel on touch-down, latched + LED),
  `TSwitch`, `TLed`, `TLcd`, `DotMatrix` (own 5×7 glyph table; keep every glyph 35 chars),
  `TKnob`, `TKnobRow`, `tactileSliderTheme()`.
- `tactile_settings.dart`: Settings → Look → Real style (finish, type, light, cap, lightness,
  clicks). Prefs: `tactileFinish/Face/Light/Cap/Lightness/Sounds` (global, not per-view).
- Fonts: `assets/fonts/tactile/*` (Barlow Semi Condensed default, Chakra Petch, Space Grotesk,
  IBM Plex Mono, Space Mono for readouts); registered in `pubspec.yaml` as `Tactile*`.
- `lib/third/third_home.dart`: the Real home (hosts Classic's `HomeScreen` layout for now).
- **Real on TV** (`homeView = 'third'` on the TV too; Customise → Home view → Real), an old TV
  set: `lib/tv/tv_real.dart` (`CrtGlass` overlay from `main_tv.dart`'s builder: scanlines,
  vignette, rounded tube; `TvReal.panel/key/paintRing/legend`). `TvDS` text styles are getters
  on `DS.face` with an emboss in Real; `TvDS.surface / surfaceFocused / onLight` switch to key
  colours, so every chip, pill and button follows. Sounds: `TvApps.sound('tick'|'clunk'|'thunk')`
  → `TvActivity` SoundPool (`android/app/src/tv/res/raw/real_*.wav`); focus moves tick, OK
  clunks (`tv_focus.dart`), Back thunks (`main_tv.dart` key handler).
- No glass in Real (`main.dart` `_themedIcons` turns `Glass.classic` off).

## File map (phone)
- `main.dart`: app, `ThemeData` per language, glass/icon settings sync, home router by view.
- `home.dart`: Classic/Real home. Top area + app sheet (`DraggableScrollableSheet`), pull-to-search
  (`_pull`, `_reveal`, `_onPull/_onPullEnd`; letting go past `pullToOpen` = 140 px in app_drawer.dart opens it),
  search state (`_searching`, `_showResults`). Search motion runs at 1.5× the shared speed (durations ×2/3:
  away 299/back 207 ms, pull spring + `SearchEnter` `Motion.snapDuration * 2/3`, pills 280, dock morph 384/207,
  history cascade 47/253 ms); keep new search motion on that pace.
  tab pages under the nav (`_TabPage`, `_presentPage`, `_openTab`, `_navOrder`), status-bar style.
  Nav order: Now · Home · Smart home · Search (no Settings or Notifications tab: long-press Home opens Settings,
  which rises from the bottom with Back at the top: `_openTab(rise: true)` → `TabPageHost.rise`). Now = the top
  Today panel (`_openNow` → `_toPanel(0)`; only with the panel on; `_syncNowTab` lights Now/Home as the pager moves).
  Home ↔ Smart home is one pager: `_HomePagerPhysics` hands a drag past home's last page to `_pullNext`, which
  presents Smart home held (`_holding`/`_held`) and sets its motion + `_backdrop` from the finger; `_letGo` settles.
  Tab pages and home's content slide a full width (`_homeSide`, `_homeAway`); controllers animate with curves and
  their values are positions, so a finger can take over mid-way. The backdrop darkens with `_homeAway`.
  The dock sits above the Today pager (not in home's page), so the nav shows on the panel too; the panel gets its height as bottom padding.
  `_onPagesScroll` (around the home pager): vertical scrolling sets `SearchDock.shrunk` (tabs 56 → 48, icons
  unchanged; back at the top / on tab change). Horizontal swipes walk `_swipeOrder` (Today ← Home ↔ Smart home ↔
  Search; Settings counts as Home, the remote as Smart home) via `_swipeNav`: the Today pager takes them on home,
  elsewhere `_onDragUpdate`/`_onDragEnd` (the open page follows the finger via `_dragX`, rubber-bands at the ends).
  Backdrops stay still and fade while content slides (like NowStage): `_backdrop` (the theme's DS.base, light or dark — the
  user's call — faded by `_homeAway`). `_TabPageBody` is transparent, and on
  sliding pages (`_NavInset.clear`) so is each route's Material — the covered route fades out under a pushed one) and the Today panel's (`todayBackdrop`, `TodayPanel(backdrop: false)`, follows `_panel.page`).
- `app_drawer.dart`: the sheet's list: hero card (pinned + most used; 2 pages of `prefs.heroRows` (2–4) × 4, optional
  names `prefs.heroLabels` in neutral black/white by the hero card's lightness, set in its ••• Customise sheet; back on
  page 1 whenever the launcher is left (paused/hidden), so coming home lands there), folders, search results
  (`_SearchResults`, `searchResults()`), pull veil (fade via a sheet-coloured overlay, not
  Opacity), `_PullPill`.
- `search_dock.dart`: bottom nav (`_NavBar`, `_NavButton`; dock 64, tabs `big` 56 / `small` 48), nav→search morph (`_NavSearch`),
  or, with `prefs.dockStyle == 'search'` (Settings → Home screen → Bottom bar), the earlier `_searchLayout` (full pill +
  Smart home and settings circles; home.dart passes `onHome: null`). Now page on/off = `prefs.classicToday` (also drops the Now tab),
  `_surface()`. `search_history.dart`: recent searches (card for top bar; `RecentSearchPills`
  above the bottom bar). "Opened from search" (`SearchAppsCard`, app_drawer.dart): `prefs.searchApps` (≤ 8 packages, newest
  first, added in home `_launch` while searching; part of search history — same switch, Clear all, phone-only), a 4-wide grid
  like the hero card; bottom bar: home draws it between Quick lights and the pills; top bar: heads the history card; long-press
  removes one. Test: `test/search_apps_test.dart`. Once something is typed, `SearchFilterPills` (same file;
  `SearchFilter` All · Apps · Movies & shows · Web/Google · Other = shortcuts + phone settings) take the recent pills' place (home.dart
  draws them above the bar; the drawer draws them under a top bar); single-select, **Apps by default**, reset to Apps whenever the
  query empties (`_syncPills`); `_filter` lives in home.dart, flows via `AppDrawer.filter/onFilter` into `_SearchResults.filter`
  (`searchResults()` for Tiles stays All). Tests: `test/search_filter_test.dart`; tests that need the web rows / long list tap
  `filter:all` first. `google_suggest.dart`: Google autocomplete (follows "Search Google").
  `play_search.dart`: Play Store apps for the query (follows "Play Store"; reads play.google.com's search page —
  unofficial, any failure shows none; installed apps left out). Card under the Apps filter; tap → `Apps.playApp`
  (`playApp` in MainActivity: market://details, web fallback).
- `sheets.dart`: all Settings. `showSettingsSheet` → `settingsNow()` (`_Setting` list with
  category + group), `_CategoryGrid`, `openCategory`. Editors: `showEditor` (live home preview),
  `_HomeEditor` (Home view tabs), wallpaper, layout, clock style, chips, top widgets, today panel.
  **Add a setting:** add a `_Setting(category, group, …)` in `settingsNow()`; inline switch /
  choice / action, or `open:` a page only for editors and long lists. One home per setting.
- `widgets.dart`: `showOneSheetWith` (sheets, paged sheets via `SheetHost`, **tab pages** via
  `TabPageHost.arm` → rendered in home under the nav), `SheetHeader`, `SheetSearchField`, `AppIcon`.
- `remote_sheet.dart`: TV remote page (setup, groups: now/dpad/nav/media/volume/brightness/apps,
  `_Dial` in Real, `_DPad` else). `tv_remote.dart`: remote protocol (pairing, keys, IME, volume).
  **Several TVs** (home, a friend's…): `prefs.tvs` (`tvList`, JSON {host,name,mac}, phone-only) holds every paired TV;
  `tvHost`/`tvName`/`tvMac` stay the CURRENT one (native reconnect still reads `flutter.tvHost`). Native already keeps a
  pairing per TV (`pin:<host>` in prefs `tv_remote`, one phone key), so switching needs no code: `prefs.switchTv(host)` +
  `tv.disconnect()` / `tv.connect(host)`. `setTv(host, name)` adds-or-renames and makes current; `forgetTv(host)` drops
  it and hands over to the next (clears the current keys first, or `tvs` re-adds it). UI: tap the TV name in the remote
  header (or ⋮ → Switch or add a TV) → `showTvPicker` (switch, ✕ forget, Add a TV); Add opens the setup in `_adding`
  mode (found TVs already paired say "· paired" and just switch; "Back to <TV>"). Settings → Your TV lists every TV +
  Add a TV (`showTvRemote(add: true)`) + Forget <current>. Test: `test/tv_list_test.dart`.
- `notifications/`: `notification_center.dart` (model, `NotifTier` priority rules, channel),
  `notifications_page.dart` (centre UI; temporary bell tab). Work-profile notifications are
  blocked by the org's policy (`permittedNotificationListeners=[]`); don't try to bypass it.
- `top/world_clock.dart`: **Second clock** (Settings → Top of home → Second clock, `Prefs.worldClock` = a zone id, '' off).
  `worldCities` (label = country if it has one zone, else city) + `WorldTime` (channel `zoneId` / `zoneOffsets` in
  MainActivity: Android's tz data, so daylight saving is right; falls back to standard offsets). `ClockPage(zone:)` shows it
  top right of the clock: place level with the date, a smaller figure (≤ 3/8 of the width), "Yesterday · −10h 30m" under it;
  the home date gains " · <your place>" so both clocks are labelled. Tactile: one dot-matrix line. Test: `test/world_clock_test.dart`.
- `top/now_page.dart`: the **Now page**, always page 0 of the top carousel (home opens on page 1).
  Reads the system from notifications (music via `Apps.media` for now); `NowStage` in home hides the
  wallpaper edge to edge (the cover art itself, no thumbnail) and dissolves with `nowAway`. Its tune button sets
  darkness/blur (`Prefs.nowDim`/`nowBlur`); phone art is 1024² JPEG (MediaWatcher fetches the full cover when the attached one is small). Future: alarms, events.
  Its player matches the Now playing card: app badge + output button on top, title + tonal play pill (colours from
  `coverScheme` in pages.dart; `SteadyPlaying` holds "playing" through the brief pause between tracks), ⏮ `WavySeekBar` ⏭ + the app's actions (`h >= 190`, by height only so it never blinks between tracks; shorter folds ⏮ ⏭ beside the pill).
  The quick chips slide down under the sheet's edge on the Now page (`nowAway`, clipped there) and `_TopArea` hands their room to the carousel.
- `top/pages.dart` **NowPlayingPage** (the Now playing top card) follows Android's media controls: the cover under a
  tint of its own `ColorScheme.fromImageProvider` colours, app badge + output button (`Apps.mediaOutput`) on top when
  `h >= 172`, title + a tonal play pill, and ⏮ `WavySeekBar` ⏭ plus up to 2 of the app's custom actions (`mediaAction`)
  when `h >= 100`; shorter collapses to one row. `WavySeekBar`'s wave moves while playing (never settles; tests pump time,
  not `pumpAndSettle`) and seeks via `mediaSeek` when the state's `canSeek`. MediaWatcher adds `canSeek`/`actions` to the state.
- **Caffeine** chip `b:caffeine` (`caffeine.dart`; also Tiles' chips row / action tile via `runQuickAction`): tap switches
  Off ↔ the chosen level (`Caffeine.choice`, prefs `caffeineChoice`: 5 min / 10 min / Keep awake = `Integer.MAX_VALUE`, default
  Keep awake) by writing `Settings.System.SCREEN_OFF_TIMEOUT`; long-press (home chips only) = menu to pick the level (turns it on).
  While on, the icon is `Caffeine.glyph`: the minutes ("5"/"10") or an eye for Keep awake, in every chip look incl. icon-only. Needs WRITE_SETTINGS ("Modify system settings"; snackbar → `openWriteSettings`). The phone's own timeout is
  saved in prefs `caffeineOriginal` on first turn-on and put back on Off; a timeout changed elsewhere counts as Off.
  Channel methods (in `QuickActions.kt`): `caffeineState` {canWrite, timeout}, `setScreenTimeout` {ms}, `openWriteSettings`.
- `quick_chips.dart` (chips row + look), `quick_actions.dart`, `folders.dart`, `search.dart`,
  `system_settings.dart`, `photo_wallpaper.dart`, `one_stream*.dart` (One Stream integration),
  `top/` (top carousel pages, clock fonts), `tiles/` (Tiles/Metro home, today panel, landing).
- `smart_home.dart` (model + `SmartHome` service, channel `one_launcher/home`, contract in its header) · `smart_home_sheet.dart` (sheet, detail, room, home picker, setup card) · `quick_lights.dart` · `top/smart_home_page.dart`.
  Entry points: the nav's Smart home tab (id `smart`, took the Remote tab's place, same `remoteButton` pref; the TV remote is
  its first tile, and the bulb stays lit on the remote), chip `b:home` (also Tiles `qa:b:home`), top page `smart_home`.
  Lights: colour (Google `ExtendedColorControl.moveToColorHsv`, fallback Matter hue/sat), warmth (Matter mireds ↔ K),
  sleep/wake (`LightEffects`); rooms have All on/off, and tapping a room name opens its lights as one (`SmartDetail.room`).
  Homes: bridge `homes` + device `homeId`; the sheet's home chips pick one (saved `smartHome.home`), "Add a home" = `connect(force: true)`
  (re-opens Google's share screen). `quick_lights.dart` (`QuickLights`): chips All / each light (its dot = on/off) / each room, power,
  brightness bar (tinted with the lights' colour; not a `Slider`), colour. `full: null` = fits its height (full / compact: colour and
  brightness buttons swap in for the chips / header only). Used on the top page (dark card, auto), the side panel kind `smart`,
  the top of the Smart home sheet (`_QuickLightsCard`) and search's empty state above the recent pills (gone at once on typing).
  Commands: one per device+trait in flight, only the newest waits (`SmartHome.set`); sent values stay on top of device updates
  until 4 s after they finish, so stale echoes don't snap the UI back. Bridge logs `set <trait> took N ms` (tag SmartHome). The SDK needs coroutines ≥ 1.11.0 (calls static `Mutex.unlock$default`; 1.8.0 crash-loops), pinned for phone.
  Kotlin bridge: `android/app/src/phone/kotlin/.../SmartHomeBridge.kt` (+ `HomeConnectActivity`, runs the permission flow; manifest in `src/phone/`), phone flavour only, Google Home APIs SDK 17.1.0
  from the local maven repo `android/home-sdk/` (190 MB, gitignored; repo + `phoneImplementation` deps only added when it exists, else the phone builds without the bridge → status unavailable).
  MainActivity attaches it reflectively (`Class.forName(...SmartHomeBridge).attach`; keep rule in `app/proguard-rules.pro`). Matter units: setpoints 0.01 °C, level 0..254. Debug: long-press the setup card = fake devices.
  Reachability: the bridge sends `reach` (offline when the device OR its OnOff/Thermostat trait's `metadata.sourceConnectivity`
  is OFFLINE; `unknown` when neither knows) and `online = reach != "offline"` → "Offline", dimmed, cloud-off mark, controls off.
  A command that throws or gets no answer in `SmartHome.answerIn` (10 s) marks the device `noReply` → "Not responding" in the
  error colour with an alert mark, controls stay on; cleared by the next command that goes through, or after 3 min.
- **App long-press menu** (`showAppActions` in sheets.dart, both views): main actions are horizontal pills (icon + label),
  two per row, an odd last one full width; then shortcuts (first 4 + Show all).
- **App lock** (`app_lock.dart` gate, `app_lock_ui.dart` PIN pad + settings page): prefs `lockedApps`, `lockTaps` (2|3), `lockPinHash`
  (`salt:sha256`, own SHA-256, no package:crypto). `AppLock.of(prefs).gate(pkg)` is called FIRST in `home.dart _launch` (sheet, search,
  folders, dock, favourites), `tiles_home.dart _launch`/`_launchFromStart`, `SmartHome.openGoogleHome`; a locked app's taps are swallowed
  (light haptic, `clearLaunchFrom`, toast "App not supported" via channel `toast`, no animation / recordLaunch) until the Nth tap within 350 ms, then `lockAllow` + launch.
  Channel (native half): `setLockedApps {packages}` (startup in main + every change), `lockAllow {package}`, `lockServiceOn`.
  Payment apps (bank/UPI; Paytm's NPCI PIN pad) refuse while ANY sideloaded accessibility service is on (even one
  listening to no events — tried in 1.47.58), so (1.47.59) App lock uses NO accessibility: `LockService.kt` is a
  foreground service (type specialUse, MIN-importance "App lock is on" notification) started by `LockService.sync`
  (AppLockGuard.setLocked + MainActivity.onStart) while apps are locked AND Usage access is granted. It polls
  `UsageStatsManager.queryEvents` every 500 ms (screen on only) for the last ACTIVITY_RESUMED and sends a locked,
  un-allowed app home with a HOME intent (background start allowed: we are the home app) + toast "App not supported"
  (deliberately vague). `lockServiceOn` = Usage access granted. Native: `AppLockGuard.kt` (locked set in prefs
  `app_lock`/`packages`, 5 s allowance after `lockAllow`).
  "Reopen without lock" (prefs `lockGrace` 0|5|10|300|600 s, phone-only, PIN to change, `AppLock.setGrace`): channel
  `setLockGrace {seconds}` (also sent by `sync`) → `AppLockGuard.graceMs` (prefs `app_lock`/`graceMs`). When an
  allowed app's allowance ends (user left it), `left[pkg]` is stamped; within graceMs `isAllowed` re-allows it
  (recents / notification) and Dart `gate` asks `lockRecent {package}` so one tap opens it.
  "Lock again when the screen locks" (prefs `lockRelock`, default on, phone-only, PIN to change, `AppLock.setRelock`):
  channel `setLockRelock {on}` (also sent by `sync`) → `AppLockGuard.relockOnScreenOff` (prefs `app_lock`/`relockOnScreenOff`);
  LockService's ACTION_SCREEN_OFF receiver calls `AppLockGuard.screenOff()`, which clears every allowance and `left`, so
  the app still in front is sent home when it resumes after unlock.
  UI: only Settings → Apps → App lock (`showAppLockPage`; Usage access row, double/triple, Reopen without lock Off/5 s/10 s/5 min/10 min, Lock again when the screen locks, change PIN, app switches — switches and segments themed with DS ink / Metro accent via a local Theme, since ThemeData is always dark); NOT in the
  long-press menu (user's call). Unlock / off / tap-count change ask the PIN (`askPin`); first lock sets it (`ensurePin`).
  **Lock types** (per app, `prefs.lockMode` / `lockModes` = ['pkg=system'|'pkg=both'], taps is the default and not stored):
  taps · `system` = Android's own dialog (fingerprint / face / the phone's PIN, pattern, password; the system checks it, we get
  yes/no) · `both` = taps, then the dialog. `SystemUnlock.kt`: framework `BiometricPrompt` (API 29+, BIOMETRIC_WEAK |
  DEVICE_CREDENTIAL on 30+, `setDeviceCredentialAllowed` on 29; no androidx.biometric) or the keyguard confirm screen on 24–28;
  channel `systemLockReady` (= `isDeviceSecure`) and `systemUnlock {package?, title?}` (title defaults to "Unlock <label>");
  manifest `USE_BIOMETRIC`. Without a phone screen lock a system app falls back to taps. A dialog "no" swallows without the
  fake toast. With a screen lock, every settings change asks Android's dialog (`confirmOwner`) instead of the app PIN, and
  the PIN row is hidden; the PIN is only for phones without one. Turning an app on asks its type (`pickLockMode`); tapping a
  locked row changes it. The native guard (recents / notifications) still just sends a locked app home whatever its type.
  `lockedApps` + `lockPinHash` + `lockModes` are phone-only: not exported, kept across a backup restore. Tests: `test/app_lock_test.dart`, `test/app_lock_page_test.dart`.
- `prefs.dart`: every setting. `perView` keys are stored per home view (`tiles.<k>`, `third.<k>`).
- `apps.dart`: the main platform channel `one_launcher/apps` (apps, icons, launching,
  shortcuts, widgets, notification counts, settings intents…).

## Android (phone, `android/app/src/main/kotlin/com/kirtanya/one_launcher/`)
`MainActivity.kt` (channel `one_launcher/apps`; also attaches `NotificationFeed`),
`MediaListener.kt` (NotificationListenerService: badges, media, `onAny` → feed),
`NotificationFeed.kt` (channel `one_launcher/notifications`: list/open/action/reply/dismiss/snooze),
`TvRemote.kt`, `RemoteNotification.kt` (remote in shade + QS tile), `NowPlayingServer.kt`,
`WidgetHost.kt`, `QuickActions.kt`, `LockService.kt`, `OneStream.kt`, `BackupFiles.kt`.
**App icon** = the shared "One" family, "Glass O, centred" (green, 2×2 grid): source `~/one-logos`
(`make.sh` regenerates). Adaptive layers are bitmaps in `res/mipmap-*` (`ic_launcher_bg` / `_foreground` /
`_monochrome`, plus legacy `ic_launcher`), TV banner `src/tv/res/drawable-xhdpi/tv_banner.png` (640×360),
`docs/app_icon.png`. `tool/make_icon.py` (old "1" mark) is retired; don't run it.
**Play graphics** (`store/`): `icon-512.png` = the Glass O square from `~/one-logos` (Play rounds it);
`tool/store_icons.py` → `store/app_icons/` (One-family logos + plain glyph icons for the shots, never
other brands' logos: Play rejects them); `test/store_shots_test.dart` → `store/raw/`; `tool/store_assets.py`
(Pillow: `/opt/homebrew/bin/python3.14`) frames them and draws `feature-graphic.png`. `STORE_RAW=dir` reads shots elsewhere.

## Gotchas (learned the hard way)
- Opacity over a large subtree didn't render its middle frames on the phone. Fade solid content
  with an overlay of the background colour (see `app_drawer.dart` veil).
- `DS.font` must stay const (TV and Tiles use it in const styles); per-language font is `DS.face`.
- Nested `Navigator` in sheets/tab pages: close via `SheetHost.close(context)` (handles tab
  pages), not `Navigator.pop` on the root.
- Sheet height and keyboard: tab pages pad by `_NavInset`; content runs under the nav.
- Haptics: Real parts use `TactileFeel`; elsewhere `HapticFeedback.*`.
- A widget's explicit `style:` / `color:` beats the theme. For stock buttons, pass
  `style: DS.third ? null : …` so Real's theme applies; for surfaces use `RoleSurface`.
- A phone build without `PinShortcutActivity` (CONFIRM_PIN_SHORTCUT, in `AndroidManifest.xml` +
  `PinnedShortcuts.kt`) makes Chrome hide "Add to Home screen" / "Install app" while One Launcher is
  the home app. Never install a build that lacks it.
- Wide `dart format` reformats other sessions' code: format only your own files.
- Work laptop: network goes through a corporate proxy; downloads work (Google Fonts CSS API),
  raw.githubusercontent can 502.
