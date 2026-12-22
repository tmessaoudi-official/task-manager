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
}

fun requestDrain(context: Context) {
    val ui = LabRuntime.uiApi
    if (ui != null && !LabRuntime.forceHeadless) {
        CoroutineScope(Dispatchers.Main).launch { ui.onInboxChanged() }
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
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val done = CompletableDeferred<String>()
        LabRuntime.headless = done
        val engine = FlutterEngine(applicationContext)
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "headlessMain"),
        )
        val result = withTimeoutOrNull(60_000) { done.await() }
        engine.destroy()
        LabRuntime.headless = null
        store.event(
            "headless_drain",
            JSONObject().put("ms", SystemClock.elapsedRealtime() - start).put("attempt", runAttemptCount)
                .put("finished", result != null).put("result", result?.let(::JSONObject) ?: JSONObject.NULL),
        )
        if (ColdPresses.active(applicationContext) && LabRuntime.uiApi == null) {
            // Only for the "app not running" series: the next press must find no process.
            Handler(Looper.getMainLooper()).postDelayed({
                if (LabRuntime.uiApi == null) Process.killProcess(Process.myPid())
            }, 3_000)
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
        val error = runCatching { write(store.meta("folder"), period) }.exceptionOrNull()
        store.event("backup", data.put("ok", error == null).put("error", error?.javaClass?.simpleName ?: JSONObject.NULL))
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
            val work = WorkManager.getInstance(context)
            for (hours in listOf(24L, 6L)) {
                work.enqueueUniquePeriodicWork(
                    "backup-$hours", ExistingPeriodicWorkPolicy.CANCEL_AND_REENQUEUE,
                    PeriodicWorkRequestBuilder<BackupWorker>(hours, TimeUnit.HOURS)
                        .setInputData(workDataOf("period" to "${hours}h")).build(),
                )
            }
        }

        fun stop(context: Context) =
            listOf(24, 6).forEach { WorkManager.getInstance(context).cancelUniqueWork("backup-$it") }
    }
}
