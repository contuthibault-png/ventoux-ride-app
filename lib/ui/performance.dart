import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../core/analytics.dart';
import '../core/models.dart';
import '../services/app_state.dart';
import 'activities.dart';
import 'charts.dart';
import 'theme.dart';

/// Tableau de bord vélo : une période, un filtre, tous les graphiques suivent.
class PerformanceView extends StatefulWidget {
  const PerformanceView({super.key});
  @override
  State<PerformanceView> createState() => _PerformanceViewState();
}

class _PerformanceViewState extends State<PerformanceView> {
  Period per = Period.m3;
  Sport? only;
  Measure meas = Measure.km;
  (Object, List<Best>, List<Best>, List<(DateTime, double)>)? _memo;

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), now = DateTime.now();
    final bikes = [for (final x in a.acts) if (x.sport.bike && (only == null || x.sport == only)) x];
    bool within(Activity x, int from, int to) {
      final d = daysBetween(x.day, now);
      return d >= from && d < to;
    }

    final cur = bikes.where((x) => within(x, 0, per.days)).toList(), prev = bikes.where((x) => within(x, per.days, per.days * 2)).toList();
    if (a.acts.isEmpty) {
      return const Padding(padding: EdgeInsets.all(28), child: Text('Importe tes sorties : ta courbe de puissance, ton volume et ta progression s’afficheront ici.', style: T.body, textAlign: TextAlign.center));
    }
    final first = a.acts.map((x) => x.day).reduce((x, y) => x.isBefore(y) ? x : y), span = daysBetween(first, now) ~/ 7 + 1;
    final weeks = min(max(8, min(per.days ~/ 7, span)), 53);
    final key = Object.hash(a.acts.length, a.load.lastOrNull?.ctl, per, only, a.athlete.ftp);
    if (_memo?.$1 != key) _memo = (key, powerCurve(cur), per == Period.all ? <Best>[] : powerCurve(prev), ftpTrend(bikes, now, min(weeks, 40)));
    final (_, curve, old, ftps) = _memo!;
    final ftp = a.ftp, delta = ftps.length > 1 ? ftps.last.$2 - ftps.first.$2 : null, split = intensitySplit(cur), tot = split.easy + split.mid + split.hard;
    final ef = [for (final x in cur.reversed) if (x.ef != null && x.moving > 2400) x], efp = [for (final x in ef) (x.start.toLocal(), x.ef!)];
    final tl = trend([for (final p in efp) (p.$1.millisecondsSinceEpoch / 864e5, p.$2)]);
    final loadBy = {for (final d in a.load) d.day: d.tss};

    Widget title(String t, [String? s]) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: T.h2), if (s != null) Text(s, style: T.small)]));

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Choice(values: Period.values, value: per, label: (p) => p.label, onChanged: (p) => setState(() => per = p)),
      const SizedBox(height: 8),
      Choice<Sport?>(values: const [null, Sport.road, Sport.mtb], value: only, label: (s) => s?.short ?? 'Route + VTT', color: (s) => s?.color ?? C.stone, onChanged: (s) => setState(() => only = s)),
      const SizedBox(height: 18),
      Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(ftp == null ? '–' : fr(ftp), style: T.num.copyWith(fontSize: 66, fontWeight: FontWeight.w700)),
          Padding(padding: const EdgeInsets.only(left: 6, bottom: 9), child: Text('W', style: T.num.copyWith(fontSize: 26, color: C.mute))),
          const Spacer(),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(ftp == null ? '–' : '${fr(ftp / a.athlete.weight, 2)} W/kg', style: T.num.copyWith(fontSize: 26)),
            const SizedBox(height: 4),
            if (delta != null)
              Row(children: [
                Icon(delta >= 0 ? Icons.trending_up : Icons.trending_down, size: 18, color: delta >= 0 ? C.green : C.red),
                const SizedBox(width: 5),
                Text('${signed(delta)} W sur la période', style: T.small.copyWith(color: C.text)),
              ]),
          ]),
        ]),
        Text(a.athlete.ftp != null ? 'FTP saisie dans ton profil' : a.ftpEstimate == null ? 'FTP inconnue : il faut un capteur ou une montée régulière de plus de 5 min' : a.ftpEstimate!.sensor ? 'FTP estimée par ton capteur de puissance' : 'FTP estimée d’après tes montées, à 5 ou 10 % près', style: T.small),
        if (ftps.length > 2) ...[const SizedBox(height: 16), SeriesChart(ftps, color: kCtl, unit: 'W')],
      ])),
      title('Courbe de puissance', 'Ta meilleure puissance pour chaque durée. Glisse dessus.'),
      Panel(
          child: curve.length < 3
              ? const Text('Il faut des sorties avec capteur de puissance sur cette période. Sans capteur, suis plutôt ton efficacité et ta vitesse ascensionnelle plus bas.', style: T.body)
              : PowerCurveChart(curve, old, weight: a.athlete.weight, ftp: ftp)),
      title('Charge et fraîcheur', 'Tous sports confondus'),
      Panel(child: LoadChart(a.load.sublist(max(0, a.load.length - min(per.days, 365))))),
      title('Volume par semaine'),
      Choice(values: Measure.values, value: meas, label: (m) => m.label, onChanged: (m) => setState(() => meas = m)),
      const SizedBox(height: 10),
      Panel(child: WeekBars(weekly(only == null ? a.acts : bikes, now, min(weeks, 26)), meas)),
      title('Répartition de l’intensité', 'Repère : environ 80 % du temps en facile'),
      Panel(
          child: tot == 0
              ? const Text('Il faut des sorties avec cardio ou capteur de puissance.', style: T.body)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Row(children: [
                        for (final (v, c) in [(split.easy, C.green), (split.mid, C.yellow), (split.hard, C.red)])
                          if (v > 0) Expanded(flex: max(1, (v / tot * 1000).round()), child: Container(height: 26, margin: const EdgeInsets.only(right: 2), color: c))
                      ])),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: KeyStat('Facile, ${mmssLong(split.easy)}', '${(split.easy / tot * 100).round()} %', C.green)),
                    Expanded(child: KeyStat('Modéré, ${mmssLong(split.mid)}', '${(split.mid / tot * 100).round()} %', C.yellow)),
                    Expanded(child: KeyStat('Intense, ${mmssLong(split.hard)}', '${(split.hard / tot * 100).round()} %', C.red)),
                  ]),
                  const SizedBox(height: 12),
                  Text(
                      split.easy / tot < .65
                          ? 'Beaucoup de « moyen ». Ralentis les jours faciles : tu seras plus fort les jours durs.'
                          : split.hard / tot < .04 && tot > 36000
                              ? 'Très bonne base. Une séance intense par semaine relancerait ta progression.'
                              : 'Bel équilibre entre endurance et intensité.',
                      style: T.body),
                ])),
      if (efp.length > 3) ...[
        title('Efficacité', 'Watts produits par battement de cœur${ef.any((x) => x.np == null) ? ', estimés sans capteur' : ''}'),
        Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SeriesChart(efp, color: C.pink, unit: 'W/bpm', dec: 2, dots: true, line: tl, names: [for (final x in ef) x.name]),
          if (tl != null) ...[
            const SizedBox(height: 10),
            Text(
                (tl.b / tl.a - 1).abs() < .015 ? 'Stable sur la période.' : '${signed((tl.b / tl.a - 1) * 100, 1)} % sur la période : ${tl.b > tl.a ? 'ton cœur travaille moins pour les mêmes watts.' : 'fatigue, chaleur ou reprise, à surveiller.'}',
                style: T.body),
          ],
        ])),
      ],
      title('Calendrier'),
      Panel(child: HeatCalendar(loadBy)),
      if (cur.isNotEmpty) ...[title('Records de la période'), Panel(pad: const EdgeInsets.symmetric(vertical: 6), child: Column(children: _records(context, cur)))],
      const SizedBox(height: 28),
    ]);
  }

  List<Widget> _records(BuildContext context, List<Activity> l) {
    Activity? top(double? Function(Activity) f) => l.where((x) => f(x) != null).fold<Activity?>(null, (b, x) => b == null || f(x)! > f(b)! ? x : b);
    final r = <(IconData, String, Activity?, String Function(Activity))>[
      (Icons.straighten, 'Plus longue', top((x) => x.distance), (x) => '${km(x.distance)} km'),
      (Icons.landscape_outlined, 'Plus de dénivelé', top((x) => x.gain > 50 ? x.gain : null), (x) => '${fr(x.gain)} m'),
      (Icons.speed, 'Plus rapide', top((x) => x.distance > 20000 ? x.kmh : null), (x) => '${fr(x.kmh, 1)} km/h'),
      (Icons.trending_up, 'Meilleure VAM', top((x) => x.vam), (x) => '${fr(x.vam!)} m/h'),
      (Icons.bolt, 'Meilleures 20 min', top((x) => x.bests[1200]), (x) => '${fr(x.bests[1200]!)} W'),
      (Icons.local_fire_department_outlined, 'Plus exigeante', top((x) => x.tss), (x) => '${fr(x.tss)} TSS'),
    ];
    return [
      for (final (i, t, x, f) in r)
        if (x != null)
          ListTile(
              leading: Icon(i, color: C.yellow), title: Text(t, style: T.body), subtitle: Text('${x.name}, ${relDay(x.day).toLowerCase()}', style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Text(f(x), style: T.num.copyWith(fontSize: 21)), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityPage(x.id))))
    ];
  }
}
