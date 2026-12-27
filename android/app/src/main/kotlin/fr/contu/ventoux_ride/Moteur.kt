package fr.contu.ventoux_ride

import btools.router.FormatJson
import btools.router.ProfileCache
import btools.router.RoutingContext
import btools.router.RoutingEngine
import btools.router.RoutingParamCollector
import java.io.File
import java.util.concurrent.Executors

/** Moteur d'itinéraires BRouter exécuté dans le téléphone (licence MIT). */
object Moteur {
    val pool = Executors.newFixedThreadPool(maxOf(2, minOf(4, Runtime.getRuntime().availableProcessors() - 1)))

    init {
        ProfileCache.setSize(6)
    }

    /** Renvoie le GeoJSON de l'itinéraire, ou lève une exception avec le message du moteur. */
    fun route(dir: String, lonlats: String, profile: String, seconds: Int): String {
        val rc = RoutingContext()
        rc.localFunction = "$dir/profils/$profile.brf"
        rc.memoryclass = 128
        val col = RoutingParamCollector()
        val pts = col.getWayPointList(lonlats)
        col.setParams(rc, pts, hashMapOf("timode" to "2", "alternativeidx" to "0", "format" to "geojson"))
        val e = RoutingEngine(null, null, File(dir, "zones"), pts, rc)
        e.quite = true
        e.doRun(seconds * 1000L)
        e.errorMessage?.let { throw IllegalStateException(it) }
        val t = e.foundTrack ?: throw IllegalStateException("no track found")
        return FormatJson(rc).format(t)
    }
}
