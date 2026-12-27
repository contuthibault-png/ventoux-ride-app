package fr.contu.ventoux_ride

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/** Reçoit les fichiers partagés (.fit, .gpx, .tcx, .zip) et le retour de connexion Strava. */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private val files = mutableListOf<Map<String, String>>()
    private var link: String? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val main = Handler(Looper.getMainLooper())
        MethodChannel(engine.dartExecutor.binaryMessenger, "ventoux/moteur").setMethodCallHandler { call, result ->
            when (call.method) {
                "route" -> Moteur.pool.execute {
                    try {
                        val r = Moteur.route(call.argument("dir")!!, call.argument("lonlats")!!, call.argument("profile")!!, call.argument("seconds")!!)
                        main.post { result.success(r) }
                    } catch (t: Throwable) {
                        main.post { result.error("route", t.message ?: t.toString(), null) }
                    }
                }
                "appareil" -> {
                    val m = ActivityManager.MemoryInfo()
                    (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(m)
                    result.success(mapOf("ram" to m.totalMem, "arm64" to Build.SUPPORTED_ABIS.contains("arm64-v8a"), "libre" to StatFs(filesDir.path).availableBytes, "sdk" to Build.VERSION.SDK_INT))
                }
                else -> result.notImplemented()
            }
        }
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "ventoux/inbox").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    synchronized(files) {
                        result.success(mapOf("files" to files.toList(), "link" to link))
                        files.clear()
                        link = null
                    }
                } else result.notImplemented()
            }
        }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (state == null) handle(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    @Suppress("DEPRECATION")
    private fun handle(i: Intent?) {
        if (i == null || i.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val data = i.data
        if (data?.scheme == "ventouxride") {
            synchronized(files) { link = data.toString() }
            channel?.invokeMethod("new", null)
            return
        }
        val uris: List<Uri> = when (i.action) {
            Intent.ACTION_VIEW -> listOfNotNull(data)
            Intent.ACTION_SEND -> listOfNotNull(i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            Intent.ACTION_SEND_MULTIPLE -> i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: emptyList()
            else -> emptyList()
        }.filter { it.scheme == "content" }
        if (uris.isEmpty()) return
        thread {
            val dir = File(cacheDir, "recus").apply { mkdirs() }
            for ((n, u) in uris.withIndex()) {
                try {
                    val name = contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                        if (it.moveToFirst()) it.getString(0) else null
                    } ?: "fichier"
                    val out = File(dir, "${System.nanoTime()}_$n")
                    contentResolver.openInputStream(u)?.use { s -> out.outputStream().use { s.copyTo(it) } }
                    synchronized(files) { files.add(mapOf("name" to name, "path" to out.path)) }
                } catch (_: Exception) {
                }
            }
            runOnUiThread { channel?.invokeMethod("new", null) }
        }
    }
}
