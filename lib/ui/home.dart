import 'package:material_ui/material_ui.dart';
import '../core/models.dart';
import '../core/scores.dart';
import '../services/app_state.dart';
import 'activities.dart';
import 'charts.dart';
import 'settings.dart';
import 'sheets.dart';
import 'theme.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.go});
  final void Function(int) go;

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), now = DateTime.now(), today = dayOf(now);
    final r = a.readiness, ck = a.today, w = a.weather;
    final todo = a.sessions.where((s) => s.day == today).toList();
    final unrated = a.acts.where((x) => x.rpe == null && daysBetween(x.day, now) <= 1 && !x.sources.contains(Source.demo)).firstOrNull;
    final week = a.acts.where((x) => !x.day.isBefore(addDays(today, 1 - now.weekday))).toList();
    final ahead = a.sessions.where((s) => s.day.isAfter(today) && !s.done).toList();
    final load = a.acts.isEmpty ? <DayLoad>[] : loadSeries(a.acts, today, planned: ahead, ahead: ahead.isEmpty ? 0 : 10);
    final from = load.length > 100 ? load.length - 100 : 0;
    const gap = SizedBox(height: 14);
    return RefreshIndicator(
      onRefresh: () async {
        if (a.icuOn) await a.syncIcu();
        if (a.stravaOn) await a.syncStrava();
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 28), children: [
        Row(children: [
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(cap(longDay(now)), style: T.h2),
            if (w != null) Text('${cap(w.label)}, ${fr(w.temp)} °C, vent ${fr(w.wind)} km/h', style: T.small),
          ])),
          if (a.syncing) const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))),
          IconButton(tooltip: 'Réglages', onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())), icon: const Icon(Icons.tune)),
        ]),
        if (a.isDemo) ...[
          gap,
          Panel(
              color: C.high, pad: const EdgeInsets.fromLTRB(16, 6, 6, 6),
              child: Row(children: [const Expanded(child: Text('Tu vois des données d’exemple.', style: T.body)), TextButton(onPressed: a.clearDemo, child: const Text('Les retirer'))])),
        ],
        const SizedBox(height: 18),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => sheet(context, ScoreDetail('Forme du jour', r, 'Combine ta charge récente (vélo et pied), ta récupération, ton ressenti et ta FC de repos. Une douleur plafonne le score.')),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Borne(value: r.value, label: 'Forme du jour', width: 142),
            const SizedBox(width: 20),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Forme du jour', style: T.small),
              const SizedBox(height: 4),
              Text(r.value == null ? 'À découvrir' : r.verdict, style: T.h1.copyWith(fontSize: 38, color: r.value == null ? C.text : scoreColor(r.value))),
              const SizedBox(height: 6),
              Text(r.missing ?? r.advice, style: T.body),
              if (r.value != null && ck == null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Sans ton ressenti du jour', style: T.small)),
            ])),
          ]),
        ),
        const SizedBox(height: 18),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _small(context, 'Récupération', a.recovery, 'Fatigue qui reste des 7 derniers jours. À charge égale, la course pèse plus sur les jambes que le vélo, la marche moins.')),
          const SizedBox(width: 12),
          Expanded(child: _small(context, 'Progression', a.progress, 'Compare tes 6 dernières semaines de vélo aux 6 précédentes : puissance, dérive cardiaque, régularité, volume, entraînement croisé.')),
        ]),
        gap,
        if (ck == null)
          FilledButton.icon(onPressed: () => sheet(context, const CheckinForm()), icon: const Icon(Icons.edit_note), label: const Text('Faire mon check-in du jour'))
        else
          OutlinedButton.icon(onPressed: () => sheet(context, const CheckinForm()), icon: const Icon(Icons.check, color: C.green), label: const Text('Check-in fait, modifier')),
        if (a.acts.isEmpty) ...[gap, const _Start()],
        if (unrated != null) ...[
          gap,
          Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('« ${unrated.name} », c’était dur ?', style: T.h2),
            const SizedBox(height: 4),
            const Text('De 1 (promenade) à 10 (à bloc)', style: T.small),
            const SizedBox(height: 12),
            Row(children: [
              for (var i = 1; i <= 10; i++)
                Expanded(
                    child: InkWell(
                        onTap: () => a.setRpe(unrated, i), borderRadius: BorderRadius.circular(10),
                        child: Container(
                            height: 46, margin: const EdgeInsets.symmetric(horizontal: 1.5), alignment: Alignment.center,
                            decoration: BoxDecoration(color: ramp((i - 1) / 9), borderRadius: BorderRadius.circular(9)), child: Text('$i', style: T.num.copyWith(fontSize: 18, color: C.ink)))))
            ]),
          ])),
        ],
        const SizedBox(height: 26),
        const Text('Aujourd’hui', style: T.h2),
        const SizedBox(height: 10),
        for (final s in todo) Padding(padding: const EdgeInsets.only(bottom: 10), child: SessionCard(s)),
        if (todo.isEmpty)
          Panel(
              onTap: () => go(1),
              child: const Row(children: [
                Icon(Icons.forum_outlined, color: C.yellow, size: 28),
                SizedBox(width: 14),
                Expanded(child: Text('Rien de prévu. Demande une sortie au coach.', style: T.body)),
                Icon(Icons.chevron_right, color: C.mute),
              ])),
        if (load.length > 7) ...[
          const SizedBox(height: 26),
          const Text('Charge d’entraînement', style: T.h2),
          const SizedBox(height: 10),
          Panel(child: LoadChart(load.sublist(from), ahead: ahead.isEmpty ? 0 : 10)),
        ],
        if (a.acts.isNotEmpty) ...[
          const SizedBox(height: 26),
          const Text('Cette semaine', style: T.h2),
          const SizedBox(height: 10),
          _Week(week),
          const SizedBox(height: 26),
          const Text('Moteur cycliste', style: T.h2),
          const SizedBox(height: 10),
          Panel(child: _engine(a)),
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: () => go(4), icon: const Icon(Icons.insights), label: const Text('Voir toutes mes stats vélo')),
        ],
      ]),
    );
  }

  Widget _engine(AppState a) {
    final f = a.ftp, e = a.ftpEstimate, bikes = a.acts.where((x) => x.sport.bike).toList(), recent = bikes.where((x) => DateTime.now().difference(x.start).inDays < 42).toList();
    double? best(double? Function(Activity) g) => [for (final x in recent) ?g(x)].fold<double?>(null, (m, v) => m == null || v > m ? v : m);
    final vam = best((x) => x.vam), dc = [for (final x in recent) ?x.decoupling];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      StatGrid([
        Stat('FTP', f == null ? '–' : fr(f), unit: 'W'),
        Stat('Rapport', f == null ? '–' : fr(f / a.athlete.weight, 2), unit: 'W/kg'),
        Stat('CTL vélo seul', a.load.isEmpty ? '–' : fr(a.load.last.bikeCtl)),
        Stat('Meilleure VAM', vam == null ? '–' : fr(vam), unit: 'm/h'),
        Stat('Dérive cardiaque', dc.isEmpty ? '–' : fr(dc.reduce((x, y) => x + y) / dc.length, 1), unit: '%'),
        Stat('Sorties (6 sem.)', '${recent.length}'),
      ]),
      const SizedBox(height: 14),
      Text(
          a.athlete.ftp != null
              ? 'FTP saisie dans ton profil${e == null ? '.' : ', estimation actuelle : ${fr(e.watts)} W.'}'
              : e == null
                  ? 'Pas encore de FTP : il faut un capteur de puissance ou une montée régulière de plus de 5 min. Tu peux aussi la saisir dans les réglages.'
                  : e.sensor
                      ? 'FTP estimée sur tes meilleurs efforts des 90 derniers jours.'
                      : 'FTP estimée sans capteur, d’après tes montées. Compte 5 à 10 % de marge.',
          style: T.small),
    ]);
  }

  Widget _small(BuildContext c, String t, Score s, String help) => Panel(
      pad: const EdgeInsets.all(14), onTap: () => sheet(c, ScoreDetail(t, s, help)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Borne(value: s.value, label: t, width: 56),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(t, style: T.h2.copyWith(fontSize: 18))), const SizedBox(height: 3), Text(s.value == null ? 'Pas assez de données' : s.verdict, style: T.small.copyWith(fontSize: 13), maxLines: 3)])),
      ]));
}

class _Week extends StatelessWidget {
  const _Week(this.l);
  final List<Activity> l;
  @override
  Widget build(BuildContext context) {
    final tot = l.fold(0.0, (s, a) => s + a.tss);
    return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      StatGrid([
        Stat('À vélo', km(l.where((a) => a.sport.bike).fold(0.0, (s, a) => s + a.distance)), unit: 'km'),
        Stat('Dénivelé vélo', fr(l.where((a) => a.sport.bike).fold(0.0, (s, a) => s + a.gain)), unit: 'm'),
        Stat('À pied', km(l.where((a) => !a.sport.bike).fold(0.0, (s, a) => s + a.distance)), unit: 'km'),
      ]),
      const SizedBox(height: 16),
      if (tot > 0) ...[
        ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Row(children: [
              for (final s in Sport.values)
                if (l.where((a) => a.sport == s).fold(0.0, (x, a) => x + a.tss) case final v when v > 0) Expanded(flex: (v * 10).round() + 1, child: Container(height: 14, color: s.color, margin: const EdgeInsets.only(right: 2)))
            ])),
        const SizedBox(height: 10),
        Wrap(spacing: 16, runSpacing: 4, children: [
          for (final s in Sport.values)
            if (l.where((a) => a.sport == s).fold(0.0, (x, a) => x + a.tss) case final v when v > 0)
              Row(mainAxisSize: MainAxisSize.min, children: [Icon(s.icon, size: 17, color: s.color), const SizedBox(width: 5), Text('${fr(v)} TSS', style: T.small)])
        ]),
      ] else
        const Text('Aucune sortie depuis lundi.', style: T.small),
    ]));
  }
}

class _Start extends StatelessWidget {
  const _Start();
  @override
  Widget build(BuildContext context) => Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Ajoute ton historique', style: T.h2),
        const SizedBox(height: 6),
        const Text('Importe tes fichiers iGPSPORT (.fit) ou ton archive Strava complète (.zip). Tout reste sur ton téléphone.', style: T.body),
        const SizedBox(height: 14),
        FilledButton(onPressed: () => pickAndImport(context), child: const Text('Importer des fichiers')),
        const SizedBox(height: 8),
        TextButton(onPressed: AppScope.read(context).loadDemo, child: const Text('Explorer avec des données d’exemple')),
      ]));
}
