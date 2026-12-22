package app.nagdone.lab_native

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.provider.DocumentsContract
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject

/** State of the one process: which engine shows the app, and what a headless engine is waiting for. */
object LabRuntime {
    @Volatile var uiApi: LabEvents? = null
    @Volatile var headless: CompletableDeferred<String>? = null

    /** While set, drains run headless although the app is open: the two engines then compete (REM-013). */
    @Volatile var forceHeadless = false

    /** Work that must not be cut off by [endIdleProcess]. */
    val busy = AtomicInteger()
}

/** Ends the process a few seconds from now if nothing of the lab is left running in it. Alarms are not affected. */
fun endIdleProcess(context: Context) {
    val store = LabStore.get(context)
    Handler(Looper.getMainLooper()).postDelayed({
        if (LabRuntime.uiApi == null && LabRuntime.busy.get() == 0 && store.pending(1000).none { it.action == "done" }) {
            Process.killProcess(Process.myPid())
        }
    }, 3_000)
}

fun requestDrain(context: Context) {
    val ui = LabRuntime.uiApi
    if (ui != null && !LabRuntime.forceHeadless) {
        CoroutineScope(Dispatchers.Main).launch {
            runCatching { ui.onInboxChanged() }.onFailure {
                LabStore.get(context).event("ui_drain_failed", JSONObject().put("error", it.message ?: ""))
            }
        }
        return
    }
    WorkManager.getInstance(context).enqueueUniqueWork(
        "drain", ExistingWorkPolicy.APPEND_OR_REPLACE,
        OneTimeWorkRequestBuilder<DrainWorker>()
            .setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST).build(),
    )
}

/** Starts a Flutter engine on `headlessMain`, waits for its drain and stops it (AND-012). */
class DrainWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = withContext(Dispatchers.Main) {
        val store = LabStore.get(applicationContext)
        // Every press appends a drain. When an earlier one has already emptied the inbox, no engine is started.
        if (store.pending(1).isEmpty()) return@withContext Result.success()
        val start = SystemClock.elapsedRealtime()
        var result: String? = null
        var engine: FlutterEngine? = null
        LabRuntime.busy.incrementAndGet()
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            val done = CompletableDeferred<String>()
            LabRuntime.headless = done
            engine = FlutterEngine(applicationContext)
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "headlessMain"),
            )
            result = withTimeoutOrNull(60_000) { done.await() }
        } finally {
            // Also reached when the system stops the job early; that is a result worth keeping.
            engine?.destroy()
            LabRuntime.headless = null
            LabRuntime.busy.decrementAndGet()
            store.event(
                "headless_drain",
                JSONObject().put("ms", SystemClock.elapsedRealtime() - start).put("attempt", runAttemptCount)
                    .put("finished", result != null).put("stopped", if (isStopped) stopReason else JSONObject.NULL)
                    .put("result", result?.let(::JSONObject) ?: JSONObject.NULL),
            )
            // Only for the "app not running" series: the next press must find no process.
            if (ColdPresses.active(applicationContext)) endIdleProcess(applicationContext)
        }
        if (result != null) Result.success() else Result.retry()
    }
}

/** SPK-007: writes one small file into the granted folder and reads it back. */
class BackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val store = LabStore.get(applicationContext)
        val period = inputData.getString("period") ?: "now"
        val data = snapshot(applicationContext).put("period", period)
            .put("opened_since_boot", store.meta("ui_boot") == store.boot().toString())
        LabRuntime.busy.incrementAndGet()
        val error = runCatching { write(store.meta("folder"), period) }.exceptionOrNull()
        LabRuntime.busy.decrementAndGet()
        // Our own checks have fixed texts; a system message could name the folder, so only its type is kept.
        val text = error?.let { if (it is IllegalStateException) it.message else it.javaClass.simpleName }
        store.event("backup", data.put("ok", error == null).put("error", text ?: JSONObject.NULL))
        noteAlone(applicationContext, data.getBoolean("opened_since_boot"))
        Result.success()
    }

    private fun write(folder: String?, period: String) {
        val tree = Uri.parse(checkNotNull(folder) { "no folder" })
        val resolver = applicationContext.contentResolver
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val stamp = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd-HHmmss"))
        val file = checkNotNull(
            DocumentsContract.createDocument(resolver, parent, "text/plain", "nagdone-lab-$stamp-$period.txt"),
        ) { "not created" }
        val text = "Nagdone lab test file, written at $stamp. You can delete it."
        checkNotNull(resolver.openOutputStream(file)) { "not writable" }.use { it.write(text.toByteArray()) }
        val back = checkNotNull(resolver.openInputStream(file)).use { it.readBytes().decodeToString() }
        check(back == text) { "read back differs" }
    }

    companion object {
        fun start(context: Context) {
            check(LabStore.get(context).meta("folder") != null) { "Choose a folder first." }
            LabStore.get(context).event("backup_started", snapshot(context))
            val work = WorkManager.getInstance(context)
            for (hours in listOf(24L, 6L)) {
                work.enqueueUniquePeriodicWork(
                    "backup-$hours", ExistingPeriodicWorkPolicy.CANCEL_AND_REENQUEUE,
                    PeriodicWorkRequestBuilder<BackupWorker>(hours, TimeUnit.HOURS)
                        .setInputData(workDataOf("period" to "${hours}h")).build(),
                )
            }
        }

        /** For the emulators: WorkManager refuses to run a periodic job before its time, even when the system forces it. */
        fun once(context: Context) =
            WorkManager.getInstance(context).enqueue(OneTimeWorkRequestBuilder<BackupWorker>().build()).let { }

        fun stop(context: Context) =
            listOf(24, 6).forEach { WorkManager.getInstance(context).cancelUniqueWork("backup-$it") }
    }
}
