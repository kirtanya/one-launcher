import 'package:flutter/services.dart';

/// A place for the second clock. [label] is what the clock shows: the country when it has one
/// time zone ("China"), the city when it has several ("New York"). [place] says the rest.
class WorldCity {
  const WorldCity(this.zone, this.label, this.place, this.standard);
  final String zone; // IANA id, e.g. America/New_York
  final String label;
  final String place;
  final int standard; // UTC offset in minutes without daylight saving (only if Android can't say)
}

/// The places the second clock offers, west to east.
const worldCities = <WorldCity>[
  WorldCity('Pacific/Honolulu', 'Hawaii', 'Honolulu, USA', -600),
  WorldCity('America/Los_Angeles', 'Los Angeles', 'Pacific time, USA', -480),
  WorldCity('America/Denver', 'Denver', 'Mountain time, USA', -420),
  WorldCity('America/Chicago', 'Chicago', 'Central time, USA', -360),
  WorldCity('America/Mexico_City', 'Mexico', 'Mexico City', -360),
  WorldCity('America/New_York', 'New York', 'Eastern time, USA', -300),
  WorldCity('America/Toronto', 'Toronto', 'Eastern time, Canada', -300),
  WorldCity('America/Sao_Paulo', 'Brazil', 'São Paulo', -180),
  WorldCity('Europe/London', 'UK', 'London', 0),
  WorldCity('Europe/Dublin', 'Ireland', 'Dublin', 0),
  WorldCity('Europe/Paris', 'France', 'Paris', 60),
  WorldCity('Europe/Berlin', 'Germany', 'Berlin', 60),
  WorldCity('Europe/Amsterdam', 'Netherlands', 'Amsterdam', 60),
  WorldCity('Europe/Zurich', 'Switzerland', 'Zurich', 60),
  WorldCity('Africa/Lagos', 'Nigeria', 'Lagos', 60),
  WorldCity('Africa/Cairo', 'Egypt', 'Cairo', 120),
  WorldCity('Africa/Johannesburg', 'South Africa', 'Johannesburg', 120),
  WorldCity('Europe/Istanbul', 'Turkey', 'Istanbul', 180),
  WorldCity('Europe/Moscow', 'Moscow', 'Moscow, Russia', 180),
  WorldCity('Asia/Riyadh', 'Saudi Arabia', 'Riyadh', 180),
  WorldCity('Asia/Dubai', 'UAE', 'Dubai', 240),
  WorldCity('Asia/Karachi', 'Pakistan', 'Karachi', 300),
  WorldCity('Asia/Kolkata', 'India', 'New Delhi, Mumbai', 330),
  WorldCity('Asia/Kathmandu', 'Nepal', 'Kathmandu', 345),
  WorldCity('Asia/Dhaka', 'Bangladesh', 'Dhaka', 360),
  WorldCity('Asia/Bangkok', 'Thailand', 'Bangkok', 420),
  WorldCity('Asia/Jakarta', 'Indonesia', 'Jakarta', 420),
  WorldCity('Asia/Singapore', 'Singapore', 'Singapore', 480),
  WorldCity('Asia/Hong_Kong', 'Hong Kong', 'Hong Kong', 480),
  WorldCity('Asia/Shanghai', 'China', 'Beijing, Shanghai', 480),
  WorldCity('Asia/Taipei', 'Taiwan', 'Taipei', 480),
  WorldCity('Asia/Seoul', 'South Korea', 'Seoul', 540),
  WorldCity('Asia/Tokyo', 'Japan', 'Tokyo', 540),
  WorldCity('Australia/Sydney', 'Sydney', 'Sydney, Australia', 600),
  WorldCity('Pacific/Auckland', 'New Zealand', 'Auckland', 720),
];

WorldCity? worldCity(String zone) {
  for (final c in worldCities) {
    if (c.zone == zone) return c;
  }
  return null;
}

/// Time zone facts from Android (its tz data knows daylight saving). Falls back to the
/// standard offsets above when the channel isn't there (tests, TV).
class WorldTime {
  static const _ch = MethodChannel('one_launcher/apps');

  /// The phone's own zone id, e.g. Asia/Kolkata ('' if unknown).
  static Future<String> deviceZone() async {
    try {
      return await _ch.invokeMethod<String>('zoneId') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// UTC offsets in minutes of [zones] at [at].
  static Future<Map<String, int>> offsets(Iterable<String> zones, DateTime at) async {
    final list = zones.toList();
    try {
      final m = await _ch.invokeMapMethod<String, int>('zoneOffsets', {'zones': list, 'at': at.millisecondsSinceEpoch});
      if (m != null && m.length == list.length) return m;
    } catch (_) {}
    return {for (final z in list) z: worldCity(z)?.standard ?? 0};
  }

  /// "New York" for the phone's zone, when it's one we list; else the city in the id
  /// ("Europe/Lisbon" → "Lisbon"); '' if unknown.
  static String localName(String zone) {
    final c = worldCity(zone);
    if (c != null) return c.label;
    if (zone == 'Asia/Calcutta') return 'India';
    final i = zone.lastIndexOf('/');
    return i < 0 ? '' : zone.substring(i + 1).replaceAll('_', ' ');
  }
}

/// "−10h 30m", "+2h", "Same time": how far another place is from here, in minutes.
String offsetText(int minutes) {
  if (minutes == 0) return 'Same time';
  final m = minutes.abs();
  final h = m ~/ 60, r = m % 60;
  final sign = minutes < 0 ? '−' : '+';
  return '$sign${h > 0 ? '${h}h' : ''}${h > 0 && r > 0 ? ' ' : ''}${r > 0 ? '${r}m' : ''}';
}

/// "Yesterday" / "Tomorrow" when [there] falls on another day than [here]; else null.
String? dayText(DateTime here, DateTime there) {
  final d = DateTime.utc(there.year, there.month, there.day).difference(DateTime.utc(here.year, here.month, here.day)).inDays;
  if (d > 0) return 'Tomorrow';
  if (d < 0) return 'Yesterday';
  return null;
}
