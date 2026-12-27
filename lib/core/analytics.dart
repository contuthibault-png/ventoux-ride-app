import 'dart:math';
import 'metrics.dart';
import 'models.dart';

/// Période d'analyse, comparée à la période équivalente juste avant.
enum Period {
  w6('6 sem.', 42), m3('3 mois', 91), y1('1 an', 365), all('Tout', 36500);

  const Period(this.label, this.days);
  final String label;
  final int days;
}

class Best {
  const Best(this.seconds, this.watts, this.act);
  final int seconds;
  final double watts;
  final Activity act;
}

/// Meilleure puissance tenue pour chaque durée. La courbe ne remonte jamais :
/// tenir 300 W pendant 5 min prouve qu'on les tient aussi 3 min.
List<Best> powerCurve(Iterable<Activity> acts) {
  final m = <int, Best>{};
  for (final a in acts) {
    a.bests.forEach((d, w) {
      if (w > 0 && w > (m[d]?.watts ?? 0)) m[d] = Best(d, w, a);
    });
  }
  final k = m.keys.toList()..sort((a, b) => b.compareTo(a));
  final out = <Best>[];
  Best? top;
  for (final d in k) {
    if (top == null || m[d]!.watts > top.watts) top = m[d];
    out.insert(0, Best(d, top!.watts, top.act));
  }
  return out;
}

class Week {
  Week(this.start);
  final DateTime start;
  final km = <Sport, double>{}, hours = <Sport, double>{}, gain = <Sport, double>{}, tss = <Sport, double>{};
}

DateTime mondayOf(DateTime d) => addDays(dayOf(d), 1 - d.weekday);

List<Week> weekly(List<Activity> acts, DateTime now, int n) {
  final m0 = mondayOf(now), w = [for (var i = n - 1; i >= 0; i--) Week(addDays(m0, -7 * i))];
  for (final a in acts) {
    final i = n - 1 - daysBetween(mondayOf(a.day), m0) ~/ 7;
    if (i < 0 || i >= n) continue;
    void add(Map<Sport, double> m, double v) => m.update(a.sport, (x) => x + v, ifAbsent: () => v);
    add(w[i].km, a.distance / 1000);
    add(w[i].hours, a.moving / 3600);
    add(w[i].gain, a.gain);
    add(w[i].tss, a.tss);
  }
  return w;
}

/// Temps passé en facile / modéré / intense (puissance si possible, sinon cardio).
({int easy, int mid, int hard}) intensitySplit(Iterable<Activity> acts) {
  var e = 0, m = 0, h = 0;
  for (final a in acts) {
    if (a.powerZones.length == 7) {
      e += a.powerZones[0] + a.powerZones[1];
      m += a.powerZones[2];
      h += a.powerZones.skip(3).fold(0, (x, y) => x + y);
    } else if (a.hrZones.length == 5) {
      e += a.hrZones[0] + a.hrZones[1];
      m += a.hrZones[2];
      h += a.hrZones[3] + a.hrZones[4];
    }
  }
  return (easy: e, mid: m, hard: h);
}

/// FTP retenue à la fin de chaque semaine (meilleure estimation des 90 jours précédents).
List<(DateTime, double)> ftpTrend(List<Activity> acts, DateTime now, int weeks) {
  final sensor = estimateFtp(acts, now)?.sensor;
  return [
    for (var i = weeks - 1; i >= 0; i--)
      if (estimateFtp(acts, addDays(now, -7 * i)) case final e? when e.sensor == sensor) (addDays(dayOf(now), -7 * i), e.watts)
  ];
}

/// Droite de tendance : (valeur au début, valeur à la fin).
({double a, double b})? trend(List<(double, double)> p) {
  if (p.length < 4) return null;
  final n = p.length, mx = p.fold(0.0, (s, q) => s + q.$1) / n, my = p.fold(0.0, (s, q) => s + q.$2) / n;
  final sxx = p.fold(0.0, (s, q) => s + pow(q.$1 - mx, 2));
  if (sxx == 0) return null;
  final k = p.fold(0.0, (s, q) => s + (q.$1 - mx) * (q.$2 - my)) / sxx, x0 = p.map((q) => q.$1).reduce(min), x1 = p.map((q) => q.$1).reduce(max);
  return (a: my + k * (x0 - mx), b: my + k * (x1 - mx));
}

class Split {
  Split(this.from, this.to, this.dist, this.seconds, this.gain, this.hr, this.power);
  final int from, to, seconds;
  final double dist, gain;
  final int? hr, power;
  double get kmh => seconds == 0 ? 0 : dist / seconds * 3.6;
}

/// Tranches régulières d'une sortie, pour voir où elle s'est jouée.
List<Split> splits(List<Pt> p, List<double> ele, double every) {
  final out = <Split>[];
  if (p.length < 5 || p.last.t <= 0) return out;
  var a = 0;
  for (var i = 1; i < p.length; i++) {
    if (p[i].dist - p[a].dist < every && i < p.length - 1) continue;
    if (p[i].dist - p[a].dist < every * .2) break;
    var g = 0.0, t = 0;
    for (var j = a + 1; j <= i; j++) {
      g += max(0, ele[j] - ele[j - 1]);
      final dt = p[j].t - p[j - 1].t;
      if (dt > 0 && dt <= 20) t += dt;
    }
    final s = p.sublist(a, i + 1);
    out.add(Split(a, i, p[i].dist - p[a].dist, t, g, mean([for (final x in s) x.hr?.toDouble()])?.round(), mean([for (final x in s) x.power?.toDouble()])?.round()));
    a = i;
  }
  return out;
}
