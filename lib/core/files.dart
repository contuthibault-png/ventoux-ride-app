import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:xml/xml.dart';
import 'fit.dart';
import 'geo.dart';
import 'models.dart';

String _iso(DateTime d) => '${d.toUtc().toIso8601String().split('.').first}Z';

/// GPX 1.1 : trace avec altitude + un waypoint par consigne de navigation.
String encodeGpx(RoutePlan r) {
  final b = XmlBuilder();
  b.processing('xml', 'version="1.0" encoding="UTF-8"');
  b.element('gpx', attributes: {
    'version': '1.1', 'creator': 'Ventoux Ride', 'xmlns': 'http://www.topografix.com/GPX/1/1',
    'xmlns:xsi': 'http://www.w3.org/2001/XMLSchema-instance',
    'xsi:schemaLocation': 'http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd',
  }, nest: () {
    void ll(String tag, Pt p, void Function() nest) =>
        b.element(tag, attributes: {'lat': p.lat!.toStringAsFixed(6), 'lon': p.lon!.toStringAsFixed(6)}, nest: nest);
    b.element('metadata', nest: () {
      b.element('name', nest: r.name);
      b.element('time', nest: _iso(r.created));
    });
    for (final t in r.turns) {
      final p = r.pts[t.index];
      ll('wpt', p, () {
        if (p.ele != null) b.element('ele', nest: p.ele!.toStringAsFixed(1));
        b.element('name', nest: t.label);
        b.element('desc', nest: '${t.label} (km ${(p.dist / 1000).toStringAsFixed(1)})');
        b.element('sym', nest: t.type);
        b.element('type', nest: t.type);
      });
    }
    b.element('trk', nest: () {
      b.element('name', nest: r.name);
      b.element('type', nest: r.sport.code);
      b.element('trkseg', nest: () {
        for (final p in r.pts) {
          ll('trkpt', p, () {
            if (p.ele != null) b.element('ele', nest: p.ele!.toStringAsFixed(1));
          });
        }
      });
    });
  });
  return b.buildDocument().toXmlString(pretty: true, indent: ' ');
}

Iterable<XmlElement> _all(XmlNode n, String name) => n.descendants.whereType<XmlElement>().where((e) => e.name.local == name);
String? _txt(XmlNode n, String name) => _all(n, name).firstOrNull?.innerText.trim();

Sport sportFromText(String? s) {
  final t = (s ?? '').toLowerCase();
  if (RegExp(r'trail').hasMatch(t) && !t.contains('bike')) return Sport.trail;
  if (RegExp(r'run|course|foot-running|trail|jogging').hasMatch(t)) return Sport.run;
  if (RegExp(r'walk|hik|marche|rando|foot').hasMatch(t)) return Sport.walk;
  if (RegExp(r'mountain|mtb|vtt|gravel').hasMatch(t)) return Sport.mtb;
  return Sport.road;
}

void _setTimes(List<Pt> p, List<DateTime?> t, ParsedFile f) {
  final has = t.isNotEmpty && t.first != null && t.last != null && t.last!.isAfter(t.first!);
  f.hasTime = has;
  if (has) {
    f.start = t.first!.toUtc();
    var last = 0;
    for (var i = 0; i < p.length; i++) {
      last = t[i] == null ? last : t[i]!.difference(t.first!).inSeconds;
      p[i].t = last;
    }
  }
  fillDistances(p);
}

ParsedFile decodeGpx(String s) {
  final x = XmlDocument.parse(s);
  final trk = _all(x, 'trk').firstOrNull;
  var nodes = _all(x, 'trkpt').toList();
  if (nodes.isEmpty) nodes = _all(x, 'rtept').toList();
  if (nodes.isEmpty) throw const FormatException('Aucune trace dans ce GPX.');
  final p = <Pt>[], t = <DateTime?>[];
  for (final n in nodes) {
    final hr = _txt(n, 'hr'), cad = _txt(n, 'cad'), pw = _txt(n, 'power') ?? _txt(n, 'PowerInWatts'), e = _txt(n, 'ele'), ti = _txt(n, 'time');
    p.add(Pt(
        lat: double.parse(n.getAttribute('lat')!), lon: double.parse(n.getAttribute('lon')!), ele: e == null ? null : double.tryParse(e),
        hr: double.tryParse(hr ?? '')?.round(), cad: double.tryParse(cad ?? '')?.round(), power: double.tryParse(pw ?? '')?.round()));
    t.add(ti == null ? null : DateTime.tryParse(ti));
  }
  String? direct(XmlElement? e, String k) => e?.childElements.where((c) => c.name.local == k).firstOrNull?.innerText.trim();
  final f = ParsedFile(pts: p, sport: sportFromText(direct(trk, 'type')), name: direct(trk, 'name'));
  _setTimes(p, t, f);
  return f;
}

ParsedFile decodeTcx(String s) {
  final x = XmlDocument.parse(s.trimLeft());
  final p = <Pt>[], t = <DateTime?>[];
  for (final n in _all(x, 'Trackpoint')) {
    final la = _txt(n, 'LatitudeDegrees'), lo = _txt(n, 'LongitudeDegrees'), hr = _all(n, 'HeartRateBpm').firstOrNull;
    p.add(Pt(
        lat: double.tryParse(la ?? ''), lon: double.tryParse(lo ?? ''), ele: double.tryParse(_txt(n, 'AltitudeMeters') ?? ''),
        dist: double.tryParse(_txt(n, 'DistanceMeters') ?? '') ?? 0,
        hr: hr == null ? null : int.tryParse(_txt(hr, 'Value') ?? ''),
        cad: int.tryParse(_txt(n, 'Cadence') ?? ''), power: double.tryParse(_txt(n, 'Watts') ?? '')?.round()));
    t.add(DateTime.tryParse(_txt(n, 'Time') ?? ''));
  }
  if (p.isEmpty) throw const FormatException('Aucune trace dans ce TCX.');
  double m = 0;
  for (final q in p) {
    m = q.dist = max(m, q.dist);
  }
  final sp = _all(x, 'Activity').firstOrNull?.getAttribute('Sport');
  final f = ParsedFile(pts: p, sport: sportFromText(sp));
  _setTimes(p, t, f);
  return f;
}

/// Détecte le format par le contenu (les partages Android perdent souvent l'extension).
ParsedFile parseAny(Uint8List b) {
  if (b.length > 2 && b[0] == 0x1F && b[1] == 0x8B) b = Uint8List.fromList(gzip.decode(b));
  if (b.length > 12 && String.fromCharCodes(b.sublist(8, 12)) == '.FIT') return decodeFit(b);
  final s = utf8.decode(b, allowMalformed: true), head = s.substring(0, min(2000, s.length));
  if (head.contains('<gpx')) return decodeGpx(s.substring(s.indexOf('<')));
  if (head.contains('TrainingCenterDatabase')) return decodeTcx(s.substring(s.indexOf('<')));
  throw const FormatException('Format non reconnu : il faut un fichier .fit, .gpx ou .tcx.');
}

/// Découpe un CSV avec guillemets (activities.csv de l'archive Strava).
List<List<String>> parseCsv(String s) {
  final rows = <List<String>>[];
  var row = <String>[], q = false;
  final c = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final x = s[i];
    if (q) {
      if (x == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          c.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        c.write(x);
      }
    } else if (x == '"') {
      q = true;
    } else if (x == ',') {
      row.add(c.toString());
      c.clear();
    } else if (x == '\n') {
      row.add(c.toString().trimRight());
      c.clear();
      rows.add(row);
      row = [];
    } else {
      c.write(x);
    }
  }
  if (c.isNotEmpty || row.isNotEmpty) rows.add([...row, c.toString()]);
  return rows;
}
