import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'services/app_state.dart';
import 'ui/activities.dart';
import 'ui/coach_page.dart';
import 'ui/home.dart';
import 'ui/map_page.dart';
import 'ui/plan_page.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.light, systemNavigationBarColor: C.card, systemNavigationBarIconBrightness: Brightness.light));
  final state = AppState();
  state.init();
  runApp(AppScope(state: state, child: const VentouxApp()));
}

class VentouxApp extends StatelessWidget {
  const VentouxApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'Ventoux Ride', debugShowCheckedModeBanner: false, theme: ventouxTheme(), locale: const Locale('fr'), supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates, home: const Shell());
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Retour dans l'appli : on va chercher les nouvelles sorties. Départ : l'IA rend sa mémoire.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final a = app;
    if (a == null || !a.ready) return;
    if (s == AppLifecycleState.resumed) a.autoSync();
    if (s == AppLifecycleState.paused && !a.thinking) a.ai.unload();
  }

  int tab = 0;
  final seen = <int>{0};
  AppState? app;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (app == null) {
      app = AppScope.of(context);
      app!.openMap.addListener(() {
        if (app!.openMap.value != null) go(2);
      });
      app!.addListener(_banner);
    }
  }

  void _banner() {
    final b = app!.banner;
    if (b == null || !mounted) return;
    app!.clearBanner();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) toast(context, b);
    });
  }

  void go(int i) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      seen.add(i);
      tab = i;
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context);
    if (!a.ready) return const Scaffold(body: Center(child: Borne(value: null, label: 'Chargement', width: 110)));
    final pages = [SafeArea(bottom: false, child: HomePage(go: go)), CoachPage(go: go), const MapPage(), SafeArea(bottom: false, child: PlanPage(go: go)), const SafeArea(bottom: false, child: ActivitiesPage())];
    return PopScope(
        canPop: tab == 0,
        onPopInvokedWithResult: (did, _) {
          if (!did) go(0);
        },
        child: Scaffold(
            body: Column(children: [
              Expanded(child: IndexedStack(index: tab, children: [for (var i = 0; i < pages.length; i++) seen.contains(i) ? pages[i] : const SizedBox()])),
              if (a.importProgress != null)
                Material(
                    color: C.card,
                    child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                        child: Row(children: [
                          Text('Calcul des sorties, ${(a.importProgress! * 100).round()} %', style: T.small.copyWith(color: C.text)),
                          const SizedBox(width: 14),
                          Expanded(child: LinearProgressIndicator(value: a.importProgress, minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: C.high)),
                        ]))),
            ]),
            bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: go, destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Accueil'),
              NavigationDestination(icon: Icon(Icons.forum_outlined), selectedIcon: Icon(Icons.forum), label: 'Coach'),
              NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Carte'),
              NavigationDestination(icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event), label: 'Calendrier'),
              NavigationDestination(icon: Icon(Icons.insights), label: 'Stats'),
            ])));
  }
}
