import 'dart:async';
import 'dart:math';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import '../core/geo.dart';
import '../core/models.dart';
import '../core/routing.dart' hide Router;
import '../services/app_state.dart';
import '../services/zones.dart';
import 'charts.dart';
import 'export.dart';
import 'ridemap.dart';
import 'theme.dart';

enum _Mode { loop, points, favs }

class MapPage extends StatefulWidget {
  const MapPage({super.key});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final map = RideMapController(), cursor = ValueNotifier<int?>(null);
  Sport sport = Sport.road;
  _Mode mode = _Mode.loop;
  Tint tint = Tint.plain;
  bool byTime = false, busy = false, open = true, anyGain = true, located = false;
  double kmT = 40, minT = 90, gainT = 400, prog = 0;
  double? bearing;
  int seed = DateTime.now().millisecond, sel = 0, job = 0;
  String? error;
  Spot? start;

  /// Points de passage du parcours affiché, modifiables au doigt.
  List<Spot> via = [];
  List<List<Spot>> undo = [];
  List<Spot>? preview, pending;
  int? picked;
  bool routing = false, dragging = false;
  List<RoutePlan> results = [];
  List<RoutePlan> others = const [];
  Session? forSession;
  TrackView? view;
  AppState? app;

  RoutePlan? get plan => sel < results.length ? results[sel] : null;
  bool get isLoop => via.length > 2 && haversine(via.first.lat, via.first.lon, via.last.lat, via.last.lon) < 60;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (app == null) {
      app = AppScope.of(context);
      start = app!.pos;
      app!.openMap.addListener(_incoming);
      app!.zones.addListener(_zone);
      WidgetsBinding.instance.addPostFrameCallback((_) => _incoming());
    }
  }

  void _zone() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    app?.openMap.removeListener(_incoming);
    app?.zones.removeListener(_zone);
    cursor.dispose();
    super.dispose();
  }

  /// Une séance arrive du coach ou du calendrier : la boucle se cherche toute seule.
  void _incoming() {
    final r = app!.openMap.value;
    if (r == null || !mounted) return;
    app!.openMap.value = null;
    setState(() {
      forSession = r.session;
      mode = _Mode.loop;
      if (r.route != null) {
        sport = r.route!.sport;
        _show([r.route!]);
      } else if (r.session != null) {
        sport = r.session!.sport;
        byTime = false;
        kmT = (r.session!.distanceKm ?? 30).clamp(_kmMin, _kmMax);
        _clear();
      }
    });
    if (r.route == null && r.session != null) _generate();
  }

  void _clear() {
    job++;
    results = [];
    others = const [];
    view = null;
    via = [];
    undo = [];
    preview = pending = null;
    picked = null;
    error = null;
    cursor.value = null;
  }

  double get _kmMin => sport.bike ? 5 : 2;
  double get _kmMax => sport == Sport.road ? 200 : sport == Sport.mtb ? 80 : 40;
  double get _speed => app!.speeds()[sport] ?? sport.defaultKmh;
  double get _km => byTime ? minT / 60 * _speed : kmT;

  void _show(List<RoutePlan> l) {
    results = [...l];
    _select(0);
  }

  void _select(int i) {
    sel = i;
    cursor.value = null;
    picked = null;
    undo = [];
    preview = pending = null;
    final r = results[i];
    others = [for (final (k, x) in results.indexed) if (k != i) x];
    view = TrackView(r.pts, r.sport);
    via = _snap(r);
    open = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => map.fit());
  }

  /// Points de passage ramenés sur la trace. Un parcours importé n'en a pas : on en pose quelques-uns.
  List<Spot> _snap(RoutePlan r) {
    if (r.pts.length < 2) return [];
    Spot at(int i) => (lat: r.pts[i].lat!, lon: r.pts[i].lon!);
    if (r.via.length < 2) {
      final n = (r.distance / 6000).ceil().clamp(2, 14), out = <Spot>[];
      var j = 0;
      for (var k = 0; k <= n; k++) {
        while (j < r.pts.length - 1 && r.pts[j].dist < r.distance * k / n) {
          j++;
        }
        out.add(at(k == n ? r.pts.length - 1 : j));
      }
      return out;
    }
    final idx = _viaIdx(r.pts, r.via);
    return [for (final i in idx) at(i)];
  }

  /// Index de chaque point de passage dans la trace, en ordre croissant.
  List<int> _viaIdx(List<Pt> p, List<Spot> v) {
    final out = <int>[0];
    var from = 0;
    for (var k = 1; k < v.length - 1; k++) {
      var best = from;
      double bd = double.infinity;
      for (var i = from; i < p.length; i++) {
        final d = haversine(p[i].lat!, p[i].lon!, v[k].lat, v[k].lon);
        if (d < bd - .5) {
          bd = d;
          best = i;
        }
      }
      out.add(from = best);
    }
    return out..add(p.length - 1);
  }

  Future<void> _locate() async {
    final p = await app!.locate();
    if (p == null || !mounted) return;
    setState(() {
      located = true;
      if (plan == null) start = p;
    });
    map.move(p.lat, p.lon);
  }

  Future<void> _generate() async {
    if (start == null) await _locate();
    if (start == null || !mounted) return;
    final me = ++job;
    setState(() {
      busy = true;
      error = null;
      prog = 0;
      _clear();
      job = me;
    });
    void name(List<RoutePlan> l) {
      for (final (i, r) in l.indexed) {
        r.name = 'Boucle ${sport.short.toLowerCase()} ${fr(r.distance / 1000)} km${l.length > 1 ? ' ${'ABC'[i]}' : ''}';
      }
    }

    try {
      final l = await app!.router.loops(start!, sport, _km,
          gain: anyGain ? null : gainT, bearing: bearing, seed: ++seed, cancelled: () => job != me || !mounted,
          progress: (p) => mounted && job == me ? setState(() => prog = p) : null,
          found: (r) {
            // La première boucle trouvée s'affiche tout de suite, les autres arrivent ensuite.
            if (!mounted || job != me || undo.isNotEmpty) return;
            setState(() {
              final first = results.isEmpty;
              results = [...results, r];
              name(results);
              first ? _select(0) : others = [for (final (k, x) in results.indexed) if (k != sel) x];
            });
          });
      if (!mounted || job != me || undo.isNotEmpty) return;
      // Une boucle déjà à l'écran n'est pas remplacée sous les yeux.
      if (results.isEmpty) {
        name(l);
        setState(() => _show(l));
      }
    } catch (e) {
      if (mounted && job == me && results.isEmpty) setState(() => error = e is RouteException ? e.message : 'Itinéraire impossible à calculer.');
    } finally {
      if (mounted && busy) setState(() => busy = false);
    }
  }

  // ---------- Modification en direct ----------
  void _remember() {
    undo = [...undo, via];
    if (undo.length > 30) undo = undo.sublist(1);
  }

  void _drag(int i, LatLng at, bool end) {
    if (!dragging) {
      dragging = true;
      _remember();
      HapticFeedback.selectionClick();
      setState(() => picked = null);
    }
    final p = (lat: at.latitude, lon: at.longitude), next = [...via], loop = isLoop;
    next[i] = p;
    if (loop && i == 0) next[next.length - 1] = p;
    if (end) dragging = false;
    if (end || app!.router.isLocal(next)) {
      _route(next);
    } else {
      setState(() => preview = [if (i > 0) next[i - 1] else if (loop) next[next.length - 2], p, if (i < next.length - 1) next[i + 1]]);
    }
    via = next;
  }

  /// Recalcule le parcours. Si le doigt bouge encore, seule la dernière position compte.
  Future<void> _route(List<Spot> next) async {
    if (next.length < 2) {
      setState(() {
        via = next;
        results = [];
        view = null;
      });
      return;
    }
    if (routing) {
      pending = next;
      return;
    }
    routing = true;
    busy = false;
    final me = ++job, wasSaved = plan;
    try {
      final r = await app!.router.edit(next, sport, name: 'Parcours');
      if (!mounted || job != me) return;
      r.name = wasSaved != null && wasSaved.favorite ? wasSaved.name : 'Parcours ${sport.short.toLowerCase()} ${fr(r.distance / 1000)} km';
      setState(() {
        final first = view == null;
        if (!dragging && pending == null) {
          via = r.via;
          preview = null;
        }
        results = [r];
        others = const [];
        sel = 0;
        cursor.value = null;
        view = TrackView(r.pts, sport);
        error = null;
        if (first && mode != _Mode.points) WidgetsBinding.instance.addPostFrameCallback((_) => map.fit());
      });
    } catch (e) {
      if (!mounted || job != me || dragging || pending != null) return;
      // Point impossible : on revient à la position précédente au lieu de casser le parcours.
      setState(() {
        preview = null;
        if (undo.isNotEmpty) {
          via = undo.last;
          undo = undo.sublist(0, undo.length - 1);
        }
      });
      toast(context, e is RouteException ? e.message : 'Itinéraire impossible à calculer.');
    } finally {
      routing = false;
      final n = pending;
      pending = null;
      if (n != null && mounted) unawaited(_route(n));
    }
  }

  void _undo() {
    if (undo.isEmpty) return;
    final v = undo.last;
    setState(() {
      undo = undo.sublist(0, undo.length - 1);
      via = v;
      picked = null;
    });
    _route(v);
  }

  void _removePoint(int i) {
    _remember();
    final loop = isLoop, next = [...via]..removeAt(i);
    if (loop && i == 0 && next.length > 1) next[next.length - 1] = next.first;
    setState(() {
      via = next;
      picked = null;
    });
    _route(next);
  }

  void _tap(LatLng l) {
    final p = (lat: l.latitude, lon: l.longitude);
    if (picked != null) return setState(() => picked = null);
    if (view == null || plan == null) {
      if (mode == _Mode.points) {
        _remember();
        final next = [...via, p];
        setState(() => via = next);
        _route(next);
      } else if (mode == _Mode.loop && !busy) {
        setState(() => start = p);
      }
      return;
    }
    _remember();
    final next = [...via];
    if (mode == _Mode.points && !isLoop) {
      next.add(p);
    } else {
      // Le nouveau point se glisse dans le tronçon le plus proche.
      final pts = plan!.pts, idx = _viaIdx(pts, via);
      var c = 0;
      double bd = double.infinity;
      for (var i = 0; i < pts.length; i++) {
        final d = haversine(pts[i].lat!, pts[i].lon!, p.lat, p.lon);
        if (d < bd) {
          bd = d;
          c = i;
        }
      }
      var k = 1;
      while (k < idx.length - 1 && idx[k] <= c) {
        k++;
      }
      next.insert(k, p);
    }
    HapticFeedback.selectionClick();
    setState(() {
      via = next;
      preview = null;
    });
    _route(next);
  }

  Future<void> _save(RoutePlan r) async {
    final c = TextEditingController(text: r.name);
    final n = await showDialog<String>(
        context: context,
        builder: (d) => AlertDialog(
                title: const Text('Nom du parcours'), content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.sentences), actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Annuler')),
              FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Enregistrer')),
            ]));
    if (n == null || n.isEmpty || !mounted) return;
    r
      ..name = n
      ..favorite = true;
    await app!.saveRoute(r);
    if (mounted) {
      setState(() {});
      toast(context, 'Parcours ajouté à tes favoris.');
    }
  }

  Future<void> _schedule(RoutePlan r) async {
    await app!.saveRoute(r);
    if (!mounted) return;
    // Séance proposée par le coach : un seul geste valide la sortie et son parcours.
    if (forSession != null) {
      final s = app!.sessions.where((x) => x.id == forSession!.id).firstOrNull ?? forSession!;
      s
        ..routeId = r.id
        ..distanceKm = r.distance / 1000
        ..gainM = r.gain.round();
      await app!.saveSession(s);
      if (mounted) toast(context, '« ${s.title} » prévue ${relDay(s.day).toLowerCase()} avec ce parcours.');
      return;
    }
    final t = dayOf(DateTime.now());
    final d = await sheet<DateTime>(
        context,
        Builder(
            builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Quel jour ?', style: T.h1),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [for (var i = 0; i < 14; i++) Pill(relDay(addDays(t, i)), onTap: () => Navigator.pop(c, addDays(t, i)))]),
                ])));
    if (d == null || !mounted) return;
    final mins = (r.distance / 1000 / _speed * 60).round();
    await app!.saveSession(Session(
        id: 's${DateTime.now().microsecondsSinceEpoch}', day: d, sport: r.sport, kind: r.sport == Sport.walk ? SessionKind.recovery : SessionKind.endurance, title: r.name, minutes: mins, steps: const [],
        why: '', tss: mins * .72, routeId: r.id, distanceKm: r.distance / 1000, gainM: r.gain.round()));
    if (mounted) toast(context, 'Sortie prévue : ${relDay(d).toLowerCase()}.');
  }

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), v = view, top = MediaQuery.viewPaddingOf(context).top, maxH = MediaQuery.sizeOf(context).height, style = MapStyle.of(a.settings);
    return Column(children: [
      Expanded(
        child: Stack(children: [
          Positioned.fill(
              child: RideMap(
                  style: style, view: v, tint: tint, others: others, issues: plan?.issues ?? const [], handles: via, start: via.isEmpty ? start : null, preview: preview, cursor: cursor, controller: map,
                  center: start, loop: isLoop, showMe: located, onTap: _tap, onDrag: via.isEmpty ? null : _drag, onHandleTap: (i) => setState(() => picked = i),
                  fitPad: EdgeInsets.fromLTRB(36, top + 76, 72, 44))),
          Positioned(
              top: 0, left: 0, right: 0, height: top + 8,
              child: IgnorePointer(child: ColoredBox(color: C.bg.withValues(alpha: .72)))),
          Positioned(
              top: top + 16, left: 12, right: 0,
              child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final s in Sport.values)
                      Padding(padding: const EdgeInsets.only(right: 8), child: Pill(s.short, icon: s.icon, color: s.color, bg: C.card, selected: s == sport, onTap: () => _setSport(s)))
                  ]))),
          Positioned(
              left: 12, bottom: 34,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                if (picked != null && via.length > 2) Pill('Retirer ce point', icon: Icons.delete_outline, bg: C.red, onTap: () => _removePoint(picked!)),
                if (undo.isNotEmpty) Pill('Annuler', icon: Icons.undo, bg: C.card, onTap: _undo),
              ])),
          Positioned(
              right: 12, bottom: 14,
              child: Column(children: [
                if (v != null) ...[
                  _round(Icons.landscape_outlined, tint == Tint.plain ? 'Colorer selon la pente' : 'Trace unie', () => setState(() => tint = tint == Tint.plain ? Tint.grade : Tint.plain), on: tint == Tint.grade),
                  const SizedBox(height: 10),
                  _round(Icons.zoom_out_map, 'Voir tout le parcours', map.fit),
                  const SizedBox(height: 10),
                ],
                _round(Icons.layers_outlined, 'Fond de carte', () => _layers(style)),
                const SizedBox(height: 10),
                _round(Icons.my_location, 'Ma position', _locate),
              ])),
          if (busy || (routing && !dragging)) Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 4, value: busy && prog > 0 ? prog : null, color: C.yellow)),
        ]),
      ),
      Material(
          color: C.bg,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Semantics(
                button: true, label: open ? 'Réduire le panneau' : 'Ouvrir le panneau',
                child: InkWell(
                    onTap: () => setState(() => open = !open),
                    child: SizedBox(height: 26, width: double.infinity, child: Icon(open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, color: C.mute, size: 22)))),
            if (!open && plan != null)
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Row(children: [
                    Expanded(child: Text('${km(plan!.distance)} km · ${fr(plan!.gain)} m · ${dur((plan!.distance / 1000 / _speed * 3600).round())}', style: T.h2)),
                    if (forSession != null) FilledButton(onPressed: () => _schedule(plan!), child: const Text('Valider')),
                  ])),
            if (open)
              ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxH * .42),
                  child: SingleChildScrollView(
                      key: ValueKey('${plan == null}$mode$sel'), padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: v != null && plan != null ? _result(a, plan!, v) : _form(a))),
          ])),
    ]);
  }

  void _setSport(Sport s) {
    if (s == sport) return;
    setState(() {
      sport = s;
      kmT = const {Sport.road: 40.0, Sport.mtb: 25.0, Sport.run: 8.0, Sport.trail: 10.0, Sport.walk: 6.0}[s]!;
      minT = s.bike ? 90 : 45;
      if (forSession?.sport != s) forSession = null;
      if (mode != _Mode.points) _clear();
      busy = false;
    });
    // En mode tracé, le même parcours est recalculé avec les règles du nouveau sport.
    if (mode == _Mode.points && via.length > 1) _route(via);
  }

  Widget _round(IconData i, String t, VoidCallback f, {bool on = false}) => Material(
      color: on ? C.yellow : C.card, shape: const CircleBorder(), elevation: 2, child: IconButton(tooltip: t, onPressed: f, icon: Icon(i, color: on ? C.ink : C.text), constraints: const BoxConstraints(minWidth: 48, minHeight: 48)));

  void _layers(MapStyle cur) => sheet(
      context,
      Builder(
          builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Fond de carte', style: T.h1),
                const SizedBox(height: 10),
                for (final s in MapStyle.values)
                  ListTile(
                      contentPadding: EdgeInsets.zero, title: Text(s.label, style: T.body), subtitle: Text(s.desc, style: T.small), trailing: s == cur ? const Icon(Icons.check_circle, color: C.yellow) : null,
                      onTap: () {
                        app!.saveSettings({'fond': s.name});
                        Navigator.pop(c);
                      })
              ])));

  Widget _form(AppState a) {
    const rule = {
      Sport.road: 'Uniquement du bitume autorisé aux vélos. Autoroutes, voies rapides, gravier et escaliers exclus.',
      Sport.mtb: 'Chemins, pistes et singletracks autorisés aux vélos. Grands axes évités.',
      Sport.run: 'Macadam et chemins stabilisés, praticables en chaussures de route. Grandes routes sans bas-côté exclues, chemins de terre évités.',
      Sport.trail: 'Sentiers et chemins en priorité, bitume seulement pour relier. Chaussures crantées conseillées.',
      Sport.walk: 'Sentiers, chemins et voies piétonnes. Routes sans bas-côté exclues.',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Choice(
          values: _Mode.values, value: mode, label: (m) => const {_Mode.loop: 'Où aller ?', _Mode.points: 'Tracer', _Mode.favs: 'Mes parcours'}[m]!,
          onChanged: (m) => setState(() {
                _clear();
                busy = false;
                mode = m;
              })),
      const SizedBox(height: 14),
      if (forSession != null && mode == _Mode.loop)
        Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              Icon(Icons.event_available, color: sport.color, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text('Pour « ${forSession!.title} »', style: T.body)),
              IconButton(tooltip: 'Ne plus lier à la séance', onPressed: () => setState(() => forSession = null), icon: const Icon(Icons.close, size: 20)),
            ])),
      if (mode != _Mode.favs && (start != null || via.isNotEmpty)) ZoneCard(a.zones, via.firstOrNull ?? start!),
      if (error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(error!, style: T.body.copyWith(color: C.red))),
      if (mode == _Mode.loop) ...[
        Row(children: [
          Pill('Distance', selected: !byTime, onTap: () => setState(() => byTime = false)),
          const SizedBox(width: 8),
          Pill('Durée', selected: byTime, onTap: () => setState(() => byTime = true)),
          const Spacer(),
          Text(byTime ? dur(minT.round() * 60) : '${fr(kmT)} km', style: T.h1),
        ]),
        if (byTime)
          Slider(value: minT, min: 20, max: 360, divisions: 68, onChanged: (x) => setState(() => minT = x))
        else
          Slider(value: kmT.clamp(_kmMin, _kmMax), min: _kmMin, max: _kmMax, onChanged: (x) => setState(() => kmT = x.roundToDouble())),
        FilledButton.icon(
            onPressed: busy ? null : _generate, icon: Icon(start == null ? Icons.my_location : Icons.loop), label: Text(busy ? 'Je cherche les meilleures boucles…' : start == null ? 'Partir de ma position' : 'Trouver une boucle')),
        const SizedBox(height: 10),
        Text(
            '${byTime ? 'Environ ${fr(_km)} km' : 'Environ ${dur((kmT / _speed * 3600).round())}'} à ta vitesse habituelle. ${start == null ? 'Appuie sur la carte pour choisir un autre départ.' : 'Départ : le point vert, appuie sur la carte pour le changer.'}',
            style: T.small),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text(anyGain ? 'Dénivelé : peu importe' : 'Dénivelé : ${fr(gainT)} m', style: T.body)),
          Switch(value: !anyGain, onChanged: (x) => setState(() => anyGain = !x)),
        ]),
        if (!anyGain) Slider(value: gainT, min: 0, max: sport.bike ? 3000 : 1200, divisions: 60, onChanged: (x) => setState(() => gainT = x)),
        const SizedBox(height: 6),
        Choice<double?>(
            values: const [null, 0, 45, 90, 135, 180, 225, 270, 315], value: bearing,
            label: (b) => b == null ? 'Toutes directions' : const ['Nord', 'Nord-est', 'Est', 'Sud-est', 'Sud', 'Sud-ouest', 'Ouest', 'Nord-ouest'][b ~/ 45], onChanged: (b) => setState(() => bearing = b)),
        const SizedBox(height: 14),
      ] else if (mode == _Mode.points)
        Text(via.isEmpty ? 'Appuie sur la carte : le premier point est le départ, les suivants prolongent le parcours.' : 'Appuie encore pour ajouter le point suivant.', style: T.body)
      else if (a.routes.isEmpty)
        const Text('Aucun parcours enregistré. Trouve ou trace un parcours, puis touche « Garder ».', style: T.body)
      else
        for (final r in a.routes)
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                  pad: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  onTap: () => setState(() {
                        sport = r.sport;
                        _show([r]);
                      }),
                  child: Row(children: [
                    SportDot(r.sport, size: 40),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(r.name, style: T.h2.copyWith(fontSize: 19), maxLines: 1, overflow: TextOverflow.ellipsis), Text('${km(r.distance)} km · D+ ${fr(r.gain)} m', style: T.small)])),
                    IconButton(
                        tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline, color: C.mute),
                        onPressed: () async {
                          if (await confirm(context, 'Supprimer ce parcours ?', '« ${r.name} » disparaîtra de tes parcours.', 'Supprimer')) a.deleteRoute(r);
                        }),
                  ]))),
      if (mode != _Mode.favs) ...[const SizedBox(height: 10), Text(rule[sport]!, style: T.small)],
    ]);
  }

  Widget _result(AppState a, RoutePlan r, TrackView v) {
    final saved = a.routes.any((x) => x.id == r.id && x.favorite), warn = r.issues.where((i) => !i.blocking).fold(0.0, (s, i) => s + i.meters);
    final reasons = <String, double>{};
    for (final i in r.issues.where((i) => i.blocking)) {
      reasons.update(i.reason, (x) => x + i.meters, ifAbsent: () => i.meters);
    }
    final tot = r.surfaces.values.fold(0.0, (x, y) => x + y);
    const sc = {'Revêtu': C.blue, 'Route (revêtement non renseigné)': Color(0xFF8FA3B5), 'Non revêtu': C.earth, 'Chemin': C.yellow, 'Sentier': C.green};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(r.name, style: T.h2, maxLines: 1, overflow: TextOverflow.ellipsis)),
        IconButton(tooltip: 'Fermer ce parcours', icon: const Icon(Icons.close), onPressed: () => setState(() {
              _clear();
              busy = false;
            })),
      ]),
      if (results.length > 1) ...[
        Choice(values: [for (var i = 0; i < results.length; i++) i], value: sel, label: (i) => '${'ABC'[min(i, 2)]} · ${fr(results[i].distance / 1000)} km · ${fr(results[i].gain)} m', onChanged: (i) => setState(() => _select(i))),
        const SizedBox(height: 14),
      ],
      StatGrid([
        Stat('Distance', km(r.distance), unit: 'km'), Stat('Dénivelé', fr(r.gain), unit: 'm'), Stat('Durée estimée', dur((r.distance / 1000 / _speed * 3600).round())),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(flex: 3, child: FilledButton.icon(onPressed: () => _schedule(r), icon: const Icon(Icons.event_available), label: Text(forSession != null ? 'Valider la sortie' : 'Prévoir'))),
        const SizedBox(width: 8),
        IconButton.outlined(tooltip: 'Envoyer vers le compteur', onPressed: () => exportSheet(context, route: r, session: forSession), icon: const Icon(Icons.ios_share), constraints: const BoxConstraints(minWidth: 52, minHeight: 50)),
        const SizedBox(width: 8),
        IconButton.outlined(
            tooltip: saved ? 'Déjà dans tes parcours' : 'Garder ce parcours', onPressed: () => saved ? toast(context, 'Déjà dans tes parcours.') : _save(r),
            icon: Icon(saved ? Icons.star : Icons.star_border, color: C.yellow), constraints: const BoxConstraints(minWidth: 52, minHeight: 50)),
      ]),
      const SizedBox(height: 10),
      const Text('Glisse un point pour dévier le parcours, ou appuie n’importe où pour passer par là.', style: T.small),
      const SizedBox(height: 12),
      ElevationChart(pts: r.pts, ele: v.ele, colors: v.colors(Tint.grade), cursor: cursor, height: 96, readout: v.readout),
      const SizedBox(height: 8),
      const Legend(Tint.grade),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(r.imported ? Icons.info_outline : r.compliant ? Icons.verified_outlined : Icons.warning_amber, color: r.imported ? C.mute : r.compliant ? C.green : C.red, size: 21),
        const SizedBox(width: 9),
        Expanded(
            child: Text(
                r.imported
                    ? 'Parcours importé : revêtement et accès non vérifiés. Déplace un point pour le recalculer selon les règles.'
                    : r.compliant
                        ? 'Vérifié tronçon par tronçon, règles « ${r.sport.label.toLowerCase()} »${warn > 100 ? '. ${fr(warn)} m à surveiller : ${{for (final i in r.issues) i.reason.toLowerCase()}.join(', ')}' : ''}.'
                        : 'Non conforme, en rouge sur la carte : ${reasons.entries.map((e) => '${e.key.toLowerCase()} (${fr(e.value)} m)').join(', ')}.',
                style: T.body)),
      ]),
      if (tot > 0) ...[
        const SizedBox(height: 12),
        ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Row(children: [for (final e in r.surfaces.entries) if (e.value > 0) Expanded(flex: (e.value / tot * 1000).round() + 1, child: Container(height: 10, color: sc[e.key] ?? C.mute))])),
        const SizedBox(height: 8),
        Wrap(spacing: 14, runSpacing: 4, children: [
          for (final e in r.surfaces.entries)
            if (e.value / tot >= .01)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 11, height: 11, decoration: BoxDecoration(color: sc[e.key] ?? C.mute, borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 6),
                Text('${e.key} ${(e.value / tot * 100).round()} %', style: T.small.copyWith(fontSize: 12.5)),
              ])
        ]),
      ],
      if (mode == _Mode.loop && !r.imported && !saved) TextButton(onPressed: busy ? null : _generate, child: Text(busy ? 'Je cherche d’autres boucles…' : 'Autres propositions')),
      ZoneCard(a.zones, via.firstOrNull ?? (lat: r.pts.first.lat!, lon: r.pts.first.lon!)),
    ]);
  }
}

/// Proposition de télécharger la zone, pour des itinéraires instantanés et hors ligne.
class ZoneCard extends StatelessWidget {
  const ZoneCard(this.z, this.at, {super.key});
  final Zones z;
  final Spot at;
  static const mb = {'E0_N50': 80, 'E0_N45': 129, 'E0_N40': 121, 'E5_N40': 70, 'E5_N45': 255, 'E5_N50': 183, 'W5_N40': 93, 'W5_N45': 65, 'W5_N50': 140};
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: z,
      builder: (_, _) {
        final t = Zones.tileOf(at.lat, at.lon);
        if (z.ready.contains(t)) return const SizedBox();
        final on = z.loading == t;
        return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Panel(
                color: C.high, pad: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Itinéraires instantanés', style: T.h2),
                  const SizedBox(height: 4),
                  Text(
                      on
                          ? 'Téléchargement de « ${Zones.label(t)} », ${(z.progress * 100).round()} %'
                          : z.error ?? 'Télécharge « ${Zones.label(t)} »${mb[t] == null ? '' : ' (${mb[t]} Mo)'} une seule fois : le parcours suit ton doigt en direct, même sans réseau.',
                      style: T.small.copyWith(color: C.text)),
                  const SizedBox(height: 10),
                  if (on) ...[
                    LinearProgressIndicator(value: z.progress, minHeight: 7, borderRadius: BorderRadius.circular(4), backgroundColor: C.line),
                    TextButton(onPressed: z.cancel, child: const Text('Mettre en pause')),
                  ] else
                    FilledButton(onPressed: z.loading != null ? null : () => z.download(t), child: Text(z.loading != null ? 'Un autre téléchargement est en cours' : 'Télécharger')),
                ])));
      });
}
