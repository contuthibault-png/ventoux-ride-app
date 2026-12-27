import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Split;
import 'package:url_launcher/url_launcher.dart';
import '../core/analytics.dart';
import '../core/geo.dart';
import '../core/metrics.dart';
import '../core/models.dart';
import '../core/routing.dart' show Spot;
import '../services/app_state.dart';
import 'charts.dart';
import 'theme.dart';
import 'performance.dart';
import 'ridemap.dart';

Future<void> pickAndImport(BuildContext context) async {
  final app = AppScope.read(context);
  final List<PlatformFile> l;
  try {
    l = await FilePicker.pickFiles(dialogTitle: 'Fichiers .fit, .gpx, .tcx ou archive .zip');
  } catch (_) {
    if (context.mounted) toast(context, 'Impossible d’ouvrir le sélecteur de fichiers.');
    return;
  }
  final f = [for (final x in l) if (x.path case final p?) (name: x.name, path: p)];
  if (f.isEmpty) return;
  final r = await app.importFiles(f);
  if (context.mounted) toast(context, '$r');
}

class ActivitiesPage extends StatefulWidget {
  const ActivitiesPage({super.key});
  @override
  State<ActivitiesPage> createState() => _ActivitiesPageState();
}

class _ActivitiesPageState extends State<ActivitiesPage> {
  Sport? only;
  bool perf = true;
  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), l = a.acts.where((x) => only == null || x.sport == only).toList();
    return CustomScrollView(slivers: [
      SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
          sliver: SliverList.list(children: [
            Row(children: [
              const Expanded(child: Text('Mes stats', style: T.h1)),
              if (a.stravaOn || a.icuOn) IconButton(tooltip: 'Synchroniser', onPressed: a.syncing ? null : () async {
                if (a.icuOn) await a.syncIcu();
                if (a.stravaOn) await a.syncStrava();
              }, icon: const Icon(Icons.sync)),
              FilledButton.icon(onPressed: a.importProgress != null ? null : () => pickAndImport(context), icon: const Icon(Icons.file_download_outlined), label: const Text('Importer')),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Pill('Performance', icon: Icons.insights, selected: perf, onTap: () => setState(() => perf = true))),
              const SizedBox(width: 8),
              Expanded(child: Pill('Sorties', icon: Icons.list, selected: !perf, onTap: () => setState(() => perf = false))),
            ]),
            const SizedBox(height: 14),
            if (perf) const PerformanceView() else Choice<Sport?>(values: const [null, ...Sport.values], value: only, label: (s) => s?.short ?? 'Tout', color: (s) => s?.color ?? C.yellow, onChanged: (s) => setState(() => only = s)),
          ])),
      if (perf)
        const SliverToBoxAdapter()
      else if (l.isEmpty)
        const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(28), child: Text('Aucune sortie ici. Importe un fichier .fit d’iGPSPORT, un .gpx, un .tcx ou ton archive Strava.', style: T.body, textAlign: TextAlign.center)))
      else
        SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
            sliver: SliverList.builder(
                itemCount: l.length,
                itemBuilder: (_, i) {
                  final x = l[i], head = i == 0 || l[i - 1].day.month != x.day.month || l[i - 1].day.year != x.day.year;
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (head) Padding(padding: const EdgeInsets.only(top: 12, bottom: 10), child: Text(_month(x.day), style: T.h2.copyWith(color: C.mute))),
                    Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Panel(
                            pad: const EdgeInsets.all(14), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityPage(x.id))),
                            child: Row(children: [
                              SportDot(x.sport),
                              const SizedBox(width: 13),
                              Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(x.name, style: T.h2.copyWith(fontSize: 19), maxLines: 1, overflow: TextOverflow.ellipsis),
                                const SizedBox(height: 3),
                                Text('${shortWd(x.day)} ${x.day.day} · ${km(x.distance)} km · ${dur(x.moving)}${x.gain > 20 ? ' · ${fr(x.gain)} m' : ''}', style: T.small),
                              ])),
                              Column(children: [Text(fr(x.tss), style: T.num.copyWith(fontSize: 22)), const Text('TSS', style: T.small)]),
                            ]))),
                  ]);
                })),
    ]);
  }

  String _month(DateTime d) {
    final s = longDay(d).split(' ').last;
    return cap('$s${d.year == DateTime.now().year ? '' : ' ${d.year}'}');
  }
}

class ActivityPage extends StatefulWidget {
  const ActivityPage(this.id, {super.key});
  final String id;
  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  final cursor = ValueNotifier<int?>(null), map = RideMapController();
  TrackView? v;
  Tint tint = Tint.plain;
  String? err;
  bool loading = true;
  Activity? _last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final a = AppScope.read(context), x = a.acts.where((x) => x.id == widget.id).firstOrNull;
    if (x == null) return;
    try {
      final p = await a.trackOf(x);
      if (!mounted) return;
      setState(() {
        v = p.length > 5 ? TrackView(p, x.sport) : null;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          err = 'Trace indisponible : $e';
          loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    cursor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), x = app.acts.where((x) => x.id == widget.id).firstOrNull ?? _last;
    if (x == null) return const Scaffold();
    _last = x;
    final t = v, b = t?.bounds, style = MapStyle.of(app.settings);
    final climbs = t == null ? <Climb>[] : (findClimbs(t.pts, t.ele)..sort((p, q) => q.gain.compareTo(p.gain)));
    final foot = !x.sport.bike, ftp = app.ftp;
    final sp = t == null ? <Split>[] : splits(t.pts, t.ele, x.distance > 60000 ? 10000 : x.distance > 15000 ? 5000 : 1000);
    const gap = SizedBox(height: 14);
    return Scaffold(
        appBar: AppBar(title: Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis), actions: [
          PopupMenuButton<String>(
              color: C.high, tooltip: 'Plus d’actions',
              onSelected: (k) async {
                if (k == 'del') {
                  if (await confirm(context, 'Supprimer cette sortie ?', 'Elle disparaîtra de Ventoux Ride et de tes statistiques. Rien ne change sur Strava ni iGPSPORT.', 'Supprimer') && context.mounted) {
                    Navigator.pop(context);
                    app.deleteActivity(x);
                  }
                } else if (k == 'route' && t != null) {
                  final p = [for (final i in simplifyIdx(t.pts.where((q) => q.hasPos).toList(), 3)) t.pts.where((q) => q.hasPos).toList()[i]];
                  await app.saveRoute(RoutePlan(id: 'r${DateTime.now().microsecondsSinceEpoch}', name: x.name, sport: x.sport, pts: [for (final q in p) Pt(lat: q.lat, lon: q.lon, ele: q.ele, dist: q.dist)], distance: x.distance, gain: x.gain, imported: true, favorite: true));
                  if (context.mounted) toast(context, 'Ajouté à tes parcours favoris.');
                } else {
                  await app.setSport(x, Sport.values.byName(k));
                  _load();
                }
              },
              itemBuilder: (_) => [
                    if (b != null) const PopupMenuItem(value: 'route', child: Text('Garder comme parcours favori')),
                    for (final s in Sport.values) if (s != x.sport) PopupMenuItem(value: s.name, child: Text('C’était : ${s.label.toLowerCase()}')),
                    const PopupMenuItem(value: 'del', child: Text('Supprimer', style: TextStyle(color: C.red))),
                  ])
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
          Text('${relDay(x.day)} à ${x.start.toLocal().hour} h ${x.start.toLocal().minute.toString().padLeft(2, '0')} · ${x.sport.label} · ${[for (final s in x.sources) s.label].join(' + ')}', style: T.small),
          gap,
          if (loading) const SizedBox(height: 260, child: Center(child: CircularProgressIndicator())),
          if (b != null)
            ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: SizedBox(
                    height: 300,
                    child: Stack(children: [
                      RideMap(style: style, view: t, tint: tint, cursor: cursor, controller: map, start: _first(t!), fitPad: const EdgeInsets.all(26), onTap: (l) => cursor.value = t.nearest(l, within: 1500)),
                      Positioned(
                          right: 10, top: 10,
                          child: Material(
                              color: C.card, shape: const CircleBorder(),
                              child: IconButton(tooltip: 'Plein écran', icon: const Icon(Icons.fullscreen), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _FullMap(x.name, t, tint, cursor)))))),
                    ]))),
          if (t != null) ...[
            if (b != null) ...[
              gap,
              Choice(values: t.tints, value: tint, label: (k) => k == Tint.speed && foot ? 'Allure' : k.label, onChanged: (k) => setState(() => tint = k)),
              if (tint != Tint.plain) ...[const SizedBox(height: 10), Legend(tint)],
            ],
            const SizedBox(height: 18),
            Panel(pad: const EdgeInsets.fromLTRB(16, 16, 16, 12), child: Lanes(pts: t.pts, lanes: lanesOf(t), cursor: cursor)),
          ],
          if (err != null) Text(err!, style: T.small),
          const SizedBox(height: 20),
          Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            StatGrid([
              Stat('Distance', km(x.distance), unit: 'km'), Stat('En mouvement', dur(x.moving)), Stat('Dénivelé', fr(x.gain), unit: 'm'),
              if (foot) Stat('Allure', pace(x.kmh), unit: '/km') else Stat('Vitesse', fr(x.kmh, 1), unit: 'km/h'),
              Stat('Charge', fr(x.tss), unit: 'TSS'),
              if (x.intensity != null) Stat('Intensité (IF)', fr(x.intensity!, 2)),
              if (x.avgHr != null) Stat('FC moyenne', '${x.avgHr}', unit: 'bpm'),
              if (x.maxHr != null) Stat('FC max', '${x.maxHr}', unit: 'bpm'),
              if (x.avgPower != null) Stat('Puissance moy.', '${x.avgPower}', unit: 'W'),
              if (x.np != null) Stat('Normalisée (NP)', '${x.np}', unit: 'W'),
              if (x.np != null) Stat('NP par kilo', fr(x.np! / app.athlete.weight, 2), unit: 'W/kg'),
              if (x.vam != null) Stat('VAM', fr(x.vam!), unit: 'm/h'),
              if (x.ef != null) Stat(x.np == null ? 'Efficacité (est.)' : 'Efficacité', fr(x.ef!, 2), unit: 'W/bpm'),
              if (x.decoupling != null) Stat(x.decouplingEstimated ? 'Dérive (estimée)' : 'Dérive cardiaque', fr(x.decoupling!, 1), unit: '%'),
              if (x.avgCad != null) Stat('Cadence', '${x.avgCad}', unit: foot ? 'pas' : 'tr/min'),
              if (x.kcal != null) Stat('Énergie', fr(x.kcal!), unit: 'kcal'),
            ]),
            const SizedBox(height: 14),
            Text('Charge calculée avec : ${x.tssMethod.toLowerCase()}.${foot ? ' Elle compte dans ta fatigue et ta forme globale, pas dans tes statistiques vélo.' : ''}', style: T.small),
          ])),
          if (x.powerZones.isNotEmpty) ...[
            const SizedBox(height: 22), Text('Zones de puissance${ftp == null ? '' : ' (FTP ${fr(ftp)} W)'}', style: T.h2), const SizedBox(height: 8), ZoneBars(names: powerZoneNames, secs: x.powerZones),
          ],
          if (x.hrZones.isNotEmpty) ...[
            const SizedBox(height: 22), Text('Zones cardiaques (seuil ${app.athlete.lt} bpm)', style: T.h2), const SizedBox(height: 8), ZoneBars(names: hrZoneNames, secs: x.hrZones),
          ],
          if (x.bests.isNotEmpty) ...[
            const SizedBox(height: 22), const Text('Meilleurs efforts', style: T.h2), const SizedBox(height: 12),
            StatGrid([for (final e in x.bests.entries) if (const [5, 30, 60, 300, 1200, 3600].contains(e.key)) Stat(shortDur(e.key), fr(e.value), unit: 'W')]),
          ],
          if (sp.length > 1) ...[const SizedBox(height: 22), const Text('Par tranche', style: T.h2), const SizedBox(height: 8), _Splits(sp, foot, cursor)],
          if (climbs.isNotEmpty) ...[
            const SizedBox(height: 22), const Text('Montées', style: T.h2), const SizedBox(height: 8),
            for (final c in climbs.take(6))
              InkWell(
                  onTap: () => cursor.value = c.to,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(children: [
                        Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: gradeColor(c.grade), borderRadius: BorderRadius.circular(10)), child: Text(c.category, style: T.num.copyWith(color: C.ink, fontSize: 16))),
                        const SizedBox(width: 12),
                        Expanded(child: Text('${fr(c.length / 1000, 1)} km à ${fr(c.grade, 1)} %, +${fr(c.gain)} m', style: T.body)),
                        if (c.vam != null) Text('${fr(c.vam!)} m/h', style: T.small),
                      ]))),
          ],
          if (x.stravaId != null && x.sources.contains(Source.stravaApi))
            Padding(
                padding: const EdgeInsets.only(top: 18),
                child: TextButton(onPressed: () => launchUrl(Uri.parse('https://www.strava.com/activities/${x.stravaId}'), mode: LaunchMode.externalApplication), child: const Text('Voir sur Strava'))),
        ]));
  }
}

Spot? _first(TrackView t) => t.pts.where((p) => p.hasPos).map((p) => (lat: p.lat!, lon: p.lon!)).firstOrNull;

/// Pistes disponibles pour une sortie : altitude, puis puissance, cardio, vitesse, cadence.
List<Lane> lanesOf(TrackView t) => [
      if (t.pts.any((p) => p.ele != null)) Lane('Altitude', 'm', const Color(0xFFB9AE97), t.ele, area: true),
      if (t.pts.any((p) => p.power != null)) Lane('Puissance', 'W', C.yellow, t.powers, zero: true),
      if (t.pts.any((p) => p.hr != null)) Lane('Fréquence cardiaque', 'bpm', C.red, t.hrs),
      if (t.hasSpeed)
        t.sport.bike
            ? Lane('Vitesse', 'km/h', C.blue, t.speeds, dec: 1, zero: true)
            : Lane('Allure', '/km', C.blue, t.speeds, zero: true, text: (v) => v < 1 ? '–' : pace(v)),
      if (t.pts.any((p) => (p.cad ?? 0) > 0)) Lane('Cadence', t.sport.bike ? 'tr/min' : 'pas', C.green, t.cads, zero: true),
    ];

class _Splits extends StatelessWidget {
  const _Splits(this.l, this.foot, this.cursor);
  final List<Split> l;
  final bool foot;
  final ValueNotifier<int?> cursor;
  @override
  Widget build(BuildContext context) {
    final top = l.map((s) => s.kmh).reduce((a, b) => a > b ? a : b);
    return Panel(
        pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(children: [
          for (final s in l)
            InkWell(
                onTap: () => cursor.value = s.to,
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(children: [
                      SizedBox(width: 62, child: Text('${km(l.first == s ? s.dist : l.takeWhile((x) => x != s).fold(s.dist, (a, x) => a + x.dist))} km', style: T.small)),
                      Expanded(
                          child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(widthFactor: (s.kmh / top).clamp(.05, 1), child: Container(height: 16, decoration: BoxDecoration(color: C.blue.withValues(alpha: .75), borderRadius: BorderRadius.circular(4)))))),
                      const SizedBox(width: 10),
                      SizedBox(width: 72, child: Text(foot ? '${pace(s.kmh)}/km' : '${fr(s.kmh, 1)} km/h', style: T.small.copyWith(color: C.text), textAlign: TextAlign.right)),
                      SizedBox(width: 58, child: Text(s.power != null ? '${s.power} W' : s.hr != null ? '${s.hr} bpm' : '+${fr(s.gain)} m', style: T.small, textAlign: TextAlign.right)),
                    ])))
        ]));
  }
}

class _FullMap extends StatefulWidget {
  const _FullMap(this.name, this.view, this.tint, this.cursor);
  final String name;
  final TrackView view;
  final Tint tint;
  final ValueNotifier<int?> cursor;
  @override
  State<_FullMap> createState() => _FullMapState();
}

class _FullMapState extends State<_FullMap> {
  late Tint tint = widget.tint;
  @override
  Widget build(BuildContext context) {
    final t = widget.view, l = lanesOf(t);
    return Scaffold(
        appBar: AppBar(title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: Column(children: [
          Expanded(child: RideMap(style: MapStyle.of(AppScope.of(context).settings), view: t, tint: tint, cursor: widget.cursor, start: _first(t), onTap: (p) => widget.cursor.value = t.nearest(p, within: 1500))),
          SafeArea(
              top: false,
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Choice(values: t.tints, value: tint, label: (k) => k.label, onChanged: (k) => setState(() => tint = k)),
                    const SizedBox(height: 12),
                    if (l.isNotEmpty) Lanes(pts: t.pts, lanes: l.take(2).toList(), cursor: widget.cursor, laneHeight: 58),
                  ]))),
        ]));
  }
}
