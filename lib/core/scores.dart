import 'dart:math';
import 'metrics.dart';
import 'models.dart';

/// Un jour de charge. `ctl`/`atl` globaux (vélo + pied), `bikeCtl` vélo seul.
class DayLoad {
  DayLoad(this.day, this.tss, this.bikeTss, this.ctl, this.atl, this.tsb, this.bikeCtl);
  final DateTime day;
  final double tss, bikeTss, ctl, atl, tsb, bikeCtl;
}

/// CTL (42 j) et ATL (7 j) en moyenne exponentielle. TSB = CTL - ATL de la veille.
List<DayLoad> loadSeries(List<Activity> acts, DateTime today, {List<Session> planned = const [], int ahead = 0}) {
  if (acts.isEmpty) return [];
  final all = <DateTime, double>{}, bike = <DateTime, double>{};
  var first = today;
  for (final a in acts) {
    all.update(a.day, (v) => v + a.tss, ifAbsent: () => a.tss);
    if (a.sport.bike) bike.update(a.day, (v) => v + a.tss, ifAbsent: () => a.tss);
    if (a.day.isBefore(first)) first = a.day;
  }
  for (final s in planned) {
    if (s.day.isAfter(today)) all.update(s.day, (v) => v + s.tss, ifAbsent: () => s.tss);
  }
  final kc = 1 - exp(-1 / 42), ka = 1 - exp(-1 / 7);
  double c = 0, a = 0, b = 0;
  final out = <DayLoad>[];
  final n = daysBetween(first, today) + ahead;
  for (var i = 0; i <= n; i++) {
    final d = addDays(first, i), x = all[d] ?? 0, y = bike[d] ?? 0;
    final tsb = c - a;
    c += (x - c) * kc;
    a += (x - a) * ka;
    b += (y - b) * kc;
    out.add(DayLoad(d, x, y, c, a, tsb, b));
  }
  return out;
}

class Part {
  Part(this.label, this.value, this.weight, this.detail);
  final String label, detail;
  final double value, weight;
}

class Score {
  Score(this.value, this.parts, {this.verdict = '', this.advice = '', this.missing});
  final int? value;
  final List<Part> parts;
  final String verdict, advice;
  final String? missing;
}

double _lerp(double x, List<(double, double)> k) {
  if (x <= k.first.$1) return k.first.$2;
  for (var i = 1; i < k.length; i++) {
    if (x <= k[i].$1) return k[i - 1].$2 + (x - k[i - 1].$1) / (k[i].$1 - k[i - 1].$1) * (k[i].$2 - k[i - 1].$2);
  }
  return k.last.$2;
}

double _weighted(List<Part> p) => p.fold(0.0, (a, b) => a + b.value * b.weight) / p.fold(0.0, (a, b) => a + b.weight);
String _s(double v, [int d = 0]) => '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(d).replaceAll('.', ',')}';

/// Contrainte musculaire relative d'une même charge : la course tape plus que le vélo.
double legImpact(Activity a) {
  final up = a.distance > 0 ? a.gain / (a.distance / 1000) : 0;
  return switch (a.sport) {
    Sport.road => 1.0,
    Sport.mtb => 1.12,
    Sport.run => 1.4 + min(.3, up / 100),
    Sport.trail => 1.5 + min(.35, up / 120),
    Sport.walk => .8 + min(.6, up / 80),
  };
}

/// Récupération : fatigue restante des 7 derniers jours, décroissance exponentielle
/// (cardio 36 h, muscles 48 h), rapportée à la charge que l'athlète encaisse d'habitude.
Score recoveryScore(List<Activity> acts, double ctl, DateTime now, {Checkin? checkin}) {
  double cardio = 0, legs = 0, foot = 0;
  for (final a in acts) {
    final h = now.difference(a.start.add(Duration(seconds: max(a.elapsed, a.moving)))).inMinutes / 60;
    if (h < 0 || h > 168) continue;
    cardio += a.tss * exp(-h / 36);
    final m = a.tss * legImpact(a) * exp(-h / 48);
    legs += m;
    if (!a.sport.bike) foot += m;
  }
  final base = max(ctl, 25);
  double f(double r) => 100 * exp(-.35 * pow(r, 1.2));
  final parts = [
    Part('Cardio', f(cardio / (base * 1.055)), .45, 'fatigue restante : ${cardio.round()} pts'),
    Part('Jambes', f(legs / (base * 1.54)), .55, foot > 1 ? 'dont ${(foot / legs * 100).round()} % course / marche' : 'vélo uniquement'),
  ];
  if (checkin != null) {
    parts.add(Part('Sommeil', (checkin.sleep - 1) * 25.0, .15, 'ressenti ${checkin.sleep}/5'));
  }
  final v = _weighted(parts).round().clamp(0, 100);
  return Score(v, parts,
      verdict: v >= 75 ? 'Bien récupéré' : v >= 50 ? 'Récupération en cours' : 'Encore fatigué');
}

/// Forme du jour : fraîcheur (TSB) + récupération + ressenti + FC de repos.
Score readinessScore({required List<DayLoad> load, required Score recovery, Checkin? checkin, List<Checkin> history = const [], required bool hasData}) {
  if (!hasData && checkin == null) {
    return Score(null, [], missing: 'Importe tes sorties ou fais ton check-in pour obtenir ta forme du jour.');
  }
  final parts = <Part>[];
  if (hasData && load.isNotEmpty) {
    final l = load.last, r = l.tsb / max(l.ctl, 20) * 100;
    parts.add(Part('Fraîcheur', _lerp(r, const [(-80, 5), (-50, 25), (-30, 50), (-15, 68), (0, 84), (12, 97), (30, 100), (60, 88)]), .35, 'TSB ${_s(l.tsb)}'));
    parts.add(Part('Récupération', recovery.value!.toDouble(), .22, '${recovery.value}/100'));
  }
  double cap = 100;
  if (checkin != null) {
    final c = checkin;
    final v = ((c.legs - 1) * .4 + (c.sleep - 1) * .25 + (c.stress - 1) * .15 + (c.mood - 1) * .2) * 25;
    parts.add(Part('Ressenti', v, .33, 'jambes ${c.legs}/5 · sommeil ${c.sleep}/5'));
    if (c.pain == 3) cap = 30;
    if (c.pain == 2) cap = 48;
    if (c.legs == 1) cap = min(cap, 48);
    if (c.restHr != null) {
      final past = [for (final h in history) if (h.restHr != null && h.day.isBefore(c.day) && daysBetween(h.day, c.day) <= 28) h.restHr!.toDouble()];
      if (past.length >= 5) {
        final d = c.restHr! - mean(past)!;
        parts.add(Part('FC de repos', _lerp(d, const [(-2, 100), (0, 88), (3, 65), (7, 25), (12, 5)]), .10, '${_s(d)} bpm vs habitude'));
      }
    }
  }
  final v = min(cap, _weighted(parts)).round().clamp(0, 100);
  final (verdict, advice) = v >= 75
      ? ('Feu vert', 'Feu vert pour rouler fort')
      : v >= 50
          ? ('Modéré', 'Endurance ou tempo, sans aller au bout')
          : ('Repos', 'Repos, marche ou sortie chill recommandée');
  return Score(v, parts, verdict: verdict, advice: advice);
}

/// Progression cycliste : 6 dernières semaines comparées aux 6 précédentes.
Score progressScore(List<Activity> acts, List<DayLoad> load, DateTime now, double weight) {
  final cut = now.subtract(const Duration(days: 42)), old = now.subtract(const Duration(days: 84));
  final bikes = acts.where((a) => a.sport.bike).toList();
  final first = bikes.isEmpty ? now : bikes.map((a) => a.start).reduce((a, b) => a.isBefore(b) ? a : b);
  if (now.difference(first).inDays < 21) {
    return Score(null, [], missing: 'Il faut 3 semaines de sorties vélo pour mesurer ta progression.');
  }
  final cur = bikes.where((a) => a.start.isAfter(cut)).toList();
  final prev = bikes.where((a) => a.start.isAfter(old) && !a.start.isAfter(cut)).toList();
  final parts = <Part>[];

  double? best(List<Activity> l, bool climb) {
    final v = [for (final a in l) if (a.ftpEstimate != null && a.ftpFromClimb == climb) a.ftpEstimate!];
    return v.isEmpty ? null : v.reduce(max);
  }

  for (final climb in [false, true]) {
    final a = best(cur, climb), b = best(prev, climb);
    if (a != null && b != null) {
      final d = (a / b - 1) * 100;
      parts.add(Part(climb ? 'Puissance en montée' : 'FTP et W/kg', (55 + d * 9).clamp(0, 100), .32,
          '${_s(d, 1)} % · ${(a / weight).toStringAsFixed(2).replaceAll('.', ',')} W/kg'));
      break;
    }
  }
  final dc = mean([for (final a in cur) a.decoupling]), dp = mean([for (final a in prev) a.decoupling]);
  if (dc != null) {
    final abs = _lerp(dc, const [(2, 100), (5, 78), (8, 50), (12, 20)]);
    final v = dp == null ? abs : (abs * .5 + (55 + (dp - dc) * 12).clamp(0, 100) * .5);
    parts.add(Part('Dérive cardiaque', v, .18, '${dc.toStringAsFixed(1).replaceAll('.', ',')} % en moyenne'));
  }
  final weeks = List<int>.filled(6, 0);
  for (final a in acts) {
    final w = daysBetween(a.day, now) ~/ 7;
    if (w >= 0 && w < 6) weeks[w]++;
  }
  final ok = weeks.fold<double>(0, (s, n) => s + min(1, n / 3));
  parts.add(Part('Régularité', ok / 6 * 100, .25, '${weeks.where((n) => n >= 3).length} sem. sur 6 à 3 séances ou plus'));
  if (load.length > 42) {
    final a = load.last.bikeCtl, b = load[load.length - 43].bikeCtl;
    parts.add(Part('Volume vélo', (50 + (a - b) * 4).clamp(0, 100), .17, 'CTL vélo ${_s(a - b)} pts'));
  }
  final tot = acts.where((a) => a.start.isAfter(cut)).fold(0.0, (s, a) => s + a.tss);
  final foot = acts.where((a) => a.start.isAfter(cut) && !a.sport.bike).fold(0.0, (s, a) => s + a.tss);
  if (tot > 0) {
    final share = foot / tot * 100;
    parts.add(Part('Entraînement croisé', _lerp(share, const [(0, 50), (6, 85), (12, 100), (25, 100), (45, 55), (80, 20)]), .08, '${share.round()} % de la charge à pied'));
  }
  final v = _weighted(parts).round().clamp(0, 100);
  return Score(v, parts, verdict: v >= 70 ? 'En nette progression' : v >= 50 ? 'Stable, sur la bonne voie' : 'En perte de vitesse');
}
