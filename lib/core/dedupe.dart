import 'dart:math';
import 'models.dart';

/// Deux enregistrements de la même sortie ? Même famille de sport, distance proche,
/// et départ proche (ou décalé d'un nombre entier d'heures : erreur de fuseau).
bool sameActivity(Activity a, Activity b) {
  if (a.stravaId != null && a.stravaId == b.stravaId) return true;
  if (a.intervalsId != null && a.intervalsId == b.intervalsId) return true;
  if (a.sport.bike != b.sport.bike) return false;
  final dd = (a.distance - b.distance).abs(), dm = max(a.distance, b.distance);
  final near = dd <= max(250, dm * .04);
  final ds = a.start.difference(b.start).inSeconds.abs();
  if (ds <= 180 && near) return true;
  // Départ différent mais chevauchement massif : compteur lancé après la montre.
  final la = max(a.elapsed, a.moving), lb = max(b.elapsed, b.moving);
  final s = max(a.start.millisecondsSinceEpoch, b.start.millisecondsSinceEpoch) ~/ 1000;
  final e = min(a.start.millisecondsSinceEpoch ~/ 1000 + la, b.start.millisecondsSinceEpoch ~/ 1000 + lb);
  if (min(la, lb) > 300 && (e - s) / max(la, lb) > .8 && dd <= max(500, dm * .1)) return true;
  final r = ds % 3600, off = min(r, 3600 - r);
  final dt = (a.moving - b.moving).abs();
  return ds <= 14 * 3600 && ds >= 3000 && off <= 60 && dd <= max(60, dm * .01) && dt <= max(60, a.moving * .03);
}

int richness(Activity a) =>
    (a.hasTrack ? 4 : 0) + (a.powerZones.isNotEmpty ? 4 : a.np != null ? 1 : 0) + (a.hrZones.isNotEmpty ? 2 : a.avgHr != null ? 1 : 0) + (a.stravaApiOnly ? 0 : 1);

final _generic = RegExp(r'^(activité|activity|sortie|ride|igpsport|\d[\d_\- .]*)', caseSensitive: false);

/// Garde la version la plus riche, réunit les sources, préfère un vrai titre.
Activity mergeActivities(Activity a, Activity b) {
  final (keep, other) = richness(b) > richness(a) ? (b, a) : (a, b);
  keep
    ..sources = {...a.sources, ...b.sources}
    ..stravaId ??= other.stravaId
    ..intervalsId ??= other.intervalsId
    ..rpe ??= other.rpe
    ..avgHr ??= other.avgHr
    ..kcal ??= other.kcal;
  // Le nom venu de l'API Strava n'est repris que s'il n'y a rien de mieux.
  if (_generic.hasMatch(keep.name) && !_generic.hasMatch(other.name)) keep.name = other.name;
  return keep;
}
