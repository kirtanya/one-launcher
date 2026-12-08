import 'package:flutter_test/flutter_test.dart';
import 'package:one_launcher/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Prefs> make([Map<String, Object> initial = const {}]) async {
    SharedPreferences.setMockInitialValues(initial);
    return Prefs.load();
  }

  test('a phone paired before the list shows its one TV', () async {
    final p = await make({'tvHost': '10.0.0.2', 'tvName': 'Living room', 'tvMac': 'aa:bb'});
    expect(p.tvs, [(host: '10.0.0.2', name: 'Living room', mac: 'aa:bb')]);
  });

  test('pairing a second TV keeps the first and makes the new one current', () async {
    final p = await make({'tvHost': '10.0.0.2', 'tvName': 'Home'});
    await p.setTv('192.168.1.9', name: 'Friend');
    expect(p.tvs.map((t) => t.name), ['Home', 'Friend']);
    expect((p.tvHost, p.tvName), ('192.168.1.9', 'Friend'));
  });

  test('switching changes the current TV and carries each TV\'s own MAC', () async {
    final p = await make({'tvHost': '10.0.0.2', 'tvName': 'Home', 'tvMac': 'aa:bb'});
    await p.setTv('192.168.1.9', name: 'Friend');
    expect(p.tvMac, isNull);
    await p.setTvMac('cc:dd');
    await p.switchTv('10.0.0.2');
    expect((p.tvHost, p.tvName, p.tvMac), ('10.0.0.2', 'Home', 'aa:bb'));
    await p.switchTv('192.168.1.9');
    expect(p.tvMac, 'cc:dd');
  });

  test('forgetting the current TV hands over to the next; the last one leaves none', () async {
    final p = await make({'tvHost': '10.0.0.2', 'tvName': 'Home'});
    await p.setTv('192.168.1.9', name: 'Friend');
    expect(await p.forgetTv('192.168.1.9'), '10.0.0.2');
    expect(p.tvName, 'Home');
    expect(await p.forgetTv('10.0.0.2'), isNull);
    expect(p.tvHost, isNull);
    expect(p.tvs, isEmpty);
  });

  test('forgetting another TV keeps the current one; re-pairing does not duplicate', () async {
    final p = await make({'tvHost': '10.0.0.2', 'tvName': 'Home'});
    await p.setTv('192.168.1.9', name: 'Friend');
    await p.setTv('10.0.0.2', name: 'Home TV');
    expect(p.tvs.map((t) => t.name), ['Home TV', 'Friend']);
    await p.forgetTv('192.168.1.9');
    expect((p.tvHost, p.tvs.length), ('10.0.0.2', 1));
  });

  test('the TV list stays on this phone (not in a backup)', () async {
    final p = await make({'tvHost': '10.0.0.2'});
    await p.setTv('192.168.1.9', name: 'Friend');
    expect(p.exportBackup(), isNot(contains('tvList')));
  });
}
