import 'dart:math';
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import '../core/geo.dart';
import '../core/models.dart';
import '../core/routing.dart' show Spot;
import 'charts.dart';
import 'theme.dart';

enum MapStyle {
  jour('Jour', 'Clair et épuré', '© OpenStreetMap · OpenMapTiles · OpenFreeMap', Color(0xFFE8452C), Color(0xFFFFFFFF)),
  nuit('Nuit', 'Sombre, assorti à l’appli', '© OpenStreetMap · OpenMapTiles · OpenFreeMap', C.yellow, Color(0xFF0C1115)),
  velo('Vélo détaillé', 'Tous les itinéraires et reliefs, plus chargé', '© OpenStreetMap · CyclOSM', Color(0xFFD5164B), Color(0xFFFFFFFF));

  const MapStyle(this.label, this.desc, this.credit, this.line, this.casing);
  final String label, desc, credit;
  final Color line, casing;

  static MapStyle of(Map<String, dynamic> s) => values.firstWhere((x) => x.name == s['fond'], orElse: () => jour);
}

/// Données que la trace peut colorer.
enum Tint {
  plain('Trace'), grade('Pente'), speed('Vitesse'), hr('FC'), power('Puissance');

  const Tint(this.label);
  final String label;
}

/// Trace préparée pour l'affichage : altitude lissée, pente et couleurs par point.
class TrackView {
  TrackView(this.pts, this.sport) {
    ele = smoothEle(pts, window: 80);
    grade = grades(pts, ele, span: 120);
  }
  final List<Pt> pts;
  final Sport sport;
  late final List<double> ele, grade;
  final _cache = <Tint, List<Color>>{};

  bool get hasSpeed => pts.any((p) => p.speed != null) || (pts.isNotEmpty && pts.last.t > 0);
  List<Tint> get tints => [
        Tint.plain, Tint.grade,
        if (hasSpeed) Tint.speed,
        if (pts.any((p) => p.hr != null)) Tint.hr,
        if (pts.any((p) => p.power != null)) Tint.power,
      ];

  static List<double?> smooth(List<double?> v, int w) {
    final n = v.length, out = List<double?>.filled(n, null);
    double s = 0;
    var k = 0;
    for (var i = 0; i < n + w; i++) {
      if (i < n && v[i] != null) {
        s += v[i]!;
        k++;
      }
      if (i > 2 * w && v[i - 2 * w - 1] != null) {
        s -= v[i - 2 * w - 1]!;
        k--;
      }
      if (i >= w && i - w < n) out[i - w] = k == 0 ? null : s / k;
    }
    return out;
  }

  double speedAt(int i) => pts[i].speed ?? (i > 0 && pts[i].t > pts[i - 1].t ? (pts[i].dist - pts[i - 1].dist) / (pts[i].t - pts[i - 1].t) : 0);
  late final speeds = smooth([for (var i = 0; i < pts.length; i++) speedAt(i) * 3.6], 5);
  late final hrs = smooth([for (final p in pts) p.hr?.toDouble()], 4);
  late final powers = smooth([for (final p in pts) p.power?.toDouble()], 8);
  late final cads = smooth([for (final p in pts) p.cad?.toDouble()], 8);

  List<Color> colors(Tint t) => _cache.putIfAbsent(t, () {
        if (t == Tint.grade || t == Tint.plain) return [for (final g in grade) gradeColor(g)];
        final v = switch (t) { Tint.hr => hrs, Tint.power => powers, _ => speeds };
        final s = v.whereType<double>().toList()..sort();
        if (s.isEmpty) return List.filled(pts.length, C.mute);
        final lo = s[(s.length * .05).floor()], hi = s[(s.length * .95).floor()];
        return [for (final x in v) x == null ? C.mute : ramp(hi - lo < .01 ? .5 : (x - lo) / (hi - lo))];
      });

  String readout(int i) => [
        '${fr(pts[i].dist / 1000, 1)} km', '${fr(ele[i])} m', '${fr(grade[i], 1)} %',
        if (hasSpeed) sport.bike ? '${fr(speeds[i] ?? 0, 1)} km/h' : '${pace(speeds[i] ?? 0)}/km',
        if (hrs[i] != null) '${hrs[i]!.round()} bpm', if (powers[i] != null) '${powers[i]!.round()} W',
      ].join('  ·  ');

  int? nearest(LatLng l, {double within = 400}) {
    int? b;
    var bd = within;
    for (var i = 0; i < pts.length; i++) {
      if (!pts[i].hasPos) continue;
      final d = haversine(pts[i].lat!, pts[i].lon!, l.latitude, l.longitude);
      if (d < bd) {
        bd = d;
        b = i;
      }
    }
    return b;
  }

  LatLngBounds? get bounds {
    double a = 90, b = -90, c = 180, d = -180;
    var n = 0;
    for (final p in pts) {
      if (!p.hasPos) continue;
      n++;
      a = min(a, p.lat!);
      b = max(b, p.lat!);
      c = min(c, p.lon!);
      d = max(d, p.lon!);
    }
    return n < 2 ? null : LatLngBounds(southwest: LatLng(a, c), northeast: LatLng(b, d));
  }
}

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
Map<String, dynamic> _fc(List<Map<String, dynamic>> f) => {'type': 'FeatureCollection', 'features': f};
Map<String, dynamic> _line(List<List<double>> c, Map<String, dynamic> p) => {'type': 'Feature', 'properties': p, 'geometry': {'type': 'LineString', 'coordinates': c}};

/// Carte vectorielle : trace, variantes, points à glisser, curseur du profil.
class RideMap extends StatefulWidget {
  const RideMap({
    super.key, required this.style, this.view, this.tint = Tint.plain, this.others = const [], this.issues = const [], this.handles = const [], this.preview,
    this.start, this.cursor, this.onTap, this.onDrag, this.onHandleTap, this.controller, this.center, this.zoom = 12, this.fitPad = const EdgeInsets.all(36), this.loop = false, this.showMe = false,
  });
  final MapStyle style;
  final TrackView? view;
  final Tint tint;
  final List<RoutePlan> others;
  final List<Issue> issues;
  final List<Spot> handles;

  /// Trait provisoire pendant le recalcul.
  final List<Spot>? preview;
  final Spot? start;
  final ValueNotifier<int?>? cursor;
  final void Function(LatLng)? onTap;
  final void Function(int index, LatLng at, bool end)? onDrag;
  final void Function(int index)? onHandleTap;
  final RideMapController? controller;
  final Spot? center;
  final double zoom;
  final EdgeInsets fitPad;
  final bool loop, showMe;
  @override
  State<RideMap> createState() => _RideMapState();
}

class RideMapController {
  _RideMapState? _s;
  void fit() => _s?._fit();
  void move(double lat, double lon, [double zoom = 13]) => _s?._map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(lat, lon), zoom));
}

class _RideMapState extends State<RideMap> {
  static final _json = <MapStyle, String>{};
  MapLibreMapController? _map;
  String? _style;
  bool _ready = false, _busy = false, _again = false, _moved = false;
  List<Circle> _circles = [];
  int? _dragging;
  TrackView? _drawn;
  Tint? _drawnTint;
  Object? _drawnOthers, _drawnPreview;

  @override
  void initState() {
    super.initState();
    widget.controller?._s = this;
    widget.cursor?.addListener(_cursor);
    _loadStyle();
  }

  Future<void> _loadStyle() async {
    final s = _json[widget.style] ??= await rootBundle.loadString('assets/map/${widget.style.name}.json');
    if (mounted) setState(() => _style = s);
  }

  @override
  void didUpdateWidget(RideMap o) {
    super.didUpdateWidget(o);
    widget.controller?._s = this;
    if (o.cursor != widget.cursor) {
      o.cursor?.removeListener(_cursor);
      widget.cursor?.addListener(_cursor);
    }
    if (o.style != widget.style) {
      _ready = false;
      _loadStyle();
    } else {
      _sync();
    }
  }

  @override
  void dispose() {
    widget.cursor?.removeListener(_cursor);
    if (widget.controller?._s == this) widget.controller!._s = null;
    super.dispose();
  }

  Future<void> _onStyle() async {
    final m = _map;
    if (m == null || !mounted) return;
    _circles = [];
    _drawn = null;
    _drawnTint = null;
    _drawnOthers = _drawnPreview = null;
    const round = 'round';
    final cas = _hex(widget.style.casing), under = m.circleManager?.layerIds.first;
    for (final s in ['autres', 'trace', 'rouge', 'provisoire', 'curseur']) {
      await m.addGeoJsonSource(s, _fc([]));
    }
    await m.addLineLayer('autres', 'autres-l', LineLayerProperties(lineColor: _hex(widget.style.line), lineWidth: 3.5, lineOpacity: .32, lineCap: round, lineJoin: round), enableInteraction: false, belowLayerId: under);
    await m.addLineLayer('trace', 'trace-bord', LineLayerProperties(lineColor: cas, lineWidth: 9, lineOpacity: .95, lineCap: round, lineJoin: round), enableInteraction: false, belowLayerId: under);
    await m.addLineLayer('trace', 'trace-l', const LineLayerProperties(lineColor: ['get', 'c'], lineWidth: 5.2, lineCap: round, lineJoin: round), enableInteraction: false, belowLayerId: under);
    await m.addLineLayer('rouge', 'rouge-l', const LineLayerProperties(lineColor: '#D5164B', lineWidth: 8, lineCap: round, lineJoin: round), enableInteraction: false, belowLayerId: under);
    await m.addLineLayer('provisoire', 'provisoire-l', LineLayerProperties(lineColor: _hex(widget.style.line), lineWidth: 3, lineOpacity: .8, lineDasharray: const [1.5, 1.5], lineJoin: round), enableInteraction: false, belowLayerId: under);
    await m.addCircleLayer('curseur', 'curseur-c', const CircleLayerProperties(circleRadius: 8, circleColor: '#FFC93C', circleStrokeColor: '#131B22', circleStrokeWidth: 3), enableInteraction: false);
    _ready = true;
    await _sync();
    if (widget.view != null) _fit(false);
  }

  void _fit([bool anim = true]) {
    final b = widget.view?.bounds, p = widget.fitPad;
    if (b == null || _map == null) return;
    final u = CameraUpdate.newLatLngBounds(b, left: p.left, top: p.top, right: p.right, bottom: p.bottom);
    anim ? _map!.animateCamera(u, duration: const Duration(milliseconds: 500)) : _map!.moveCamera(u);
  }

  List<List<double>> _co(List<Pt> p, int a, int b) => [for (var i = a; i <= b; i++) if (p[i].hasPos) [p[i].lon!, p[i].lat!]];

  List<Map<String, dynamic>> _track(TrackView v) {
    if (widget.tint == Tint.plain) {
      final c = _co(v.pts, 0, v.pts.length - 1);
      return c.length < 2 ? [] : [_line(c, {'c': _hex(widget.style.line)})];
    }
    final col = v.colors(widget.tint), idx = [for (var i = 0; i < v.pts.length; i++) if (v.pts[i].hasPos) i], out = <Map<String, dynamic>>[];
    if (idx.length < 2) return out;
    final step = max(1, idx.length ~/ 2500), k = [for (var i = 0; i < idx.length; i += step) idx[i], if ((idx.length - 1) % step != 0) idx.last];
    String q(Color c) => _hex(Color.fromARGB(255, (c.r * 15).round() * 17, (c.g * 15).round() * 17, (c.b * 15).round() * 17));
    var seg = [[v.pts[k[0]].lon!, v.pts[k[0]].lat!]], c = q(col[k[1]]);
    for (var j = 1; j < k.length; j++) {
      final n = q(col[k[j]]), l = [v.pts[k[j]].lon!, v.pts[k[j]].lat!];
      if (n != c) {
        out.add(_line(seg, {'c': c}));
        seg = [seg.last];
        c = n;
      }
      seg.add(l);
    }
    return out..add(_line(seg, {'c': c}));
  }

  /// Pousse l'état vers la carte native. Un seul envoi à la fois ; le dernier état gagne.
  Future<void> _sync() async {
    if (!_ready || _map == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    final m = _map!;
    try {
      do {
        _again = false;
        final v = widget.view;
        if (v != _drawn || widget.tint != _drawnTint) {
          _drawn = v;
          _drawnTint = widget.tint;
          await m.setGeoJsonSource('trace', _fc(v == null ? [] : _track(v)));
          await m.setGeoJsonSource('rouge', _fc([if (v != null) for (final i in widget.issues) if (i.blocking) _line(_co(v.pts, i.from, min(i.to, v.pts.length - 1)), {})]));
        }
        if (!identical(widget.others, _drawnOthers)) {
          _drawnOthers = widget.others;
          await m.setGeoJsonSource('autres', _fc([for (final r in widget.others) _line(_co(r.pts, 0, r.pts.length - 1), {})]));
        }
        if (!identical(widget.preview, _drawnPreview)) {
          _drawnPreview = widget.preview;
          final p = widget.preview;
          await m.setGeoJsonSource('provisoire', _fc([if (p != null && p.length > 1) _line([for (final s in p) [s.lon, s.lat]], {})]));
        }
        await _handles(m);
      } while (_again && mounted);
    } catch (_) {
      // La carte peut être démontée pendant l'envoi.
    } finally {
      _busy = false;
    }
  }

  Future<void> _handles(MapLibreMapController m) async {
    final h = widget.handles.isNotEmpty ? widget.handles : [?widget.start];
    // Boucle : l'arrivée est au même endroit que le départ, un seul point suffit.
    final n = widget.loop && h.length > 2 ? h.length - 1 : h.length, drag = widget.onDrag != null;
    while (_circles.length > n) {
      await m.removeCircle(_circles.removeLast());
    }
    for (var i = 0; i < n; i++) {
      final at = LatLng(h[i].lat, h[i].lon), first = i == 0, last = i == n - 1 && !widget.loop && n > 1;
      final o = CircleOptions(
          geometry: at, circleRadius: first ? 9.5 : 8.5, circleColor: first ? '#55BE8D' : last ? '#F0694D' : '#FFFFFF', circleStrokeColor: '#131B22', circleStrokeWidth: 3, draggable: drag);
      if (i >= _circles.length) {
        _circles.add(await m.addCircle(o, {'i': i}));
      } else if (_dragging != i) {
        final cur = _circles[i].options;
        if (cur.geometry != at || cur.circleColor != o.circleColor) await m.updateCircle(_circles[i], o);
      }
    }
  }

  void _cursor() {
    final i = widget.cursor?.value, v = widget.view;
    if (!_ready || _map == null || v == null) return;
    _map!.setGeoJsonSource('curseur', _fc([
      if (i != null && i < v.pts.length && v.pts[i].hasPos)
        {'type': 'Feature', 'properties': <String, dynamic>{}, 'geometry': {'type': 'Point', 'coordinates': [v.pts[i].lon, v.pts[i].lat]}}
    ]));
  }

  void _created(MapLibreMapController c) {
    _map = c;
    c.onFeatureDrag.add((point, origin, current, delta, id, ann, type) {
      final i = _circles.indexWhere((x) => x.id == ann?.id);
      if (i < 0) return;
      final end = type == DragEventType.end;
      _dragging = end ? null : i;
      _moved = true;
      if (end) Future<void>.delayed(const Duration(milliseconds: 250), () => _moved = false);
      widget.onDrag?.call(i, current, end);
    });
    c.onCircleTapped.add((x) {
      final i = _circles.indexWhere((y) => y.id == x.id);
      if (i >= 0 && !_moved) widget.onHandleTap?.call(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_style == null) return const ColoredBox(color: C.high);
    final b = widget.view?.bounds, c = widget.center ?? widget.start;
    return Stack(children: [
      MapLibreMap(
          key: ValueKey(widget.style), styleString: _style!, onMapCreated: _created, onStyleLoadedCallback: _onStyle,
          initialCameraPosition: CameraPosition(
              target: b != null ? LatLng((b.southwest.latitude + b.northeast.latitude) / 2, (b.southwest.longitude + b.northeast.longitude) / 2) : LatLng(c?.lat ?? 46.7, c?.lon ?? 2.6),
              zoom: b != null ? 11 : c == null ? 5 : widget.zoom),
          onMapClick: (_, l) => widget.onTap?.call(l), rotateGesturesEnabled: false, tiltGesturesEnabled: false, compassEnabled: false, attributionEnabled: false,
          myLocationEnabled: widget.showMe, minMaxZoomPreference: const MinMaxZoomPreference(3, 18.5),
          annotationOrder: const [AnnotationType.circle], annotationConsumeTapEvents: const [AnnotationType.circle]),
      Positioned(
          left: 8, bottom: 8,
          child: IgnorePointer(
              child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: BoxDecoration(color: C.bg.withValues(alpha: .78), borderRadius: BorderRadius.circular(7)),
                  child: Text(widget.style.credit, style: const TextStyle(fontSize: 10.5, color: C.text))))),
    ]);
  }
}

class Legend extends StatelessWidget {
  const Legend(this.t, {super.key});
  final Tint t;
  @override
  Widget build(BuildContext context) {
    if (t == Tint.grade || t == Tint.plain) {
      return Wrap(spacing: 12, runSpacing: 4, children: [
        for (final (v, l) in const [(-5.0, 'descente'), (0.0, '< 2 %'), (3.0, '2 à 5'), (6.0, '5 à 8'), (10.0, '8 à 12'), (14.0, '> 12')])
          Row(mainAxisSize: MainAxisSize.min, children: [Container(width: 11, height: 11, decoration: BoxDecoration(color: gradeColor(v), borderRadius: BorderRadius.circular(3))), const SizedBox(width: 5), Text(l, style: T.small.copyWith(fontSize: 12.5))])
      ]);
    }
    return Row(children: [
      Text('Bas', style: T.small.copyWith(fontSize: 12.5)),
      const SizedBox(width: 8),
      Expanded(child: Container(height: 8, decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: LinearGradient(colors: [for (var i = 0; i < 5; i++) ramp(i / 4)])))),
      const SizedBox(width: 8),
      Text('Haut', style: T.small.copyWith(fontSize: 12.5)),
    ]);
  }
}
