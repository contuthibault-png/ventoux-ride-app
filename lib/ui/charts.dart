import 'dart:math';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import '../core/analytics.dart';
import '../core/models.dart';
import '../core/scores.dart';
import 'theme.dart';

void _label(Canvas c, String s, Offset o, {Color color = C.mute, double size = 12, double anchor = 0, double? maxX, bool plate = false}) {
  final t = TextPainter(text: TextSpan(text: s, style: TextStyle(fontFamily: 'Barlow', fontSize: size, color: color, fontWeight: FontWeight.w500)), textDirection: TextDirection.ltr)..layout();
  var x = o.dx - t.width * anchor;
  if (maxX != null) x = x.clamp(0, max(0, maxX - t.width));
  // Fond discret : l'étiquette reste lisible au-dessus d'une courbe ou d'une barre.
  if (plate) c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 3, o.dy - 1, t.width + 6, t.height + 2), const Radius.circular(4)), Paint()..color = C.card.withValues(alpha: .82));
  t.paint(c, Offset(x, o.dy));
}

/// Charge en deux panneaux qui partagent le même axe de temps :
/// forme et fatigue en haut, fraîcheur en bas. Le pointillé est la projection.
class LoadChart extends StatefulWidget {
  const LoadChart(this.data, {super.key, this.ahead = 0, this.height = 190});
  final List<DayLoad> data;
  final int ahead;
  final double height;
  @override
  State<LoadChart> createState() => _LoadChartState();
}

const kCtl = Color(0xFF3F93D0), kAtl = Color(0xFFC9619A);
Color tsbColor(double v) => v < -30 ? C.red : v < -10 ? C.green : v <= 5 ? const Color(0xFF7D8D99) : v <= 25 ? C.blue : C.yellow;
String tsbWord(double v) => v < -30 ? 'surcharge' : v < -10 ? 'tu construis' : v <= 5 ? 'neutre' : v <= 25 ? 'frais' : 'tu désentraînes';

class _LoadChartState extends State<LoadChart> {
  int? sel;
  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    if (d.length < 2) return const SizedBox();
    final i = min(sel ?? d.length - 1 - widget.ahead, d.length - 1), cur = d[i];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(sel == null ? 'Aujourd’hui' : '${relDay(cur.day)}${i > d.length - 1 - widget.ahead ? ' (prévu)' : ''}', style: T.small),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: KeyStat('Forme', fr(cur.ctl), kCtl)),
        Expanded(child: KeyStat('Fatigue', fr(cur.atl), kAtl)),
        Expanded(child: KeyStat('Fraîcheur, ${tsbWord(cur.tsb)}', signed(cur.tsb), tsbColor(cur.tsb))),
      ]),
      const SizedBox(height: 12),
      Scrub(n: d.length, height: widget.height, onPick: (x) => setState(() => sel = x), painter: _LoadPainter(d, widget.ahead, sel)),
    ]);
  }
}

/// Valeur avec un repère de couleur ; le texte reste en couleur de texte.
class KeyStat extends StatelessWidget {
  const KeyStat(this.label, this.value, this.color, {super.key, this.unit = ''});
  final String label, value, unit;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 4, height: 38, margin: const EdgeInsets.only(right: 9), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(TextSpan(text: value, style: T.num.copyWith(fontSize: 25), children: [if (unit.isNotEmpty) TextSpan(text: ' $unit', style: T.num.copyWith(fontSize: 15, color: C.mute))]), maxLines: 1),
          Text(label, style: T.small.copyWith(fontSize: 12.5), maxLines: 2),
        ])),
      ]);
}

/// Zone de tracé qu'on parcourt du doigt ; `onPick(null)` quand on lâche.
class Scrub extends StatelessWidget {
  const Scrub({super.key, required this.n, required this.height, required this.onPick, required this.painter, this.at, this.keep = false});
  final int n;
  final double height;
  final void Function(int?) onPick;
  final CustomPainter painter;

  /// Position 0..1 → index, si l'axe n'est pas régulier.
  final int Function(double)? at;
  final bool keep;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        void pick(Offset o) {
          final f = (o.dx / b.maxWidth).clamp(0.0, 1.0);
          onPick(at?.call(f) ?? (f * (n - 1)).round());
        }

        return GestureDetector(
            behavior: HitTestBehavior.opaque, onTapDown: (e) => pick(e.localPosition), onTapUp: (_) => keep ? null : Future.delayed(const Duration(seconds: 2), () => onPick(null)),
            onHorizontalDragUpdate: (e) => pick(e.localPosition), onHorizontalDragEnd: (_) => keep ? null : onPick(null),
            child: RepaintBoundary(child: CustomPaint(size: Size(b.maxWidth, height), painter: painter)));
      });
}

Paint _stroke(Color c, double w) => Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round..color = c..strokeWidth = w;
final _grid = Paint()..color = C.line.withValues(alpha: .55);

class _LoadPainter extends CustomPainter {
  _LoadPainter(this.d, this.ahead, this.sel);
  final List<DayLoad> d;
  final int ahead;
  final int? sel;
  @override
  void paint(Canvas c, Size s) {
    final n = d.length, top = (s.height - 30) * .66, low = (s.height - 30) - top - 8, y0 = top + 8;
    final mx = d.map((e) => max(e.ctl, e.atl)).reduce(max) * 1.1 + 5, tm = max(20.0, d.map((e) => e.tsb.abs()).reduce(max) * 1.08), today = n - 1 - ahead;
    double x(int i) => i / (n - 1) * s.width;
    double y(double v) => top - v / mx * top;
    double z(double v) => y0 + low / 2 - v / tm * low / 2;
    for (final f in [0.0, .5]) {
      c.drawLine(Offset(0, top * f), Offset(s.width, top * f), _grid);
    }
    Path line(double Function(DayLoad) f, int a, int b) {
      final p = Path()..moveTo(x(a), y(f(d[a])));
      for (var i = a + 1; i <= b; i++) {
        p.lineTo(x(i), y(f(d[i])));
      }
      return p;
    }

    final area = line((e) => e.ctl, 0, today)..lineTo(x(today), top)..lineTo(0, top)..close();
    c.drawPath(area, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [kCtl.withValues(alpha: .42), kCtl.withValues(alpha: .04)]).createShader(Rect.fromLTWH(0, 0, s.width, top)));
    c.drawPath(line((e) => e.atl, 0, today), _stroke(kAtl, 1.8));
    c.drawPath(line((e) => e.ctl, 0, today), _stroke(kCtl, 2.6));
    for (var i = today; i < n - 1; i += 2) {
      c.drawPath(line((e) => e.atl, i, i + 1), _stroke(kAtl, 1.8));
      c.drawPath(line((e) => e.ctl, i, i + 1), _stroke(kCtl, 2.6));
    }
    c.drawLine(Offset(0, z(0)), Offset(s.width, z(0)), _grid);
    final w = max(1.2, s.width / n - 1);
    for (var i = 0; i < n; i++) {
      final v = d[i].tsb, a = z(0), b = z(v);
      c.drawRect(Rect.fromLTRB(x(i) - w / 2, min(a, b), x(i) + w / 2, max(a, b)), Paint()..color = tsbColor(v).withValues(alpha: i > today ? .4 : .9));
    }
    if (ahead > 0) c.drawLine(Offset(x(today), 0), Offset(x(today), y0 + low), Paint()..color = C.mute.withValues(alpha: .6));
    if (sel != null && sel! < n) {
      c.drawLine(Offset(x(sel!), 0), Offset(x(sel!), y0 + low), Paint()..color = C.text..strokeWidth = 1);
      for (final (v, k) in [(d[sel!].atl, kAtl), (d[sel!].ctl, kCtl)]) {
        c.drawCircle(Offset(x(sel!), y(v)), 6, Paint()..color = C.card);
        c.drawCircle(Offset(x(sel!), y(v)), 4.2, Paint()..color = k);
      }
    }
    _label(c, fr(mx * .5), Offset(3, top * .5 + 3), size: 11, plate: true);
    final f0 = y0 + low + 8;
    _label(c, _dm(d.first.day), Offset(0, f0));
    if (ahead > 0) _label(c, 'aujourd’hui', Offset(x(today), f0), anchor: .5, maxX: s.width);
    if (ahead == 0) _label(c, 'aujourd’hui', Offset(s.width, f0), anchor: 1);
  }

  @override
  bool shouldRepaint(_LoadPainter o) => o.d != d || o.sel != sel || o.ahead != ahead;
}

String _dm(DateTime t) => '${t.day}/${t.month.toString().padLeft(2, '0')}';

// ---------- Courbe de puissance ----------
String shortDur(int s) => s < 60 ? '$s s' : s < 3600 ? '${s ~/ 60} min' : s % 3600 == 0 ? '${s ~/ 3600} h' : '${s ~/ 3600} h ${(s % 3600) ~/ 60}';

class PowerCurveChart extends StatefulWidget {
  const PowerCurveChart(this.now, this.before, {super.key, required this.weight, this.ftp});
  final List<Best> now, before;
  final double weight;
  final double? ftp;
  @override
  State<PowerCurveChart> createState() => _PowerCurveChartState();
}

class _PowerCurveChartState extends State<PowerCurveChart> {
  int? sel;
  @override
  Widget build(BuildContext context) {
    final l = widget.now, i = min(sel ?? l.indexWhere((b) => b.seconds >= 1200).clamp(0, l.length - 1), l.length - 1), b = l[i];
    final old = widget.before.where((x) => x.seconds == b.seconds).firstOrNull, lo = log(l.first.seconds), hi = log(l.last.seconds);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(shortDur(b.seconds), style: T.h1),
        const SizedBox(width: 18),
        Expanded(child: KeyStat('${fr(b.watts / widget.weight, 2)} W/kg', fr(b.watts), C.yellow, unit: 'W')),
        if (old != null) Expanded(child: KeyStat('période d’avant', signed(b.watts - old.watts), const Color(0xFF7D8D99), unit: 'W')),
      ]),
      const SizedBox(height: 4),
      Text('${b.act.name}, ${relDay(b.act.day).toLowerCase()}', style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 10),
      Scrub(
          n: l.length, height: 200, keep: true, onPick: (x) => setState(() => sel = x),
          at: (f) {
            final t = lo + f * (hi - lo);
            var k = 0;
            for (var j = 1; j < l.length; j++) {
              if ((log(l[j].seconds) - t).abs() < (log(l[k].seconds) - t).abs()) k = j;
            }
            return k;
          },
          painter: _CurvePainter(l, widget.before, i, widget.ftp)),
      const SizedBox(height: 8),
      const Wrap(spacing: 16, children: [LegendKey(C.yellow, 'Cette période'), LegendKey(Color(0xFF7D8D99), 'Période d’avant'), LegendKey(C.blue, 'FTP', dash: true)]),
    ]);
  }
}

class LegendKey extends StatelessWidget {
  const LegendKey(this.color, this.label, {super.key, this.dash = false, this.box = false});
  final Color color;
  final String label;
  final bool dash, box;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        if (dash) ...[Container(width: 6, height: 3, color: color), const SizedBox(width: 3), Container(width: 6, height: 3, color: color)] else Container(width: box ? 11 : 16, height: box ? 11 : 3, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(box ? 3 : 2))),
        const SizedBox(width: 6),
        Text(label, style: T.small.copyWith(fontSize: 12.5)),
      ]);
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.a, this.b, this.sel, this.ftp);
  final List<Best> a, b;
  final int sel;
  final double? ftp;
  @override
  void paint(Canvas c, Size s) {
    final h = s.height - 22, lo = log(a.first.seconds), hi = max(lo + .1, log(a.last.seconds));
    final mx = [...a, ...b].map((e) => e.watts).reduce(max) * 1.06;
    double x(int t) => ((log(t) - lo) / (hi - lo)).clamp(0, 1) * s.width;
    double y(double w) => h - w / mx * h;
    final step = mx > 900 ? 300 : mx > 450 ? 150 : 100;
    for (var w = step; w < mx; w += step) {
      c.drawLine(Offset(0, y(w.toDouble())), Offset(s.width, y(w.toDouble())), _grid);
    }
    // Courbe lissée monotone : pas de bosse inventée entre deux mesures.
    Path curve(List<Best> l) {
      final p = Path()..moveTo(x(l.first.seconds), y(l.first.watts));
      for (var i = 1; i < l.length; i++) {
        final x0 = x(l[i - 1].seconds), x1 = x(l[i].seconds), m = (x0 + x1) / 2;
        p.cubicTo(m, y(l[i - 1].watts), m, y(l[i].watts), x1, y(l[i].watts));
      }
      return p;
    }

    if (b.length > 1) c.drawPath(curve(b), _stroke(const Color(0xFF7D8D99), 2));
    final p = curve(a), area = Path.from(p)..lineTo(s.width, h)..lineTo(0, h)..close();
    c.drawPath(area, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.yellow.withValues(alpha: .30), C.yellow.withValues(alpha: .02)]).createShader(Rect.fromLTWH(0, 0, s.width, h)));
    c.drawPath(p, _stroke(C.yellow, 2.8));
    if (ftp != null && ftp! < mx) {
      for (double i = 0; i < s.width; i += 9) {
        c.drawLine(Offset(i, y(ftp!)), Offset(i + 4.5, y(ftp!)), Paint()..color = C.blue..strokeWidth = 1.6);
      }
    }
    final q = Offset(x(a[sel].seconds), y(a[sel].watts));
    c.drawLine(Offset(q.dx, 0), Offset(q.dx, h), Paint()..color = C.text.withValues(alpha: .5));
    c.drawCircle(q, 7.5, Paint()..color = C.card);
    c.drawCircle(q, 5.2, Paint()..color = C.yellow);
    for (var w = step; w < mx; w += step) {
      _label(c, '$w W', Offset(3, y(w.toDouble()) + 3), size: 11, plate: true);
    }
    for (final t in [5, 60, 300, 1200, 3600]) {
      if (t >= a.first.seconds && t <= a.last.seconds) _label(c, shortDur(t), Offset(x(t), h + 5), anchor: .5, maxX: s.width);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter o) => o.a != a || o.b != b || o.sel != sel;
}

// ---------- Volume hebdomadaire ----------
enum Measure {
  km('Distance', 'km'), hours('Temps', 'h'), gain('Dénivelé', 'm'), tss('Charge', 'TSS');

  const Measure(this.label, this.unit);
  final String label, unit;
  Map<Sport, double> of(Week w) => switch (this) { Measure.km => w.km, Measure.hours => w.hours, Measure.gain => w.gain, Measure.tss => w.tss };
}

class WeekBars extends StatefulWidget {
  const WeekBars(this.weeks, this.measure, {super.key});
  final List<Week> weeks;
  final Measure measure;
  @override
  State<WeekBars> createState() => _WeekBarsState();
}

class _WeekBarsState extends State<WeekBars> {
  int? sel;
  @override
  Widget build(BuildContext context) {
    final w = widget.weeks, i = min(sel ?? w.length - 1, w.length - 1), cur = widget.measure.of(w[i]), tot = cur.values.fold(0.0, (a, b) => a + b);
    final used = Sport.values.where((s) => w.any((x) => (widget.measure.of(x)[s] ?? 0) > 0)).toList(), dec = widget.measure == Measure.hours ? 1 : 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(TextSpan(text: fr(tot, dec), style: T.num.copyWith(fontSize: 34), children: [TextSpan(text: ' ${widget.measure.unit}', style: T.num.copyWith(fontSize: 18, color: C.mute))])),
      Text(i == w.length - 1 ? 'Cette semaine' : 'Semaine du ${_dm(w[i].start)}', style: T.small),
      const SizedBox(height: 10),
      Scrub(n: w.length, height: 150, keep: true, at: (f) => (f * w.length).floor().clamp(0, w.length - 1), onPick: (x) => setState(() => sel = x), painter: _WeekPainter(w, widget.measure, used, i)),
      const SizedBox(height: 10),
      Wrap(spacing: 14, runSpacing: 5, children: [for (final s in used) LegendKey(s.color, '${s.short} ${fr(cur[s] ?? 0, dec)}', box: true)]),
    ]);
  }
}

class _WeekPainter extends CustomPainter {
  _WeekPainter(this.w, this.m, this.sports, this.sel);
  final List<Week> w;
  final Measure m;
  final List<Sport> sports;
  final int sel;
  @override
  void paint(Canvas c, Size s) {
    final h = s.height - 20, tot = [for (final x in w) m.of(x).values.fold(0.0, (a, b) => a + b)], mx = max(1e-6, tot.reduce(max) * 1.05), slot = s.width / w.length, bw = min(26.0, slot * .68);
    for (final f in [0.0, .5, 1.0]) {
      c.drawLine(Offset(0, h * f), Offset(s.width, h * f), _grid);
    }
    for (var i = 0; i < w.length; i++) {
      final x = slot * i + (slot - bw) / 2;
      var y = h;
      final parts = [for (final k in sports) if ((m.of(w[i])[k] ?? 0) > 0) k];
      for (final (j, k) in parts.indexed) {
        final hh = m.of(w[i])[k]! / mx * h, last = j == parts.length - 1, r = Radius.circular(last ? min(4, hh) : 0);
        c.drawRRect(RRect.fromLTRBAndCorners(x, y - hh, x + bw, y - (j == 0 ? 0 : min(2, hh * .5)), topLeft: r, topRight: r), Paint()..color = k.color.withValues(alpha: i == sel ? 1 : .62));
        y -= hh;
      }
      if (i == sel) c.drawRect(Rect.fromLTWH(x, h + 2, bw, 2.5), Paint()..color = C.text);
    }
    _label(c, fr(mx / 2), Offset(3, h / 2 + 3), size: 11, plate: true);
    _label(c, _dm(w.first.start), Offset(0, h + 6));
    _label(c, 'cette sem.', Offset(s.width, h + 6), anchor: 1);
  }

  @override
  bool shouldRepaint(_WeekPainter o) => o.w != w || o.m != m || o.sel != sel;
}

// ---------- Courbe simple (FTP, efficacité) ----------
class SeriesChart extends StatefulWidget {
  const SeriesChart(this.pts, {super.key, required this.color, required this.unit, this.dec = 0, this.dots = false, this.line, this.names});
  final List<(DateTime, double)> pts;
  final Color color;
  final String unit;
  final int dec;

  /// Nuage de points avec droite de tendance `line`, au lieu d'une courbe.
  final bool dots;
  final ({double a, double b})? line;
  final List<String>? names;
  @override
  State<SeriesChart> createState() => _SeriesChartState();
}

class _SeriesChartState extends State<SeriesChart> {
  int? sel;
  @override
  Widget build(BuildContext context) {
    final p = widget.pts, i = min(sel ?? p.length - 1, p.length - 1), t0 = p.first.$1.millisecondsSinceEpoch, span = max(1, p.last.$1.millisecondsSinceEpoch - t0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(TextSpan(text: fr(p[i].$2, widget.dec), style: T.num.copyWith(fontSize: 30), children: [
        TextSpan(text: ' ${widget.unit}', style: T.num.copyWith(fontSize: 17, color: C.mute)),
        TextSpan(text: '   ${relDay(p[i].$1)}${widget.names == null ? '' : ', ${widget.names![i]}'}', style: T.small),
      ]), maxLines: 1, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 8),
      Scrub(
          n: p.length, height: 120, keep: true, onPick: (x) => setState(() => sel = x),
          at: (f) {
            var k = 0;
            for (var j = 1; j < p.length; j++) {
              if (((p[j].$1.millisecondsSinceEpoch - t0) / span - f).abs() < ((p[k].$1.millisecondsSinceEpoch - t0) / span - f).abs()) k = j;
            }
            return k;
          },
          painter: _SeriesPainter(p, widget.color, widget.dots, widget.line, i, widget.dec)),
    ]);
  }
}

class _SeriesPainter extends CustomPainter {
  _SeriesPainter(this.p, this.col, this.dots, this.line, this.sel, this.dec);
  final List<(DateTime, double)> p;
  final Color col;
  final bool dots;
  final ({double a, double b})? line;
  final int sel, dec;
  @override
  void paint(Canvas c, Size s) {
    final h = s.height - 20, v = p.map((e) => e.$2), a = v.reduce(min), b = v.reduce(max), pad = max((b - a) * .18, b.abs() * .015 + .001), lo = a - pad, hi = b + pad;
    final t0 = p.first.$1.millisecondsSinceEpoch, span = max(1, p.last.$1.millisecondsSinceEpoch - t0);
    double x(int i) => 6 + (p[i].$1.millisecondsSinceEpoch - t0) / span * (s.width - 12);
    double y(double w) => h - (w - lo) / (hi - lo) * h;
    for (final w in [a, b]) {
      c.drawLine(Offset(0, y(w)), Offset(s.width, y(w)), _grid);
    }
    if (dots) {
      for (var i = 0; i < p.length; i++) {
        c.drawCircle(Offset(x(i), y(p[i].$2)), 4.2, Paint()..color = col.withValues(alpha: .55));
      }
      if (line != null) c.drawLine(Offset(x(0), y(line!.a)), Offset(x(p.length - 1), y(line!.b)), _stroke(C.text, 2));
    } else {
      final q = Path()..moveTo(x(0), y(p[0].$2));
      for (var i = 1; i < p.length; i++) {
        q.lineTo(x(i), y(p[i].$2));
      }
      final area = Path.from(q)..lineTo(x(p.length - 1), h)..lineTo(x(0), h)..close();
      c.drawPath(area, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [col.withValues(alpha: .35), col.withValues(alpha: .02)]).createShader(Rect.fromLTWH(0, 0, s.width, h)));
      c.drawPath(q, _stroke(col, 2.6));
    }
    final o = Offset(x(sel), y(p[sel].$2));
    c.drawCircle(o, 7.5, Paint()..color = C.card);
    c.drawCircle(o, 5.2, Paint()..color = col);
    for (final w in [a, b]) {
      _label(c, fr(w, dec), Offset(s.width - 3, w == b ? y(w) - 17 : y(w) + 3), anchor: 1, size: 11, plate: true);
    }
    _label(c, _dm(p.first.$1), Offset(0, h + 5));
    _label(c, _dm(p.last.$1), Offset(s.width, h + 5), anchor: 1);
  }

  @override
  bool shouldRepaint(_SeriesPainter o) => o.p != p || o.sel != sel;
}

// ---------- Calendrier de charge ----------
class HeatCalendar extends StatefulWidget {
  const HeatCalendar(this.load, {super.key, this.weeks = 18});
  final Map<DateTime, double> load;
  final int weeks;
  @override
  State<HeatCalendar> createState() => _HeatCalendarState();
}

class _HeatCalendarState extends State<HeatCalendar> {
  DateTime? sel;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final t = dayOf(DateTime.now()), m0 = addDays(mondayOf(t), -7 * (widget.weeks - 1)), cell = (b.maxWidth - 16) / widget.weeks;
        final d = sel ?? t, v = widget.load[d] ?? 0;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${relDay(d)} : ${v == 0 ? 'repos' : '${fr(v)} TSS'}', style: T.body),
          const SizedBox(height: 10),
          GestureDetector(
              onTapDown: (e) {
                final x = ((e.localPosition.dx - 16) / cell).floor(), y = (e.localPosition.dy / cell).floor();
                if (x < 0 || x >= widget.weeks || y < 0 || y > 6) return;
                final k = addDays(m0, x * 7 + y);
                if (!k.isAfter(t)) setState(() => sel = k);
              },
              child: CustomPaint(size: Size(b.maxWidth, cell * 7), painter: _HeatPainter(widget.load, m0, widget.weeks, d, t))),
          const SizedBox(height: 10),
          Row(children: [
            Text('Repos', style: T.small.copyWith(fontSize: 12.5)),
            const SizedBox(width: 8),
            for (final x in [0.0, 40.0, 80.0, 130.0, 200.0]) Container(width: 15, height: 15, margin: const EdgeInsets.only(right: 3), decoration: BoxDecoration(color: heat(x), borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 6),
            Text('200 TSS et plus', style: T.small.copyWith(fontSize: 12.5)),
          ]),
        ]);
      });
}

/// Une seule teinte, de plus en plus claire : plus c'est vif, plus la journée était dure.
Color heat(double v) => v <= 0 ? const Color(0xFF263440) : Color.lerp(const Color(0xFF5A4A1D), const Color(0xFFFFD257), (v / 200).clamp(0.0, 1.0))!;

class _HeatPainter extends CustomPainter {
  _HeatPainter(this.l, this.m0, this.n, this.sel, this.today);
  final Map<DateTime, double> l;
  final DateTime m0, sel, today;
  final int n;
  @override
  void paint(Canvas c, Size s) {
    final k = (s.width - 16) / n;
    for (final (i, t) in ['L', '', 'M', '', 'V', '', 'D'].indexed) {
      _label(c, t, Offset(0, i * k + k / 2 - 8), size: 11);
    }
    for (var w = 0; w < n; w++) {
      for (var d = 0; d < 7; d++) {
        final day = addDays(m0, w * 7 + d);
        if (day.isAfter(today)) continue;
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(16 + w * k + 1.2, d * k + 1.2, k - 2.4, k - 2.4), Radius.circular(k * .24));
        c.drawRRect(r, Paint()..color = heat(l[day] ?? 0));
        if (day == sel) c.drawRRect(r, _stroke(C.text, 2));
      }
    }
  }

  @override
  bool shouldRepaint(_HeatPainter o) => o.l != l || o.sel != sel;
}

// ---------- Sortie détaillée : pistes superposées ----------
class Lane {
  const Lane(this.label, this.unit, this.color, this.values, {this.dec = 0, this.area = false, this.zero = false, this.invert = false, this.text});
  final String label, unit;
  final Color color;
  final List<double?> values;
  final int dec;
  final bool area, zero, invert;
  final String Function(double)? text;
}

/// Toutes les courbes de la sortie, une piste chacune, sur le même axe de distance.
/// Un seul trait vertical les lit toutes, et suit la carte.
class Lanes extends StatelessWidget {
  const Lanes({super.key, required this.pts, required this.lanes, required this.cursor, this.laneHeight = 74});
  final List<Pt> pts;
  final List<Lane> lanes;
  final ValueNotifier<int?> cursor;
  final double laneHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final w = b.maxWidth, tot = max(1.0, pts.last.dist);
        void pick(Offset o) {
          final d = (o.dx / w).clamp(0, 1) * tot;
          var a = 0, z = pts.length - 1;
          while (a < z) {
            final m = (a + z) ~/ 2;
            pts[m].dist < d ? a = m + 1 : z = m;
          }
          cursor.value = a;
        }

        return GestureDetector(
            behavior: HitTestBehavior.opaque, onTapDown: (e) => pick(e.localPosition), onHorizontalDragUpdate: (e) => pick(e.localPosition),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final l in lanes) ...[
                ValueListenableBuilder(
                    valueListenable: cursor,
                    builder: (_, i, _) {
                      final v = l.values.whereType<double>(), x = i == null || i >= l.values.length ? (v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length) : l.values[i];
                      return Row(children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: l.color, borderRadius: BorderRadius.circular(3))),
                        const SizedBox(width: 7),
                        Text(l.label, style: T.small),
                        const Spacer(),
                        Text.rich(TextSpan(text: x == null ? '–' : l.text?.call(x) ?? fr(x, l.dec), style: T.num.copyWith(fontSize: 19), children: [TextSpan(text: ' ${l.unit}${i == null ? ' en moyenne' : ''}', style: T.small.copyWith(fontSize: 12.5))])),
                      ]);
                    }),
                const SizedBox(height: 3),
                RepaintBoundary(child: CustomPaint(size: Size(w, laneHeight), painter: _LanePainter(pts, l), foregroundPainter: _LaneCursor(pts, l, cursor))),
                const SizedBox(height: 12),
              ],
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('0', style: T.small.copyWith(fontSize: 12)), Text('${km(tot / 2)} km', style: T.small.copyWith(fontSize: 12)), Text('${km(tot)} km', style: T.small.copyWith(fontSize: 12))]),
            ]));
      });
}

({double lo, double hi}) _span(Lane l) {
  final v = l.values.whereType<double>().toList()..sort();
  if (v.isEmpty) return (lo: 0, hi: 1);
  final a = l.zero ? 0.0 : v[(v.length * .003).floor()], b = v[(v.length * .997).floor()], p = max((b - a) * .08, .5);
  return (lo: l.zero ? 0 : a - p, hi: b + p);
}

double _ly(Lane l, ({double lo, double hi}) r, double v, double h) {
  final f = ((v - r.lo) / (r.hi - r.lo)).clamp(0.0, 1.0);
  return l.invert ? f * h : h - f * h;
}

class _LanePainter extends CustomPainter {
  _LanePainter(this.p, this.l);
  final List<Pt> p;
  final Lane l;
  @override
  void paint(Canvas c, Size s) {
    final r = _span(l), tot = max(1.0, p.last.dist), n = s.width.floor(), h = s.height;
    c.drawLine(Offset(0, h), Offset(s.width, h), _grid);
    final vals = l.values.whereType<double>();
    if (vals.isEmpty) return;
    final path = Path(), area = Path()..moveTo(0, h);
    var j = 0, on = false;
    double lastX = 0;
    for (var x = 0; x <= n; x++) {
      final d = x / n * tot;
      double sum = 0;
      var k = 0;
      do {
        if (l.values[j] != null) {
          sum += l.values[j]!;
          k++;
        }
        if (j >= p.length - 1 || p[j].dist >= d) break;
        j++;
      } while (true);
      if (k == 0) {
        on = false;
        continue;
      }
      final y = _ly(l, r, sum / k, h);
      on ? path.lineTo(x.toDouble(), y) : path.moveTo(x.toDouble(), y);
      on = true;
      area.lineTo(x.toDouble(), y);
      lastX = x.toDouble();
    }
    area..lineTo(lastX, h)..close();
    c.drawPath(area, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [l.color.withValues(alpha: l.area ? .55 : .28), l.color.withValues(alpha: l.area ? .12 : .02)]).createShader(Rect.fromLTWH(0, 0, s.width, h)));
    c.drawPath(path, _stroke(l.color, 1.7));
    final m = vals.reduce((a, b) => a + b) / vals.length;
    if (!l.area) {
      for (double i = 0; i < s.width; i += 8) {
        c.drawLine(Offset(i, _ly(l, r, m, h)), Offset(i + 3.5, _ly(l, r, m, h)), Paint()..color = C.text.withValues(alpha: .4)..strokeWidth = 1);
      }
    }
  }

  @override
  bool shouldRepaint(_LanePainter o) => o.l.values != l.values;
}

class _LaneCursor extends CustomPainter {
  _LaneCursor(this.p, this.l, this.cur) : super(repaint: cur);
  final List<Pt> p;
  final Lane l;
  final ValueNotifier<int?> cur;
  @override
  void paint(Canvas c, Size s) {
    final i = cur.value;
    if (i == null || i >= p.length) return;
    final x = p[i].dist / max(1, p.last.dist) * s.width;
    c.drawLine(Offset(x, 0), Offset(x, s.height), Paint()..color = C.text..strokeWidth = 1);
    final v = i < l.values.length ? l.values[i] : null;
    if (v == null) return;
    final y = _ly(l, _span(l), v, s.height);
    c.drawCircle(Offset(x, y), 6, Paint()..color = C.card);
    c.drawCircle(Offset(x, y), 4.2, Paint()..color = l.color);
  }

  @override
  bool shouldRepaint(_LaneCursor o) => o.l != l;
}

/// Couleur de pente : descente bleue, plat vert, puis jaune, orange, rouge.
Color gradeColor(double g) => g < -3 ? C.blue : g < 2 ? C.green : g < 5 ? C.yellow : g < 8 ? C.earth : g < 12 ? C.red : const Color(0xFFB93A6B);
Color ramp(double t) {
  const k = [C.blue, C.green, C.yellow, C.earth, C.red];
  final x = t.clamp(0.0, .9999) * (k.length - 1);
  return Color.lerp(k[x.floor()], k[x.floor() + 1], x - x.floor())!;
}

/// Profil altimétrique interactif, relié à la carte par `cursor` (index dans la trace).
class ElevationChart extends StatelessWidget {
  const ElevationChart({super.key, required this.pts, required this.ele, required this.colors, required this.cursor, this.height = 130, this.readout});
  final List<Pt> pts;
  final List<double> ele;
  final List<Color> colors;
  final ValueNotifier<int?> cursor;
  final double height;
  final String Function(int)? readout;

  int _index(double d) {
    var a = 0, b = pts.length - 1;
    while (a < b) {
      final m = (a + b) ~/ 2;
      pts[m].dist < d ? a = m + 1 : b = m;
    }
    return a;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        void pick(Offset o) => cursor.value = _index((o.dx / b.maxWidth).clamp(0, 1) * pts.last.dist);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ValueListenableBuilder(
              valueListenable: cursor,
              builder: (_, i, _) => SizedBox(
                  height: 22,
                  child: Text(i == null || i >= pts.length ? 'Glisse sur le profil pour suivre la trace' : readout?.call(i) ?? '', style: T.small.copyWith(color: i == null ? C.mute : C.text), maxLines: 1, overflow: TextOverflow.ellipsis))),
          GestureDetector(
              behavior: HitTestBehavior.opaque, onTapDown: (e) => pick(e.localPosition), onHorizontalDragUpdate: (e) => pick(e.localPosition),
              child: RepaintBoundary(
                  child: CustomPaint(
                      size: Size(b.maxWidth, height), painter: _ElePainter(pts, ele, colors), foregroundPainter: _CursorPainter(pts, ele, cursor)))),
        ]);
      });
}

({double lo, double hi}) _range(List<double> e) {
  final lo = e.reduce(min), hi = e.reduce(max), pad = max(10.0, (hi - lo) * .1);
  return (lo: lo - pad, hi: max(hi + pad, lo + 60));
}

class _ElePainter extends CustomPainter {
  _ElePainter(this.p, this.e, this.col);
  final List<Pt> p;
  final List<double> e;
  final List<Color> col;
  @override
  void paint(Canvas c, Size s) {
    if (p.length < 2) return;
    final h = s.height - 18, r = _range(e), tot = max(1.0, p.last.dist), n = s.width.floor();
    double y(double v) => h - (v - r.lo) / (r.hi - r.lo) * (h - 4);
    var j = 0;
    final line = Path();
    for (var x = 0; x <= n; x++) {
      final d = x / n * tot;
      while (j < p.length - 1 && p[j].dist < d) {
        j++;
      }
      final v = y(e[j]);
      c.drawRect(Rect.fromLTWH(x.toDouble(), v, 1.6, h - v), Paint()..color = col[j].withValues(alpha: .55));
      x == 0 ? line.moveTo(0, v) : line.lineTo(x.toDouble(), v);
    }
    c.drawPath(line, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = C.stone..strokeJoin = StrokeJoin.round);
    _label(c, '${fr(e.reduce(max))} m', const Offset(0, 0));
    _label(c, '0', Offset(0, h + 4));
    _label(c, '${km(tot / 2)} km', Offset(s.width / 2, h + 4), anchor: .5);
    _label(c, '${km(tot)} km', Offset(s.width, h + 4), anchor: 1);
  }

  @override
  bool shouldRepaint(_ElePainter o) => o.p != p || o.col != col;
}

class _CursorPainter extends CustomPainter {
  _CursorPainter(this.p, this.e, this.cur) : super(repaint: cur);
  final List<Pt> p;
  final List<double> e;
  final ValueListenable<int?> cur;
  @override
  void paint(Canvas c, Size s) {
    final i = cur.value;
    if (i == null || i >= p.length) return;
    final h = s.height - 18, r = _range(e), x = p[i].dist / max(1, p.last.dist) * s.width, y = h - (e[i] - r.lo) / (r.hi - r.lo) * (h - 4);
    c.drawLine(Offset(x, 0), Offset(x, h), Paint()..color = C.text..strokeWidth = 1.2);
    c.drawCircle(Offset(x, y), 6, Paint()..color = C.yellow);
    c.drawCircle(Offset(x, y), 6, Paint()..color = C.ink..style = PaintingStyle.stroke..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_CursorPainter o) => o.p != p;
}

class ZoneBars extends StatelessWidget {
  const ZoneBars({super.key, required this.names, required this.secs});
  final List<String> names;
  final List<int> secs;
  @override
  Widget build(BuildContext context) {
    final tot = max(1, secs.fold(0, (a, b) => a + b)), top = max(1, secs.reduce(max));
    return Column(children: [
      for (var i = 0; i < secs.length; i++)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 104, child: Text('Z${i + 1} ${names[i]}', style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis)),
              Expanded(
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                          widthFactor: max(.008, secs[i] / top), child: Container(height: 14, decoration: BoxDecoration(color: ramp(i / (secs.length - 1)), borderRadius: BorderRadius.circular(5)))))),
              SizedBox(width: 92, child: Text('${mmssLong(secs[i])} · ${(secs[i] / tot * 100).round()} %', style: T.small.copyWith(color: C.text), textAlign: TextAlign.right)),
            ]))
    ]);
  }
}

String mmssLong(int s) => s >= 3600 ? '${s ~/ 3600}h${(s % 3600 ~/ 60).toString().padLeft(2, '0')}' : '${(s / 60).round()} min';

/// Séance vue comme un relief : largeur = durée, hauteur = intensité.
class StepsGraph extends StatelessWidget {
  const StepsGraph(this.steps, {super.key, this.height = 74});
  final List<WorkoutStep> steps;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final s in steps)
          Expanded(
              flex: max(1, s.seconds),
              child: Container(
                  margin: const EdgeInsets.only(right: 2), height: height * (((s.ftpHi ?? 60) - 25) / 100).clamp(.18, 1.0),
                  decoration: BoxDecoration(color: ramp((((s.ftpHi ?? 60) - 50) / 72).clamp(0, 1).toDouble()), borderRadius: BorderRadius.circular(6))))
      ]));
}
