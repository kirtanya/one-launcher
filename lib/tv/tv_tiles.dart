import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../apps.dart';
import '../prefs.dart';
import '../tiles/landing.dart';
import '../tiles/tiles_home.dart' show TileSpec, TileSurface, tileSwatches;
import '../top/header_fonts.dart';
import '../ui/ds.dart';
import '../ui/motion.dart';
import 'tv_actions.dart';
import 'tv_apps.dart';
import 'tv_ds.dart';
import 'tv_focus.dart';
import 'tv_metro.dart';
import 'tv_parts.dart';
import 'tv_settings.dart';

/// What the Resume tile shows: the show that's playing / paused, or the latest from history.
class TvResumeInfo {
  const TvResumeInfo({required this.title, this.app, this.art, this.progress, this.playing = false});
  final String title;
  final String? app;
  final ImageProvider? art;
  final double? progress;
  final bool playing;
}

/// A quick action above the Resume row (Tiles view): a built-in, a pinned app, or "+" (edit).
class TvTileAction {
  const TvTileAction({required this.id, required this.label, required this.onSelect, this.icon, this.app, this.onOptions});
  final String id, label;
  final IconData? icon;
  final AppEntry? app; // pinned app: its icon
  final VoidCallback onSelect;
  final VoidCallback? onOptions;
}

/// One card in the Resume row: what's playing / paused, the watch history, the apps' Watch Next.
class TvResumeCard {
  const TvResumeCard({required this.key, required this.info, required this.onSelect, this.onOptions});
  final String key;
  final TvResumeInfo info;
  final VoidCallback onSelect;
  final VoidCallback? onOptions;
}

/// The Start screen's own landing (Customise → Tiles → Start animation).
final tvStartLanding = Landing();

// ---- Tiles on TV: the list, defaults, pinning ------------------------------------------

/// Tiles saved in prefs (the TV app has its own prefs), else the TV defaults. App tiles whose
/// app is gone are skipped.
List<TileSpec> tvTiles(Prefs prefs, List<AppEntry> apps) {
  final installed = {for (final a in apps) a.package};
  final raw = prefs.tiles;
  final list = raw == null ? _defaults(prefs, apps) : [for (final m in raw) TileSpec.fromJson(m)];
  return [
    for (final t in list)
      if (!t.isApp || installed.contains(t.package)) t,
  ];
}

List<TileSpec> _defaults(Prefs prefs, List<AppEntry> apps) {
  final byPkg = {for (final a in apps) a.package: a};
  final picks = <AppEntry>[
    for (final p in prefs.favourites) ?byPkg[p],
    for (final a in apps)
      if (!prefs.favourites.contains(a.package)) a,
  ].take(8).toList();
  const sizes = ['m', 'm', 's', 's', 's', 's', 'm', 'm'];
  return [
    const TileSpec('clock', 'm'), // (Resume lives in its own row above the tiles)
    for (final (i, a) in picks.indexed) TileSpec('app:${a.package}', sizes[i]),
    const TileSpec('qa:t:inputs', 's'),
    const TileSpec('qa:t:settings', 's'),
    const TileSpec('allapps', 'm'),
  ];
}

Future<void> saveTvTiles(Prefs prefs, List<TileSpec> tiles) => prefs.setTiles([for (final t in tiles) t.toJson()]);

bool tvPinned(Prefs prefs, List<AppEntry> apps, String package) => tvTiles(prefs, apps).any((t) => t.id == 'app:$package');

Future<void> tvTogglePin(Prefs prefs, List<AppEntry> apps, String package) {
  final list = tvTiles(prefs, apps);
  final i = list.indexWhere((t) => t.id == 'app:$package');
  // Customise → Tiles → New tiles: the size a newly pinned app starts at.
  final size = prefs.tvSettings['tileNewSize'] as String? ?? 'm';
  i >= 0 ? list.removeAt(i) : list.add(TileSpec('app:$package', const ['s', 'm', 'w'].contains(size) ? size : 'm'));
  return saveTvTiles(prefs, list);
}

/// The sizes a tile can take on TV (smallest first). Clock / Resume need room for text.
List<String> _sizes(TileSpec t) => switch (t.id) {
  'clock' || 'resume' => const ['m', 'w', 'l'],
  _ => const ['s', 'm', 'w', 'l'],
};

/// Cells a tile covers: s 1×1, m 2×2, w 4×2, l 4×4 (never taller than the rows on screen).
(int, int) _span(TileSpec t, int rows) {
  final (w, h) = t.span;
  return (w, math.min(h, rows));
}

/// Places tiles column by column (top to bottom, then the next column) on a grid [rows] high
/// that grows sideways — the TV Start scrolls left / right, like Windows Media Center / Xbox.
List<(TileSpec, int, int)> packTvTiles(List<TileSpec> tiles, int rows) {
  final used = <(int, int)>{};
  final out = <(TileSpec, int, int)>[];
  for (final t in tiles) {
    final (w, h) = _span(t, rows);
    var placed = false;
    for (var col = 0; !placed; col++) {
      for (var row = 0; row + h <= rows && !placed; row++) {
        var free = true;
        for (var x = col; x < col + w && free; x++) {
          for (var y = row; y < row + h && free; y++) {
            if (used.contains((x, y))) free = false;
          }
        }
        if (!free) continue;
        for (var x = col; x < col + w; x++) {
          for (var y = row; y < row + h; y++) {
            used.add((x, y));
          }
        }
        out.add((t, col, row));
        placed = true;
      }
    }
  }
  return out;
}

/// Columns the packed grid covers.
int tvTilesCols(List<(TileSpec, int, int)> placed, int rows) =>
    placed.fold<int>(0, (m, p) => math.max(m, p.$2 + _span(p.$1, rows).$1));

/// Rows to pack into: [sizeRows] (Customise → Tiles → Rows of tiles) sets the tile size; when
/// that many rows don't reach across the screen's [across] columns, the most rows that do (or,
/// if none do, the fewest). Never below the tallest tile, so big tiles keep their shape.
(int, List<(TileSpec, int, int)>) tvTilesFit(List<TileSpec> tiles, int sizeRows, int across) {
  var best = (sizeRows, packTvTiles(tiles, sizeRows));
  if (across <= 0 || tvTilesCols(best.$2, sizeRows) >= across) return best;
  final tallest = tiles.fold<int>(1, (m, t) => math.max(m, math.min(t.span.$2, sizeRows)));
  for (var r = sizeRows - 1; r >= tallest; r--) {
    best = (r, packTvTiles(tiles, r));
    if (tvTilesCols(best.$2, r) >= across) break;
  }
  return best;
}

// ---- The Start screen ---------------------------------------------------------------

/// One Launcher TV in the Tiles design language (Customise → Home screen → Home view):
/// a Metro Start of live tiles that scrolls sideways, driven by the remote. Shares the
/// phone's tile model, look settings (colours, glass, corners, transparency, names),
/// clock-tile style, entrance animations and interactions.
class TvTilesStart extends StatefulWidget {
  const TvTilesStart({
    super.key,
    required this.prefs,
    required this.apps,
    required this.header,
    required this.resume,
    required this.onLaunch,
    required this.onResume,
    required this.onAllApps,
    required this.onTop,
    this.quick = const [],
    this.resumeCards = const [],
  });
  final Prefs prefs;
  final List<AppEntry> apps;
  final Widget header;
  final TvResumeInfo? resume;
  final void Function(AppEntry app) onLaunch;
  final VoidCallback onResume, onAllApps;
  final VoidCallback onTop; // ↑ from the top row: the top bar
  final List<TvTileAction> quick; // quick actions row (top)
  final List<TvResumeCard> resumeCards; // Resume row (under the quick actions)

  @override
  State<TvTilesStart> createState() => TvTilesStartState();
}

class TvTilesStartState extends State<TvTilesStart> {
  final _nodes = <String, FocusNode>{};
  final _scroll = ScrollController(); // the tiles, sideways
  final _page = ScrollController(); // the whole Start, up / down (quick actions → resume → tiles)
  double _gridTop = 0;
  bool _onTiles = false; // the page is showing the tiles (not the rows above)
  int _qi = 0, _ri = 0; // last focused quick action / resume card
  final _colours = <String, Color>{};
  String? _moving;
  List<(TileSpec, int, int)> _placed = const [];
  int _rows = 4;

  Prefs get prefs => widget.prefs;

  /// The rows above the tiles, as Customise → Tiles → Layout shows them.
  List<TvTileAction> get _quick => TvLook.on('tileQuickRow') ? widget.quick : const [];
  List<TvResumeCard> get _resumeCards => TvLook.on('tileResumeRow') ? widget.resumeCards : const [];
  FocusNode _node(String id) => _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'tile:$id'));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => land());
    FocusManager.instance.addListener(_onFocus);
  }

  // ---- Background: the focused item's artwork (Customise → Tiles → Background) ----
  ImageProvider? _focusArt;
  Timer? _artTimer;

  /// Settles a beat after the focus stops, so moving quickly across tiles doesn't flicker.
  void _onFocus() {
    if (TvLook.str('tileBg') != 'focus') return;
    final f = FocusManager.instance.primaryFocus;
    final id = _nodes.entries.where((e) => e.value == f).firstOrNull?.key;
    if (id == null) return;
    _artTimer?.cancel();
    _artTimer = Timer(TvLook.anim(const Duration(milliseconds: 280)), () => _pickArt(id));
  }

  Future<void> _pickArt(String id) async {
    if (id.startsWith('q:')) return; // quick actions have no picture: keep the last one
    ImageProvider? art;
    if (id.startsWith('r:')) {
      art = _resumeCards.where((r) => 'r:${r.key}' == id).firstOrNull?.info.art;
    } else if (id == 'resume') {
      art = widget.resume?.art;
    } else {
      final t = _placed.where((p) => p.$1.id == id).firstOrNull?.$1;
      if (t != null && t.isApp) art = TvApps.instance.backdropNow(t.package) ?? await TvApps.instance.backdrop(t.package);
    }
    if (mounted && art != _focusArt) setState(() => _focusArt = art);
  }

  @override
  void didUpdateWidget(TvTilesStart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The focused card / action went away (Hold OK → Remove from Continue watching / quick
    // actions): focus stays in its row, on the one now in its place, so the remote isn't lost.
    bool lost(Iterable<String> was, Iterable<String> now) => was.toSet().difference(now.toSet()).any((id) => _nodes[id]?.hasPrimaryFocus ?? false);
    final resume = lost([for (final r in oldWidget.resumeCards) 'r:${r.key}'], [for (final r in widget.resumeCards) 'r:${r.key}']);
    final quick = lost([for (final a in oldWidget.quick) 'q:${a.id}'], [for (final a in widget.quick) 'q:${a.id}']);
    if (!resume && !quick) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (resume && _resumeCards.isNotEmpty) return _toResume();
      if (quick && _quick.isNotEmpty) return _toQuick();
      focusFirst();
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    _artTimer?.cancel();
    _scroll.dispose();
    _page.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// Home / Back / landing: back to the top (first quick action, else Resume, else the first
  /// tile), everything scrolled to its start, tiles fly in.
  void land() {
    if (!mounted) return;
    for (final c in [_scroll, _page]) {
      if (c.hasClients) c.jumpTo(0);
    }
    _qi = _ri = 0;
    _onTiles = false;
    // Customise → Remote & behaviour → Start on (falls through when that row isn't there).
    switch (TvLook.str('landing')) {
      case 'search':
        widget.onTop();
      case 'resume' when _resumeCards.isNotEmpty:
        _toResume();
      case 'app':
        _toTiles();
      default:
        focusFirst();
    }
    tvStartLanding.play();
  }

  /// ↓ from the top bar: the first row there is (no animation).
  void focusFirst() {
    if (_quick.isNotEmpty) return _toQuick();
    if (_resumeCards.isNotEmpty) return _toResume();
    _toTiles();
  }

  void _toQuick() => _focusIn('q:${_quick[_qi.clamp(0, _quick.length - 1)].id}', top: true);
  void _toResume() => _focusIn('r:${_resumeCards[_ri.clamp(0, _resumeCards.length - 1)].key}', top: true);
  void _toTiles() {
    final first = tvTiles(prefs, widget.apps).firstOrNull;
    if (first != null) _focusIn(first.id, top: false);
  }

  /// Focus [id]; the page shows the top rows ([top]) or the tiles; the row slides it into view.
  void _focusIn(String id, {required bool top}) {
    final node = _node(id)..requestFocus();
    _onTiles = !top;
    _pageTo(top);
    final ctx = node.context;
    if (ctx != null) _reveal(ctx);
  }

  void _pageTo(bool top) {
    if (!_page.hasClients) return;
    final y = top ? 0.0 : (_gridTop - TvDS.safe.top).clamp(0.0, _page.position.maxScrollExtent);
    if ((_page.offset - y).abs() <= 1) return;
    if (_rapid()) {
      _page.jumpTo(y);
    } else {
      _page.animateTo(y, duration: TvLook.anim(const Duration(milliseconds: 380)), curve: Curves.easeOutCubic);
    }
  }

  DateTime _lastFocusMove = DateTime.fromMillisecondsSinceEpoch(0);

  /// Held D-pad: focus moves < 150 ms apart jump instead of animating (a queue of scroll
  /// animations is what drops frames on a weak GPU).
  bool _rapid() {
    final now = DateTime.now();
    final r = now.difference(_lastFocusMove).inMilliseconds < 150;
    _lastFocusMove = now;
    return r;
  }

  /// Slide the item's own row (sideways only) so it sits comfortably in view.
  void _reveal(BuildContext ctx) {
    final ro = ctx.findRenderObject();
    final pos = Scrollable.maybeOf(ctx)?.position;
    if (ro == null || pos == null || pos.axis != Axis.horizontal) return;
    pos.ensureVisible(ro, alignment: .3, duration: _rapid() ? Duration.zero : TvLook.anim(const Duration(milliseconds: 320)), curve: Curves.easeOutCubic);
  }

  bool _moveQuick(int i, AxisDirection d) {
    final n = _quick.length;
    switch (d) {
      case AxisDirection.left when i > 0:
        _qi = i - 1;
        _toQuick();
      case AxisDirection.right when i < n - 1:
        _qi = i + 1;
        _toQuick();
      case AxisDirection.up:
        widget.onTop();
      case AxisDirection.down:
        _resumeCards.isNotEmpty ? _toResume() : _toTiles();
      default:
        break;
    }
    return true;
  }

  bool _moveResume(int i, AxisDirection d) {
    final n = _resumeCards.length;
    switch (d) {
      case AxisDirection.left when i > 0:
        _ri = i - 1;
        _toResume();
      case AxisDirection.right when i < n - 1:
        _ri = i + 1;
        _toResume();
      case AxisDirection.up:
        _quick.isNotEmpty ? _toQuick() : widget.onTop();
      case AxisDirection.down:
        _toTiles();
      default:
        break;
    }
    return true;
  }

  /// Leaves for an app: everything swings away (turnstile), the chosen tile last.
  void _go(TileSpec t, VoidCallback open) {
    if (prefs.fx('turnstile') && prefs.tileAnim != 'none' && TvLook.str('motion') != 'reduced') {
      tvStartLanding.exit(last: t.id);
      Future.delayed(const Duration(milliseconds: 260), open);
    } else {
      open();
    }
  }

  void _open(TileSpec t) {
    final byPkg = {for (final a in widget.apps) a.package: a};
    switch (t.id) {
      case 'resume':
        _go(t, widget.onResume);
      case 'allapps':
        widget.onAllApps();
      case 'clock':
        TvApps.instance.openAction('t:datetime');
      default:
        if (t.isApp && byPkg[t.package] != null) _go(t, () => widget.onLaunch(byPkg[t.package]!));
        if (t.isAction) TvApps.instance.openAction(t.action);
    }
  }

  // ---- Editing with the remote ----

  Future<void> _update(List<TileSpec> list) => saveTvTiles(prefs, list);

  void _menu(TileSpec t) {
    final list = tvTiles(prefs, widget.apps);
    final i = list.indexWhere((x) => x.id == t.id);
    final sizes = _sizes(t);
    final s = sizes.indexOf(t.size);
    final app = t.isApp ? widget.apps.where((a) => a.package == t.package).firstOrNull : null;
    showTvPanel(
      context,
      title: _title(t, app),
      actions: [
        TvAction(Icons.open_in_new_rounded, 'Open', () => _open(t)),
        TvAction(Icons.open_with_rounded, 'Move', () {
          setState(() => _moving = t.id);
          _node(t.id).requestFocus();
        }),
        if (s >= 0 && s < sizes.length - 1) TvAction(Icons.zoom_out_map_rounded, 'Bigger', () => _update(list..[i] = t.resized(sizes[s + 1]))),
        if (s > 0) TvAction(Icons.zoom_in_map_rounded, 'Smaller', () => _update(list..[i] = t.resized(sizes[s - 1]))),
        TvAction(Icons.palette_outlined, 'Colour', () => _palette(t)),
        TvAction(Icons.push_pin_outlined, 'Unpin from Start', () => _update(list..removeAt(i))),
        if (app != null) TvAction(Icons.info_outline_rounded, 'App info', () => TvApps.instance.appInfo(app.package)),
      ],
    );
  }

  static const _swatchNames = ['Blue', 'Teal', 'Green', 'Lime', 'Amber', 'Orange', 'Rust', 'Red', 'Pink', 'Purple', 'Indigo', 'Slate'];

  void _palette(TileSpec t) {
    showTvPanel(
      context,
      title: 'Tile colour',
      refresh: prefs,
      build: () {
        final list = tvTiles(prefs, widget.apps);
        final i = list.indexWhere((x) => x.id == t.id);
        final cur = i < 0 ? null : list[i].colour;
        void set(String? c) {
          if (i >= 0) _update(list..[i] = list[i].recoloured(c));
        }

        return [
          TvAction(Icons.auto_awesome_outlined, 'Start default', () => set(null), keepOpen: true, selected: cur == null),
          TvAction(Icons.circle, 'Accent', () => set('accent'), keepOpen: true, swatch: TvMetro.accent, selected: cur == 'accent'),
          if (t.isApp) TvAction(Icons.apps_rounded, 'App colour', () => set('app'), keepOpen: true, selected: cur == 'app'),
          for (final (k, c) in tileSwatches.indexed)
            TvAction(
              Icons.circle,
              _swatchNames[k % _swatchNames.length],
              () => set(c.toARGB32().toRadixString(16)),
              keepOpen: true,
              swatch: c,
              selected: cur == c.toARGB32().toRadixString(16),
            ),
        ];
      },
    );
  }

  /// Moving: ← ↑ earlier, → ↓ later in the order (the grid repacks around it). OK / Back: done.
  bool _shift(TileSpec t, AxisDirection d) {
    final list = tvTiles(prefs, widget.apps);
    final i = list.indexWhere((x) => x.id == t.id);
    final j = i + (d == AxisDirection.left || d == AxisDirection.up ? -1 : 1);
    if (i < 0 || j < 0 || j >= list.length) return true;
    list.insert(j, list.removeAt(i));
    _update(list);
    WidgetsBinding.instance.addPostFrameCallback((_) => _node(t.id).requestFocus());
    return true;
  }

  /// The remote on the grid: the nearest tile in that direction, preferring ones that line up
  /// (tiles have different sizes, so "below" can be several tiles). ↑ off the top: the top bar.
  bool _navigate(TileSpec from, AxisDirection d) {
    final me = _placed.where((p) => p.$1.id == from.id).firstOrNull;
    if (me == null) return false;
    (double, double, double, double) box((TileSpec, int, int) p) {
      final (w, h) = _span(p.$1, _rows);
      return (p.$2.toDouble(), p.$3.toDouble(), (p.$2 + w).toDouble(), (p.$3 + h).toDouble()); // l, t, r, b
    }

    final (l, t, r, b) = box(me);
    (TileSpec, int, int)? best;
    var bestScore = double.infinity;
    for (final p in _placed) {
      if (p.$1.id == from.id) continue;
      final (pl, pt, pr, pb) = box(p);
      final double gap;
      final double off; // how far apart across the movement (0 = they line up)
      switch (d) {
        case AxisDirection.right:
          if (pl < r) continue;
          gap = pl - r;
          off = math.max(0, math.max(pt - (b - .5), t - (pb - .5)));
        case AxisDirection.left:
          if (pr > l) continue;
          gap = l - pr;
          off = math.max(0, math.max(pt - (b - .5), t - (pb - .5)));
        case AxisDirection.down:
          if (pt < b) continue;
          gap = pt - b;
          off = math.max(0, math.max(pl - (r - .5), l - (pr - .5)));
        case AxisDirection.up:
          if (pb > t) continue;
          gap = t - pb;
          off = math.max(0, math.max(pl - (r - .5), l - (pr - .5)));
      }
      // Lined-up tiles win; then the nearest; then the one closest to where the focus is.
      final across = d == AxisDirection.up || d == AxisDirection.down ? ((pl + pr) / 2 - (l + r) / 2).abs() : ((pt + pb) / 2 - (t + b) / 2).abs();
      final score = off * 100 + gap * 10 + across;
      if (score < bestScore) {
        bestScore = score;
        best = p;
      }
    }
    if (best == null) {
      // ↑ off the tiles: the Resume row, the quick actions, then the top bar.
      if (d == AxisDirection.up) {
        if (_resumeCards.isNotEmpty) {
          _toResume();
        } else if (_quick.isNotEmpty) {
          _toQuick();
        } else {
          widget.onTop();
        }
      }
      return true;
    }
    _focusIn(best.$1.id, top: false);
    return true;
  }

  bool endMove() {
    if (_moving == null) return false;
    setState(() => _moving = null);
    return true;
  }

  // ---- Colours ----

  /// A tile's colour: its own (Hold OK → Colour), else Customise → Tiles → Tile colours — the
  /// accent, each app's colour, a rainbow along Start, or dark tiles — with the transparency.
  Color _colour(TileSpec t, int index) {
    final mode =
        t.colour ??
        switch (prefs.tileColours) {
          'colourful' => 'app',
          'rainbow' => 'rainbow',
          'dark' => 'dark',
          _ => 'accent',
        };
    final Color c = switch (mode) {
      'accent' => TvMetro.accent,
      'app' when t.isApp => _colours[t.package] ?? _fetchColour(t.package),
      'app' => TvMetro.accent,
      'rainbow' => tileSwatches[index % tileSwatches.length],
      'dark' => const Color(0xFF262626),
      _ => Color(int.tryParse(mode, radix: 16) ?? TvMetro.accent.toARGB32()),
    };
    return c.withValues(alpha: prefs.tileOpacity);
  }

  Color _fetchColour(String pkg) {
    TvApps.instance.iconColour(pkg).then((c) {
      if (!mounted || c == null) return;
      // Deep enough for white text, like the phone's tiles.
      final h = HSLColor.fromColor(c);
      setState(() => _colours[pkg] = h.withSaturation(math.max(h.saturation, .45)).withLightness(.4).toColor());
    });
    return TvMetro.accent;
  }

  // ---- Build ----

  /// Customise → Tiles → Title: "start", "home", a greeting, or nothing.
  String? _heading() => switch (TvLook.str('tileTitle')) {
    'off' => null,
    'home' => 'home',
    'greeting' => switch (DateTime.now().hour) {
      < 5 => 'good night',
      < 12 => 'good morning',
      < 17 => 'good afternoon',
      _ => 'good evening',
    },
    _ => 'start',
  };

  /// Customise → Tiles → Background, behind everything.
  Widget? _background() {
    final a = TvMetro.accent;
    switch (TvLook.str('tileBg')) {
      case 'glow':
        return TvBaked.gradient(
          RadialGradient(
            center: const Alignment(-.6, -.4),
            radius: 1.3,
            colors: [a.withValues(alpha: .75), a.withValues(alpha: .18), TvDS.canvas],
            stops: const [0, .55, 1],
          ),
        );
      case 'gradient':
        return TvBaked.gradient(
          LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(a, Colors.black, .35)!, Color.lerp(a, Colors.black, .82)!],
          ),
        );
      case 'accent':
        return ColoredBox(color: Color.lerp(a, Colors.black, .25)!);
      case 'focus':
        // The focused show / app's artwork, softened and dimmed; nothing focused with a
        // picture: what you're watching; nothing at all: the accent glow.
        final art = _focusArt ?? widget.resume?.art ?? widget.resumeCards.map((r) => r.info.art).nonNulls.firstOrNull;
        return AnimatedSwitcher(
          duration: TvLook.anim(const Duration(milliseconds: 350)), // two full-screen pictures blend meanwhile: keep it short (as Spotlight)
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: art == null
              ? TvBaked.gradient(
                  RadialGradient(center: const Alignment(.6, -.6), radius: 1.2, colors: [a.withValues(alpha: .45), TvDS.canvas]),
                  key: const ValueKey('glow'),
                )
              : TvArtWash(key: ValueKey(art), art: art),
        );
      case 'art':
        // The artwork of what you're watching, dimmed; no artwork: the accent glow.
        final art = widget.resume?.art ?? widget.resumeCards.map((r) => r.info.art).nonNulls.firstOrNull;
        if (art == null) {
          return TvBaked.gradient(RadialGradient(center: const Alignment(.6, -.6), radius: 1.2, colors: [a.withValues(alpha: .55), TvDS.canvas]));
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            _slotImage(art, fit: BoxFit.cover),
            const ColoredBox(color: Color(0xB3000000)),
          ],
        );
    }
    return null;
  }

  /// A row heading (Customise → Tiles → Row headings), or nothing.
  Widget? _rowHeading(String text) {
    if (TvLook.str('tileHeadings') == 'off') return null;
    return Padding(
      padding: EdgeInsets.only(left: TvDS.safe.left, bottom: 6),
      child: SizedBox(
        height: _headH - 6,
        child: Text(TvMetro.cased(text), style: TvMetro.header),
      ),
    );
  }

  static const _headH = 30.0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        TvLook.read(prefs);
        final tiles = tvTiles(prefs, widget.apps);
        final sizeRows = TvLook.number('tileRows').round(); // sets the tile size
        final index = {for (final (i, t) in tiles.indexed) t.id: i};
        final gap = TvLook.number('tileGap');
        final heads = TvLook.str('tileHeadings') != 'off';
        final title = _heading();
        return LayoutBuilder(
          builder: (context, c) {
            const quickH = 44.0, space = 18.0;
            final resumeH = TvLook.number('tileResumeSize');
            final headH = heads ? _headH : 0.0;
            final topH = title == null ? TvTileButton.size : 60.0;
            final hasQuick = _quick.isNotEmpty, hasResume = _resumeCards.isNotEmpty;
            final stacked = hasQuick || hasResume;
            // With rows above, the tiles fill a screen of their own (scrolled to with ↓) so they stay
            // big, and the gap over them is wider than the top margin: nothing peeks in above them.
            // With no rows above, they fit under "start" (no scrolling).
            final gridGap = stacked ? TvDS.safe.top + 3 : 23.0;
            _gridTop =
                TvDS.safe.top -
                6 +
                topH +
                (hasQuick ? space + headH + quickH : 0) +
                (hasResume ? space + headH + resumeH : 0) +
                gridGap +
                (stacked ? headH : 0);
            final gridH = c.maxHeight - (stacked ? TvDS.safe.top + headH : _gridTop) - TvDS.safe.bottom;
            final unit = (gridH - (sizeRows - 1) * gap) / sizeRows;
            // Small tiles and not many of them: fewer rows, so they spread across the screen
            // instead of leaving its right side empty.
            final across = ((c.maxWidth - TvDS.safe.left * 2 + gap) / (unit + gap)).floor();
            final (rows, placed) = tvTilesFit(tiles, sizeRows, across);
            _placed = placed;
            _rows = rows;
            final cols = tvTilesCols(placed, rows);
            final width = TvDS.safe.left * 2 + cols * unit + (cols - 1) * gap;
            Widget sideways({required Key key, required double height, required List<Widget> children}) => SizedBox(
              key: key,
              height: height,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: EdgeInsets.symmetric(horizontal: TvDS.safe.left),
                child: Row(
                  children: [
                    for (final (i, w) in children.indexed) ...[if (i > 0) SizedBox(width: gap), w],
                  ],
                ),
              ),
            );
            final bg = _background();
            // A layout setting changed while on the tiles (rows above / headings / sizes): stay on them.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_onTiles || !_page.hasClients || _page.position.isScrollingNotifier.value) return;
              final y = (_gridTop - TvDS.safe.top).clamp(0.0, _page.position.maxScrollExtent);
              if ((_page.offset - y).abs() > 1) _page.jumpTo(y);
            });
            return Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: TvDS.canvas),
                ?bg,
                BackdropGroup(
                  child: SingleChildScrollView(
                    controller: _page,
                    clipBehavior: Clip.none,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: TvDS.safe.top - 6),
                        // "start" and the top bar's tile buttons on one line.
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: TvDS.safe.left),
                          child: SizedBox(
                            height: topH,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                if (title != null) Text(title, style: TvMetro.title(size: 44).copyWith(height: 1)),
                                const Spacer(),
                                widget.header,
                              ],
                            ),
                          ),
                        ),
                        // ---- Quick actions ----
                        if (hasQuick) ...[
                          const SizedBox(height: space),
                          ?_rowHeading('Quick actions'),
                          sideways(key: const ValueKey('quick'), height: quickH, children: [for (final (i, a) in _quick.indexed) _quickTile(a, i)]),
                        ],
                        // ---- Resume: everything you were watching ----
                        if (hasResume) ...[
                          const SizedBox(height: space),
                          ?_rowHeading('Resume'),
                          sideways(
                            key: const ValueKey('resume'),
                            height: resumeH,
                            children: [for (final (i, r) in _resumeCards.indexed) _resumeTile(r, i, resumeH)],
                          ),
                        ],
                        SizedBox(height: gridGap),
                        if (stacked) ?_rowHeading('Tiles'),
                        // ---- The tiles ----
                        SizedBox(
                          key: const ValueKey('grid'), // keeps its state (and focus) when rows / headings come and go
                          height: rows * unit + (rows - 1) * gap,
                          child: SingleChildScrollView(
                            controller: _scroll,
                            scrollDirection: Axis.horizontal,
                            clipBehavior: Clip.none,
                            child: SizedBox(
                              width: width,
                              height: rows * unit + (rows - 1) * gap,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  for (final (t, col, row) in placed)
                                    AnimatedPositioned(
                                      key: ValueKey(t.id),
                                      duration: TvLook.anim(Motion.snapDuration),
                                      curve: Motion.settle,
                                      left: TvDS.safe.left + col * (unit + gap),
                                      top: row * (unit + gap),
                                      width: _span(t, rows).$1 * unit + (_span(t, rows).$1 - 1) * gap,
                                      height: _span(t, rows).$2 * unit + (_span(t, rows).$2 - 1) * gap,
                                      child: Landed(
                                        landing: tvStartLanding,
                                        style: TvLook.str('motion') == 'reduced' ? 'none' : prefs.tileAnim,
                                        delay: Duration(milliseconds: 40 * col + 22 * row),
                                        id: t.id,
                                        child: _tile(t, index[t.id] ?? 0),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: TvDS.safe.bottom),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Tile shadow (Customise → Tiles → Tile shadow) + the focus glow.
  List<BoxShadow>? _shadow(bool f) {
    final l = [if (TvLook.on('tileShadow')) const BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 6)), ...?TvMetro.glow(f)];
    return l.isEmpty ? null : l;
  }

  /// A quick action as a small tile (tile colour / glass / corners, the focus frame).
  /// Customise → Tiles → Quick action tiles: icon + name, or just the icon.
  Widget _quickTile(TvTileAction a, int i) {
    final named = a.label.isNotEmpty && TvLook.str('tileQuickStyle') != 'icon';
    return TvFocusable(
      key: ValueKey('q:${a.id}'), // keyed: a reorder moves the tile (and its focus) with it
      focusNode: _node('q:${a.id}'),
      onSelect: a.onSelect,
      onLongSelect: a.onOptions,
      onMove: (d) => _moveQuick(i, d),
      builder: (context, f) => Container(
        height: 44,
        constraints: const BoxConstraints(minWidth: 44),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(prefs.tileRadius), boxShadow: _shadow(f)),
        foregroundDecoration: TvMetro.frame(f, width: 2, r: prefs.tileRadius),
        child: ExcludeFocus(
          child: TvTileSurface(
            colour: TvMetro.tileFill,
            prefs: prefs,
            onTap: a.onSelect,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: named ? 14 : 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: named ? null : 44,
                    // A pinned app: its own icon (cached after the first load, so no flicker).
                    child: Center(
                      child: a.app != null
                          ? SizedBox.square(
                              dimension: 22,
                              child: _appIcon(a.app!, fallback: const Icon(Icons.apps_rounded, color: Colors.white, size: 20)),
                            )
                          : Icon(a.icon ?? Icons.bolt_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                  if (named) ...[const SizedBox(width: 8), Text(TvMetro.cased(a.label), style: TvDS.tileName.copyWith(fontSize: 14, color: Colors.white))],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A Resume card: wide tile with the artwork, title, app and progress; OK resumes it.
  Widget _resumeTile(TvResumeCard r, int i, double h) {
    return TvFocusable(
      key: ValueKey('r:${r.key}'), // keyed: when a card goes, the others keep their focus / flip
      focusNode: _node('r:${r.key}'),
      onSelect: r.onSelect,
      onLongSelect: r.onOptions,
      onMove: (d) => _moveResume(i, d),
      builder: (context, f) => Container(
        width: h * 16 / 9,
        height: h,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(prefs.tileRadius), boxShadow: _shadow(f)),
        foregroundDecoration: TvMetro.frame(f, r: prefs.tileRadius),
        child: ExcludeFocus(
          child: TvTileSurface(
            colour: TvMetro.tileFill,
            prefs: prefs,
            onTap: r.onSelect,
            // Live tiles: only the one that's playing flips.
            child: _ResumeFace(info: r.info, live: prefs.fx('live') && r.info.playing && TvLook.str('motion') != 'reduced', names: true, radius: prefs.tileRadius),
          ),
        ),
      ),
    );
  }

  Widget _tile(TileSpec t, int index) {
    final moving = _moving == t.id;
    final app = t.isApp ? widget.apps.where((a) => a.package == t.package).firstOrNull : null;
    return TvFocusable(
      focusNode: _node(t.id),
      onSelect: () => moving ? endMove() : _open(t),
      onLongSelect: () => _menu(t),
      onMove: moving ? (d) => _shift(t, d) : (d) => _navigate(t, d),
      builder: (context, f) {
        final radius = BorderRadius.circular(prefs.tileRadius);
        // ExcludeFocus: the surface's own tap target must not catch the remote's focus.
        Widget tile = ExcludeFocus(
          child: TvTileSurface(colour: _colour(t, index), prefs: prefs, onTap: () => _open(t), child: _face(t, app)),
        );
        // Focus: Metro's frame (Customise → Tiles → Focus / Focus colour), a small lift, and
        // (Tilt on focus) a slight lean. Moving: always the white frame.
        tile = Container(
          decoration: BoxDecoration(borderRadius: radius, boxShadow: _shadow(f)),
          foregroundDecoration: moving
              ? BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: Colors.white, width: 3),
                )
              : TvMetro.frame(f, r: prefs.tileRadius),
          child: tile,
        );
        final tilt = f && prefs.fx('tilt') && TvLook.str('motion') != 'reduced';
        return Transform(
          alignment: Alignment.center,
          // Not tilted: identity, so no transform layer (a perspective one on every tile cost raster).
          transform: tilt
              ? (Matrix4.identity()
                  ..setEntry(3, 2, .0012)
                  ..rotateY(-.018)
                  ..rotateX(.01))
              : Matrix4.identity(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              tile,
              if (moving)
                const IgnorePointer(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(Icons.chevron_left_rounded, color: Colors.white, size: 30),
                      Icon(Icons.chevron_right_rounded, color: Colors.white, size: 30),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// An app's icon (cached after the first load), white glyph when Customise → Tiles → App icons
  /// says so.
  Widget _appIcon(AppEntry app, {required Widget fallback}) {
    final ready = TvApps.instance.iconNow(app.package);
    Widget icon(ImageProvider p) {
      final img = _slotImage(p);
      return TvLook.str('tileIconStyle') == 'white' ? ColorFiltered(colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn), child: img) : img;
    }

    return ready != null
        ? icon(ready)
        : FutureBuilder<MemoryImage?>(future: TvApps.instance.icon(app.package), builder: (context, s) => s.data != null ? icon(s.data!) : fallback);
  }

  String _title(TileSpec t, AppEntry? app) => switch (t.id) {
    'clock' => 'Clock',
    'resume' => 'Resume',
    'allapps' => 'All apps',
    _ when t.isAction => tvActions[t.action]?.$1 ?? 'Quick action',
    _ => app?.label ?? 'App',
  };

  /// A tile's name (Customise → Tiles → Name position / Name size).
  Widget _label(String text) {
    final top = TvLook.str('tileLabelPos') == 'top';
    return Positioned(
      left: 10,
      right: 10,
      top: top ? 8 : null,
      bottom: top ? null : 8,
      child: Text(
        text,
        style: TvDS.tileName.copyWith(fontSize: TvLook.number('tileLabelSize'), color: Colors.white),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _face(TileSpec t, AppEntry? app) {
    final small = t.size == 's';
    final names = prefs.tileLabels && !small;
    final k = TvLook.number('tileIconSize'); // Customise → Tiles → Icon size
    switch (t.id) {
      case 'clock':
        final date = switch (TvLook.str('tileClockDate')) {
          'on' => true,
          'off' => false,
          _ => t.size != 'm',
        };
        return _ClockFace(prefs: prefs, date: date);
      case 'resume':
        return _ResumeFace(info: widget.resume, live: prefs.fx('live') && TvLook.str('motion') != 'reduced', names: names, radius: prefs.tileRadius);
      case 'allapps':
        return Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Icon(Icons.apps_rounded, color: Colors.white, size: 40 * k),
            ),
            if (names) _label(TvMetro.cased('All apps')),
          ],
        );
    }
    if (t.isAction) {
      final (label, icon) = tvActions[t.action] ?? ('Action', Icons.bolt_rounded);
      return Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Icon(icon, color: Colors.white, size: (small ? 26 : 40) * k),
          ),
          if (names) _label(TvMetro.cased(label)),
        ],
      );
    }
    if (app == null) return const SizedBox.shrink();
    // App: its TV banner filling the tile (Customise → Tiles → App tiles show), else its icon.
    final banner = TvLook.str('tileFace') == 'banner' ? TvApps.instance.artNow(app.package) : null;
    if (banner != null && banner.banner && !small) {
      final top = TvLook.str('tileLabelPos') == 'top';
      return Stack(
        fit: StackFit.expand,
        children: [
          _slotImage(banner.image, fit: BoxFit.cover, radius: prefs.tileRadius),
          if (names)
            Positioned.fill(
              child: _shade(
                LinearGradient(
                  begin: top ? Alignment.bottomCenter : Alignment.topCenter,
                  end: top ? Alignment.topCenter : Alignment.bottomCenter,
                  colors: const [Color(0x00000000), Color(0x99000000)],
                  stops: const [.55, 1],
                ),
                prefs.tileRadius,
              ),
            ),
          if (names) _label(app.label),
        ],
      );
    }
    final size =
        switch (t.size) {
          's' => 34.0,
          'l' => 96.0,
          _ => 56.0,
        } *
        k;
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: SizedBox.square(
            dimension: size,
            child: _appIcon(
              app,
              fallback: Center(
                child: Text(app.label.isEmpty ? '?' : app.label[0], style: TvDS.panelTitle.copyWith(fontSize: size * .55)),
              ),
            ),
          ),
        ),
        if (names) _label(app.label),
      ],
    );
  }
}

/// The clock tile: the time in the tile clock style (Customise → Tiles → Clock style), the day
/// and date on the bigger sizes. Ticks on the minute.
class _ClockFace extends StatefulWidget {
  const _ClockFace({required this.prefs, required this.date});
  final Prefs prefs;
  final bool date; // the day and date under the time

  @override
  State<_ClockFace> createState() => _ClockFaceState();
}

class _ClockFaceState extends State<_ClockFace> {
  Timer? _t;
  DateTime _now = DateTime.now();
  static const _days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
  static const _months = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november', 'december'];

  @override
  void initState() {
    super.initState();
    _tick();
  }

  void _tick() {
    final now = DateTime.now();
    _t = Timer(Duration(seconds: 60 - now.second, milliseconds: -now.millisecond + 20), () {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      _tick();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.prefs;
    final h24 = switch (TvLook.str('clock24')) {
      '12' => false,
      '24' => true,
      _ => MediaQuery.alwaysUse24HourFormatOf(context),
    };
    final h = h24 ? _now.hour : (_now.hour % 12 == 0 ? 12 : _now.hour % 12);
    final time = '${h.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Expanded(
            child: FittedBox(
              alignment: Alignment.bottomLeft,
              child: Text(
                time,
                style: clockStyle(
                  weight: p.tileClockWeight,
                  width: p.tileClockWidth,
                  slant: p.tileClockSlant,
                  round: p.tileClockRound,
                ).copyWith(color: Colors.white, height: 1),
              ),
            ),
          ),
          if (widget.date) ...[
            const SizedBox(height: 6),
            Text('${_days[_now.weekday - 1]} ${_now.day} ${_months[_now.month - 1]}', style: TvDS.tileName.copyWith(color: Colors.white, fontSize: 15)),
          ],
        ],
      ),
    );
  }
}

/// The Resume tile: artwork, title, app and progress of what's playing / paused (or the
/// latest from your history). Live tiles on: it flips between the artwork and the details.
class _ResumeFace extends StatefulWidget {
  const _ResumeFace({required this.info, required this.live, required this.names, required this.radius});
  final TvResumeInfo? info;
  final bool live, names;
  final double radius; // the tile corners, for the artwork

  @override
  State<_ResumeFace> createState() => _ResumeFaceState();
}

class _ResumeFaceState extends State<_ResumeFace> with WidgetsBindingObserver {
  Timer? _flip;
  bool _back = false;
  bool _active = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _active = state == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _active = (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed;
    // Customise → Tiles → Live tile speed.
    _flip = Timer.periodic(Duration(milliseconds: (TvLook.number('tileFlip') * 1000).round()), (_) {
      if (mounted && _active && widget.live && widget.info?.art != null) setState(() => _back = !_back);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flip?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.info;
    if (i == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white54, size: 44)),
          Positioned(
            left: 10,
            bottom: 8,
            child: Text(
              TvMetro.cased('Nothing playing'),
              style: const TextStyle(fontFamily: DS.font, fontSize: 13, color: Colors.white70),
            ),
          ),
        ],
      );
    }
    final details = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Row(
            children: [
              Icon(i.playing ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 4),
              Text(TvMetro.cased(i.playing ? 'Now playing' : 'Resume'), style: TvDS.tileName.copyWith(color: Colors.white70)),
            ],
          ),
          const SizedBox(height: 4),
          Text(i.title, style: TvDS.panelTitle.copyWith(fontSize: 18, height: 1.15), maxLines: 2, overflow: TextOverflow.ellipsis),
          if (i.app != null) Text(TvMetro.cased(i.app!), style: TvDS.tileName.copyWith(color: Colors.white70)),
          if (i.progress != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(math.min(2, DS.metroRadius))),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: i.progress!.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(math.min(2, DS.metroRadius)))),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    final art = i.art == null
        ? null
        : Stack(
            fit: StackFit.expand,
            children: [
              _slotImage(i.art!, fit: BoxFit.cover, radius: widget.radius),
              Positioned.fill(
                child: _shade(
                  const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xB3000000)],
                    stops: [.35, 1],
                  ),
                  widget.radius,
                ),
              ),
              details,
            ],
          );
    if (art == null) return details;
    if (!widget.live) return art;
    // Live tile: flips (around the horizontal axis) between artwork-with-title and details.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 650),
      transitionBuilder: (child, a) => AnimatedBuilder(
        animation: a,
        child: child,
        builder: (context, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .0015)
            ..rotateX((1 - a.value) * math.pi / 2),
          child: a.value < .5 ? const SizedBox.shrink() : child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(_back), child: _back ? details : art),
    );
  }
}

/// A top-bar button drawn as a tile (Tiles view): the tile colour / glass, the tile corners and
/// the tiles' white focus frame. Search carries its word; the others are square icons.
class TvTileButton extends StatelessWidget {
  const TvTileButton({super.key, required this.prefs, required this.icon, required this.focusNode, required this.onSelect, this.label, this.onMove});
  final Prefs prefs;
  final IconData icon;
  final String? label;
  final FocusNode focusNode;
  final VoidCallback onSelect;
  final bool Function(AxisDirection)? onMove;

  static const size = 44.0;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: TvFocusable(
        focusNode: focusNode,
        onSelect: onSelect,
        onMove: onMove,
        builder: (context, f) => Container(
          height: size,
          constraints: const BoxConstraints(minWidth: size),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(prefs.tileRadius), boxShadow: TvMetro.glow(f)),
          foregroundDecoration: TvMetro.frame(f, width: 2, r: prefs.tileRadius),
          child: ExcludeFocus(
            child: TvTileSurface(
              colour: TvMetro.tileFill,
              prefs: prefs,
              onTap: onSelect,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: label == null ? size : null,
                      child: Icon(icon, color: Colors.white, size: 22),
                    ),
                    if (label != null) ...[
                      const SizedBox(width: 8),
                      Text(TvMetro.cased(label!), style: TvDS.tileName.copyWith(fontSize: 15, color: Colors.white)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A picture as a background: softened (drawn tiny and stretched — a cheap, steady blur that
/// costs nothing per frame), dimmed, and darker towards the bottom and left where the title,
/// headings and tile names sit. Settles from a slight zoom (450 ms) as it fades in (350 ms).
class TvArtWash extends StatelessWidget {
  const TvArtWash({super.key, required this.art});
  final ImageProvider art;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      TweenAnimationBuilder<double>(
        tween: Tween(begin: TvLook.str('motion') == 'reduced' ? 1.1 : 1.18, end: 1.1),
        // 450 ms then still (as Spotlight's settle): 1.8 s redrew the full screen after every focus move.
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (context, s, child) => Transform.scale(scale: s, child: child),
        child: Image(
          image: ResizeImage(art, width: 64, policy: ResizeImagePolicy.fit),
          fit: BoxFit.cover,
          // Bilinear: the picture is a soft wash anyway, and the TV's GPU does cubic sampling of a
          // full-screen stretch every frame for nothing.
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
        ),
      ),
      // The dim and both shadings as ONE baked full-screen picture (was three full-screen layers:
      // on the TV's Mali each costs raster every frame).
      const Positioned.fill(child: TvBaked(painter: _WashShade(), id: 'artWashShade')),
    ],
  );
}

/// [TvArtWash]'s dim + darker-to-the-bottom + darker-to-the-left, painted in one go.
class _WashShade extends CustomPainter {
  const _WashShade();

  static const _down = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x66000000), Color(0x00000000), Color(0xB3000000)],
    stops: [0, .35, 1],
  );
  static const _left = LinearGradient(colors: [Color(0x80000000), Color(0x00000000)], stops: [0, .5]);

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawRect(box, Paint()..color = const Color(0x8C000000));
    canvas.drawRect(box, Paint()..shader = _down.createShader(box));
    canvas.drawRect(box, Paint()..shader = _left.createShader(box));
  }

  @override
  bool shouldRepaint(_WashShade o) => false;
}

/// An image decoded at its slot's physical size (not the artwork's full size): logical slot ×
/// devicePixelRatio, `fit` policy, never upscaled. Cover slots may be taller than the art is
/// wide, so the decode width covers a 16:9 picture filling the slot's height too.
Widget _slotImage(ImageProvider p, {BoxFit? fit, double radius = 0}) => LayoutBuilder(
  builder: (context, k) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final ok = k.hasBoundedWidth && k.hasBoundedHeight && k.maxWidth > 0 && k.maxHeight > 0;
    final w = ok ? math.max(k.maxWidth, fit == BoxFit.cover ? k.maxHeight * 16 / 9 : 0.0) : 960.0;
    final sized = ResizeImage(p, width: math.max(1, (w * dpr).round()), policy: ResizeImagePolicy.fit);
    // Round corners: one rounded rect filled with the picture, never a clip.
    if (radius > 0) return TvRoundImage(image: sized, radius: radius, fit: fit ?? BoxFit.contain);
    return Image(
      image: sized,
      fit: fit,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
    );
  },
);

/// A shading gradient over a tile's picture, baked, with the tile's corners (no clip).
Widget _shade(Gradient g, double radius) => radius <= 0 ? TvBaked.gradient(g) : TvBaked(painter: _RoundFill(radius, gradient: g), id: ('shade', g, radius));

/// The TV's tile surface: [TileSurface]'s look (the colour, or Glass: tint, bright edge, sheen; the
/// tile corners) baked into ONE rounded picture, the content drawn over it. No clip and no blur:
/// on the TV's Mali each costs ~10 ms a frame (AGENTS.md, TV performance), so Glass frost is off.
class TvTileSurface extends StatelessWidget {
  const TvTileSurface({super.key, required this.colour, required this.prefs, required this.onTap, required this.child});
  final Color colour;
  final Prefs prefs;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = prefs.tileStyle == 'glass';
    final fill = _RoundFill(
      prefs.tileRadius,
      colour: glass ? colour.withValues(alpha: prefs.glassTint) : colour,
      edge: glass && prefs.glassEdge,
      sheen: glass && prefs.glassSheen,
    );
    return Material(
      type: MaterialType.transparency, // text styles, nothing drawn, no clip
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(child: TvBaked(painter: fill, id: fill.id)),
            child,
          ],
        ),
      ),
    );
  }
}

/// A rounded rect: a colour and / or a gradient, Glass's sheen and bright edge.
class _RoundFill extends CustomPainter {
  const _RoundFill(this.radius, {this.colour, this.gradient, this.edge = false, this.sheen = false});
  final double radius;
  final Color? colour;
  final Gradient? gradient;
  final bool edge, sheen;

  Object get id => ('roundFill', radius, colour, gradient, edge, sheen);

  static const _sheen = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x38FFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x14FFFFFF)],
    stops: [0, .45, .75, 1],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final r = RRect.fromRectAndRadius(box, Radius.circular(radius));
    if (colour != null) canvas.drawRRect(r, Paint()..color = colour!);
    if (gradient != null) canvas.drawRRect(r, Paint()..shader = gradient!.createShader(box));
    if (sheen) canvas.drawRRect(r, Paint()..shader = _sheen.createShader(box));
    if (edge) {
      canvas.drawRRect(
        r.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x59FFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(_RoundFill o) => o.id != id;
}
