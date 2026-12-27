@Tags(['live'])
library;

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:ventoux_ride/core/files.dart';
import 'package:ventoux_ride/core/fit.dart';
import 'package:ventoux_ride/core/models.dart';
import 'package:ventoux_ride/core/routing.dart';

/// Essais réels sur le serveur BRouter, avec les profils stricts de l'appli.
void main() {
  final log = StringBuffer();
  final r = Router(client: IOClient(HttpClient()), loadProfile: (n) => File('assets/profiles/$n.brf').readAsString());
  Directory('build/samples').createSync(recursive: true);
  void show(String t, RoutePlan p) {
    log.writeln('$t : ${(p.distance / 1000).toStringAsFixed(1)} km, D+ ${p.gain.round()} m, ${p.turns.length} consignes, recouvrement ${(overlap(p.pts) * 100).round()} %, '
        'bloquant ${p.blockedMeters.round()} m, ${p.surfaces.map((k, v) => MapEntry(k, v.round()))}');
    for (final i in p.issues) {
      log.writeln('   ${i.blocking ? 'BLOQUANT' : 'avis'} ${i.meters.round()} m ${i.reason}');
    }
  }

  tearDownAll(() => File('build/samples/live.txt').writeAsStringSync(log.toString()));
  const bedoin = (lat: 44.1246, lon: 5.1805), lille = (lat: 50.6366, lon: 3.0635);
  for (final (n, s, at, km) in [
    ('Lille course route', Sport.run, lille, 8.0), ('Bédoin course route', Sport.run, bedoin, 8.0), ('Pévèle course route', Sport.run, (lat: 50.5290, lon: 3.1800), 10.0), ('Bédoin trail', Sport.trail, bedoin, 10.0),
  ]) {
    test(n, () async {
      try {
        final l = await r.loops(at, s, km, bearing: 20, seed: 1);
        for (final p in l) {
          show(n, p);
        }
        File('build/samples/${n.replaceAll(' ', '_')}.fit').writeAsBytesSync(encodeCourse(l.first));
        File('build/samples/${n.replaceAll(' ', '_')}.gpx').writeAsStringSync(encodeGpx(l.first));
        expect(l.first.blockedMeters, lessThan(60));
        expect(overlap(l.first.pts), lessThan(.4));
        expect(l.first.distance / 1000, closeTo(km, km * .25));
      } catch (e) {
        log.writeln('$n : ÉCHEC $e');
        rethrow;
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
