import 'dart:math';
import '../core/geo.dart';
import '../core/models.dart';

/// Données d'exemple : 14 semaines d'entraînement fictif autour du Ventoux.
List<(Activity, List<Pt>)> demoActivities(DateTime now) {
  final r = Random(7), out = <(Activity, List<Pt>)>[];
  const plan = [(1, Sport.road, 75, .86), (2, Sport.walk, 45, .4), (3, Sport.road, 90, .68), (5, Sport.mtb, 100, .74), (6, Sport.road, 165, .69), (4, Sport.run, 38, .70)];
  const names = {Sport.road: ['Tour des Dentelles', 'Col de la Madeleine', 'Gorges de la Nesque'], Sport.mtb: ['Pistes du Groseau', 'Forêt de Bédoin'], Sport.run: ['Footing des vignes'], Sport.walk: ['Marche au belvédère']};
  for (var w = 13; w >= 0; w--) {
    for (final (wd, sp, min_, eff) in plan) {
      if (w % 4 == 1 && (wd == 1 || wd == 5)) continue; // semaine allégée
      if (sp == Sport.run && w.isEven) continue;
      final d = addDays(dayOf(now), -w * 7 - 7 + wd);
      if (!d.isBefore(dayOf(now)) || daysBetween(d, now) < 1) continue;
      final prog = 1 + (13 - w) * .006, ftp = 232 * prog, secs = (min_ * 60 * (.9 + r.nextDouble() * .2)).round();
      final pts = <Pt>[];
      double lat = 44.1246, lon = 5.1805, ele = 310, dist = 0, hd = r.nextDouble() * 2 * pi, hr = 95;
      final amp = sp == Sport.road ? 5.5 : 7.0, per = 5200.0 + r.nextInt(2500);
      for (var t = 0; t <= secs; t += 5) {
        final g = amp * sin(dist / per * 2 * pi), hard = sp == Sport.road && wd == 1 && t > 1200 && t < secs - 900 && (t - 1200) % 1200 < 900;
        double v, pw = 0;
        if (sp.bike) {
          pw = ftp * (hard ? 1.0 : eff * (g > 0 ? 1.05 : .72)) * (.93 + r.nextDouble() * .14);
          v = _speed(pw, g, sp == Sport.mtb ? 85 : 81, sp == Sport.mtb);
        } else {
          v = (sp == Sport.run ? 2.75 : 1.5) * (1 - g / 45);
        }
        final target = 60 + 112 * (sp.bike ? pw / ftp * .93 : eff + g / 60) + t / secs * (7 - (13 - w) * .3);
        hr += (target - hr) * .09;
        final o = offset(lat, lon, v * 5, hd * 180 / pi);
        lat = o.lat;
        lon = o.lon;
        hd += 2 * pi * v * 5 / (secs * v * 1.02) + sin(dist / 900) * .018;
        dist += v * 5;
        ele += v * 5 * g / 100;
        pts.add(Pt(t: t, lat: lat, lon: lon, ele: ele, hr: hr.round(), power: sp.bike ? pw.round() : null, cad: sp.bike ? 78 + r.nextInt(14) : null, speed: v, dist: dist));
      }
      final n = names[sp]!;
      out.add((
        Activity(id: 'demo_${dayKey(d)}_${sp.name}', name: n[(w + wd) % n.length], sport: sp, start: DateTime(d.year, d.month, d.day, 9, r.nextInt(50)).toUtc(), sources: {Source.demo}),
        pts
      ));
    }
  }
  return out;
}

/// Vitesse d'équilibre pour une puissance et une pente données (dichotomie).
double _speed(double w, double g, double mass, bool mtb) {
  double lo = .8, hi = mtb ? 11 : 17;
  for (var i = 0; i < 24; i++) {
    final v = (lo + hi) / 2, a = g / 100;
    final f = (mass * 9.81 * (a + (mtb ? .018 : .0055)) + .5 * 1.2 * (mtb ? .42 : .33) * v * v) * v / .975;
    f < w ? lo = v : hi = v;
  }
  return lo;
}
