import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../core/models.dart';

/// Palette : nuit bleu ardoise, calcaire du sommet, jaune des bornes de col.
abstract final class C {
  static const bg = Color(0xFF131B22);
  static const card = Color(0xFF1C2730);
  static const high = Color(0xFF283641);
  static const line = Color(0xFF344451);
  static const text = Color(0xFFF2EEE6);
  static const mute = Color(0xFF9FB0BC);
  static const stone = Color(0xFFEDE7DA);
  static const ink = Color(0xFF1A232B);
  static const yellow = Color(0xFFFFC93C);
  static const green = Color(0xFF55BE8D);
  static const red = Color(0xFFF0694D);
  static const blue = Color(0xFF6CB8E6);
  static const earth = Color(0xFFDE9355);
  static const pink = Color(0xFFE08BB4);
  static const sage = Color(0xFFA9C48A);
}

extension SportUi on Sport {
  Color get color => switch (this) { Sport.road => const Color(0xFF3F93D0), Sport.mtb => const Color(0xFFD07A2E), Sport.run => const Color(0xFFC9619A), Sport.trail => const Color(0xFF7566EA), Sport.walk => const Color(0xFF4FA36B) };
  IconData get icon => switch (this) {
        Sport.road => Icons.directions_bike, Sport.mtb => Icons.terrain, Sport.run => Icons.directions_run, Sport.trail => Icons.hiking, Sport.walk => Icons.directions_walk
      };
  String get short => switch (this) { Sport.road => 'Route', Sport.mtb => 'VTT', Sport.run => 'Course', Sport.trail => 'Trail', Sport.walk => 'Marche' };
}

Color scoreColor(int? v) => v == null ? C.mute : v >= 75 ? C.green : v >= 50 ? C.yellow : C.red;

abstract final class T {
  static const num = TextStyle(fontFamily: 'BarlowCondensed', fontWeight: FontWeight.w600, color: C.text, height: 1);
  static const h1 = TextStyle(fontFamily: 'BarlowCondensed', fontWeight: FontWeight.w600, fontSize: 30, color: C.text, height: 1.05);
  static const h2 = TextStyle(fontFamily: 'BarlowCondensed', fontWeight: FontWeight.w600, fontSize: 21, color: C.text, height: 1.1);
  static const body = TextStyle(fontSize: 15.5, color: C.text, height: 1.4);
  static const small = TextStyle(fontSize: 13.5, color: C.mute, height: 1.35);
}

ThemeData ventouxTheme() {
  const s = ColorScheme.dark(
      primary: C.yellow, onPrimary: C.ink, secondary: C.blue, onSecondary: C.ink, surface: C.bg, onSurface: C.text, error: C.red, onError: C.ink,
      outline: C.line, surfaceContainerHighest: C.high, onSurfaceVariant: C.mute);
  final r = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const label = TextStyle(fontFamily: 'Barlow', fontWeight: FontWeight.w600, fontSize: 15.5);
  return ThemeData(
    useMaterial3: true, colorScheme: s, scaffoldBackgroundColor: C.bg, fontFamily: 'Barlow', splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(backgroundColor: C.bg, surfaceTintColor: Colors.transparent, elevation: 0, titleTextStyle: T.h2, centerTitle: false),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: r, minimumSize: const Size(48, 50), textStyle: label, disabledBackgroundColor: C.high, disabledForegroundColor: C.mute)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: r, minimumSize: const Size(48, 50), foregroundColor: C.text, side: const BorderSide(color: C.line), textStyle: label)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: r, minimumSize: const Size(48, 48), foregroundColor: C.yellow, textStyle: label)),
    inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: C.high, labelStyle: const TextStyle(color: C.mute), hintStyle: const TextStyle(color: C.mute),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.yellow, width: 1.5))),
    navigationBarTheme: NavigationBarThemeData(
        backgroundColor: C.card, indicatorColor: C.yellow, surfaceTintColor: Colors.transparent, height: 68,
        iconTheme: WidgetStateProperty.resolveWith((x) => IconThemeData(color: x.contains(WidgetState.selected) ? C.ink : C.mute)),
        labelTextStyle: WidgetStateProperty.resolveWith((x) => TextStyle(fontFamily: 'Barlow', fontSize: 12.5, fontWeight: FontWeight.w500, color: x.contains(WidgetState.selected) ? C.text : C.mute))),
    bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: C.card, surfaceTintColor: Colors.transparent, showDragHandle: true, dragHandleColor: C.line,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    dialogTheme: DialogThemeData(backgroundColor: C.card, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)), titleTextStyle: T.h2),
    snackBarTheme: SnackBarThemeData(backgroundColor: C.stone, contentTextStyle: const TextStyle(fontFamily: 'Barlow', color: C.ink, fontSize: 15), behavior: SnackBarBehavior.floating, shape: r),
    sliderTheme: const SliderThemeData(activeTrackColor: C.yellow, thumbColor: C.yellow, inactiveTrackColor: C.line, trackHeight: 6),
    dividerTheme: const DividerThemeData(color: C.line, space: 1),
  );
}

/// Élément signature : une borne de col. La calotte prend la couleur du score.
class Borne extends StatelessWidget {
  const Borne({super.key, required this.value, required this.label, this.width = 96});
  final int? value;
  final String label;
  final double width;

  @override
  Widget build(BuildContext context) {
    final w = width;
    return Semantics(
      label: '$label : ${value == null ? 'indisponible' : '$value sur 100'}',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: (value ?? 0).toDouble()),
        duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => CustomPaint(
          painter: _BornePainter(scoreColor(value)),
          size: Size(w, w * 1.22),
          child: SizedBox(
            width: w, height: w * 1.22,
            child: Padding(
              padding: EdgeInsets.only(top: w * .43),
              child: Column(children: [
                Text(value == null ? '–' : '${v.round()}', style: T.num.copyWith(fontSize: w * .48, color: C.ink, fontWeight: FontWeight.w700)),
                Text('/100', style: T.num.copyWith(fontSize: max(12, w * .125), color: const Color(0xFF55606A), fontWeight: FontWeight.w500)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _BornePainter extends CustomPainter {
  _BornePainter(this.cap);
  final Color cap;
  @override
  void paint(Canvas c, Size s) {
    final body = RRect.fromLTRBAndCorners(0, 0, s.width, s.height,
        topLeft: Radius.elliptical(s.width / 2, s.width * .42), topRight: Radius.elliptical(s.width / 2, s.width * .42),
        bottomLeft: Radius.circular(s.width * .08), bottomRight: Radius.circular(s.width * .08));
    c.drawRRect(body, Paint()..color = C.stone);
    c.save();
    c.clipRRect(body);
    c.drawRect(Rect.fromLTWH(0, 0, s.width, s.width * .36), Paint()..color = cap);
    c.restore();
  }

  @override
  bool shouldRepaint(_BornePainter o) => o.cap != cap;
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.onTap, this.pad = const EdgeInsets.all(18), this.color = C.card});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets pad;
  final Color color;
  @override
  Widget build(BuildContext context) => Material(
      color: color, borderRadius: BorderRadius.circular(22), clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, child: Padding(padding: pad, child: child)));
}

class SportDot extends StatelessWidget {
  const SportDot(this.sport, {super.key, this.size = 44});
  final Sport sport;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
      width: size, height: size, decoration: BoxDecoration(color: sport.color, borderRadius: BorderRadius.circular(size * .32)),
      child: Icon(sport.icon, color: C.ink, size: size * .56, semanticLabel: sport.label));
}

/// Chiffre + unité + libellé.
class Stat extends StatelessWidget {
  const Stat(this.label, this.value, {super.key, this.unit = '', this.size = 26, this.color = C.text});
  final String label, value, unit;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        FittedBox(
            fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Text.rich(TextSpan(text: value, style: T.num.copyWith(fontSize: size, color: color), children: [if (unit.isNotEmpty) TextSpan(text: ' $unit', style: T.num.copyWith(fontSize: size * .6, color: C.mute, fontWeight: FontWeight.w500))]))),
        const SizedBox(height: 3),
        Text(label, style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]);
}

class StatGrid extends StatelessWidget {
  const StatGrid(this.items, {super.key, this.cols = 3});
  final List<Stat> items;
  final int cols;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (_, b) => Wrap(runSpacing: 18, children: [for (final s in items) SizedBox(width: b.maxWidth / cols, child: Padding(padding: const EdgeInsets.only(right: 10), child: s))]));
}

class Choice<V> extends StatelessWidget {
  const Choice({super.key, required this.values, required this.value, required this.label, required this.onChanged, this.color, this.icon});
  final List<V> values;
  final V value;
  final String Function(V) label;
  final Color Function(V)? color;
  final IconData Function(V)? icon;
  final ValueChanged<V> onChanged;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final v in values)
          Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Pill(label(v), selected: v == value, color: color?.call(v) ?? C.yellow, icon: icon?.call(v), onTap: () => onChanged(v)))
      ]));
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.selected = false, this.color = C.yellow, this.icon, this.onTap, this.bg = C.high});
  final String text;
  final bool selected;
  final Color color, bg;
  final IconData? icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
      button: onTap != null, selected: selected,
      child: Material(
          color: selected ? color : bg, borderRadius: BorderRadius.circular(14),
          child: InkWell(
              borderRadius: BorderRadius.circular(14), onTap: onTap,
              child: Container(
                  constraints: const BoxConstraints(minHeight: 44), padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (icon != null) ...[Icon(icon, size: 19, color: selected ? C.ink : C.mute), const SizedBox(width: 7)],
                    Text(text, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: selected ? C.ink : C.text)),
                  ])))));
}

void toast(BuildContext c, String s) => ScaffoldMessenger.of(c)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(s), duration: Duration(milliseconds: 2500 + s.length * 35)));

Future<bool> confirm(BuildContext c, String title, String body, String action) async =>
    await showDialog<bool>(
        context: c,
        builder: (d) => AlertDialog(title: Text(title), content: Text(body, style: T.body), actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Annuler')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(action)),
            ])) ??
    false;

Future<V?> sheet<V>(BuildContext c, Widget child) => showModalBottomSheet<V>(
    context: c, isScrollControlled: true, useSafeArea: true,
    builder: (x) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(x).bottom),
        child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.viewPaddingOf(x).bottom), child: child)));

// ---------- Mise en forme française ----------
String fr(num v, [int d = 0]) {
  final s = v.abs().toStringAsFixed(d).split('.');
  final a = s[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]} ');
  final zero = double.parse(v.abs().toStringAsFixed(d)) == 0;
  return '${v < 0 && !zero ? '−' : ''}$a${d > 0 ? ',${s[1]}' : ''}';
}

String signed(num v, [int d = 0]) => v.round() > 0 || (d > 0 && v > 0) ? '+${fr(v, d)}' : fr(v, d);
String km(double m) => fr(m / 1000, m < 100000 ? 1 : 0);
String dur(int s) {
  final h = s ~/ 3600, m = (s % 3600 / 60).round();
  return m == 60 ? '${h + 1} h 00' : h > 0 ? '$h h ${m.toString().padLeft(2, '0')}' : '$m min';
}

String mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
String pace(double kmh) => kmh <= 0 ? '–' : mmss((3600 / kmh).round());

const _j = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
const _m = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String longDay(DateTime d) => '${_j[d.weekday - 1]} ${d.day == 1 ? '1er' : d.day} ${_m[d.month - 1]}';
String shortWd(DateTime d) => cap(_j[d.weekday - 1].substring(0, 3));
String relDay(DateTime d) {
  final n = daysBetween(DateTime.now(), d);
  return switch (n) { 0 => 'Aujourd’hui', 1 => 'Demain', -1 => 'Hier', _ => cap('${longDay(d)}${d.year != DateTime.now().year ? ' ${d.year}' : ''}') };
}
