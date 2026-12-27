import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'geo.dart';
import 'models.dart';

const userAgent = 'VentouxRide/1.0 (fr.contu.ventoux_ride)';

class RouteException implements Exception {
  RouteException(this.message, {this.server = false});
  final String message;

  /// Panne ou surcharge du serveur, par opposition à « pas de passage ici ».
  final bool server;
  @override
  String toString() => message;
}

/// Contrôle a posteriori : chaque tronçon renvoyé par le moteur est relu et jugé
/// selon ses étiquettes OpenStreetMap, indépendamment du profil de routage.
({String surface, String? issue, bool blocking}) judgeWay(Sport sport, Map<String, String> t) {
  final hw = t['highway'] ?? '', sf = t['surface'], bi = t['bicycle'], ac = t['access'], ft = t['foot'], tt = t['tracktype'];
  const hard = {'asphalt', 'paved', 'concrete', 'paving_stones'};
  const roads = {'primary', 'primary_link', 'secondary', 'secondary_link', 'tertiary', 'tertiary_link', 'unclassified', 'residential', 'living_street', 'trunk', 'trunk_link'};
  const ok = {'yes', 'designated', 'permissive', 'destination', 'mtb'};
  final isHard = hard.contains(sf) || (sf == null && (roads.contains(hw) || hw == 'cycleway' || (hw == 'service' && tt == null)));
  final surface = hard.contains(sf)
      ? 'Revêtu'
      : sf != null
          ? 'Non revêtu'
          : isHard
              ? 'Route (revêtement non renseigné)'
              : hw == 'path' || hw == 'footway'
                  ? 'Sentier'
                  : 'Chemin';
  ({String surface, String? issue, bool blocking}) bad(String r, [bool b = true]) => (surface: surface, issue: r, blocking: b);

  if (t['route'] == 'ferry') return bad('Traversée en bac');
  if (hw.startsWith('motorway') || t['motorroad'] == 'yes') return bad('Voie rapide interdite');
  if (sport.bike) {
    if (hw == 'steps') return bad('Escaliers');
    if (bi == 'no' || bi == 'private' || bi == 'dismount' || bi == 'use_sidepath') return bad('Interdit aux vélos');
    final allowed = ok.contains(bi) || t['bicycle_road'] == 'yes';
    if (!allowed && (ac == 'no' || ac == 'private')) return bad('Accès privé ou interdit');
    if (!allowed && hw.startsWith('trunk')) return bad('Voie rapide non autorisée aux vélos');
    if (!allowed && (hw == 'footway' || hw == 'pedestrian') && t['mtb:scale'] == null) return bad('Voie piétonne');
  } else {
    if (ft == 'no' || ft == 'private' || ft == 'use_sidepath') return bad('Interdit aux piétons');
    if (!ok.contains(ft) && (ac == 'no' || ac == 'private')) return bad('Accès privé ou interdit');
    if (hw.startsWith('trunk')) return bad('Route dangereuse à pied');
  }
  if (sport == Sport.road && !isHard) return bad('Revêtement non goudronné');
  if (sport == Sport.run) {
    // Chaussures de route : bitume, ou chemin stabilisé (compacté, gravillon fin, grade1).
    const roll = {'compacted', 'fine_gravel', 'sett'};
    if (hw == 'steps') return bad('Escaliers');
    if (sf != null && !hard.contains(sf) && !roll.contains(sf)) return bad('Sol meuble', false);
    if (sf == null && (hw == 'path' || hw == 'track' || hw == 'bridleway') && tt != 'grade1') return bad('Chemin de qualité inconnue', false);
  }
  if (sport == Sport.road && RegExp('bad|horrible|impassable|rough|poor').hasMatch(t['smoothness'] ?? '')) return bad('Chaussée dégradée', false);
  if (sport == Sport.mtb && (hw.startsWith('primary') || hw.startsWith('secondary'))) return bad('Grand axe routier', false);
  if (!sport.bike && (hw.startsWith('primary') || hw.startsWith('secondary'))) {
    final walk = {'both', 'left', 'right', 'yes', 'separate'}.contains(t['sidewalk']) || ft == 'yes' || ft == 'designated';
    if (!walk) return bad('Route passante sans bas-côté');
  }
  return (surface: surface, issue: null, blocking: false);
}

const _hints = {
  2: ('left', 'À gauche'), 3: ('slight_left', 'Légèrement à gauche'), 4: ('sharp_left', 'Franchement à gauche'),
  5: ('right', 'À droite'), 6: ('slight_right', 'Légèrement à droite'), 7: ('sharp_right', 'Franchement à droite'),
  8: ('slight_left', 'Serrer à gauche'), 9: ('slight_right', 'Serrer à droite'), 10: ('uturn', 'Demi-tour'), 11: ('uturn', 'Demi-tour'),
  15: ('uturn', 'Demi-tour'), 17: ('left', 'Sortie à gauche'), 18: ('right', 'Sortie à droite'),
};

/// Transforme la réponse GeoJSON de BRouter en itinéraire contrôlé.
RoutePlan parseBrouter(Map<String, dynamic> j, Sport sport, {String name = 'Itinéraire'}) {
  final f = j['features'][0], pr = f['properties'];
  final pts = [
    for (final c in f['geometry']['coordinates'])
      Pt(lon: (c[0] as num).toDouble(), lat: (c[1] as num).toDouble(), ele: c.length > 2 ? (c[2] as num).toDouble() : null)
  ];
  if (pts.length < 2) throw RouteException('Itinéraire vide.');
  fillDistances(pts);
  final rows = (pr['messages'] as List?) ?? [];
  final issues = <Issue>[], surf = <String, double>{};
  if (rows.length > 1) {
    final h = List<String>.from(rows.first), il = h.indexOf('Longitude'), ia = h.indexOf('Latitude'), iw = h.indexOf('WayTags');
    var a = 0;
    for (final r in rows.skip(1)) {
      final lo = int.parse(r[il]), la = int.parse(r[ia]);
      var b = a;
      while (b < pts.length - 1 && ((pts[b].lon! * 1e6).round() - lo).abs() + ((pts[b].lat! * 1e6).round() - la).abs() > 2) {
        b++;
      }
      // Dernier tronçon : l'arrivée est projetée sur la voie, les coordonnées peuvent différer.
      final tags = {
        for (final kv in (r[iw] as String).split(' '))
          if (kv.contains('=')) kv.substring(0, kv.indexOf('=')): kv.substring(kv.indexOf('=') + 1)
      };
      final m = pts[b].dist - pts[a].dist, v = judgeWay(sport, tags);
      surf.update(v.surface, (x) => x + m, ifAbsent: () => m);
      if (v.issue != null && m > 0) {
        final l = issues.lastOrNull;
        if (l != null && l.to == a && l.reason == v.issue) {
          issues[issues.length - 1] = Issue(l.from, b, l.meters + m, l.reason, l.blocking);
        } else {
          issues.add(Issue(a, b, m, v.issue!, v.blocking));
        }
      }
      a = b;
    }
  }
  final turns = <Turn>[];
  for (final v in (pr['voicehints'] as List?) ?? []) {
    final i = (v[0] as num).toInt(), c = (v[1] as num).toInt(), ex = (v[2] as num).toInt();
    if (i >= pts.length) continue;
    if (c == 13 || c == 14) {
      turns.add(Turn(i, 'straight', 'Rond-point, sortie ${ex.abs()}'));
    } else if (_hints[c] case final x?) {
      turns.add(Turn(i, x.$1, x.$2));
    }
  }
  return RoutePlan(
      id: 'r${DateTime.now().microsecondsSinceEpoch}', name: name, sport: sport, pts: pts, turns: turns, issues: issues,
      distance: pts.last.dist, gain: totalGain(smoothEle(pts, window: 100), eps: 3), surfaces: surf);
}

/// Part de la trace parcourue deux fois (aller-retour), de 0 à 1.
double overlap(List<Pt> p) {
  final seen = <String, double>{};
  double dup = 0, next = 0;
  for (final x in p) {
    if (x.dist < next) continue;
    next = x.dist + 25;
    final k = '${(x.lat! * 3000).round()}:${(x.lon! * 3000 * cos(x.lat! * pi / 180)).round()}';
    final s = seen[k];
    if (s != null && x.dist - s > 150 && x.dist > 300 && p.last.dist - x.dist > 300) dup += 25;
    seen.putIfAbsent(k, () => x.dist);
  }
  return p.last.dist == 0 ? 0 : min(1, dup / p.last.dist * 2);
}

/// Moteur embarqué : calcule dans le téléphone, sans réseau, à partir des zones téléchargées.
abstract class LocalEngine {
  bool covers(Iterable<({double lat, double lon})> pts);
  Future<Map<String, dynamic>> route(String lonlats, String profile);
}

typedef Spot = ({double lat, double lon});

/// Assemble des tronçons calculés séparément en un seul itinéraire.
RoutePlan mergeLegs(List<RoutePlan> l, Sport sport, String name) {
  if (l.length == 1) return l.first..name = name;
  final pts = <Pt>[], turns = <Turn>[], issues = <Issue>[], surf = <String, double>{};
  for (final (k, r) in l.indexed) {
    final off = k == 0 ? 0 : pts.length - 1, d0 = pts.isEmpty ? 0.0 : pts.last.dist;
    if (k > 0 && pts.length > 1 && r.pts.length > 1) {
      final a = _bearingAt(pts, pts.length - 1, -1), b = _bearingAt(r.pts, 0, 1), t = (b - a + 540) % 360 - 180;
      if (t.abs() > 35) {
        final left = t < 0;
        turns.add(t.abs() > 150 ? Turn(off, 'uturn', 'Demi-tour') : Turn(off, left ? 'left' : 'right', left ? 'À gauche' : 'À droite'));
      }
    }
    for (final p in k == 0 ? r.pts : r.pts.skip(1)) {
      pts.add(Pt(lat: p.lat, lon: p.lon, ele: p.ele, dist: d0 + p.dist));
    }
    turns.addAll([for (final t in r.turns) Turn(t.index + off, t.type, t.label)]);
    issues.addAll([for (final i in r.issues) Issue(i.from + off, i.to + off, i.meters, i.reason, i.blocking)]);
    r.surfaces.forEach((s, m) => surf.update(s, (x) => x + m, ifAbsent: () => m));
  }
  return RoutePlan(
      id: 'r${DateTime.now().microsecondsSinceEpoch}', name: name, sport: sport, pts: pts, turns: turns, issues: issues, surfaces: surf,
      distance: pts.last.dist, gain: totalGain(smoothEle(pts, window: 100), eps: 3));
}

/// Cap de la trace près du point `i`, mesuré sur une vingtaine de mètres.
double _bearingAt(List<Pt> p, int i, int dir) {
  var j = i;
  while (j + dir >= 0 && j + dir < p.length && (p[j].dist - p[i].dist).abs() < 20) {
    j += dir;
  }
  final a = dir < 0 ? p[j] : p[i], b = dir < 0 ? p[i] : p[j];
  return atan2((b.lon! - a.lon!) * cos(a.lat! * pi / 180), b.lat! - a.lat!) * 180 / pi;
}

class Router {
  Router({http.Client? client, this.base = 'https://brouter.de/brouter', this.loadProfile, this.engine}) : _c = client ?? http.Client();
  final http.Client _c;
  String base;
  final Future<String> Function(String name)? loadProfile;
  LocalEngine? engine;
  final _ids = <String, Future<String>>{};
  final _legs = <String, RoutePlan>{};

  static String profileName(Sport s) => switch (s) { Sport.road => 'road', Sport.mtb => 'mtb', Sport.run => 'run', Sport.trail => 'trail', Sport.walk => 'foot' };

  bool isLocal(Iterable<Spot> p) => engine?.covers(p) ?? false;

  /// Dépose le profil strict sur le serveur et retient son identifiant.
  Future<String> _profile(String name) => _ids[name] ??= () async {
        final src = await (loadProfile ?? (n) => rootBundle.loadString('assets/profiles/$n.brf'))(name);
        final r = await _c.post(Uri.parse('$base/profile'), headers: {'User-Agent': userAgent, 'Content-Type': 'text/plain'}, body: src).timeout(const Duration(seconds: 20));
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        if (j['error'] != null) throw RouteException('Profil refusé par le serveur : ${j['error']}');
        return j['profileid'] as String;
      }()
          .then((v) => v, onError: (Object e) {
        _ids.remove(name);
        throw e;
      });

  static RouteException _explain(String low) {
    if (low.contains('not mapped') || low.contains('island') || low.contains('no track') || low.contains('datafile') || low.contains('timeout')) {
      return RouteException('Aucun passage conforme pour ce sport entre ces points. Déplace un point vers une voie autorisée.');
    }
    return RouteException('Le serveur d’itinéraires est occupé. Réessaie dans un instant.', server: true);
  }

  Future<RoutePlan> route(List<Spot> via, Sport sport, {String name = 'Itinéraire'}) async {
    final pn = profileName(sport), ll = via.map((p) => '${p.lon.toStringAsFixed(6)},${p.lat.toStringAsFixed(6)}').join('|');
    final e = engine;
    if (e != null && e.covers(via)) {
      try {
        final sw = Stopwatch()..start(), j = await e.route(ll, pn);
        // ignore: avoid_print
        print('itineraire local ${via.length} points : ${sw.elapsedMilliseconds} ms');
        return parseBrouter(j, sport, name: name)..via = [...via];
      } catch (x) {
        // ignore: avoid_print
        print('itineraire local en echec : $x');
        final m = _explain('$x'.toLowerCase());
        // Panne du moteur, et non passage impossible : le serveur prend le relais.
        if (!m.server) throw m;
      }
    }
    var renew = false;
    for (var attempt = 0;; attempt++) {
      final http.Response r;
      try {
        final id = await _profile(pn);
        r = await _slot(() => _c.get(Uri.parse(base).replace(queryParameters: {'lonlats': ll, 'profile': id, 'alternativeidx': '0', 'format': 'geojson', 'timode': '2'}),
            headers: {'User-Agent': userAgent}).timeout(const Duration(seconds: 25)));
      } on RouteException {
        rethrow;
      } catch (_) {
        if (attempt == 0) continue;
        throw RouteException('Serveur d’itinéraires injoignable. Vérifie ta connexion, ou télécharge ta zone pour t’en passer.', server: true);
      }
      final body = utf8.decode(r.bodyBytes, allowMalformed: true);
      if (r.statusCode == 200 && body.trimLeft().startsWith('{')) return parseBrouter(jsonDecode(body), sport, name: name)..via = [...via];
      final low = body.toLowerCase();
      if (!renew && low.contains('profile')) {
        renew = true;
        _ids.remove(pn);
        continue;
      }
      final x = _explain(low);
      if (x.server && attempt < 2) {
        await Future<void>.delayed(Duration(seconds: 2 + attempt * 3));
        continue;
      }
      throw x;
    }
  }

  /// Le serveur public refuse les rafales : deux demandes à la fois au plus.
  Future<T> _slot<T>(Future<T> Function() f) async {
    while (_running >= 2) {
      await (_free ??= Completer<void>()).future;
    }
    _running++;
    try {
      return await f();
    } finally {
      _running--;
      _free?.complete();
      _free = null;
    }
  }

  int _running = 0;
  Completer<void>? _free;

  /// Itinéraire par tronçons gardés en mémoire : déplacer un point ne recalcule que ses deux voisins.
  Future<RoutePlan> edit(List<Spot> via, Sport sport, {String name = 'Itinéraire'}) async {
    // Sans la zone dans le téléphone, une seule demande groupée au serveur va plus vite.
    if (!isLocal(via)) return route(via, sport, name: name);
    String key(int i) => '${sport.name}|${via[i].lat.toStringAsFixed(5)},${via[i].lon.toStringAsFixed(5)}|${via[i + 1].lat.toStringAsFixed(5)},${via[i + 1].lon.toStringAsFixed(5)}';
    final out = await Future.wait([
      for (var i = 0; i < via.length - 1; i++)
        if (_legs[key(i)] case final hit?) Future.value(hit) else route([via[i], via[i + 1]], sport).then((r) => _legs[key(i)] = r)
    ]);
    if (_legs.length > 240) {
      for (final k in _legs.keys.take(120).toList()) {
        _legs.remove(k);
      }
    }
    // Copie : la fusion ne doit jamais modifier un tronçon mis en mémoire.
    final r = out.length == 1 ? RoutePlan.fromJson(out.first.toJson(), out.first.pts) : mergeLegs(out, sport, name);
    // Chaque point est ramené sur la voie réellement empruntée.
    return r
      ..id = 'r${DateTime.now().microsecondsSinceEpoch}'
      ..name = name
      ..via = [(lat: out.first.pts.first.lat!, lon: out.first.pts.first.lon!), for (final l in out) (lat: l.pts.last.lat!, lon: l.pts.last.lon!)];
  }

  /// Boucles autour d'un départ. Trois directions cherchées en parallèle ; `found` reçoit
  /// chaque proposition dès qu'elle est prête, la liste finale est classée.
  Future<List<RoutePlan>> loops(Spot start, Sport sport, double km,
      {double? gain, double? bearing, int seed = 0, void Function(double)? progress, void Function(RoutePlan)? found, bool Function()? cancelled}) async {
    final rnd = Random(seed), local = isLocal([start, for (final b in [0.0, 90.0, 180.0, 270.0]) offset(start.lat, start.lon, km * 1000 / 3, b)]);
    final base = bearing ?? rnd.nextDouble() * 360, target = km * 1000;
    final dirs = bearing == null ? [base, base + 120, base + 240] : [base, base - 40, base + 40];
    final ok = <(double, RoutePlan)>[], tries = local ? 6 : 3, tol = local ? .07 : .12;
    Object? last;
    var step = 0;

    Future<void> search(double d0) async {
      var r = target / (2 * pi * 1.28), dir = d0, spread = 95.0;
      (double, RoutePlan)? best;
      for (var it = 0; it < tries && !(cancelled?.call() ?? false); it++) {
        progress?.call(min(.95, ++step / (dirs.length * tries * .7)));
        try {
          final c = offset(start.lat, start.lon, r, dir);
          final via = [start, for (final a in [-spread, 0.0, spread]) offset(c.lat, c.lon, r, dir + a), start];
          var p = await route(via, sport);
          var fixed = _trimSpurs(p, via);
          for (var k = 0; k < (local ? 2 : 1) && fixed != null; k++) {
            p = await route(fixed, sport);
            fixed = _trimSpurs(p, fixed);
          }
          final s = _cost(p, target, gain, sport);
          if (best == null || s < best.$1) best = (s, p);
          final q = target / p.distance;
          if ((q - 1).abs() < tol && overlap(p.pts) < .15 && (gain == null || it >= 2 || (p.gain - gain).abs() < max(120, gain * .25))) break;
          if ((q - 1).abs() < tol) {
            // Bonne distance mais mauvais relief ou aller-retour : on essaie à côté.
            dir += 28;
          } else {
            r *= q.clamp(.55, 1.6);
          }
        } on RouteException catch (e) {
          last = e;
          if (e.server) break;
          dir += 23;
          spread = it.isEven ? 75 : 110;
          if (it >= 2) r *= .85;
        }
      }
      if (best != null && (best.$2.distance / target - 1).abs() < .45) {
        ok.add(best);
        found?.call(best.$2);
      }
    }

    if (local) {
      await Future.wait([for (final d in dirs) search(d)]);
    } else {
      // Serveur public partagé : deux recherches à la fois au plus.
      await Future.wait([search(dirs[0]), search(dirs[1])]);
      if (!(cancelled?.call() ?? false) && !(last is RouteException && (last as RouteException).server)) await search(dirs[2]);
    }
    if (ok.isEmpty) throw last ?? RouteException('Aucune boucle conforme de cette distance ici. Change de distance, de direction ou de départ.');
    ok.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in ok) f.$2];
  }

  double _cost(RoutePlan p, double target, double? gain, Sport sport) =>
      (p.distance / target - 1).abs() * 2.5 +
      overlap(p.pts) * 2.2 +
      p.blockedMeters / 200 +
      (sport == Sport.run ? p.issues.where((i) => !i.blocking).fold(0.0, (s, i) => s + i.meters) / p.distance * 3 : 0) +
      (gain == null ? 0 : (p.gain - gain).abs() / max(150, gain) * .8);

  /// Le point `a` est-il à moins de 18 m du tracé autour de `b` ?
  bool _near(List<Pt> p, int a, int b) {
    for (var i = max(1, b - 6); i <= min(p.length - 1, b + 6); i++) {
      final k = cos(p[a].lat! * pi / 180) * 111320, x = (p[i - 1].lon! - p[a].lon!) * k, y = (p[i - 1].lat! - p[a].lat!) * 111320;
      final dx = (p[i].lon! - p[i - 1].lon!) * k, dy = (p[i].lat! - p[i - 1].lat!) * 111320, l = dx * dx + dy * dy;
      final t = l == 0 ? 0.0 : (-(x * dx + y * dy) / l).clamp(0.0, 1.0);
      if (sqrt(pow(x + t * dx, 2) + pow(y + t * dy, 2)) < 18) return true;
    }
    return false;
  }

  /// Un point intermédiaire tombé au fond d'une impasse crée un aller-retour :
  /// on le ramène à l'embranchement. Renvoie null si rien à corriger.
  List<Spot>? _trimSpurs(RoutePlan r, List<Spot> via) {
    final out = [...via], p = r.pts;
    var changed = false;
    for (var k = 1; k < via.length - 1; k++) {
      var c = 0;
      double bd = double.infinity;
      for (var i = 0; i < p.length; i++) {
        final d = haversine(p[i].lat!, p[i].lon!, via[k].lat, via[k].lon);
        if (d < bd) {
          bd = d;
          c = i;
        }
      }
      // On s'éloigne du point des deux côtés, à distance égale, tant que les deux brins se superposent.
      var a = c, b = c, base = c;
      for (var m = 25.0; ; m += 25) {
        while (a > 0 && p[c].dist - p[a].dist < m) {
          a--;
        }
        while (b < p.length - 1 && p[b].dist - p[c].dist < m) {
          b++;
        }
        if (a == 0 || b == p.length - 1 || !_near(p, a, b)) break;
        base = a;
      }
      a = base;
      if (p[c].dist - p[a].dist > 80) {
        out[k] = (lat: p[a].lat!, lon: p[a].lon!);
        changed = true;
      }
    }
    return changed ? out : null;
  }
}
