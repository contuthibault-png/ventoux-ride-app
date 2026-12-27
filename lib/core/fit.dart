import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'models.dart';

/// Origine des dates FIT : 31/12/1989 00:00 UTC.
final fitEpoch = DateTime.utc(1989, 12, 31);
int fitTime(DateTime d) => d.toUtc().difference(fitEpoch).inSeconds;
int semi(double deg) => (deg * 2147483648 / 180).round().clamp(-2147483648, 2147483647);
double deg(int s) => s * 180 / 2147483648;

const _crcTable = [
  0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, 0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400
];
int fitCrc(List<int> b, [int crc = 0]) {
  for (final x in b) {
    var t = _crcTable[crc & 0xF];
    crc = (crc >> 4) & 0x0FFF;
    crc = crc ^ t ^ _crcTable[x & 0xF];
    t = _crcTable[crc & 0xF];
    crc = (crc >> 4) & 0x0FFF;
    crc = crc ^ t ^ _crcTable[(x >> 4) & 0xF];
  }
  return crc;
}

/// Types de base FIT : octet de type, taille, valeur « absente ».
enum FT {
  enum_(0x00, 1, 0xFF),
  uint8(0x02, 1, 0xFF),
  sint32(0x85, 4, 0x7FFFFFFF),
  uint16(0x84, 2, 0xFFFF),
  uint32(0x86, 4, 0xFFFFFFFF),
  uint32z(0x8C, 4, 0),
  string(0x07, 0, 0);

  const FT(this.code, this.size, this.invalid);
  final int code, size, invalid;
}

/// Écrit un fichier FIT (en-tête 14 octets, définitions, données, CRC).
class FitWriter {
  final _b = BytesBuilder();
  final _defs = <String, int>{};
  final _slots = <int, String>{};
  var _next = 0;

  /// `fields` : (numéro de champ, type, valeur int/String/null, taille si chaîne).
  void message(int global, List<(int, FT, Object?, int)> fields) {
    final key = '$global:${fields.map((f) => '${f.$1}/${f.$2.code}/${f.$4}').join(',')}';
    var local = _defs[key];
    if (local == null) {
      local = _next++ % 16;
      _defs.remove(_slots[local]);
      _slots[local] = key;
      _defs[key] = local;
      _b.add([0x40 | local, 0, 0, global & 0xFF, global >> 8, fields.length]);
      for (final f in fields) {
        _b.add([f.$1, f.$2 == FT.string ? f.$4 : f.$2.size, f.$2.code]);
      }
    }
    _b.addByte(local);
    for (final f in fields) {
      if (f.$2 == FT.string) {
        _b.add(_str(f.$3 as String? ?? '', f.$4));
      } else {
        var v = (f.$3 as int?) ?? f.$2.invalid;
        for (var i = 0; i < f.$2.size; i++) {
          _b.addByte(v & 0xFF);
          v >>= 8;
        }
      }
    }
  }

  static List<int> _str(String s, int n) {
    // Coupe sans casser un caractère UTF-8 et garde un zéro final.
    var u = utf8.encode(s);
    while (u.length > n - 1) {
      s = s.substring(0, s.length - 1);
      u = utf8.encode(s);
    }
    return [...u, ...List.filled(n - u.length, 0)];
  }

  Uint8List finish() {
    final data = _b.toBytes();
    final h = [14, 0x20, 0x5C, 0x08, ..._le(data.length, 4), 0x2E, 0x46, 0x49, 0x54];
    final head = [...h, ..._le(fitCrc(h), 2)];
    final body = [...head, ...data];
    return Uint8List.fromList([...body, ..._le(fitCrc(body), 2)]);
  }

  static List<int> _le(int v, int n) => [for (var i = 0; i < n; i++) (v >> (8 * i)) & 0xFF];
}

(int, int) fitSport(Sport s) => switch (s) { Sport.road => (2, 7), Sport.mtb => (2, 8), Sport.run => (1, 0), Sport.trail => (1, 3), Sport.walk => (11, 0) };

const _turnFit = {'left': 6, 'right': 7, 'straight': 8, 'slight_left': 19, 'sharp_left': 20, 'slight_right': 21, 'sharp_right': 22, 'uturn': 23, 'summit': 1};

/// Parcours (Course) FIT : trace, altitude et points de navigation.
Uint8List encodeCourse(RoutePlan r, {DateTime? at}) {
  final t0 = fitTime(at ?? DateTime.now()), w = FitWriter();
  final (sp, sub) = fitSport(r.sport);
  final p = r.pts, v = r.sport.defaultKmh / 3.6;
  int ts(int i) => t0 + (p[i].dist / v).round();
  const no = 0;
  w.message(0, [(0, FT.enum_, 6, no), (1, FT.uint16, 255, no), (2, FT.uint16, 1, no), (3, FT.uint32z, 20270001, no), (4, FT.uint32, t0, no)]);
  w.message(31, [(4, FT.enum_, sp, no), (5, FT.string, r.name, 32), (7, FT.enum_, sub, no)]);
  final end = ts(p.length - 1), dur = (end - t0) * 1000;
  w.message(19, [
    (253, FT.uint32, end, no), (2, FT.uint32, t0, no),
    (3, FT.sint32, semi(p.first.lat!), no), (4, FT.sint32, semi(p.first.lon!), no),
    (5, FT.sint32, semi(p.last.lat!), no), (6, FT.sint32, semi(p.last.lon!), no),
    (7, FT.uint32, dur, no), (8, FT.uint32, dur, no), (9, FT.uint32, (r.distance * 100).round(), no),
    (21, FT.uint16, r.gain.round(), no), (0, FT.enum_, 9, no), (1, FT.enum_, 1, no),
  ]);
  w.message(21, [(253, FT.uint32, t0, no), (0, FT.enum_, 0, no), (1, FT.enum_, 0, no), (4, FT.uint8, 0, no)]);
  // Les points de navigation précèdent les enregistrements, comme dans les fichiers Garmin Connect.
  for (var k = 0; k < r.turns.length; k++) {
    final c = r.turns[k], q = p[c.index];
    w.message(32, [
      (254, FT.uint16, k, no), (1, FT.uint32, ts(c.index), no), (2, FT.sint32, semi(q.lat!), no), (3, FT.sint32, semi(q.lon!), no),
      (4, FT.uint32, (q.dist * 100).round(), no), (5, FT.enum_, _turnFit[c.type] ?? 0, no), (6, FT.string, c.label, 24),
    ]);
  }
  var last = -1;
  for (var i = 0; i < p.length; i++) {
    final q = p[i], alt = q.ele == null ? null : ((q.ele! + 500) * 5).round().clamp(0, 65534);
    last = max(last + 1, ts(i));
    w.message(20, [
      (253, FT.uint32, last, no), (0, FT.sint32, semi(q.lat!), no), (1, FT.sint32, semi(q.lon!), no),
      (2, FT.uint16, alt, no), (5, FT.uint32, (q.dist * 100).round(), no),
    ]);
  }
  w.message(21, [(253, FT.uint32, last, no), (0, FT.enum_, 0, no), (1, FT.enum_, 9, no), (4, FT.uint8, 0, no)]);
  return w.finish();
}

/// Séance structurée (Workout) FIT. Cibles en watts (vélo avec FTP connue) sinon en bpm.
Uint8List encodeWorkout(Session s, {required double? ftp, required int lthr, DateTime? at}) {
  final w = FitWriter();
  final (sp, _) = fitSport(s.sport);
  const no = 0;
  w.message(0, [(0, FT.enum_, 5, no), (1, FT.uint16, 255, no), (2, FT.uint16, 1, no), (3, FT.uint32z, 20270002, no), (4, FT.uint32, fitTime(at ?? DateTime.now()), no)]);
  w.message(26, [(4, FT.enum_, sp, no), (5, FT.uint32z, 32, no), (6, FT.uint16, s.steps.length, no), (8, FT.string, s.title, 32)]);
  const kinds = {'active': 0, 'rest': 1, 'warmup': 2, 'cooldown': 3};
  for (var i = 0; i < s.steps.length; i++) {
    final x = s.steps[i], pw = s.sport.bike && ftp != null && x.ftpLo != null;
    w.message(27, [
      (254, FT.uint16, i, no), (0, FT.string, x.name, 24),
      (1, FT.enum_, 0, no), (2, FT.uint32, x.seconds * 1000, no),
      (3, FT.enum_, pw ? 4 : 1, no), (4, FT.uint32, 0, no),
      (5, FT.uint32, pw ? 1000 + (x.ftpLo! * ftp / 100).round() : 100 + (x.hrLo * lthr / 100).round(), no),
      (6, FT.uint32, pw ? 1000 + (x.ftpHi! * ftp / 100).round() : 100 + (x.hrHi * lthr / 100).round(), no),
      (7, FT.enum_, kinds[x.kind] ?? 0, no),
    ]);
  }
  return w.finish();
}

class ParsedFile {
  ParsedFile({required this.pts, required this.sport, this.start, this.name, this.gain, this.kcal, this.hasTime = true, this.moving, this.distance, this.avgHr, this.avgPower});
  List<Pt> pts;
  Sport sport;
  DateTime? start;
  String? name;
  double? gain, distance;
  int? kcal, moving, avgHr, avgPower;
  bool hasTime;
}

class _Def {
  _Def(this.global, this.big, this.fields, this.dev);
  final int global, dev;
  final bool big;
  final List<(int, int, int)> fields;
}

/// Lit une activité ou un parcours FIT (iGPSPORT, Garmin, Wahoo, Strava...).
ParsedFile decodeFit(Uint8List b) {
  if (b.length < 14 || String.fromCharCodes(b.sublist(8, 12)) != '.FIT') throw const FormatException('Ce fichier n’est pas un FIT valide.');
  final bd = ByteData.sublistView(b);
  var o = b[0];
  final end = min(b.length, o + bd.getUint32(4, Endian.little));
  final defs = <int, _Def>{};
  final pts = <Pt>[];
  final times = <int>[];
  var lastTs = 0;
  int? sport, sub, startTs, kcal, ascent, moving, avgHr, avgPw, sesDist;
  String? name;
  var course = false;

  int? rd(int off, int size, int type, bool big) {
    final e = big ? Endian.big : Endian.little;
    final t = type & 0x1F;
    if (size < _minSize(t)) return null;
    switch (t) {
      case 0 || 2 || 13:
        final v = bd.getUint8(off);
        return v == 0xFF ? null : v;
      case 10:
        final v = bd.getUint8(off);
        return v == 0 ? null : v;
      case 1:
        final v = bd.getInt8(off);
        return v == 0x7F ? null : v;
      case 3:
        final v = bd.getInt16(off, e);
        return v == 0x7FFF ? null : v;
      case 4 || 11:
        final v = bd.getUint16(off, e);
        return v == 0xFFFF ? null : v;
      case 5:
        final v = bd.getInt32(off, e);
        return v == 0x7FFFFFFF ? null : v;
      case 6 || 12:
        final v = bd.getUint32(off, e);
        return v == 0xFFFFFFFF ? null : v;
    }
    return null;
  }

  while (o < end) {
    final h = b[o++];
    if (h & 0x80 == 0 && h & 0x40 != 0) {
      if (o + 5 > end) break;
      final big = b[o + 1] == 1, g = bd.getUint16(o + 2, big ? Endian.big : Endian.little), n = b[o + 4];
      o += 5;
      if (o + n * 3 > end) break;
      final f = [for (var i = 0; i < n; i++) (b[o + i * 3], b[o + i * 3 + 1], b[o + i * 3 + 2])];
      o += n * 3;
      var dev = 0;
      if (h & 0x20 != 0) {
        final m = b[o++];
        for (var i = 0; i < m; i++) {
          dev += b[o + i * 3 + 1];
        }
        o += m * 3;
      }
      defs[h & 0xF] = _Def(g, big, f, dev);
      continue;
    }
    final comp = h & 0x80 != 0, d = defs[comp ? (h >> 5) & 3 : h & 0xF];
    if (d == null) throw const FormatException('Fichier FIT abîmé.');
    final size = d.fields.fold(0, (a, f) => a + f.$2) + d.dev;
    if (o + size > end) break;
    final v = <int, int>{};
    var q = o;
    for (final f in d.fields) {
      if ((f.$3 & 0x1F) == 7) {
        if ((d.global == 31 && f.$1 == 5) || (d.global == 26 && f.$1 == 8)) {
          name = utf8.decode(b.sublist(q, q + f.$2).takeWhile((c) => c != 0).toList(), allowMalformed: true);
        }
      } else if (rd(q, f.$2, f.$3, d.big) case final x?) {
        v[f.$1] = x;
      }
      q += f.$2;
    }
    o += size;
    if (comp) {
      final off = h & 0x1F;
      lastTs += (off - (lastTs & 0x1F)) & 0x1F;
      v[253] = lastTs;
    } else if (v[253] != null) {
      lastTs = v[253]!;
    }
    switch (d.global) {
      case 0:
        course = v[0] == 6;
      case 20:
        if (v[253] == null) break;
        times.add(v[253]!);
        final alt = v[78] ?? v[2], sp = v[73] ?? v[6];
        pts.add(Pt(
            lat: v[0] == null || v[1] == null ? null : deg(v[0]!),
            lon: v[0] == null || v[1] == null ? null : deg(v[1]!),
            ele: alt == null ? null : alt / 5 - 500,
            hr: (v[3] ?? 0) == 0 ? null : v[3],
            cad: v[4],
            dist: (v[5] ?? -100) / 100,
            speed: sp == null ? null : sp / 1000,
            power: v[7]));
      case 18:
        sport = v[5] ?? sport;
        sub = v[6] ?? sub;
        startTs = v[2] ?? startTs;
        kcal = v[11] ?? kcal;
        ascent = v[22] ?? ascent;
        moving = v[8] ?? moving;
        sesDist = v[9] ?? sesDist;
        avgHr = v[16] ?? avgHr;
        avgPw = v[20] ?? avgPw;
      case 12:
        sport ??= v[0];
        sub ??= v[1];
      case 31:
        sport ??= v[4];
        sub ??= v[7];
    }
  }
  if (pts.isEmpty && sesDist == null) throw const FormatException('Aucun enregistrement dans ce fichier FIT.');
  final t0 = times.isEmpty ? (startTs ?? 0) : times.first;
  double d0 = 0;
  for (var i = 0; i < pts.length; i++) {
    pts[i].t = times[i] - t0;
    if (pts[i].dist < 0) pts[i].dist = d0;
    d0 = pts[i].dist = max(d0, pts[i].dist);
  }
  return ParsedFile(
      hasTime: !course, pts: pts, sport: sportFromFit(sport, sub), start: fitEpoch.add(Duration(seconds: t0)), name: name, gain: ascent?.toDouble(), kcal: kcal,
      moving: moving == null ? null : moving ~/ 1000, distance: sesDist == null ? null : sesDist / 100, avgHr: avgHr, avgPower: avgPw);
}

int _minSize(int t) => switch (t) { 0 || 1 || 2 || 10 || 13 => 1, 3 || 4 || 11 => 2, 5 || 6 || 12 => 4, _ => 99 };

Sport sportFromFit(int? s, int? sub) => switch (s) {
      1 => sub == 3 ? Sport.trail : Sport.run,
      11 || 17 => Sport.walk,
      _ => sub == 8 || sub == 9 || sub == 47 ? Sport.mtb : Sport.road,
    };
