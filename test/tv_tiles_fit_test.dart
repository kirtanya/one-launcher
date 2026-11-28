import 'package:flutter_test/flutter_test.dart';
import 'package:one_launcher/tiles/tiles_home.dart';
import 'package:one_launcher/tv/tv_tiles.dart';

void main() {
  // The TV's Start: a clock, 9 medium apps and 2 small ones.
  final tiles = [
    const TileSpec('clock', 'm'),
    for (var i = 0; i < 9; i++) TileSpec('app:$i', 'm'),
    const TileSpec('all', 's'),
    const TileSpec('settings', 's'),
  ];

  test('small tiles that would leave the right side empty spread across in fewer rows', () {
    // 6 rows of small tiles pack into 7 columns; the screen has room for 11.
    expect(tvTilesCols(packTvTiles(tiles, 6), 6), lessThan(11));
    final (rows, placed) = tvTilesFit(tiles, 6, 11);
    expect(rows, lessThan(6));
    expect(tvTilesCols(placed, rows), greaterThanOrEqualTo(11), reason: 'reaches the right edge');
  });

  test('enough tiles to fill the screen: rows stay as set', () {
    final (rows, _) = tvTilesFit(tiles, 4, 8);
    expect(rows, 4);
  });

  test('never fewer rows than the tallest tile', () {
    final (rows, _) = tvTilesFit([const TileSpec('big', 'l'), const TileSpec('a', 's')], 6, 40);
    expect(rows, 4);
  });
}
