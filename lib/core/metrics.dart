import 'dart:math';
import 'geo.dart';
import 'models.dart';

/// Durées (s) des meilleurs efforts de puissance conservés.
const bestDurations = [1, 5, 15, 30, 60, 120, 180, 300, 480, 720, 1200, 1800, 2700, 3600, 5400];

/// Série rééchantillonnée à 1 Hz, pauses retirées.
class Sec {
  Sec(this.power, this.hr, this.speed, this.grade, this.moving);
  final List<double?> power, hr;
  final List<double> speed, grade;
  final int moving;
}

double movingThreshold(Sport s) => s.bike ? .9 : .35;

Sec resample(List<Pt> p, Sport sport) {
  final e = smoothEle(p), g = grades(p, e);
  final pw = <double?>[], hr = <double?>[], sp = <double>[], gr = <double>[];
  var moving = 0;
  for (var i = 1; i < p.length; i++) {
    final dt = p[i].t - p[i - 1].t;
    if (dt <= 0 || dt > 20) continue;
    final v = p[i].speed ?? (p[i].dist - p[i - 1].dist) / dt;
    if (v < movingThreshold(sport) && (p[i].power ?? 0) == 0) continue;
    moving += dt;
    for (var k = 0; k < dt; k++) {
      pw.add(p[i].power?.toDouble());
      hr.add(p[i].hr?.toDouble());
      sp.add(v);
      gr.add(g[i]);
    }
  }
  return Sec(pw, hr, sp, gr, moving);
}

double? mean(Iterable<double?> x) {
  double s = 0;
  var n = 0;
  for (final v in x) {
    if (v != null) {
      s += v;
      n++;
    }
  }
  return n == 0 ? null : s / n;
}

double coverage(List<double?> x) => x.isEmpty ? 0 : x.where((v) => v != null).length / x.length;

/// Puissance normalisée : moyenne glissante 30 s, puissance 4, moyenne, racine 4e.
double? normalized(List<double?> x) {
  if (x.length < 30) return mean(x);
  double s = 0, acc = 0;
  var n = 0;
  for (var i = 0; i < x.length; i++) {
    s += x[i] ?? 0;
    if (i >= 30) s -= x[i - 30] ?? 0;
    if (i >= 29) {
      acc += pow(s / 30, 4);
      n++;
    }
  }
  return pow(acc / n, .25).toDouble();
}

double? bestMean(List<double?> x, int d) {
  if (x.length < d) return null;
  double s = 0, best = 0;
  for (var i = 0; i < x.length; i++) {
    s += x[i] ?? 0;
    if (i >= d) s -= x[i - d] ?? 0;
    if (i >= d - 1) best = max(best, s / d);
  }
  return best;
}

/// Puissance mécanique estimée (W) à partir de la vitesse et de la pente.
/// Fiable en côte, approximative sur le plat (vent inconnu).
double physicsPower(double v, double gradePct, double mass, Sport s) {
  final crr = s == Sport.mtb ? .018 : .0055, cda = s == Sport.mtb ? .42 : .33;
  final a = gradePct / 100, c = 1 / sqrt(1 + a * a);
  final f = mass * 9.81 * (a * c + crr * c) + .5 * 1.2 * cda * v * v;
  return max(0, f * v / .975);
}

/// Coût énergétique de la course selon la pente (Minetti 2002), rapporté au plat.
double gradeCost(double gradePct) {
  final i = (gradePct / 100).clamp(-.3, .3);
  return (155.4 * pow(i, 5) - 30.4 * pow(i, 4) - 43.3 * pow(i, 3) + 46.3 * i * i + 19.5 * i + 3.6) / 3.6;
}

/// Convertit un effort maximal de `seconds` en FTP équivalente.
double ftpFrom(int seconds, double watts) {
  const k = [(300, 1.20), (480, 1.12), (720, 1.08), (1200, 1.05), (3600, 1.0)];
  if (seconds <= 300) return watts / 1.2;
  if (seconds >= 3600) return watts;
  for (var i = 1; i < k.length; i++) {
    if (seconds <= k[i].$1) {
      final t = (log(seconds) - log(k[i - 1].$1)) / (log(k[i].$1) - log(k[i - 1].$1));
      return watts / (k[i - 1].$2 + t * (k[i].$2 - k[i - 1].$2));
    }
  }
  return watts;
}

double _trimpRate(double hr, Athlete a) {
  final r = ((hr - a.hrRest) / max(1, a.hrMax - a.hrRest)).clamp(0.0, 1.05);
  return r * .64 * exp(1.92 * r);
}

/// Charge cardiaque ramenée à l'échelle TSS : 1 h au seuil = 100.
double hrTss(List<double?> hr, Athlete a) {
  double s = 0;
  for (final h in hr) {
    if (h != null) s += _trimpRate(h, a);
  }
  return 100 * s / (3600 * _trimpRate(a.lt.toDouble(), a));
}

double hrTssAvg(double hr, int seconds, Athlete a) => 100 * seconds * _trimpRate(hr, a) / (3600 * _trimpRate(a.lt.toDouble(), a));

/// Estimation de charge sans capteur, à partir de la vitesse et du D+.
double fallbackTss(Sport s, int moving, double km, double gain) {
  if (moving <= 0) return 0;
  final h = moving / 3600, v = km / h, up = gain / h;
  final i = switch (s) {
    Sport.road => .42 + v * .007 + up / 1000 * .12,
    Sport.mtb => .50 + v * .008 + up / 1000 * .12,
    Sport.run => .50 + v * .025 + up / 1000 * .15,
    Sport.trail => .55 + v * .025 + up / 1000 * .15,
    Sport.walk => .28 + v * .035 + up / 1000 * .22,
  };
  return h * pow(i.clamp(.3, s == Sport.walk ? .8 : 1.0), 2) * 100;
}

const powerZoneTop = [.55, .75, .90, 1.05, 1.20, 1.50];
const powerZoneNames = ['Récup', 'Endurance', 'Tempo', 'Seuil', 'VO₂max', 'Anaérobie', 'Sprint'];
const hrZoneTop = [.81, .90, .94, 1.0];
const hrZoneNames = ['Récup', 'Endurance', 'Tempo', 'Seuil', 'Au-dessus'];

List<int> zoneTimes(List<double?> x, List<double> tops, double ref) {
  final z = List<int>.filled(tops.length + 1, 0);
  for (final v in x) {
    if (v == null) continue;
    var i = 0;
    while (i < tops.length && v / ref >= tops[i]) {
      i++;
    }
    z[i]++;
  }
  return z;
}

/// Dérive cardiaque Pw:HR (%) : perte d'efficacité entre les deux moitiés, hors 10 min d'échauffement.
double? decoupling(List<double?> out, List<double?> hr) {
  if (out.length < 3000 || coverage(hr) < .8) return null;
  const skip = 600;
  final mid = skip + (out.length - skip) ~/ 2;
  double? ef(int a, int b) {
    final o = normalized(out.sublist(a, b)), h = mean(hr.sublist(a, b));
    return o == null || h == null || h == 0 || o == 0 ? null : o / h;
  }

  final a = ef(skip, mid), b = ef(mid, out.length);
  if (a == null || b == null) return null;
  final d = (a - b) / a * 100;
  return d.abs() > 30 ? null : d;
}

/// Calcule toutes les métriques d'une activité à partir de sa trace.
void enrich(Activity a, List<Pt> p, Athlete ath, double ftp) {
  if (p.length < 10 || p.last.t <= 0) {
    if (a.tss == 0) estimateSummary(a, ath, ftp);
    return;
  }
  a.detailed = true;
  a.tssMethod = '';
  fillDistances(p);
  final s = resample(p, a.sport), e = smoothEle(p);
  final hasEle = p.any((x) => x.ele != null);
  a.elapsed = p.last.t;
  if (s.moving > 0) a.moving = s.moving;
  if (p.last.dist > 0) a.distance = p.last.dist;
  if (a.gain == 0 && hasEle) a.gain = totalGain(e);
  final mass = ath.weight + (a.sport == Sport.mtb ? ath.mtbBike : ath.roadBike);

  final hrOk = coverage(s.hr) > .6, pwOk = a.sport.bike && coverage(s.power) > .6;
  a.avgHr = hrOk ? mean(s.hr)!.round() : a.avgHr;
  a.maxHr = hrOk ? s.hr.whereType<double>().reduce(max).round() : a.maxHr;
  final cad = mean([for (final x in p) (x.cad ?? 0) > 0 ? x.cad!.toDouble() : null]);
  a.avgCad = cad?.round() ?? a.avgCad;
  a.hrZones = hrOk ? zoneTimes(s.hr, hrZoneTop, ath.lt.toDouble()) : [];
  a.powerZones = pwOk ? zoneTimes(s.power, powerZoneTop, ftp) : [];

  final climbs = hasEle ? findClimbs(p, e) : <Climb>[];
  final vams = [for (final c in climbs) if (c.gain >= 80 && c.seconds >= 240) c.vam!];
  a.vam = vams.isEmpty ? null : vams.reduce(max);

  final h = a.moving / 3600;
  a.ftpEstimate = null;
  a.ftpFromClimb = false;
  a.intensity = null;
  if (a.sport.bike) {
    if (pwOk) {
      a.avgPower = mean(s.power)!.round();
      a.np = normalized(s.power)!.round();
      a.bests = {for (final d in bestDurations) if (bestMean(s.power, d) case final b?) d: b};
      for (final d in [480, 720, 1200, 3600]) {
        if (a.bests[d] case final b?) a.ftpEstimate = max(a.ftpEstimate ?? 0, ftpFrom(d, b));
      }
      a.intensity = a.np! / ftp;
      a.tss = h * pow(a.intensity!, 2) * 100;
      a.tssMethod = 'Puissance';
    } else {
      // Sans capteur : une montée régulière de plus de 5 min donne une puissance crédible.
      for (final c in climbs) {
        if (c.seconds < 300 || c.grade < 4) continue;
        final w = physicsPower(c.length / c.seconds, c.grade, mass, a.sport);
        final f = ftpFrom(c.seconds, w);
        if (f / ath.weight < 6.2 && f > (a.ftpEstimate ?? 0)) {
          a.ftpEstimate = f;
          a.ftpFromClimb = true;
        }
      }
    }
  }
  if (!pwOk) {
    if (hrOk) {
      a.tss = hrTss(s.hr, ath);
      a.tssMethod = 'Fréquence cardiaque';
      a.intensity = h > 0 ? sqrt(a.tss / 100 / h) : null;
    }
    if (a.sport.running && ath.runPace != null && a.distance > 0) {
      double ng = 0;
      for (var i = 0; i < s.speed.length; i++) {
        ng += s.speed[i] * gradeCost(s.grade[i]);
      }
      ng /= max(1, s.speed.length);
      a.intensity = ng / (1000 / ath.runPace!);
      a.tss = h * pow(a.intensity!, 2) * 100;
      a.tssMethod = 'rTSS (allure ajustée à la pente)';
    }
    if (!hrOk && a.tssMethod == '') {
      a.tss = fallbackTss(a.sport, a.moving, a.distance / 1000, a.gain);
      a.tssMethod = 'Estimation vitesse + D+';
    }
  }

  a.decoupling = null;
  a.ef = null;
  if (hrOk && a.sport != Sport.walk) {
    final out = pwOk
        ? s.power
        : a.sport.bike
            ? <double?>[for (var i = 0; i < s.speed.length; i++) physicsPower(s.speed[i], s.grade[i], mass, a.sport)]
            : <double?>[for (var i = 0; i < s.speed.length; i++) s.speed[i] * gradeCost(s.grade[i])];
    a.decoupling = decoupling(out, s.hr);
    a.decouplingEstimated = !pwOk;
    final w = a.sport.bike ? (pwOk ? a.np?.toDouble() : normalized(out)) : null;
    a.ef = w == null || a.moving < 1200 ? null : w / a.avgHr!;
  }
}

/// Charge horaire typique selon l'effort ressenti (RPE 1 à 10).
const rpeTssPerHour = [20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 100.0, 120.0, 140.0];

/// Sans capteur, l'effort ressenti est plus fiable que la vitesse.
void applyRpe(Activity a) {
  if (a.rpe != null && (a.tssMethod.startsWith('Estimation') || a.tssMethod.startsWith('Effort'))) {
    a.tss = a.moving / 3600 * rpeTssPerHour[a.rpe!.clamp(1, 10) - 1];
    a.tssMethod = 'Effort ressenti (RPE ${a.rpe})';
  }
}

/// Charge d'une activité dont on n'a que le résumé (liste Strava).
void estimateSummary(Activity a, Athlete ath, double ftp) {
  final h = a.moving / 3600;
  if (h <= 0) return;
  if (a.sport.bike && a.np != null) {
    a.intensity = a.np! / ftp;
    a.tss = h * pow(a.intensity!, 2) * 100;
    a.tssMethod = 'Puissance';
  } else if (a.avgHr != null) {
    a.tss = hrTssAvg(a.avgHr!.toDouble(), a.moving, ath);
    a.intensity = sqrt(a.tss / 100 / h);
    a.tssMethod = 'Fréquence cardiaque moyenne';
  } else {
    a.tss = fallbackTss(a.sport, a.moving, a.distance / 1000, a.gain);
    a.tssMethod = 'Estimation vitesse + D+';
  }
}

/// FTP retenue : meilleure estimation des 90 jours avant `at`. Le capteur prime sur les montées.
({double watts, bool sensor})? estimateFtp(List<Activity> acts, DateTime at) {
  double pw = 0, cl = 0;
  for (final a in acts) {
    final d = at.difference(a.start).inDays;
    if (!a.sport.bike || a.ftpEstimate == null || d < 0 || d > 90) continue;
    if (a.ftpFromClimb) {
      cl = max(cl, a.ftpEstimate!);
    } else {
      pw = max(pw, a.ftpEstimate!);
    }
  }
  if (pw > 0) return (watts: pw, sensor: true);
  if (cl > 0) return (watts: cl, sensor: false);
  return null;
}
