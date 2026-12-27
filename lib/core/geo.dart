import 'dart:math';
import 'models.dart';

const _r = 6371008.8;
double _rad(double d) => d * pi / 180;

double haversine(double la1, double lo1, double la2, double lo2) {
  final a = pow(sin(_rad(la2 - la1) / 2), 2) + cos(_rad(la1)) * cos(_rad(la2)) * pow(sin(_rad(lo2 - lo1) / 2), 2);
  return 2 * _r * asin(min(1, sqrt(a)));
}

double ptDist(Pt a, Pt b) => haversine(a.lat!, a.lon!, b.lat!, b.lon!);

/// Point situé à `m` mètres dans la direction `bearing` (degrés).
({double lat, double lon}) offset(double lat, double lon, double m, double bearing) {
  final d = m / _r, b = _rad(bearing), la = _rad(lat), lo = _rad(lon);
  final la2 = asin(sin(la) * cos(d) + cos(la) * sin(d) * cos(b));
  final lo2 = lo + atan2(sin(b) * sin(d) * cos(la), cos(d) - sin(la) * sin(la2));
  return (lat: la2 * 180 / pi, lon: lo2 * 180 / pi);
}

/// Remplit `dist` si la source ne l'a pas donnée.
void fillDistances(List<Pt> p) {
  if (p.isEmpty || p.last.dist > 0) return;
  double d = 0;
  Pt? prev;
  for (final x in p) {
    if (x.hasPos) {
      if (prev != null) d += ptDist(prev, x);
      prev = x;
    }
    x.dist = d;
  }
}

/// Altitude lissée sur une fenêtre de distance (mètres), trous comblés.
List<double> smoothEle(List<Pt> p, {double window = 60}) {
  final n = p.length;
  if (n == 0) return [];
  final raw = List<double>.filled(n, 0);
  double last = p.firstWhere((x) => x.ele != null, orElse: () => Pt(ele: 0)).ele!;
  for (var i = 0; i < n; i++) {
    last = p[i].ele ?? last;
    raw[i] = last;
  }
  final out = List<double>.filled(n, 0);
  var a = 0, b = 0;
  double s = 0;
  for (var i = 0; i < n; i++) {
    while (b < n && p[b].dist <= p[i].dist + window / 2) {
      s += raw[b++];
    }
    while (p[a].dist < p[i].dist - window / 2) {
      s -= raw[a++];
    }
    out[i] = s / (b - a);
  }
  return out;
}

/// Dénivelé positif avec hystérésis : ignore le bruit inférieur à `eps` mètres.
double totalGain(List<double> e, {double eps = 2}) {
  if (e.isEmpty) return 0;
  double g = 0, ref = e.first;
  for (final x in e) {
    if (x > ref + eps) {
      g += x - ref;
      ref = x;
    } else if (x < ref - eps) {
      ref = x;
    }
  }
  return g;
}

/// Pente en % à chaque point, mesurée sur `span` mètres.
List<double> grades(List<Pt> p, List<double> e, {double span = 80}) {
  final n = p.length;
  final g = List<double>.filled(n, 0);
  var a = 0, b = 0;
  for (var i = 0; i < n; i++) {
    while (a < i && p[a].dist < p[i].dist - span / 2) {
      a++;
    }
    while (b < n - 1 && p[b].dist < p[i].dist + span / 2) {
      b++;
    }
    final d = p[b].dist - p[a].dist;
    g[i] = d < 5 ? 0 : ((e[b] - e[a]) / d * 100).clamp(-35, 35).toDouble();
  }
  return g;
}

class Climb {
  Climb(this.from, this.to, this.gain, this.length, this.seconds);
  final int from, to, seconds;
  final double gain, length;
  double get grade => gain / length * 100;
  double? get vam => seconds > 0 ? gain / seconds * 3600 : null;

  /// Catégorie façon Grand Tour : longueur (m) × pente (%).
  String get category {
    final s = length * grade;
    return s >= 80000 ? 'HC' : s >= 64000 ? '1' : s >= 32000 ? '2' : s >= 16000 ? '3' : s >= 8000 ? '4' : '';
  }
}

List<Climb> findClimbs(List<Pt> p, List<double> e, {double minGain = 40, double minGrade = 3}) {
  final out = <Climb>[];
  if (p.length < 3) return out;
  var lo = 0, hi = 0;
  void close(int i) {
    final g = e[hi] - e[lo], l = p[hi].dist - p[lo].dist;
    if (g >= minGain && l > 200 && g / l * 100 >= minGrade) {
      out.add(Climb(lo, hi, g, l, p[hi].t >= 0 && p[lo].t >= 0 ? p[hi].t - p[lo].t : 0));
    }
    lo = hi = i;
  }

  for (var i = 1; i < p.length; i++) {
    if (e[i] > e[hi]) hi = i;
    if (hi == lo && e[i] <= e[lo]) {
      lo = hi = i;
    } else if (e[hi] - e[i] > max(10, (e[hi] - e[lo]) * .1) || p[i].dist - p[hi].dist > 600) {
      close(i);
    } else if (p[i].dist - p[lo].dist > 500 && (e[i] - e[lo]) / (p[i].dist - p[lo].dist) < .012) {
      lo = hi = i;
    }
  }
  close(p.length - 1);
  return out;
}

/// Allège une trace pour l'affichage (Douglas-Peucker itératif, tolérance en mètres).
List<int> simplifyIdx(List<Pt> p, double tol) {
  if (p.length < 3) return [for (var i = 0; i < p.length; i++) i];
  final keep = List<bool>.filled(p.length, false);
  keep[0] = keep[p.length - 1] = true;
  final st = <(int, int)>[(0, p.length - 1)];
  final k = cos(_rad(p.first.lat!));
  while (st.isNotEmpty) {
    final (a, b) = st.removeLast();
    double best = 0;
    var bi = -1;
    final ax = p[a].lon! * k, ay = p[a].lat!, bx = p[b].lon! * k, by = p[b].lat!;
    final dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy;
    for (var i = a + 1; i < b; i++) {
      final x = p[i].lon! * k, y = p[i].lat!;
      final t = l2 == 0 ? 0.0 : (((x - ax) * dx + (y - ay) * dy) / l2).clamp(0.0, 1.0);
      final d = sqrt(pow(x - ax - t * dx, 2) + pow(y - ay - t * dy, 2)) * 111320;
      if (d > best) {
        best = d;
        bi = i;
      }
    }
    if (best > tol) {
      keep[bi] = true;
      st..add((a, bi))..add((bi, b));
    }
  }
  return [for (var i = 0; i < p.length; i++) if (keep[i]) i];
}
