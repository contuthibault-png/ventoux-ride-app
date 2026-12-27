import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/routing.dart';

/// Données d'itinéraires par carrés de 5° téléchargées une fois, puis utilisées hors ligne.
class Zones extends ChangeNotifier implements LocalEngine {
  static const _c = MethodChannel('ventoux/moteur');
  static const _url = 'https://brouter.de/brouter';
  late final Directory dir;
  final ready = <String>{};
  String? loading, error;
  double progress = 0;
  bool _stop = false;

  static String tileOf(double lat, double lon) {
    final x = (lon / 5).floor() * 5, y = (lat / 5).floor() * 5;
    return '${x < 0 ? 'W${-x}' : 'E$x'}_${y < 0 ? 'S${-y}' : 'N$y'}';
  }

  static String label(String t) => const {
        'E0_N50': 'Nord, Picardie, Belgique', 'E0_N45': 'Paris, Centre, Bourgogne, Auvergne', 'E0_N40': 'Occitanie, Pyrénées est, Drôme sud',
        'E5_N45': 'Alpes, Jura, Vosges, Alsace', 'E5_N40': 'Provence, Ventoux, Côte d’Azur, Corse', 'W5_N45': 'Bretagne, Normandie, Pays de la Loire',
        'W5_N40': 'Aquitaine, Pays basque', 'E5_N50': 'Pays-Bas, Rhénanie', 'W5_N50': 'Ouest de l’Angleterre',
      }[t] ?? t;

  Future<void> init() async {
    dir = Directory('${(await getApplicationSupportDirectory()).path}/brouter');
    for (final d in ['profils', 'zones']) {
      await Directory('${dir.path}/$d').create(recursive: true);
    }
    for (final f in ['road.brf', 'mtb.brf', 'run.brf', 'trail.brf', 'foot.brf']) {
      await File('${dir.path}/profils/$f').writeAsString(await rootBundle.loadString('assets/profiles/$f'), flush: true);
    }
    final lk = File('${dir.path}/profils/lookups.dat');
    if (!await lk.exists()) await lk.writeAsString(await rootBundle.loadString('assets/profiles/lookups.dat'), flush: true);
    await for (final f in Directory('${dir.path}/zones').list()) {
      if (f.path.endsWith('.rd5')) ready.add(f.uri.pathSegments.last.replaceAll('.rd5', ''));
    }
    notifyListeners();
  }

  int size(String t) => File('${dir.path}/zones/$t.rd5').lengthSync();

  @override
  bool covers(Iterable<Spot> pts) => pts.isNotEmpty && pts.every((p) => ready.contains(tileOf(p.lat, p.lon)));

  @override
  Future<Map<String, dynamic>> route(String lonlats, String profile) async {
    final s = await _c.invokeMethod<String>('route', {'dir': dir.path, 'lonlats': lonlats, 'profile': profile, 'seconds': 40});
    return s!.length > 60000 ? await compute(_json, s) : _json(s);
  }

  static Map<String, dynamic> _json(String s) => jsonDecode(s) as Map<String, dynamic>;

  void cancel() => _stop = true;

  Future<void> remove(String t) async {
    ready.remove(t);
    await File('${dir.path}/zones/$t.rd5').delete();
    notifyListeners();
  }

  /// Télécharge une zone, en reprenant là où une coupure l'avait arrêtée.
  Future<bool> download(String t) async {
    if (loading != null) return false;
    loading = t;
    error = null;
    progress = 0;
    _stop = false;
    notifyListeners();
    final part = File('${dir.path}/zones/$t.part'), client = http.Client();
    try {
      // Le dictionnaire doit toujours correspondre à la génération des données.
      final lk = await client.get(Uri.parse('$_url/profiles2/lookups.dat'), headers: {'User-Agent': userAgent}).timeout(const Duration(seconds: 25));
      if (lk.statusCode != 200 || !lk.body.startsWith('---lookupversion')) throw const HttpException('lookups');
      var have = await part.exists() ? await part.length() : 0;
      final rq = http.Request('GET', Uri.parse('$_url/segments4/$t.rd5'))..headers['User-Agent'] = userAgent;
      if (have > 0) rq.headers['Range'] = 'bytes=$have-';
      final r = await client.send(rq).timeout(const Duration(seconds: 30));
      if (r.statusCode == 404) throw const HttpException('404');
      if (r.statusCode == 416) {
        await part.delete();
        throw const HttpException('reprise');
      }
      if (r.statusCode != 200 && r.statusCode != 206) throw HttpException('${r.statusCode}');
      if (r.statusCode == 200) have = 0;
      final total = have + (r.contentLength ?? 0), out = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var got = have, shown = 0;
      try {
        await for (final b in r.stream.timeout(const Duration(seconds: 40))) {
          if (_stop) break;
          out.add(b);
          got += b.length;
          if (got - shown > 700000) {
            shown = got;
            progress = total > 0 ? got / total : 0;
            await out.flush();
            notifyListeners();
          }
        }
      } finally {
        await out.close();
      }
      if (_stop) return false;
      if (total > 0 && got != total) throw const HttpException('incomplet');
      await File('${dir.path}/profils/lookups.dat').writeAsString(lk.body, flush: true);
      await part.rename('${dir.path}/zones/$t.rd5');
      ready.add(t);
      return true;
    } catch (e) {
      error = '$e'.contains('404') ? 'Aucune donnée pour cette zone.' : 'Téléchargement interrompu. Relance-le, il reprendra où il s’est arrêté.';
      return false;
    } finally {
      client.close();
      loading = null;
      notifyListeners();
    }
  }
}
