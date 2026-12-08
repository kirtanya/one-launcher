import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apps.dart';
import 'folders.dart';
import 'tv_remote.dart';
import 'play_build.dart';

/// Everything the user customises, saved on the phone.
class Prefs extends ChangeNotifier {
  Prefs._(this._sp);
  final SharedPreferences _sp;

  static Future<Prefs> load() async {
    final sp = await SharedPreferences.getInstance();
    // One-time: switch the new "Just wallpaper" page on for people who already chose pages.
    if (!sp.containsKey('blankAdded')) {
      final on = sp.getStringList('topEnabled');
      if (on != null && !on.contains('blank')) await sp.setStringList('topEnabled', [...on, 'blank']);
      await sp.setBool('blankAdded', true);
    }
    // One-time: switch "Now playing" on (just before "Just wallpaper") for existing setups.
    if (!sp.containsKey('nowPlayingAdded')) {
      final on = sp.getStringList('topEnabled');
      if (on != null && !on.contains('now_playing')) await sp.setStringList('topEnabled', [...on, 'now_playing']);
      final order = sp.getStringList('topOrder');
      if (order != null && !order.contains('now_playing')) {
        final b = order.indexOf('blank');
        await sp.setStringList('topOrder', [...order]..insert(b < 0 ? order.length : b, 'now_playing'));
      }
      await sp.setBool('nowPlayingAdded', true);
    }
    return Prefs._(sp);
  }

  static const maxFavourites = 16; // pinned apps lead the green card (2 pages × 8)

  // ---- Speed: JSON settings are parsed once and kept until something changes ----
  /// Look settings each home view keeps for itself — Classic and Tiles are separate designs
  /// (docs/DESIGN_LANGUAGES.md). Tiles keeps `tiles.<key>`, starting from Classic's value
  /// until it's changed in Tiles. Features and data (apps, folders, quick actions, search
  /// sources, the wallpaper photo) stay shared.
  static const perView = {
    'themeSource', 'themeSeed', 'themeStyle', 'cardStyle', 'wallpaperDim', 'photoBlur', //
    'glassBlur', 'glassTint', 'glassEdge', 'glassSheen', 'themedIcons', 'chipLook',
  };
  String _k(String key) => !perView.contains(key) || homeView == 'classic' || homeView == 'spotlight' || homeView == 'googletv' ? key : '$homeView.$key'; // 'tiles.…', 'third.…' (TV Spotlight and Google TV share Classic's)
  String? _viewString(String key) => _sp.getString(_k(key)) ?? _sp.getString(key);
  double? _viewDouble(String key) => _sp.getDouble(_k(key)) ?? _sp.getDouble(key);
  int? _viewInt(String key) => _sp.getInt(_k(key)) ?? _sp.getInt(key);
  bool? _viewBool(String key) => _sp.getBool(_k(key)) ?? _sp.getBool(key);

  final _parsed = <String, Map>{};
  Map _json(String key) => _parsed.putIfAbsent(key, () => jsonDecode(_sp.getString(key) ?? '{}') as Map);

  /// Bumps on every change; lets callers cache work derived from settings.
  int get version => _version;
  int _version = 0;

  @override
  void notifyListeners() {
    _parsed.clear();
    _version++;
    super.notifyListeners();
  }

  List<String> get favourites => _sp.getStringList('favourites') ?? const [];
  /// Pins a fresh install's green card once (phone, WhatsApp, SMS, Chrome). Never again after the
  /// user has pinned or unpinned anything: an empty list they chose stays empty.
  Future<void> seedPins(Future<List<String>> Function() pins) async {
    if (_sp.containsKey('favourites')) return;
    final list = await pins();
    if (list.isNotEmpty) await setFavourites(list.take(maxFavourites).toList());
  }
  List<String> get hidden => _sp.getStringList('hidden') ?? const [];
  // ---- App lock (lib/app_lock.dart) ----
  /// Packages that only open on a fast double / triple tap.
  List<String> get lockedApps => _sp.getStringList('lockedApps') ?? const [];
  bool isLocked(String package) => lockedApps.contains(package);
  Future<void> setLockedApps(List<String> v) => _setList('lockedApps', v);

  /// How each locked app opens: [LockMode.taps] (default), [LockMode.system] (Android's own
  /// fingerprint / screen-lock dialog) or [LockMode.both] (taps, then the dialog). Saved as 'pkg=mode'.
  LockMode lockMode(String package) {
    for (final e in _sp.getStringList('lockModes') ?? const <String>[]) {
      final i = e.lastIndexOf('=');
      if (i > 0 && e.substring(0, i) == package) return LockMode.parse(e.substring(i + 1));
    }
    return LockMode.taps;
  }

  Future<void> setLockMode(String package, LockMode mode) async {
    final rest = [
      for (final e in _sp.getStringList('lockModes') ?? const <String>[])
        if (!e.startsWith('$package=')) e,
    ];
    await _sp.setStringList('lockModes', [...rest, if (mode != LockMode.taps) '$package=${mode.name}']);
    notifyListeners();
  }

  /// Taps a locked app needs: 2 or 3.
  int get lockTaps => (_sp.getInt('lockTaps') ?? 2) == 3 ? 3 : 2;
  Future<void> setLockTaps(int n) async {
    await _sp.setInt('lockTaps', n == 3 ? 3 : 2);
    notifyListeners();
  }

  /// "Reopen without lock": seconds after leaving a locked app in which it opens normally
  /// (0 = off, 5, 10 s, 5 or 10 min).
  int get lockGrace => switch (_sp.getInt('lockGrace')) { 5 => 5, 10 => 10, 300 => 300, 600 => 600, _ => 0 };
  Future<void> setLockGrace(int s) async {
    await _sp.setInt('lockGrace', s);
    notifyListeners();
  }

  /// App lock: locking the screen (screen off) locks every app again, whatever time is left.
  bool get lockRelock => _sp.getBool('lockRelock') ?? true;
  Future<void> setLockRelock(bool v) async {
    await _sp.setBool('lockRelock', v);
    notifyListeners();
  }

  /// 'salt:sha256' of the 4-digit PIN (never the PIN). Null = no PIN set yet.
  String? get lockPinHash => _sp.getString('lockPinHash');
  Future<void> setLockPinHash(String v) async {
    await _sp.setString('lockPinHash', v);
    notifyListeners();
  }

  bool get autoOpenSingleMatch => _sp.getBool('autoOpenSingleMatch') ?? true;

  /// How often each app was opened from One Launcher.
  Map<String, int> get launchCounts => Map<String, int>.from(_json('launchCounts'));

  /// Folders the user picked by hand (package → folder id).
  Map<String, String> get folderOverrides => Map<String, String>.from(_json('folderOverrides'));

  /// Folder names the user typed (folder id → name).
  Map<String, String> get folderNames => Map<String, String>.from(_json('folderNames'));

  /// Folder order the user set (ids, top to bottom). Empty = default order.
  List<String> get folderOrder => _sp.getStringList('folderOrder') ?? const [];

  String folderName(Folder f) => folderNames[f.id] ?? f.name;

  Future<void> renameFolder(String id, String? name) async {
    final m = folderNames;
    (name == null || name.trim().isEmpty) ? m.remove(id) : m[id] = name.trim();
    await _sp.setString('folderNames', jsonEncode(m));
    notifyListeners();
  }

  /// Names the user gave apps (package → name): shown everywhere and found by search instead of
  /// the app's own. Not in the Play build.
  Map<String, String> get appNames => playBuild ? const {} : Map<String, String>.from(_json('appNames'));

  /// Empty name = back to the app's own.
  Future<void> renameApp(String package, String? name) async {
    final m = appNames;
    (name == null || name.trim().isEmpty) ? m.remove(package) : m[package] = name.trim();
    await _sp.setString('appNames', jsonEncode(m));
    Apps.instance.names = m;
    notifyListeners();
    Apps.instance.onAppsChanged?.call(); // the lists reload with the new name
  }

  Future<void> setFolderOrder(List<String> ids) => _setList('folderOrder', ids);

  /// Back to automatic: default name, and apps the user moved in go back to their own folders.
  Future<void> resetFolder(String id) async {
    final names = folderNames..remove(id);
    final overrides = folderOverrides..removeWhere((_, f) => f == id);
    await _sp.setString('folderNames', jsonEncode(names));
    await _sp.setString('folderOverrides', jsonEncode(overrides));
    notifyListeners();
  }

  /// Top carousel pages, in order, and which are switched on.
  static const topDefaultOrder = ['clock', 'screen_time', 'battery', 'up_next', 'now_playing', 'tv_remote', if (!playBuild) 'smart_home', 'blank'];
  List<String> get topOrder {
    final saved = _sp.getStringList('topOrder') ?? const [];
    bool known(String id) => topDefaultOrder.contains(id) || (id.startsWith('widget:') && widgetLabels.containsKey(id));
    return [...saved.where(known), ...topDefaultOrder.where((id) => !saved.contains(id))];
  }

  Set<String> get topEnabled => (_sp.getStringList('topEnabled') ?? const ['clock', 'screen_time', 'now_playing', 'blank']).toSet();
  List<String> get topPages => [
    for (final id in topOrder)
      if (topEnabled.contains(id)) id,
  ];

  Future<void> setTopOrder(List<String> ids) => _setList('topOrder', ids);

  /// App widget pages (`widget:<id>`) and their names.
  Map<String, String> get widgetLabels => Map<String, String>.from(_json('widgetLabels'));

  /// Adds an app widget as a page (before "Just wallpaper") and switches it on.
  Future<void> addWidgetPage(int id, String label) async {
    final key = 'widget:$id';
    await _sp.setString('widgetLabels', jsonEncode(widgetLabels..[key] = label));
    _parsed.remove('widgetLabels');
    // Keep "Just wallpaper" as the last page: new widgets go just before it.
    final order = topOrder.where((x) => x != key).toList();
    final blank = order.indexOf('blank');
    blank < 0 ? order.add(key) : order.insert(blank, key);
    await _sp.setStringList('topOrder', order);
    await _sp.setStringList('topEnabled', {...topEnabled, key}.toList());
    notifyListeners();
  }

  Future<void> removeWidgetPage(String key) async {
    await _sp.setString('widgetLabels', jsonEncode(widgetLabels..remove(key)));
    await _sp.setStringList('topOrder', topOrder.where((x) => x != key).toList());
    final on = topEnabled..remove(key);
    await _sp.setStringList('topEnabled', on.isEmpty ? ['clock'] : on.toList());
    notifyListeners();
  }

  Future<void> setTopEnabled(String id, bool on) {
    final set = topEnabled;
    on ? set.add(id) : set.remove(id);
    if (set.isEmpty) return Future.value(); // keep at least one page
    return _setList('topEnabled', set.toList());
  }

  /// Now page: how dark the scrims over the cover art are (0 lightest … 1 darkest; 0.5 is the
  /// designed look) and how much the cover is blurred (sigma, 0 sharp).
  static const nowBlurMax = 40.0;
  double get nowDim => (_sp.getDouble('nowDim') ?? 0.5).clamp(0.0, 1.0);
  double get nowBlur => (_sp.getDouble('nowBlur') ?? 0).clamp(0.0, nowBlurMax);
  Future<void> setNowDim(double v) async {
    await _sp.setDouble('nowDim', v.clamp(0.0, 1.0));
    notifyListeners();
  }

  Future<void> setNowBlur(double v) async {
    await _sp.setDouble('nowBlur', v.clamp(0.0, nowBlurMax));
    notifyListeners();
  }

  /// Share of the screen for the top widgets; the app sheet rests on the rest.
  static const topShareMin = 0.20, topShareMax = 0.50;
  double get topShare => (_sp.getDouble('topShare') ?? 0.40).clamp(topShareMin, topShareMax);
  Future<void> setTopShare(double v) async {
    await _sp.setDouble('topShare', v.clamp(topShareMin, topShareMax));
    notifyListeners();
  }

  /// Clock style (variable font axes): weight 100–1000, width 25–151, slant −10…0.
  double get clockWeight => _sp.getDouble('clockWeight') ?? 300;
  double get clockWidth => _sp.getDouble('clockWidth') ?? 25;
  double get clockSlant => _sp.getDouble('clockSlant') ?? 0;
  double get clockRound => _sp.getDouble('clockRound') ?? 0; // 0 sharp … 100 fully rounded
  Future<void> setClockStyle({double? weight, double? width, double? slant, double? round}) async {
    if (round != null) await _sp.setDouble('clockRound', round.clamp(0, 100));
    if (weight != null) await _sp.setDouble('clockWeight', weight.clamp(100, 1000));
    if (width != null) await _sp.setDouble('clockWidth', width.clamp(25, 151));
    if (slant != null) await _sp.setDouble('clockSlant', slant.clamp(-10, 0));
    notifyListeners();
  }

  /// Clock → Outline: the figures drawn as a stroke only (no fill), [clockStroke] dp wide (1–8).
  bool get clockOutline => _sp.getBool('clockOutline') ?? false;
  double get clockStroke => _sp.getDouble('clockStroke') ?? 2;
  Future<void> setClockOutline({bool? on, double? stroke}) async {
    if (on != null) await _sp.setBool('clockOutline', on);
    if (stroke != null) await _sp.setDouble('clockStroke', stroke.clamp(1, 8));
    notifyListeners();
  }

  /// Clock → Second clock: another place's time beside the clock (a zone id from
  /// `worldCities`, e.g. America/New_York); '' = off.
  String get worldClock => _sp.getString('worldClock') ?? '';
  Future<void> setWorldClock(String zone) async {
    await _sp.setString('worldClock', zone);
    notifyListeners();
  }

  /// The Tiles view's clock tile has its own style (same axes), saved apart from the classic clock.
  double get tileClockWeight => _sp.getDouble('tileClockWeight') ?? 300;
  double get tileClockWidth => _sp.getDouble('tileClockWidth') ?? 60;
  double get tileClockSlant => _sp.getDouble('tileClockSlant') ?? 0;
  double get tileClockRound => _sp.getDouble('tileClockRound') ?? 0;
  Future<void> setTileClockStyle({double? weight, double? width, double? slant, double? round}) async {
    if (round != null) await _sp.setDouble('tileClockRound', round.clamp(0, 100));
    if (weight != null) await _sp.setDouble('tileClockWeight', weight.clamp(100, 1000));
    if (width != null) await _sp.setDouble('tileClockWidth', width.clamp(25, 151));
    if (slant != null) await _sp.setDouble('tileClockSlant', slant.clamp(-10, 0));
    notifyListeners();
  }

  /// How the quick-action chips look (colour, opacity, shape, size, content, outline) — see ChipLook.
  Map get chipLook => _json(_k('chipLook'));
  Future<void> setChipLook(Map<String, Object> look) async {
    final saving = _sp.setString(_k('chipLook'), jsonEncode(look)); // memory updates at once
    _parsed.remove(_k('chipLook')); // so a quick second change builds on this one
    await saving;
    notifyListeners();
  }

  /// Own photo as the launcher background (a file in app storage), or null = phone wallpaper.
  String? get wallpaperPhoto => _sp.getString('wallpaperPhoto');

  Future<void> setWallpaperPhoto(String? path) async {
    if (path == null) {
      await _sp.remove('wallpaperPhoto');
    } else {
      await _sp.setString('wallpaperPhoto', path);
      // A new photo starts centred, in both views.
      await setPhotoFrame(zoom: 1, x: 0, y: 0);
      await setPhotoFrame(zoom: 1, x: 0, y: 0, tiles: true);
    }
    notifyListeners();
  }

  /// How the photo sits on screen: zoom 1–3, position −1…1 on each axis (which part shows
  /// when zoomed / cropped), blur 0–24.
  /// Each view frames the photo for itself: Classic for its top window, Tiles for the whole
  /// screen ([tiles]). Blur is shared.
  double get photoZoom => (_sp.getDouble('photoZoom') ?? 1).clamp(1, 3);
  double get photoX => (_sp.getDouble('photoX') ?? 0).clamp(-1, 1);
  double get photoY => (_sp.getDouble('photoY') ?? 0).clamp(-1, 1);
  (double zoom, double x, double y) photoFrame({bool tiles = false}) => tiles
      ? (
          (_sp.getDouble('tilesPhotoZoom') ?? 1).clamp(1.0, 3.0),
          (_sp.getDouble('tilesPhotoX') ?? 0).clamp(-1.0, 1.0),
          (_sp.getDouble('tilesPhotoY') ?? 0).clamp(-1.0, 1.0),
        )
      : (photoZoom, photoX, photoY);
  double get photoBlur => (_viewDouble('photoBlur') ?? 0).clamp(0, 24);
  Future<void> setPhotoFrame({double? zoom, double? x, double? y, double? blur, bool tiles = false}) async {
    final k = tiles ? 'tilesPhoto' : 'photo';
    if (zoom != null) await _sp.setDouble('${k}Zoom', zoom.clamp(1, 3));
    if (x != null) await _sp.setDouble('${k}X', x.clamp(-1, 1));
    if (y != null) await _sp.setDouble('${k}Y', y.clamp(-1, 1));
    if (blur != null) await _sp.setDouble(_k('photoBlur'), blur.clamp(0, 24));
    notifyListeners();
  }

  /// Black over the wallpaper (0 = off … 0.6), for legibility of everything on it.
  double get wallpaperDim => (_viewDouble('wallpaperDim') ?? 0.2).clamp(0, .6);
  Future<void> setWallpaperDim(double v) async {
    await _sp.setDouble(_k('wallpaperDim'), v.clamp(0, .6));
    notifyListeners();
  }

  /// Extra breathing room around the top widgets (pt).
  static const topPaddingMax = 40.0;
  double get topPadding => (_sp.getDouble('topPadding') ?? 16).clamp(0, topPaddingMax);
  Future<void> setTopPadding(double v) async {
    await _sp.setDouble('topPadding', v.clamp(0, topPaddingMax));
    notifyListeners();
  }

  /// Colours & style: 'system' (Material You), 'basic' (one of 8 colours) or 'original'.
  String get themeSource => _viewString('themeSource') ?? 'system';
  int get themeSeed => _viewInt('themeSeed') ?? 0xFF4285F4;
  String get themeStyle => _viewString('themeStyle') ?? 'tonal';

  /// Cards: 'light', 'dark', or 'auto' (follow the phone's dark theme).
  // ---- Tactile (the third view's own theming; docs/TACTILE_LANGUAGE.md §3) ----

  /// The plastic: 'auto' (follows the phone's dark theme), 'porcelain', 'concrete' or 'graphite'.
  String get tactileFinish => _sp.getString('tactileFinish') ?? 'auto';

  /// The colour of the light (LEDs, lit legends, displays): 'theme' (from the wallpaper) or an ARGB.
  String get tactileLight => _sp.getString('tactileLight') ?? 'theme';

  /// The coloured cap (the green card, main actions): 'none' (plain plastic) or an ARGB.
  String get tactileCap => _sp.getString('tactileCap') ?? 'none';

  /// How light the plastic is, 0 (darker) – 1 (lighter); 0.5 = as moulded. Kept apart for the
  /// light finishes (Porcelain, Concrete) and Graphite: the same step doesn't suit both.
  double get tactileLightness => _sp.getDouble('tactileLightness') ?? .5;
  double get tactileLightnessDark => _sp.getDouble('tactileLightnessDark') ?? tactileLightness; // starts from the one setting there was

  /// The face (Tactile.faces id).
  String get tactileFace => _sp.getString('tactileFace') ?? 'barlow';

  /// Key clicks (the phone's touch sound) on top of the haptics.
  bool get tactileSounds => _sp.getBool('tactileSounds') ?? true;

  Future<void> setTactile({String? finish, String? light, String? cap, double? lightness, double? lightnessDark, bool? sounds, String? face}) async {
    if (lightnessDark != null) await _sp.setDouble('tactileLightnessDark', lightnessDark);
    if (face != null) await _sp.setString('tactileFace', face);
    if (finish != null) await _sp.setString('tactileFinish', finish);
    if (light != null) await _sp.setString('tactileLight', light);
    if (cap != null) await _sp.setString('tactileCap', cap);
    if (lightness != null) await _sp.setDouble('tactileLightness', lightness);
    if (sounds != null) await _sp.setBool('tactileSounds', sounds);
    notifyListeners();
  }

  String get cardStyle => _viewString('cardStyle') ?? 'light';
  Future<void> setCardStyle(String v) async {
    await _sp.setString(_k('cardStyle'), v);
    notifyListeners();
  }

  Future<void> setTheme({String? source, int? seed, String? style}) async {
    if (source != null) await _sp.setString(_k('themeSource'), source);
    if (seed != null) await _sp.setInt(_k('themeSeed'), seed);
    if (style != null) await _sp.setString(_k('themeStyle'), style);
    notifyListeners();
  }

  // ---- Backup & restore -----------------------------------------------------------

  static const _backupFormat = 1;

  /// Everything the user set, as a JSON file. App widgets are left out: Android ties them to
  /// the phone they were added on, so they can't be restored elsewhere.
  static const _phoneOnly = {
    'widgetLabels',
    'panelWidgets',
    'todayTiles',
    'installId',
    'wallpaperPhoto',
    'slowFrames',
    'tvHost',
    'tvName',
    'tvList',
    'tvBrightness',
    'searchHistory',
    'searchApps',
    'lockedApps', // the lock and its PIN stay on this phone (a restore must not undo or leak them)
    'lockPinHash',
    'lockModes',
    'lockGrace',
    'lockRelock',
  };

  String exportBackup() {
    final out = <String, Object>{};
    for (final k in _sp.getKeys()) {
      if (_phoneOnly.contains(k)) continue; // phone-specific
      final v = _sp.get(k);
      out[k] = switch (v) {
        final String s => {'t': 's', 'v': s},
        final bool b => {'t': 'b', 'v': b},
        final int i => {'t': 'i', 'v': i},
        final double d => {'t': 'd', 'v': d},
        final List l => {
          't': 'l',
          'v': [
            for (final x in l)
              if (!(x as String).startsWith('widget:')) x,
          ],
        },
        _ => {'t': 's', 'v': '$v'},
      };
    }
    return const JsonEncoder.withIndent('  ')
        .convert({'app': 'One Launcher', 'format': _backupFormat, 'created': DateTime.now().toIso8601String(), 'settings': out});
  }

  /// Replaces all settings with the backup's. Widgets on this phone are kept as they are.
  /// Returns how many settings were restored; throws [FormatException] for a wrong file.
  Future<int> importBackup(String text) async {
    final data = jsonDecode(text);
    if (data is! Map || data['app'] != 'One Launcher' || data['settings'] is! Map) {
      throw const FormatException('Not a One Launcher backup');
    }
    if ((data['format'] as num? ?? 0) > _backupFormat) throw const FormatException('Backup is from a newer version');

    // Keep what belongs to this phone: its widget pages and its install id.
    final id = installId;
    final labels = widgetLabels;
    final widgetOrder = topOrder.where((x) => x.startsWith('widget:')).toList();
    final widgetOn = topEnabled.where((x) => x.startsWith('widget:')).toList();
    final keepLocked = _sp.getStringList('lockedApps');
    final keepPin = _sp.getString('lockPinHash');
    final keepModes = _sp.getStringList('lockModes');
    final keepGrace = _sp.getInt('lockGrace');
    final keepRelock = _sp.getBool('lockRelock');

    await _sp.clear();
    if (keepLocked != null) await _sp.setStringList('lockedApps', keepLocked);
    if (keepPin != null) await _sp.setString('lockPinHash', keepPin);
    if (keepModes != null) await _sp.setStringList('lockModes', keepModes);
    if (keepGrace != null) await _sp.setInt('lockGrace', keepGrace);
    if (keepRelock != null) await _sp.setBool('lockRelock', keepRelock);
    _parsed.clear(); // drop cached settings from before the restore
    if (id != null) await _sp.setString('installId', id);
    var n = 0;
    for (final MapEntry(:key, :value) in (data['settings'] as Map).entries) {
      final t = (value as Map)['t'], v = value['v'];
      switch (t) {
        case 's':
          await _sp.setString(key as String, v as String);
        case 'b':
          await _sp.setBool(key as String, v as bool);
        case 'i':
          await _sp.setInt(key as String, (v as num).toInt());
        case 'd':
          await _sp.setDouble(key as String, (v as num).toDouble());
        case 'l':
          await _sp.setStringList(key as String, [for (final x in v as List) '$x']);
        default:
          continue;
      }
      n++;
    }
    if (labels.isNotEmpty) {
      await _sp.setString('widgetLabels', jsonEncode(labels));
      _parsed.clear();
      final order = topOrder;
      final blank = order.indexOf('blank');
      blank < 0 ? order.addAll(widgetOrder) : order.insertAll(blank, widgetOrder);
      await _sp.setStringList('topOrder', order);
      await _sp.setStringList('topEnabled', {...topEnabled, ...widgetOn}.toList());
    }
    notifyListeners(); // everything (theme, pages, folders…) updates live
    return n;
  }

  // ---- First launch ---------------------------------------------------------------

  /// Nothing set yet (a brand-new install with no restored settings).
  bool get isFresh => _sp.getKeys().difference({'blankAdded', 'nowPlayingAdded'}).isEmpty;

  /// Random id saved with the settings. If settings carry one on a first launch, Android
  /// restored them from the phone's Google backup.
  String? get installId => _sp.getString('installId');
  Future<void> setInstallId() => _sp.setString('installId', '${DateTime.now().microsecondsSinceEpoch}');

  /// Drop widget pages whose widget doesn't exist on this phone (e.g. restored from another).
  Future<void> pruneWidgetPages(Set<int> bound) async {
    final stale = widgetLabels.keys.where((k) => !bound.contains(int.tryParse(k.substring(7)))).toList();
    if (stale.isEmpty) return;
    final labels = widgetLabels..removeWhere((k, _) => stale.contains(k));
    await _sp.setString('widgetLabels', jsonEncode(labels));
    _parsed.clear();
    await _sp.setStringList('topOrder', topOrder.where((x) => !stale.contains(x)).toList());
    final on = topEnabled..removeAll(stale);
    await _sp.setStringList('topEnabled', on.isEmpty ? ['clock'] : on.toList());
    notifyListeners();
  }

  // ---- Quick action chips ---------------------------------------------------------

  /// Chips above the green card, in order (built-in "b:…" or app shortcut "s:…").
  List<String> get quickChips => _sp.getStringList('quickChips') ?? const ['b:timer', 'b:torch', 'b:camera', 'b:calculator'];

  /// Names of app-shortcut chips (id → "label|app").
  Map<String, String> get quickLabels => Map<String, String>.from(_json('quickLabels'));

  Future<void> setQuickChips(List<String> ids) => _setList('quickChips', ids);

  Future<void> addQuickChip(String id, {String? label, String? app, bool first = false}) async {
    if (label != null) {
      await _sp.setString('quickLabels', jsonEncode(quickLabels..[id] = '$label|${app ?? ''}'));
      _parsed.remove('quickLabels');
    }
    final list = quickChips.where((x) => x != id).toList();
    first ? list.insert(0, id) : list.add(id);
    await _setList('quickChips', list);
  }

  /// Remembers an app shortcut's name (for a quick-action tile) without adding a chip.
  Future<void> nameQuickAction(String id, String label, String app) async {
    await _sp.setString('quickLabels', jsonEncode(quickLabels..[id] = '$label|$app'));
    _parsed.remove('quickLabels');
  }

  Future<void> removeQuickChip(String id) => _setList('quickChips', quickChips.where((x) => x != id).toList());

  /// The Paytm-style "Scan QR" chip is offered once (needs app shortcuts to be available).
  bool get qrSeeded => _sp.getBool('qrSeeded') ?? false;
  Future<void> setQrSeeded() => _sp.setBool('qrSeeded', true);

  Future<void> unpinAll() => _setList('favourites', []);

  Future<void> clearLaunches() async {
    await _sp.remove('launchCounts');
    notifyListeners();
  }

  Future<void> recordLaunch(String pkg) async {
    final m = launchCounts;
    m[pkg] = (m[pkg] ?? 0) + 1;
    await _sp.setString('launchCounts', jsonEncode(m));
    final last = lastLaunch..[pkg] = DateTime.now().millisecondsSinceEpoch;
    await _sp.setString('lastLaunch', jsonEncode(last));
    notifyListeners();
  }

  /// When each app was last opened from the launcher (ms since epoch). A new app's dot shows
  /// until it's opened once after being installed.
  Map<String, int> get lastLaunch => Map<String, int>.from(_json('lastLaunch'));

  /// The "Recently installed" folder at the top of the app list: shown or not, and how far back
  /// (days) an install counts as recent.
  bool get recentInstalls => _sp.getBool('recentInstalls') ?? true;
  int get recentDays => _sp.getInt('recentDays') ?? 7;
  Future<void> setRecentInstalls({bool? on, int? days}) async {
    if (on != null) await _sp.setBool('recentInstalls', on);
    if (days != null) await _sp.setInt('recentDays', days);
    notifyListeners();
  }

  Future<void> setFolder(String pkg, String? folderId) async {
    final m = folderOverrides;
    folderId == null ? m.remove(pkg) : m[pkg] = folderId;
    await _sp.setString('folderOverrides', jsonEncode(m));
    notifyListeners();
  }

  bool isFavourite(String pkg) => favourites.contains(pkg);
  bool get favouritesFull => favourites.length >= maxFavourites;

  /// TV: the user's own order of apps inside a row (row id → packages; apps not listed keep
  /// their place after the listed ones).
  List<String> tvRowOrder(String row) => List<String>.from((_json('tvRowOrder')[row] as List?) ?? const []);
  Future<void> setTvRowOrder(String row, List<String> packages) async {
    final m = Map<String, dynamic>.from(_json('tvRowOrder'))..[row] = packages;
    await _sp.setString('tvRowOrder', jsonEncode(m));
    notifyListeners();
  }

  /// TV: look & behaviour settings (Customise), one JSON map; see lib/tv/tv_settings.dart.
  Map<String, dynamic> get tvSettings => Map<String, dynamic>.from(_json('tvSettings'));
  Future<void> setTvSetting(String key, Object? value) async {
    await _sp.setString('tvSettings', jsonEncode(tvSettings..[key] = value));
    notifyListeners();
  }

  Future<void> resetTvSettings() async {
    await _sp.remove('tvSettings');
    notifyListeners();
  }

  /// TV: the quick action chips above the rows, in order ("t:…" built-in, `a:<package>` apps).
  // Speed up goes last: the first chip is focused when home opens, and a stray OK mustn't fire it.
  static const tvQuickDefault = ['t:inputs', 't:assistant', 't:wifi', 't:sound', 't:settings', 't:boost'];

  /// The phone remote's quick apps (ids from remoteAppCatalog, or `c:name|package` for one
  /// the user typed in), left to right.
  /// The remote's groups, top to bottom (⋮ → Arrange remote). Groups added in a later version
  /// appear at their default spot; hidden ones keep their place for when they're shown again.
  static const remoteGroupsDefault = ['now', 'dpad', 'nav', 'media', 'volume', 'brightness', 'apps'];
  List<String> get remoteGroups {
    final saved = [
      for (final g in _sp.getStringList('remoteGroups') ?? remoteGroupsDefault)
        if (remoteGroupsDefault.contains(g)) g,
    ];
    for (final (i, g) in remoteGroupsDefault.indexed) {
      if (!saved.contains(g)) saved.insert(i.clamp(0, saved.length), g);
    }
    return saved;
  }

  Future<void> setRemoteGroups(List<String> ids) => _setList('remoteGroups', ids);
  Set<String> get remoteHidden => (_sp.getStringList('remoteHidden') ?? const []).toSet();
  Future<void> setRemoteHidden(String id, bool hidden) {
    final next = remoteHidden..remove(id);
    if (hidden) next.add(id);
    return _setList('remoteHidden', next.toList());
  }

  static const remoteAppsDefault = ['youtube', 'netflix', 'prime', 'hotstar'];
  List<String> get remoteApps => _sp.getStringList('remoteApps') ?? remoteAppsDefault;
  Future<void> setRemoteApps(List<String> ids) => _setList('remoteApps', ids);
  List<String> get tvQuickActions {
    final saved = _sp.getStringList('tvQuickActions');
    if (saved == null) return tvQuickDefault;
    // "Speed up" arrived later: add it once, at the end, to a row the user already set up.
    if (_sp.getBool('tvBoostSeeded') != true) {
      _sp.setBool('tvBoostSeeded', true);
      if (!saved.contains('t:boost')) {
        final seeded = [...saved, 't:boost'];
        _sp.setStringList('tvQuickActions', seeded);
        return seeded;
      }
    }
    return saved;
  }

  Future<void> setTvQuickActions(List<String> ids) => _setList('tvQuickActions', ids);

  /// TV: apps opened from the launcher, newest first ("Jump back in").
  List<String> get tvRecents => _sp.getStringList('tvRecents') ?? const [];
  Future<void> noteTvLaunch(String pkg) => _setList('tvRecents', [pkg, ...tvRecents.where((p) => p != pkg)].take(12).toList());

  /// Favourites in a new order (TV: Move left / right).
  Future<void> setFavourites(List<String> ids) => _setList('favourites', ids);

  Future<void> toggleFavourite(String pkg) {
    final list = [...favourites];
    list.contains(pkg) ? list.remove(pkg) : list.add(pkg);
    return _setList('favourites', list);
  }

  Future<void> toggleHidden(String pkg) {
    final list = [...hidden];
    list.contains(pkg) ? list.remove(pkg) : list.add(pkg);
    return _setList('hidden', list);
  }

  /// Lighter effects: 'auto' (on for budget phones / when frames drop), 'lite' or 'full'.
  String get effects => _sp.getString('effects') ?? 'auto';
  Future<void> setEffects(String v) async {
    await _sp.setString('effects', v);
    notifyListeners();
  }

  /// This phone was seen dropping frames (remembered, so auto mode starts light next time).
  bool get slowFrames => _sp.getBool('slowFrames') ?? false;
  Future<void> setSlowFrames(bool v) => _sp.setBool('slowFrames', v);

  /// Where the search bar lives: 'bottom' (floating dock) or 'top' (in the app drawer, above
  /// the pinned / most-used card).
  String get searchPosition => _sp.getString('searchPosition') ?? 'bottom';
  Future<void> setSearchPosition(String v) async {
    await _sp.setString('searchPosition', v);
    notifyListeners();
  }

  /// What search looks through: apps, app shortcuts, phone settings, Google (web), Play Store.
  /// Plus 'onestream' (movies & shows from One Stream, when installed): on unless switched off,
  /// kept apart so lists saved before it existed still get it.
  static const searchSourceIds = ['apps', 'shortcuts', 'settings', 'google', 'play'];
  Set<String> get searchIn => {...(_sp.getStringList('searchIn') ?? searchSourceIds), if (_sp.getBool('searchOneStream') ?? true) 'onestream'};
  Future<void> setSearchIn(String id, bool on) async {
    if (id == 'onestream') {
      await _sp.setBool('searchOneStream', on);
      return notifyListeners();
    }
    final s = searchIn;
    on ? s.add(id) : s.remove(id);
    await _sp.setStringList('searchIn', [
      for (final x in searchSourceIds)
        if (s.contains(x)) x,
    ]);
    notifyListeners();
  }

  /// Search history: recent searches, newest first, saved only once a search was used (Enter, or a
  /// result opened). On this phone only — left out of backups.
  static const searchHistoryMax = 20;
  bool get saveSearchHistory => _sp.getBool('saveSearchHistory') ?? true;
  List<String> get searchHistory => saveSearchHistory ? (_sp.getStringList('searchHistory') ?? const []) : const [];

  /// Turning it off clears the history too.
  Future<void> setSaveSearchHistory(bool v) async {
    await _sp.setBool('saveSearchHistory', v);
    if (!v) {
      await _sp.remove('searchHistory');
      await _sp.remove('searchApps');
    }
    notifyListeners();
  }

  /// Saves [query] at the top (a repeat, in any case, moves up). Under 2 letters isn't kept.
  Future<void> addSearch(String query, {int at = 0}) async {
    final q = query.trim();
    if (q.length < 2 || !saveSearchHistory) return;
    final list = [...searchHistory]..removeWhere((x) => x.toLowerCase() == q.toLowerCase());
    list.insert(at.clamp(0, list.length), q);
    await _setList('searchHistory', list.take(searchHistoryMax).toList());
  }

  Future<void> removeSearch(String query) => _setList('searchHistory', [...searchHistory]..remove(query));
  Future<void> clearSearchHistory() async {
    await _sp.remove('searchHistory');
    await _sp.remove('searchApps');
    notifyListeners();
  }

  /// Apps opened from search, newest first (package ids): the "Opened from search" grid that
  /// shows when search opens. Part of search history — same switch, same Clear all, phone-only.
  static const searchAppsMax = 8;
  List<String> get searchApps => saveSearchHistory ? (_sp.getStringList('searchApps') ?? const []) : const [];

  Future<void> addSearchApp(String package) async {
    if (!saveSearchHistory) return;
    await _setList('searchApps', [package, ...searchApps.where((p) => p != package)].take(searchAppsMax).toList());
  }

  Future<void> removeSearchApp(String package) => _setList('searchApps', [...searchApps]..remove(package));

  /// TV remote: the paired TV (address + name) and whether the dock shows the remote button.
  String? get tvHost => _sp.getString('tvHost');
  String get tvName => _sp.getString('tvName') ?? 'TV';

  /// The TV's network (MAC) address for Wake-on-LAN (⋮ → Turn on from phone); null = not set.
  String? get tvMac => _sp.getString('tvMac');
  Future<void> setTvMac(String? mac) async {
    mac == null || mac.isEmpty ? await _sp.remove('tvMac') : await _sp.setString('tvMac', mac);
    final h = tvHost;
    if (h != null) await _saveTvs([for (final t in tvs) t.host == h ? (host: t.host, name: t.name, mac: tvMac) : t]);
    notifyListeners();
  }

  /// Every paired TV (home, a friend's…), oldest first. The one the remote controls now is
  /// [tvHost] / [tvName] / [tvMac]; [switchTv] changes it. Each TV keeps its own pairing natively
  /// (`pin:<host>`), so switching needs no new code. A phone paired before the list existed
  /// shows its one TV here.
  List<TvEntry> get tvs {
    final list = <TvEntry>[];
    for (final e in _sp.getStringList('tvList') ?? const <String>[]) {
      try {
        final m = jsonDecode(e) as Map<String, dynamic>;
        list.add((host: m['host'] as String, name: m['name'] as String? ?? 'TV', mac: m['mac'] as String?));
      } catch (_) {}
    }
    final h = tvHost;
    if (h != null && !list.any((t) => t.host == h)) list.insert(0, (host: h, name: tvName, mac: tvMac));
    return list;
  }

  Future<void> _saveTvs(List<TvEntry> list) => _sp.setStringList('tvList', [
    for (final t in list) jsonEncode({'host': t.host, 'name': t.name, if (t.mac != null) 'mac': t.mac}),
  ]);

  /// Makes [host] (already paired) the TV the remote controls.
  Future<void> switchTv(String host) async {
    final t = tvs.where((t) => t.host == host).firstOrNull;
    if (t == null) return;
    await _saveTvs(tvs); // keeps a pre-list TV in the list before the active keys change
    await _sp.setString('tvHost', t.host);
    await _sp.setString('tvName', t.name);
    t.mac == null ? await _sp.remove('tvMac') : await _sp.setString('tvMac', t.mac!);
    notifyListeners();
  }

  /// Drops [host] from the list. When it was the current TV, the next paired one (if any) takes
  /// over; returns the new current host (null = no TV left).
  Future<String?> forgetTv(String host) async {
    final rest = [for (final t in tvs) if (t.host != host) t];
    await _saveTvs(rest);
    if (tvHost == host) {
      // Clear it first: [tvs] would otherwise add the current TV back.
      await _sp.remove('tvHost');
      await _sp.remove('tvName');
      await _sp.remove('tvMac');
      if (rest.isNotEmpty) await switchTv(rest.first.host);
    }
    notifyListeners();
    return tvHost;
  }

  /// The secret One Launcher TV answers Now playing to (made once per phone).
  String get tvPhoneToken {
    final t = _sp.getString('tvPhoneToken');
    if (t != null) return t;
    final made = TvRemote.newToken();
    _sp.setString('tvPhoneToken', made);
    return made;
  }

  /// A TV just paired: adds it to [tvs] (or renames it) and makes it the current one.
  /// `setTv(null)` forgets the current TV (see [forgetTv]).
  Future<void> setTv(String? host, {String? name}) async {
    if (host == null) {
      final h = tvHost;
      if (h != null) await forgetTv(h);
      return;
    }
    final list = tvs;
    final old = list.where((t) => t.host == host).firstOrNull;
    final entry = (host: host, name: name ?? old?.name ?? 'TV', mac: old?.mac);
    await _saveTvs(old == null ? [...list, entry] : [for (final t in list) t.host == host ? entry : t]);
    await switchTv(host);
  }

  /// Last TV brightness set from the remote (0–100 %); TVs don't report it, so we remember it.
  int get tvBrightness => _sp.getInt('tvBrightness') ?? 40;
  Future<void> setTvBrightness(int v) => _sp.setInt('tvBrightness', v.clamp(0, 100));

  /// The TV remote in the notification shade while the TV is connected (play / pause, volume, mute).
  bool get remoteNotification => _sp.getBool('remoteNotification') ?? true;
  Future<void> setRemoteNotification(bool v) async {
    await _sp.setBool('remoteNotification', v);
    notifyListeners();
  }

  /// Classic home's bottom bar: 'nav' (Now · Home · Smart home · Search tabs) or 'search' (the
  /// earlier full search pill with the Smart home and settings circles on its right).
  String get dockStyle => _sp.getString('dockStyle') == 'search' ? 'search' : 'nav';
  Future<void> setDockStyle(String v) async {
    await _sp.setString('dockStyle', v);
    notifyListeners();
  }

  bool get remoteButton => _sp.getBool('remoteButton') ?? true;
  Future<void> setRemoteButton(bool v) async {
    await _sp.setBool('remoteButton', v);
    notifyListeners();
  }

  /// Which home screen: 'classic' (clock on top, app drawer below), 'tiles' (Start tiles +
  /// app list, Lumia-style), 'third' (the new view, being designed) or 'pixel' (Pixel
  /// Launcher's home, with more settings: lib/pixel/).
  /// The view a fresh install opens on: the phone's Classic; the TV app sets Spotlight (main_tv.dart).
  static String homeViewDefault = 'classic';
  String get homeView => _sp.getString('homeView') ?? homeViewDefault;
  Future<void> setHomeView(String v) async {
    await _sp.setString('homeView', v);
    notifyListeners();
  }

  /// Tiles on the Start screen, in order: [{id: 'app:<package>' | 'clock', size: 's'|'m'|'w'}].
  /// Null until the user (or the first Tiles launch) sets them.
  List<Map<String, dynamic>>? get tiles {
    final raw = _sp.getString('tiles');
    if (raw == null) return null;
    return [for (final t in jsonDecode(raw) as List) Map<String, dynamic>.from(t as Map)];
  }

  Future<void> setTiles(List<Map<String, dynamic>> v) async {
    await _sp.setString('tiles', jsonEncode(v));
    notifyListeners();
  }

  /// Start screen grid: 4 or 6 columns; tile opacity (wallpaper shows through below 1);
  /// names on bigger tiles; 'glyph' (themed white glyphs) or 'icon' (full-colour icons).
  int get tileColumns => _sp.getInt('tileColumns') ?? 4;
  double get tileOpacity => (_sp.getDouble('tileOpacity') ?? 1).clamp(.3, 1);
  bool get tileLabels => _sp.getBool('tileLabels') ?? true;
  String get tileIcons => _sp.getString('tileIcons') ?? 'glyph';

  /// Tile corner roundness in dp: 0 = square, like Windows Phone.
  double get tileRadius => (_sp.getDouble('tileRadius') ?? 0).clamp(0, 32);
  Future<void> setTileLook({int? columns, double? opacity, bool? labels, String? icons, double? radius}) async {
    if (radius != null) await _sp.setDouble('tileRadius', radius.clamp(0, 32));
    if (columns != null) await _sp.setInt('tileColumns', columns);
    if (opacity != null) await _sp.setDouble('tileOpacity', opacity.clamp(.3, 1));
    if (labels != null) await _sp.setBool('tileLabels', labels);
    if (icons != null) await _sp.setString('tileIcons', icons);
    notifyListeners();
  }

  /// Landing animations: how Start's tiles and the app list's rows come in ('turnstile',
  /// 'cascade', 'zoom', 'slide', 'none').
  String get tileAnim => _sp.getString('tileAnim') ?? 'turnstile';
  String get listAnim => _sp.getString('listAnim') ?? 'cascade';
  Future<void> setLandingAnims({String? tiles, String? list}) async {
    if (tiles != null) await _sp.setString('tileAnim', tiles);
    if (list != null) await _sp.setString('listAnim', list);
    notifyListeners();
  }

  /// Tile look: 'solid' or 'glass' (frosted: the wallpaper blurred behind each tile, tinted
  /// with its colour). Glass: blur 0–40, tint 0–.7, a bright edge, a soft sheen.
  String get tileStyle => _sp.getString('tileStyle') ?? 'solid';
  double get glassBlur => (_viewDouble('glassBlur') ?? 18).clamp(0, 40);
  double get glassTint => (_viewDouble('glassTint') ?? .25).clamp(0, .7);
  bool get glassEdge => _viewBool('glassEdge') ?? true;
  bool get glassSheen => _viewBool('glassSheen') ?? true;

  /// The Classic home's look: 'solid' or 'glass' (drawer, cards, chips, dock — same glass values).
  String get classicStyle => _sp.getString('classicStyle') ?? 'solid';
  Future<void> setGlass({String? style, String? classic, double? blur, double? tint, bool? edge, bool? sheen}) async {
    if (classic != null) await _sp.setString('classicStyle', classic);
    if (style != null) await _sp.setString('tileStyle', style);
    if (blur != null) await _sp.setDouble(_k('glassBlur'), blur.clamp(0, 40));
    if (tint != null) await _sp.setDouble(_k('glassTint'), tint.clamp(0, .7));
    if (edge != null) await _sp.setBool(_k('glassEdge'), edge);
    if (sheen != null) await _sp.setBool(_k('glassSheen'), sheen);
    notifyListeners();
  }

  /// Tiles interactions the user switches on or off (Settings → Home view → Interactions):
  /// tilt (press tilts the tile), live (tiles flip to live content), turnstile (Start swings
  /// away on launch), window (wallpaper only through the tiles), folders, badges, lock
  /// (double-tap empty space), shortcuts (app shortcuts on tiles).
  static const tileFxDefaults = {'tilt', 'live', 'turnstile', 'folders', 'badges', 'shortcuts'};
  Set<String> get tileFx => (_sp.getStringList('tileFx') ?? tileFxDefaults.toList()).toSet();
  bool fx(String name) => tileFx.contains(name);
  Future<void> setFx(String name, bool on) async {
    final set = tileFx;
    on ? set.add(name) : set.remove(name);
    await _sp.setStringList('tileFx', set.toList());
    notifyListeners();
  }

  /// The Tiles "today" page: notes ({t, done}) and the app widgets placed there ({id, label}).
  List<Map<String, Object?>> get todayNotes => [for (final m in jsonDecode(_sp.getString('todayNotes') ?? '[]') as List) Map<String, Object?>.from(m as Map)];
  Future<void> setTodayNotes(List<Map<String, Object>> notes) async {
    await _sp.setString('todayNotes', jsonEncode(notes));
    notifyListeners();
  }

  /// The today page's widgets as tiles ({id, size, colour?, name?}); null = the defaults.
  /// ids: `today:<kind>` for One Launcher's own widgets, `aw:<id>` for an app widget.
  List<Map<String, dynamic>>? get todayTiles {
    final raw = _sp.getString('todayTiles');
    return raw == null ? null : [for (final m in jsonDecode(raw) as List) Map<String, dynamic>.from(m as Map)];
  }

  Future<void> setTodayTiles(List<Map<String, dynamic>>? v) async {
    v == null ? await _sp.remove('todayTiles') : await _sp.setString('todayTiles', jsonEncode(v));
    notifyListeners();
  }

  /// The day line's slots: {n: name, s: start minute, e: end minute (may wrap past midnight), c: ARGB,
  /// d: weekdays it repeats on, 1 = Monday (missing = every day)}.
  static const defaultDaySlots = <Map<String, Object>>[
    {'n': 'Sleep', 's': 23 * 60, 'e': 7 * 60, 'c': 0xFF4527A0},
    {
      'n': 'Office',
      's': 9 * 60 + 30,
      'e': 18 * 60 + 30,
      'c': 0xFF1565C0,
      'd': [1, 2, 3, 4, 5],
    },
  ];
  List<Map<String, Object>> get daySlots {
    final raw = _sp.getString('daySlots');
    if (raw == null) return [for (final m in defaultDaySlots) Map<String, Object>.from(m)];
    return [for (final m in jsonDecode(raw) as List) Map<String, Object>.from(m as Map)];
  }

  Future<void> setDaySlots(List<Map<String, Object>> slots) async {
    await _sp.setString('daySlots', jsonEncode(slots));
    notifyListeners();
  }

  /// The today page's layout ('tiles' | 'list') and background ('wallpaper' | 'black').
  String get todayLayout => _sp.getString('todayLayout') ?? 'tiles';
  String get todayBg => _sp.getString('todayBg') ?? 'wallpaper';

  /// Cards/tiles layout: each row only as tall as its tallest widget, instead of the square grid.
  bool get todayHug => _sp.getBool('todayHug') ?? false;
  Future<void> setTodayLook({String? layout, String? bg, bool? hug}) async {
    if (layout != null) await _sp.setString('todayLayout', layout);
    if (bg != null) await _sp.setString('todayBg', bg);
    if (hug != null) await _sp.setBool('todayHug', hug);
    notifyListeners();
  }

  /// Classic home: rows of 4 per page in the pinned & most used card (2–4; 2 pages).
  int get heroRows => (_sp.getInt('heroRows') ?? 2).clamp(2, 4);
  /// Classic home: app names under the pinned & most used icons (neutral black / white).
  bool get heroLabels => _sp.getBool('heroLabels') ?? false;
  /// Classic home: the one-line "Pull down to search apps" hint above the pinned card shows until
  /// the user opens search by pulling once, or closes the hint.
  bool get pullHintSeen => _sp.getBool('pullHintSeen') ?? false;
  Future<void> setPullHintSeen() async {
    if (pullHintSeen) return;
    await _sp.setBool('pullHintSeen', true);
    notifyListeners();
  }
  Future<void> setHero({int? rows, bool? labels}) async {
    if (rows != null) await _sp.setInt('heroRows', rows.clamp(2, 4));
    if (labels != null) await _sp.setBool('heroLabels', labels);
    notifyListeners();
  }

  /// Classic home: the today panel left of home (swipe right). Tiles always has its today page.
  bool get classicToday => _sp.getBool('classicToday') ?? true;
  Future<void> setClassicToday(bool v) async {
    await _sp.setBool('classicToday', v);
    notifyListeners();
  }

  List<Map<String, Object?>> get panelWidgets => [
    for (final m in jsonDecode(_sp.getString('panelWidgets') ?? '[]') as List) Map<String, Object?>.from(m as Map),
  ];
  Future<void> setPanelWidgets(List<Map<String, Object>> list) async {
    await _sp.setString('panelWidgets', jsonEncode(list));
    notifyListeners();
  }

  /// Themed icons (like Pixel's): apps with a one-colour icon show it in the theme's colours.
  bool get themedIcons => _viewBool('themedIcons') ?? false;
  Future<void> setThemedIcons(bool v) async {
    await _sp.setBool(_k('themedIcons'), v);
    notifyListeners();
  }

  /// Pixel view (lib/pixel/): its home layout and its settings, each one JSON object
  /// (shape in lib/pixel/pixel_model.dart). Empty until the view first opens / a setting changes.
  Map<String, dynamic> get pixelLayout => Map<String, dynamic>.from(_json('pixel.layout'));
  Future<void> setPixelLayout(Map<String, dynamic> v) async {
    await _sp.setString('pixel.layout', jsonEncode(v));
    notifyListeners();
  }

  Map<String, dynamic> get pixelSettings => Map<String, dynamic>.from(_json('pixel.settings'));
  Future<void> setPixelSettings(Map<String, dynamic> v) async {
    await _sp.setString('pixel.settings', jsonEncode(v));
    notifyListeners();
  }

  /// Start over with the default tiles (next time Tiles opens).
  Future<void> resetTiles() async {
    await _sp.remove('tiles');
    notifyListeners();
  }

  /// Tile colours: 'accent' (all in the theme's accent, Lumia-like) or 'colourful' (each app's own).
  String get tileColours => _sp.getString('tileColours') ?? 'accent';
  Future<void> setTileColours(String v) async {
    await _sp.setString('tileColours', v);
    notifyListeners();
  }

  /// Pull down on the app drawer (when it can't scroll further) to open search.
  bool get pullToSearch => _sp.getBool('pullToSearch') ?? true;
  Future<void> setPullToSearch(bool v) async {
    await _sp.setBool('pullToSearch', v);
    notifyListeners();
  }

  /// Scroll-to-open: the folder that settles in the middle of the app list opens by itself
  /// (and the one before closes). Off by default.
  bool get autoOpenFolders => _sp.getBool('autoOpenFolders') ?? false;
  Future<void> setAutoOpenFolders(bool v) async {
    await _sp.setBool('autoOpenFolders', v);
    notifyListeners();
  }

  Future<void> setAutoOpenSingleMatch(bool v) async {
    await _sp.setBool('autoOpenSingleMatch', v);
    notifyListeners();
  }

  Future<void> _setList(String key, List<String> v) async {
    await _sp.setStringList(key, v);
    notifyListeners();
  }

  // ---- TV: shows & films catalog (lib/tv/catalog.dart) ----------------------------

  /// TV search: the Stremio addon manifest links the catalog is built from, in order (null = not
  /// set up yet: the build's list is used). Links can hold personal tokens — they stay on the TV.
  List<String>? get catalogSources => _sp.getStringList('catalogSources');
  Future<void> setCatalogSources(List<String> urls) => _setList('catalogSources', urls);

  /// Sources switched off (kept in the list, not read).
  List<String> get catalogSourcesOff => _sp.getStringList('catalogSourcesOff') ?? const [];
  Future<void> setCatalogSourcesOff(List<String> urls) => _setList('catalogSourcesOff', urls);

  /// Every source a build has brought, so one the user removed doesn't come back with the next build.
  List<String> get catalogSourcesSeen => _sp.getStringList('catalogSourcesSeen') ?? const [];
  Future<void> setCatalogSourcesSeen(List<String> urls) => _sp.setStringList('catalogSourcesSeen', urls);
}

/// How a locked app opens (Settings → Apps → Mindful open).
enum LockMode {
  /// A fast double / triple tap ([Prefs.lockTaps]).
  taps,

  /// Android's own dialog: fingerprint, face or the phone's PIN / pattern / password.
  system,

  /// The taps, then Android's dialog.
  both;

  static LockMode parse(String s) => values.firstWhere((m) => m.name == s, orElse: () => taps);
  bool get usesTaps => this != system;
  bool get usesSystem => this != taps;
}

/// A paired TV on the phone remote: its address, its name and (for Turn on from phone) its MAC.
typedef TvEntry = ({String host, String name, String? mac});
