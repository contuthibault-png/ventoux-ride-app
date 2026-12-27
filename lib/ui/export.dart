import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/files.dart';
import '../core/fit.dart';
import '../core/models.dart';
import '../services/app_state.dart';
import 'theme.dart';

String slug(String s) {
  const a = 'àâäéèêëîïôöùûüç', b = 'aaaeeeeiioouuuc';
  final o = s.toLowerCase().split('').map((c) => a.contains(c) ? b[a.indexOf(c)] : c).join();
  final r = o.replaceAll(RegExp('[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
  return r.isEmpty ? 'parcours' : r;
}

Future<void> _share(BuildContext c, String name, Uint8List bytes, String mime) async {
  final d = Directory('${(await getTemporaryDirectory()).path}/export')..createSync(recursive: true);
  final f = File('${d.path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: mime, name: name)], subject: name));
}

/// Feuille d'export : parcours (.gpx, .fit) et séance (.fit), partage ou téléchargement.
Future<void> exportSheet(BuildContext context, {RoutePlan? route, Session? session}) {
  final app = AppScope.read(context);
  final n = slug(route?.name ?? session!.title);
  final items = <(String, String, IconData, String, String, Uint8List Function())>[
    if (route != null) ...[
      ('Parcours .fit', 'Navigation sur compteur : trace, altitude, virages. À privilégier pour iGPSPORT, Garmin, Wahoo.', Icons.navigation, '$n.fit', 'application/vnd.ant.fit', () => encodeCourse(route)),
      ('Parcours .gpx', 'Format universel : trace, altitude et un point par virage.', Icons.route, '$n.gpx', 'application/gpx+xml', () => Uint8List.fromList(utf8.encode(encodeGpx(route)))),
    ],
    if (session != null && session.steps.isNotEmpty)
      ('Séance .fit', 'Intervalles avec cibles en ${session.sport.bike && app.ftp != null ? 'watts' : 'fréquence cardiaque'} pour le compteur.', Icons.timer_outlined, 'seance_${slug(session.title)}.fit', 'application/vnd.ant.fit',
          () => encodeWorkout(session, ftp: app.ftp, lthr: app.athlete.lt)),
  ];
  return sheet(
      context,
      Builder(
          builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Exporter', style: T.h1),
                const SizedBox(height: 6),
                const Text('« Partager » ouvre la liste de tes applis : choisis iGPSPORT, ou enregistre le fichier sur le téléphone.', style: T.small),
                const SizedBox(height: 16),
                for (final (t, d, ic, file, mime, make) in items) ...[
                  Panel(
                      color: C.high,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [Icon(ic, color: C.yellow), const SizedBox(width: 10), Text(t, style: T.h2)]),
                        const SizedBox(height: 6),
                        Text(d, style: T.small),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(
                              child: FilledButton(
                                  onPressed: () => _share(c, file, make(), mime).catchError((_) {
                                        if (c.mounted) toast(c, 'Partage impossible sur ce téléphone.');
                                      }),
                                  child: const Text('Partager'))),
                          const SizedBox(width: 10),
                          Expanded(
                              child: OutlinedButton(
                                  onPressed: () async {
                                    final u = await FilePicker.saveFile(fileName: file, bytes: make());
                                    if (u != null && c.mounted) toast(c, 'Fichier enregistré : $file');
                                  },
                                  child: const Text('Enregistrer'))),
                        ]),
                      ])),
                  const SizedBox(height: 12),
                ],
              ])));
}
