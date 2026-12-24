package app.nagdone.lab_native

import android.app.Activity
import android.app.Application
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import java.io.File
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/** Registered on every engine, the headless one included; each attach is recorded with its process id. */
class LabNativePlugin : FlutterPlugin, ActivityAware {
    private lateinit var host: LabHost
    private lateinit var events: LabEvents
    private var binding: ActivityPluginBinding? = null

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        host = LabHost(flutterPluginBinding.applicationContext)
        events = LabEvents(flutterPluginBinding.binaryMessenger)
        LabApi.setUp(flutterPluginBinding.binaryMessenger, host)
        LabStore.get(flutterPluginBinding.applicationContext)
            .event(
                "engine_attached",
                JSONObject().put("headless", LabRuntime.headless != null).put("process", Application.getProcessName()),
            )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        LabApi.setUp(binding.binaryMessenger, null)
        LabStore.get(binding.applicationContext).event("engine_detached")
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addActivityResultListener(host)
        host.activity = binding.activity
        LabRuntime.uiApi = events
        val store = LabStore.get(binding.activity)
        store.setMeta("ui_boot", store.boot().toString())
        rearmAll(binding.activity, "app_open")
    }

    override fun onDetachedFromActivity() {
        // Finishing: the user swiped the app away. Pressing Home keeps the screen, and turning the phone brings it back.
        binding?.activity?.let { LabStore.get(it).event("ui_closed", JSONObject().put("finishing", it.isFinishing)) }
        binding?.removeActivityResultListener(host)
        binding = null
        host.activity = null
        LabRuntime.uiApi = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()
}

class LabHost(private val context: Context) :
    LabApi, io.flutter.plugin.common.PluginRegistry.ActivityResultListener {
    var activity: Activity? = null
    private val store = LabStore.get(context)
    private val series = Handler(Looper.getMainLooper())
    private var folderChosen: CompletableDeferred<Boolean>? = null

    override fun condition(): String {
        val running = JSONArray()
        store.liveRuns().forEach { running.put(it.id) }
        store.meta("cold")?.let { running.put(JSONObject(it).getString("test")) }
        return snapshot(context)
            .put("manufacturer", Build.MANUFACTURER).put("model", Build.MODEL)
            .put("android", Build.VERSION.RELEASE).put("api", Build.VERSION.SDK_INT)
            .put("build", Build.DISPLAY).put("patch", Build.VERSION.SECURITY_PATCH)
            .put("zone", ZoneId.systemDefault().id)
            .put("lab", context.packageManager.getPackageInfo(context.packageName, 0).let { "${it.versionName}+${it.longVersionCode}" })
            .put("now", System.currentTimeMillis()).put("elapsed", SystemClock.elapsedRealtime())
            .put("boot", store.boot()).put("pid", Process.myPid())
            .put("process", Application.getProcessName())
            .put("folder_chosen", store.meta("folder") != null)
            .put("widget_count", widgets().size)
            .put("native_store", store.engineFacts())
            .put("running", running)
            .put("bluetooth_watched", store.meta("bluetooth") != null)
            .toString()
    }

    override fun startChain(
        test: String, offsetsSec: List<Long>, silent: Boolean, probesBeforeSec: List<Long>, controlsBeforeSec: List<Long>,
        backstop: Boolean,
    ) {
        cancelChain(test)
        val now = System.currentTimeMillis()
        val plan = offsetsSec.map { now + it * 1000 }
        store.putRun(test, "item-$test", "Lab: $test", plan, silent)
        store.setMeta("backstop:$test", if (backstop) "1" else null)
        store.setMeta("probes:$test", probesBeforeSec.joinToString(","))
        store.setMeta("controls:$test", controlsBeforeSec.joinToString(","))
        armRun(context, test)
        store.event(
            "chain_started",
            snapshot(context).put("test", test).put("plan", JSONArray(plan)).put("controls", JSONArray(controlsBeforeSec))
                .put("backstop", backstop),
        )
    }

    override fun cancelChain(test: String) {
        store.run(test)?.let {
            cancelRun(context, it)
            if (it.nextFireAt != null) store.event("chain_stopped", JSONObject().put("test", test))
        }
        store.dropRun(test)
        if (store.meta("cold")?.let { JSONObject(it).getString("test") } == test) ColdPresses.stop(context)
    }

    override fun readInbox(limit: Long): List<InboxAction> = store.pending(limit.toInt())
    override fun ackInbox(ids: List<String>) = store.ack(ids)

    override fun headlessDone(resultJson: String) {
        LabRuntime.headless?.complete(resultJson)
    }

    override fun startPresses(test: String, count: Long, gapMs: Long, cold: Boolean) {
        store.event("presses_started", snapshot(context).put("test", test).put("count", count).put("cold", cold))
        if (cold) {
            ColdPresses.start(context, test, count.toInt(), gapMs)
            return
        }
        ColdPresses.stop(context)
        LabRuntime.forceHeadless = true
        series.removeCallbacksAndMessages(null)
        repeat(count.toInt()) { i ->
            series.postDelayed({
                val item = "item-$test-${i + 1}"
                val press = donePress(context, test, item, SystemClock.elapsedRealtime())
                note(context, item, "Lab: press ${i + 1}", "Answers itself", true, null)
                press.send()
            }, i * gapMs)
        }
        series.postDelayed({ LabRuntime.forceHeadless = false }, count * gapMs + 180_000)
    }

    override fun requestDrain() = requestDrain(context)

    override fun postDone(itemId: String) =
        note(context, itemId, "Lab: press Done here", "With the app closed", false, donePress(context, "by_hand", itemId, 0))

    override fun setWidgetRows(rows: List<WidgetRow>, turnInSec: Long) {
        val zone = ZoneId.systemDefault()
        // The day start has minute precision; the turn is the first full minute at least that far away.
        val turn = Instant.now().plusSeconds(turnInSec + 59).truncatedTo(ChronoUnit.MINUTES)
        val dayStart = LocalTime.ofInstant(turn, zone)
        store.event(
            "widget_started",
            JSONObject().put("turn_at", turn.toEpochMilli()).put("widgets", widgets().size).put("first", rows.first().id),
        )
        store.setWidget(rows, dayStart)
        store.setMeta("widget", "1")
        armTurn(context, turn.toEpochMilli())
        CoroutineScope(Dispatchers.Default).launch { refreshWidget(context, "rows") }
    }

    private fun widgets() =
        AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, LabWidgetReceiver::class.java))

    override fun pinWidget() {
        AppWidgetManager.getInstance(context)
            .requestPinAppWidget(ComponentName(context, LabWidgetReceiver::class.java), null, null)
    }

    override suspend fun pickBackupFolder(): Boolean {
        val shown = activity ?: return false
        val chosen = CompletableDeferred<Boolean>().also { folderChosen = it }
        // Start in Documents: the root of the storage and Download cannot be granted.
        val documents = DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:Documents")
        shown.startActivityForResult(
            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).putExtra(DocumentsContract.EXTRA_INITIAL_URI, documents),
            FOLDER_REQUEST,
        )
        return chosen.await()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != FOLDER_REQUEST) return false
        val tree = data?.data?.takeIf { resultCode == Activity.RESULT_OK }
        if (tree != null) {
            context.contentResolver.takePersistableUriPermission(
                tree, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            store.setMeta("folder", tree.toString())
        }
        folderChosen?.complete(tree != null)
        folderChosen = null
        return true
    }

    override fun startBackup() = BackupWorker.start(context)
    override fun stopBackup() = BackupWorker.stop(context)

    override fun watchBluetooth(on: Boolean) {
        store.setMeta("bluetooth", if (on) "1" else null)
        store.event(if (on) "bluetooth_started" else "bluetooth_stopped", snapshot(context))
    }

    override fun holdsBytes(uri: String, bytes: ByteArray): Boolean =
        readable(uri).firstNotNullOf { runCatching { context.contentResolver.openInputStream(it) }.getOrNull() }
            .use { it.readBytes() }.contentEquals(bytes)

    /**
     * file_picker 13.6.3 returns only the path of the address it saved to: `/document/primary:Download/x.json` without
     * the provider in front. The two providers of Android itself are tried; a cloud folder stays unread. The path is
     * looked at first, because Uri.parse takes all that stands before the first colon for the scheme.
     */
    private fun readable(uri: String): List<Uri> = when {
        uri.startsWith("/document/") -> listOf("providers.downloads", "externalstorage").map {
            DocumentsContract.buildDocumentUri("com.android.$it.documents", Uri.decode(uri).removePrefix("/document/"))
        }
        uri.startsWith("/") -> listOf(Uri.fromFile(File(uri)))
        else -> listOf(Uri.parse(uri))
    }

    override fun logEvent(kind: String, dataJson: String) = store.event(kind, JSONObject(dataJson)).let { }

    override fun report(): String = JSONObject()
        .put("format", "nagdone-lab-report")
        .put("version", 2)
        .put("condition", JSONObject(condition()))
        .put("integrity", store.integrity())
        .put("fires", store.table("lab_fire"))
        .put("deliveries", store.table("deliveries"))
        .put("presses", store.table("lab_press"))
        .put("pending_actions", store.pending(1000).size)
        .put("runs", store.table("run_state"))
        .put("events", store.table("lab_event"))
        .toString(1)

    override fun integrity(): String = store.integrity()

    override fun clearResults() {
        store.liveRuns().forEach { cancelRun(context, it) }
        store.clear()
    }

    override fun openSettings(which: String) {
        val app = Uri.parse("package:${context.packageName}")
        val intent = when (which) {
            "exact" -> Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, app)
            "notifications" -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            "battery" -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app)
        }
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    private companion object {
        const val FOLDER_REQUEST = 7007
    }
}
