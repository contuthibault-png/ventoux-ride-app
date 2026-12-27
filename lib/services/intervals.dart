import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../core/files.dart';
import '../core/models.dart';

class IntervalsException implements Exception {
  IntervalsException(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef IcuItem = ({String id, String name, Sport? sport, bool strava});

/// Intervals.icu : reçoit automatiquement les sorties iGPSPORT, et les redonne en fichier d'origine.
class Intervals {
  Intervals(this.key, {http.Client? client}) : _c = client ?? http.Client();
  final String key;
  final http.Client _c;
  static const _api = 'https://intervals.icu/api/v1';

  Future<http.Response> _get(String path) async {
    final http.Response r;
    try {
      r = await _c.get(Uri.parse('$_api$path'), headers: {'Authorization': 'Basic ${base64Encode(utf8.encode('API_KEY:$key'))}'}).timeout(const Duration(seconds: 40));
    } catch (_) {
      throw IntervalsException('Intervals.icu injoignable.');
    }
    if (r.statusCode == 401 || r.statusCode == 403) throw IntervalsException('Clé Intervals.icu refusée. Recopie-la depuis ses réglages.');
    if (r.statusCode == 429) throw IntervalsException('Trop de demandes à Intervals.icu. Réessaie dans quelques minutes.');
    return r;
  }

  static Sport? sportOf(String t) => switch (t) {
        'Ride' || 'VirtualRide' || 'EBikeRide' || 'TrackRide' || 'Velomobile' || 'Handcycle' => Sport.road,
        'MountainBikeRide' || 'GravelRide' || 'EMountainBikeRide' || 'Cyclocross' => Sport.mtb,
        'Run' || 'VirtualRun' => Sport.run,
        'TrailRun' => Sport.trail,
        'Walk' || 'Hike' => Sport.walk,
        _ => null,
      };

  Future<List<IcuItem>> list(DateTime oldest) async {
    final r = await _get('/athlete/0/activities?oldest=${dayKey(oldest)}&fields=id,name,type,source,start_date_local');
    if (r.statusCode != 200) throw IntervalsException('Erreur Intervals.icu ${r.statusCode}.');
    return [
      for (final j in jsonDecode(utf8.decode(r.bodyBytes)) as List)
        (id: '${j['id']}', name: '${j['name'] ?? ''}', sport: sportOf('${j['type']}'), strava: j['source'] == 'STRAVA')
    ];
  }

  /// Fichier d'origine, sinon le .fit reconstitué par Intervals.icu. Null si aucun des deux.
  Future<Uint8List?> file(String id) async {
    for (final p in ['/activity/$id/file', '/activity/$id/fit-file']) {
      final r = await _get(p);
      if (r.statusCode == 200 && r.bodyBytes.length > 100) {
        try {
          parseAny(r.bodyBytes);
          return r.bodyBytes;
        } catch (_) {}
      }
    }
    return null;
  }
}
