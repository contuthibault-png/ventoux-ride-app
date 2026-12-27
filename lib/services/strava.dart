import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/files.dart';
import '../core/models.dart';

class StravaException implements Exception {
  StravaException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Client Strava (OAuth 2.0 + activités + flux détaillés).
/// `read`/`write` : coffre chiffré Android.
class Strava {
  Strava({required this.read, required this.write, http.Client? client}) : _c = client ?? http.Client();
  final Future<String?> Function(String) read;
  final Future<void> Function(String, String?) write;
  final http.Client _c;

  static const redirect = 'ventouxride://localhost/strava';
  static const api = 'https://www.strava.com/api/v3';

  Uri authorizeUrl(String clientId, String state) => Uri.https('www.strava.com', '/oauth/mobile/authorize', {
        'client_id': clientId, 'redirect_uri': redirect, 'response_type': 'code', 'approval_prompt': 'auto',
        'scope': 'read,activity:read_all', 'state': state,
      });

  Future<bool> get connected async => await read('strava_refresh') != null;

  Future<void> exchange(Uri cb) async {
    final q = cb.queryParameters;
    final st = await read('strava_state');
    if (q['error'] != null) throw StravaException('Tu as refusé l’accès à Strava.');
    if (st == null || q['state'] != st) throw StravaException('Connexion Strava expirée, recommence.');
    await write('strava_state', null);
    if (!(q['scope'] ?? '').contains('activity:read')) throw StravaException('Coche « Voir les données de vos activités » sur la page Strava.');
    await _token({'grant_type': 'authorization_code', 'code': q['code']!});
  }

  Future<String> _token(Map<String, String> extra) async {
    final id = await read('strava_id'), sec = await read('strava_secret');
    if (id == null || sec == null) throw StravaException('Renseigne ton Client ID et ton Client Secret Strava.');
    final r = await _c.post(Uri.parse('https://www.strava.com/oauth/token'), body: {'client_id': id, 'client_secret': sec, ...extra}).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw StravaException('Strava refuse la connexion (${r.statusCode}). Vérifie le Client Secret.');
    final j = jsonDecode(r.body);
    await write('strava_access', j['access_token']);
    await write('strava_refresh', j['refresh_token']);
    await write('strava_expires', '${j['expires_at']}');
    return j['access_token'];
  }

  Future<String> _access() async {
    final exp = int.tryParse(await read('strava_expires') ?? '') ?? 0;
    if (exp - 300 > DateTime.now().millisecondsSinceEpoch ~/ 1000) return (await read('strava_access'))!;
    final rf = await read('strava_refresh');
    if (rf == null) throw StravaException('Strava n’est pas connecté.');
    return _token({'grant_type': 'refresh_token', 'refresh_token': rf});
  }

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    final r = await _c.get(Uri.parse('$api$path').replace(queryParameters: q), headers: {'Authorization': 'Bearer ${await _access()}'}).timeout(const Duration(seconds: 30));
    if (r.statusCode == 429) throw StravaException('Limite de requêtes Strava atteinte. Réessaie dans 15 minutes.');
    if (r.statusCode == 401 || r.statusCode == 403) throw StravaException('Strava bloque l’accès. Un abonnement Strava actif est nécessaire pour l’API.');
    if (r.statusCode != 200) throw StravaException('Erreur Strava ${r.statusCode}.');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  static Sport? sportOf(String t) => switch (t) {
        'Ride' || 'VirtualRide' || 'EBikeRide' => Sport.road,
        'MountainBikeRide' || 'GravelRide' || 'EMountainBikeRide' => Sport.mtb,
        'Run' || 'VirtualRun' => Sport.run,
        'TrailRun' => Sport.trail,
        'Walk' || 'Hike' => Sport.walk,
        _ => null,
      };

  Future<List<Activity>> activities(DateTime after) async {
    final out = <Activity>[];
    for (var page = 1; page < 20; page++) {
      final l = await _get('/athlete/activities', {'after': '${after.millisecondsSinceEpoch ~/ 1000}', 'per_page': '200', 'page': '$page'}) as List;
      for (final j in l) {
        final sp = sportOf(j['sport_type'] ?? j['type'] ?? '');
        if (sp == null) continue;
        int? i(String k) => (j[k] as num?)?.round();
        final real = j['device_watts'] == true;
        out.add(Activity(
            id: 'strava_${j['id']}', stravaId: '${j['id']}', name: j['name'] ?? sp.label, sport: sp, start: DateTime.parse(j['start_date']).toUtc(),
            sources: {Source.stravaApi}, elapsed: i('elapsed_time') ?? 0, moving: i('moving_time') ?? 0,
            distance: (j['distance'] as num? ?? 0).toDouble(), gain: (j['total_elevation_gain'] as num? ?? 0).toDouble(),
            avgHr: i('average_heartrate'), maxHr: i('max_heartrate'), avgPower: real ? i('average_watts') : null, np: real ? i('weighted_average_watts') : null,
            avgCad: i('average_cadence'), fetchedAt: DateTime.now()));
      }
      if (l.length < 200) break;
    }
    return out;
  }

  Future<List<Pt>> streams(String id) async {
    final j = await _get('/activities/$id/streams', {'keys': 'time,latlng,distance,altitude,velocity_smooth,heartrate,cadence,watts', 'key_by_type': 'true'}) as Map<String, dynamic>;
    List? s(String k) => j[k]?['data'] as List?;
    final t = s('time');
    if (t == null) return [];
    final ll = s('latlng'), d = s('distance'), e = s('altitude'), v = s('velocity_smooth'), h = s('heartrate'), c = s('cadence'), w = s('watts');
    return [
      for (var i = 0; i < t.length; i++)
        Pt(
            t: (t[i] as num).toInt(), lat: (ll?[i][0] as num?)?.toDouble(), lon: (ll?[i][1] as num?)?.toDouble(), dist: (d?[i] as num? ?? 0).toDouble(),
            ele: (e?[i] as num?)?.toDouble(), speed: (v?[i] as num?)?.toDouble(), hr: (h?[i] as num?)?.toInt(), cad: (c?[i] as num?)?.toInt(), power: (w?[i] as num?)?.toInt())
    ];
  }

  Future<void> disconnect() async {
    try {
      final t = await _access();
      await _c.post(Uri.parse('https://www.strava.com/oauth/revoke'), body: {'token': t, 'client_id': await read('strava_id') ?? '', 'client_secret': await read('strava_secret') ?? ''});
    } catch (_) {}
    for (final k in ['strava_access', 'strava_refresh', 'strava_expires']) {
      await write(k, null);
    }
  }
}

/// Titres et sports de l'archive Strava. L'en-tête change selon la langue du compte :
/// on repère les colonnes par leur contenu et leur position.
Map<String, ({String id, String name, Sport? sport})> readArchiveIndex(String csv) {
  final rows = parseCsv(csv), out = <String, ({String id, String name, Sport? sport})>{};
  if (rows.length < 2) return out;
  // Sports non gérés : ignorés (sport nul).
  final other = RegExp('nat|swim|ski|snow|muscul|weight|yoga|workout|entra|crossfit|row|avir|kay|cano|surf|pilates|escalade|climb|golf|tennis|foot(ball| )|soccer', caseSensitive: false);
  for (final r in rows.skip(1)) {
    final f = r.where((c) => c.startsWith('activities/')).firstOrNull;
    if (f != null && r.length > 3) out[f] = (id: r[0], name: r[2], sport: other.hasMatch(r[3]) ? null : sportFromText(r[3]));
  }
  return out;
}
