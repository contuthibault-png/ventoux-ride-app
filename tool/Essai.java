import btools.router.*;
import java.io.File;
import java.util.*;
/** Vitesse et résultats du moteur embarqué, avec les vraies données. */
public class Essai {
  static String go(String p, String ll) {
    RoutingContext rc = new RoutingContext(); rc.localFunction = "/tmp/bt/profils/" + p + ".brf"; rc.memoryclass = 128;
    RoutingParamCollector c = new RoutingParamCollector(); List<OsmNodeNamed> w = c.getWayPointList(ll);
    Map<String, String> m = new HashMap<>(); m.put("timode", "2"); m.put("alternativeidx", "0"); m.put("format", "geojson"); c.setParams(rc, w, m);
    RoutingEngine e = new RoutingEngine(null, null, new File("/tmp/bt/zones"), w, rc); e.quite = true; e.doRun(40000);
    return e.getErrorMessage() != null ? "ERREUR " + e.getErrorMessage() : e.getFoundTrack().distance + " m, D+ " + e.getFoundTrack().ascend + ", " + new FormatJson(rc).format(e.getFoundTrack()).length() + " car.";
  }
  public static void main(String[] a) {
    String loop = "5.1805,44.1246|5.22,44.09|5.16,44.03|5.10,44.09|5.1805,44.1246", leg = "5.1805,44.1246|5.22,44.09";
    for (int k = 0; k < 3; k++) for (String p : new String[]{"road", "mtb", "run", "trail", "foot"}) for (String l : new String[]{loop, leg}) {
      long t = System.nanoTime(); String r; try { r = go(p, l); } catch (Throwable x) { r = "EXC " + x; }
      System.out.println(p + (l == loop ? " boucle " : " troncon ") + (System.nanoTime() - t) / 1000000 + " ms " + r);
    }
  }
}
