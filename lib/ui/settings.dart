import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_state.dart';
import '../services/intervals.dart';
import '../services/zones.dart';
import 'activities.dart';
import 'coach_page.dart' show AiCard;
import 'map_page.dart' show ZoneCard;
import 'theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), p = a.athlete;
    Widget item(IconData i, String t, String s, VoidCallback f, {Color? c}) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), leading: Icon(i, color: c ?? C.yellow), title: Text(t, style: T.body.copyWith(color: c)), subtitle: Text(s, style: T.small), onTap: f, trailing: const Icon(Icons.chevron_right, color: C.mute));
    void open(Widget w) => sheet(context, w);
    return Scaffold(
        appBar: AppBar(title: const Text('Réglages')),
        body: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 30), children: [
          item(Icons.person_outline, 'Mon profil', '${fr(p.weight, 1)} kg · FTP ${p.ftp == null ? 'estimée' : '${p.ftp} W'} · FC max ${p.hrMax}', () => open(const _Profile())),
          item(Icons.sync, 'Sorties iGPSPORT automatiques', a.icuOn ? 'Reliées' : 'À relier, gratuit', () => open(const _Icu())),
          item(Icons.file_download_outlined, 'Importer', 'Archive Strava (.zip) ou fichiers .fit, .gpx, .tcx', () => open(const _ImportHelp())),
          item(Icons.auto_awesome_outlined, 'Coach et IA locale', a.ai.usable ? 'IA installée' : 'Coach spécialisé, hors ligne', () => open(const _Ai())),
          item(Icons.offline_bolt_outlined, 'Itinéraires hors ligne', a.zones.ready.isEmpty ? 'Aucune zone téléchargée' : a.zones.ready.map(Zones.label).join(', '), () => open(const _ZonesList())),
          item(Icons.link, 'API Strava', a.stravaOn ? 'Connectée' : 'Facultatif, abonnement Strava requis', () => open(const _StravaForm())),
          const Divider(height: 28),
          item(Icons.save_alt, 'Sauvegarder mes données', 'Une copie complète, hors clés et connexion Strava', () async {
            final b = await File(await a.backupPath()).readAsBytes();
            final u = await FilePicker.saveFile(fileName: 'ventoux_ride_sauvegarde.db', bytes: b);
            if (u != null && context.mounted) toast(context, 'Sauvegarde enregistrée.');
          }),
          item(Icons.restore, 'Restaurer une sauvegarde', 'Remplace les données actuelles', () async {
            if (!await confirm(context, 'Restaurer une sauvegarde ?', 'Elle remplacera toutes les données actuelles de l’appli.', 'Choisir le fichier')) return;
            final f = await FilePicker.pickFile();
            if (f?.path == null) return;
            try {
              await a.restore(f!.path!);
              if (context.mounted) toast(context, 'Données restaurées.');
            } on FormatException catch (e) {
              if (context.mounted) toast(context, e.message);
            }
          }),
          item(Icons.delete_outline, 'Tout effacer', 'Sorties, ressentis, parcours, clés', () async {
            if (await confirm(context, 'Tout effacer ?', 'Toutes tes données seront supprimées de ce téléphone. C’est définitif, sauf si tu as une sauvegarde.', 'Tout effacer')) {
              await a.wipe();
              if (context.mounted) toast(context, 'Tout est effacé.');
            }
          }, c: C.red),
          const Divider(height: 28),
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                  'Tes données restent sur ce téléphone. Seuls partent : les points de tes itinéraires vers BRouter tant que ta zone n’est pas téléchargée, ta position arrondie à 1 km vers Open-Meteo, la zone de carte affichée vers les serveurs de tuiles, et, si tu les relies, tes échanges avec Intervals.icu ou Strava.\n\n'
                  'Cartes © contributeurs OpenStreetMap, OpenMapTiles, OpenFreeMap, CyclOSM. Itinéraires BRouter (MIT). IA Gemma (Apache 2.0). Météo Open-Meteo. Police Barlow (OFL).\n\nVentoux Ride 1.1.0',
                  style: T.small)),
        ]));
  }
}

class _Profile extends StatefulWidget {
  const _Profile();
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  late final a = AppScope.read(context);
  late final c = {
    'weight': TextEditingController(text: fr(a.athlete.weight, 1)), 'ftp': TextEditingController(text: a.athlete.ftp?.toString() ?? ''), 'max': TextEditingController(text: '${a.athlete.hrMax}'),
    'rest': TextEditingController(text: '${a.athlete.hrRest}'), 'lt': TextEditingController(text: a.athlete.lthr?.toString() ?? ''),
    'pace': TextEditingController(text: a.athlete.runPace == null ? '' : mmss(a.athlete.runPace!)), 'road': TextEditingController(text: fr(a.athlete.roadBike, 1)), 'mtb': TextEditingController(text: fr(a.athlete.mtbBike, 1)),
  };
  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  Widget f(String k, String l, String u, [String? h]) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(controller: c[k], keyboardType: k == 'pace' ? TextInputType.datetime : const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: l, suffixText: u, helperText: h, helperStyle: T.small, helperMaxLines: 2)));

  void save() {
    double? n(String k, double lo, double hi) {
      final v = double.tryParse(c[k]!.text.trim().replaceAll(',', '.'));
      return v == null || v < lo || v > hi ? null : v;
    }

    bool empty(String k) => c[k]!.text.trim().isEmpty;
    final w = n('weight', 30, 200), mx = n('max', 120, 230), rs = n('rest', 28, 110), rb = n('road', 4, 30), mb = n('mtb', 5, 35);
    final ftp = n('ftp', 60, 550), lt = n('lt', 90, 215), pm = RegExp(r'^(\d{1,2})[:h.](\d{2})$').firstMatch(c['pace']!.text.trim());
    final pc = pm == null ? null : int.parse(pm[1]!) * 60 + int.parse(pm[2]!);
    final bad = [
      if (w == null) 'poids', if (mx == null) 'FC max', if (rs == null) 'FC de repos', if (rb == null || mb == null) 'poids des vélos',
      if (!empty('ftp') && ftp == null) 'FTP', if (!empty('lt') && lt == null) 'FC seuil', if (!empty('pace') && (pc == null || pc < 150 || pc > 600)) 'allure seuil (ex. 4:45)',
      if (mx != null && lt != null && lt >= mx) 'FC seuil (elle doit être sous la FC max)',
    ];
    if (bad.isNotEmpty) return toast(context, 'À corriger : ${bad.join(', ')}.');
    a.athlete
      ..weight = w!
      ..hrMax = mx!.round()
      ..hrRest = rs!.round()
      ..roadBike = rb!
      ..mtbBike = mb!
      ..ftp = ftp?.round()
      ..lthr = lt?.round()
      ..runPace = pc;
    Navigator.pop(context);
    a.saveSettings().then((_) => a.recompute());
  }

  @override
  Widget build(BuildContext context) {
    final e = a.ftpEstimate;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Mon profil', style: T.h1),
      const SizedBox(height: 16),
      f('weight', 'Poids', 'kg'),
      f('ftp', 'FTP (facultatif)', 'W', e == null ? 'Vide : l’appli l’estime d’après tes sorties.' : 'Vide : l’appli utilise son estimation, ${fr(e.watts)} W.'),
      f('max', 'FC maximale', 'bpm'),
      f('rest', 'FC de repos', 'bpm'),
      f('lt', 'FC au seuil (facultatif)', 'bpm', 'Vide : 89 % de ta FC max.'),
      f('pace', 'Allure seuil en course (facultatif)', 'min/km', 'Ex. 4:45. Ce que tu tiens environ 1 h.'),
      Row(children: [Expanded(child: f('road', 'Vélo de route', 'kg')), const SizedBox(width: 10), Expanded(child: f('mtb', 'VTT', 'kg'))]),
      FilledButton(onPressed: save, child: const Text('Enregistrer et recalculer')),
    ]);
  }
}

class _Ai extends StatelessWidget {
  const _Ai();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Coach', style: T.h1),
        const SizedBox(height: 12),
        const Text('Deux cerveaux, tous les deux dans ton téléphone. Le moteur spécialisé vélo décide de la séance à partir de tes scores, de ton ressenti et de tes limites. L’IA locale discute avec toi et explique ce choix, sans pouvoir le modifier.', style: T.body),
        const SizedBox(height: 16),
        AiCard(AppScope.read(context).ai, full: true),
        const SizedBox(height: 14),
        const Text('Modèle Gemma 4 E2B de Google, licence Apache 2.0. Comme toute IA, elle peut se tromper : fie-toi aux chiffres de la séance affichée. Les sorties venues de l’API Strava ne lui sont jamais montrées, Strava l’interdit.', style: T.small),
      ]);
}

class _Icu extends StatefulWidget {
  const _Icu();
  @override
  State<_Icu> createState() => _IcuState();
}

class _IcuState extends State<_Icu> {
  final key = TextEditingController();
  bool busy = false;
  @override
  void dispose() {
    key.dispose();
    super.dispose();
  }

  Future<void> go() async {
    if (key.text.trim().length < 10) return toast(context, 'Colle ta clé Intervals.icu.');
    setState(() => busy = true);
    try {
      await AppScope.read(context).connectIcu(key.text);
      if (mounted) Navigator.pop(context);
    } on IntervalsException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'Connexion impossible. Réessaie dans un instant.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Sorties iGPSPORT automatiques', style: T.h1),
      const SizedBox(height: 12),
      if (a.icuOn) ...[
        const Text('C’est relié. Tes nouvelles sorties arrivent toutes seules quand tu ouvres Ventoux Ride, avec leur fichier d’origine.', style: T.body),
        const SizedBox(height: 14),
        FilledButton(onPressed: a.syncing ? null : () => a.syncIcu(), child: Text(a.syncing ? 'Synchronisation…' : 'Synchroniser maintenant')),
        TextButton(onPressed: a.disconnectIcu, child: const Text('Délier')),
      ] else ...[
        const Text('iGPSPORT envoie tes sorties à Intervals.icu, un service gratuit, et Ventoux Ride les y récupère. À faire une seule fois :', style: T.body),
        const SizedBox(height: 12),
        const Text(
            '1. Crée un compte gratuit sur intervals.icu.\n2. Dans l’appli iGPSPORT, là où l’on relie Strava et les autres applis, active Intervals.icu.\n3. Sur intervals.icu, va dans Settings, tout en bas, Developer Settings, et copie l’API Key.\n4. Colle-la ici.',
            style: T.body),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => launchUrl(Uri.parse('https://intervals.icu/settings'), mode: LaunchMode.externalApplication), child: const Text('Ouvrir Intervals.icu')),
        const SizedBox(height: 12),
        TextField(controller: key, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Clé API Intervals.icu')),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy ? null : go, child: Text(busy ? 'Vérification…' : 'Relier')),
        const SizedBox(height: 10),
        const Text('La clé est chiffrée sur ton téléphone. Ton mot de passe iGPSPORT n’est jamais demandé. Pour tes anciennes sorties, importe ton archive Strava.', style: T.small),
      ],
    ]);
  }
}

class _ZonesList extends StatelessWidget {
  const _ZonesList();
  @override
  Widget build(BuildContext context) {
    final z = AppScope.read(context).zones;
    return ListenableBuilder(
        listenable: z,
        builder: (_, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Itinéraires hors ligne', style: T.h1),
              const SizedBox(height: 8),
              const Text('Avec sa zone, le parcours se calcule dans le téléphone : instantané et sans réseau. Un parcours à cheval sur deux zones demande les deux.', style: T.body),
              const SizedBox(height: 10),
              for (final t in ZoneCard.mb.keys)
                ListTile(
                    contentPadding: EdgeInsets.zero, title: Text(Zones.label(t), style: T.body),
                    subtitle: Text(z.loading == t ? '${(z.progress * 100).round()} %' : z.ready.contains(t) ? 'Prête' : '${ZoneCard.mb[t]} Mo', style: T.small),
                    trailing: z.loading == t
                        ? IconButton(tooltip: 'Mettre en pause', onPressed: z.cancel, icon: const Icon(Icons.pause))
                        : z.ready.contains(t)
                            ? IconButton(tooltip: 'Supprimer', onPressed: () => z.remove(t), icon: const Icon(Icons.delete_outline, color: C.mute))
                            : IconButton(tooltip: 'Télécharger', onPressed: z.loading != null ? null : () => z.download(t), icon: const Icon(Icons.file_download_outlined, color: C.yellow))),
              if (z.error != null) Text(z.error!, style: T.small.copyWith(color: C.red)),
            ]));
  }
}

class _StravaForm extends StatefulWidget {
  const _StravaForm();
  @override
  State<_StravaForm> createState() => _StravaFormState();
}

class _StravaFormState extends State<_StravaForm> {
  final id = TextEditingController(), sec = TextEditingController();
  @override
  void dispose() {
    id.dispose();
    sec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Strava', style: T.h1),
      const SizedBox(height: 12),
      if (a.stravaOn) ...[
        const Text('Connecté. Tes sorties se synchronisent à l’ouverture de l’appli, sur les 12 derniers mois. Strava limite à 7 jours la conservation des traces issues de son API : elles se rechargent quand tu ouvres une sortie.', style: T.body),
        const SizedBox(height: 14),
        FilledButton(onPressed: a.syncing ? null : () => a.syncStrava(), child: Text(a.syncing ? 'Synchronisation…' : 'Synchroniser maintenant')),
        const SizedBox(height: 8),
        TextButton(
            onPressed: () async {
              if (await confirm(context, 'Déconnecter Strava ?', 'Les sorties venues uniquement de Strava seront retirées. Celles importées en fichier restent.', 'Déconnecter')) await a.disconnectStrava();
            },
            child: const Text('Déconnecter')),
      ] else ...[
        const Text('Depuis juin 2026, Strava réserve son API aux abonnés payants. Sans abonnement, importe plutôt ton archive (Réglages, Importer) : c’est gratuit et complet.', style: T.body),
        const SizedBox(height: 14),
        const Text('Avec un abonnement :\n1. Ouvre la page API de Strava et crée une application.\n2. Dans « Domaine du rappel d’autorisation », écris : localhost\n3. Copie ici le Client ID et le Client Secret.', style: T.body),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => launchUrl(Uri.parse('https://www.strava.com/settings/api'), mode: LaunchMode.externalApplication), child: const Text('Ouvrir la page API de Strava')),
        const SizedBox(height: 14),
        TextField(controller: id, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Client ID')),
        const SizedBox(height: 10),
        TextField(controller: sec, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Client Secret')),
        const SizedBox(height: 14),
        FilledButton(
            onPressed: () {
              if (int.tryParse(id.text.trim()) == null || sec.text.trim().length < 20) return toast(context, 'Vérifie le Client ID (un nombre) et le Client Secret.');
              Navigator.pop(context);
              a.connectStrava(id.text, sec.text);
            },
            child: const Text('Me connecter à Strava')),
        const SizedBox(height: 10),
        const Text('Ces codes sont chiffrés sur ton téléphone.', style: T.small),
      ],
    ]);
  }
}

class _ImportHelp extends StatelessWidget {
  const _ImportHelp();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Importer', style: T.h1),
        const SizedBox(height: 14),
        const Text('iGPSPORT', style: T.h2),
        const SizedBox(height: 4),
        const Text('Depuis l’appli ou le site iGPSPORT, exporte ta sortie en .fit. Tu peux la partager directement vers Ventoux Ride, ou brancher le compteur en USB et choisir les fichiers.', style: T.body),
        const SizedBox(height: 16),
        const Text('Tout ton historique Strava', style: T.h2),
        const SizedBox(height: 4),
        const Text('Sur strava.com : Paramètres, Mon compte, Télécharger ou supprimer votre compte, puis Demander l’archive. N’appuie que sur la demande d’archive. Strava t’envoie un .zip par e-mail, à choisir ici tel quel.', style: T.body),
        const SizedBox(height: 16),
        const Text('Une même sortie venue de deux sources n’est comptée qu’une fois.', style: T.small),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              await pickAndImport(context);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Choisir des fichiers')),
      ]);
}
