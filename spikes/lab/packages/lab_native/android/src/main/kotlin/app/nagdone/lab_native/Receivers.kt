package app.nagdone.lab_native

import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Process
import android.os.SystemClock
import java.io.File
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONObject

/** Every alarm of the lab ends here; a probe and a control are only recorded. None of this starts the Flutter engine (REM-008). */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val firedAt = System.currentTimeMillis()
        val kind = intent.getStringExtra("kind") ?: return
        val runId = intent.getStringExtra("run") ?: return
        val step = intent.getIntExtra("step", 0)
        val plannedAt = intent.getLongExtra("planned_at", 0)
        val store = LabStore.get(context)
        store.fire(
            runId, step, kind, plannedAt,
            intent.getLongExtra("planned_elapsed", 0), intent.getIntExtra("planned_boot", -1),
            snapshot(context).put("armed_exact", intent.getBooleanExtra("armed_exact", false)),
        )
        when (kind) {
            EXACT -> {
                val run = store.run(runId) ?: return
                if (run.decided || run.nextFireAt != plannedAt) return
                post(context, run, step, null)
                val next = (step + 1).takeIf { it < run.plan.size }
                store.delivered(run, step, plannedAt, firedAt, next, intent.getBooleanExtra("armed_exact", false), catchUp = false)
                armRun(context, runId)
                if (runId == "three_days" && next == null) noteAlone(context, openedSinceBoot = false)
            }
            BACKSTOP -> {
                val run = store.run(runId) ?: return
                // The exact alarm of this step never came: the inexact one behind it announces it and goes on.
                if (!run.decided && run.nextFireAt == plannedAt - BACKSTOP_MS) rearmAll(context, "backstop")
            }
            TURN -> {
                val pending = goAsync()
                CoroutineScope(Dispatchers.Default).launch {
                    try {
                        refreshWidget(
                            context, "turn",
                            snapshot(context).put("late_ms", firedAt - plannedAt).put("first", store.widgetRows().firstOrNull()?.id ?: ""),
                        )
                        armTurn(context, nextTurn(Instant.now(), ZoneId.systemDefault(), store.dayStart()).toEpochMilli())
                    } finally {
                        pending.finish()
                    }
                }
            }
        }
    }
}

/** Done on a notification: handled here to the end, then a drain is requested (REM-010, REM-011). */
class ActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val received = SystemClock.elapsedRealtime()
        val start = SystemClock.elapsedRealtimeNanos()
        val age = received - Process.getStartElapsedRealtime()
        val itemId = intent.getStringExtra("item") ?: return
        val test = intent.getStringExtra("test") ?: "by_hand"
        val store = LabStore.get(context)
        val run = store.liveRuns().filter { it.itemId == itemId }
        val (action, runs) = store.done(itemId)
        run.forEach { cancelRun(context, it) }
        (runs + itemId).forEach { unnote(context, it) }
        requestDrain(context)
        val receiverUs = (SystemClock.elapsedRealtimeNanos() - start) / 1000
        store.press(action, test, intent.getLongExtra("sent_elapsed", 0), received, receiverUs, age)
        ColdPresses.pressed(context, itemId)
    }
}

/** A series of presses with the app not running: each press arms the next one, and the drain ends the process. */
object ColdPresses {
    fun start(context: Context, test: String, count: Int, gapMs: Long) {
        LabStore.get(context).setMeta("cold", JSONObject().put("test", test).put("left", count).put("gap", gapMs).toString())
        next(context)
    }

    fun stop(context: Context) = LabStore.get(context).setMeta("cold", null)

    fun active(context: Context) = LabStore.get(context).meta("cold") != null

    /** Only the press the series is waiting for moves it on. */
    fun pressed(context: Context, itemId: String) {
        val state = LabStore.get(context).meta("cold")?.let(::JSONObject) ?: return
        if (state.optString("item") == itemId) next(context)
    }

    /** A restart or a task cleaner may have removed the one alarm the series hangs on. */
    fun resume(context: Context) {
        val state = LabStore.get(context).meta("cold")?.let(::JSONObject) ?: return
        val at = state.optLong("at")
        if (state.has("item") && at < System.currentTimeMillis() - 10_000) next(context)
        else if (state.has("item")) armPress(context, state.getString("test"), state.getString("item"), at)
    }

    private fun next(context: Context) {
        val store = LabStore.get(context)
        val state = store.meta("cold")?.let(::JSONObject) ?: return
        val left = state.getInt("left")
        if (left == 0) {
            store.setMeta("cold", null)
            return
        }
        val item = "item-${state.getString("test")}-$left"
        val at = System.currentTimeMillis() + state.getLong("gap")
        store.setMeta("cold", state.put("left", left - 1).put("item", item).put("at", at).toString())
        note(context, item, "Lab: press $left", "Answers itself at ${clockText(at)}", true, null)
        armPress(context, state.getString("test"), item, at)
    }
}

/** Restart, update, clock, zone, exact-alarm permission: re-arm from the native store (REM-007). */
class SystemReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action?.substringAfterLast('.') ?: return
        rearmAll(context, action)
        if (action == "BOOT_COMPLETED") unnote(context, "backup")
        ColdPresses.resume(context)
        val store = LabStore.get(context)
        if (store.meta("widget") != null) {
            armTurn(context, nextTurn(Instant.now(), ZoneId.systemDefault(), store.dayStart()).toEpochMilli())
        }
    }
}

/** SPK-003. The device is reported as a number; its name and address never leave the phone. */
class BluetoothReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val connected = when (intent.action) {
            BluetoothDevice.ACTION_ACL_CONNECTED -> true
            BluetoothDevice.ACTION_ACL_DISCONNECTED -> false
            else -> return
        }
        val device = if (android.os.Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
        } else {
            @Suppress("DEPRECATION") intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
        }
        val store = LabStore.get(context)
        // Recorded only while the test runs: a diary of the user's devices is nobody's business.
        if (store.meta("bluetooth") == null) return
        val number = device?.let { store.deviceNumber(it.address) } ?: 0
        val kind = if (connected) "bt_connect" else "bt_disconnect"
        store.event(kind, snapshot(context).put("device", number).put("transport", intent.getIntExtra("android.bluetooth.device.extra.TRANSPORT", -1)))
        val what = if (connected) "connected" else "disconnected"
        note(context, "bt", "Bluetooth device $number $what", "Seen at ${clockText(System.currentTimeMillis())}", true, null)
        // Otherwise the process stays in memory and the next event would not find the app closed.
        endIdleProcess(context)
    }
}

/**
 * Lets a computer drive the lab over ADB with the same code the buttons use. The manifest protects it with
 * android.permission.DUMP, which the shell holds and ordinary apps cannot get.
 */
class CommandReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val lab = LabHost(context)
        val test = intent.getStringExtra("test") ?: "adb"
        when (val command = intent.getStringExtra("cmd")) {
            "chain" -> {
                val gap = intent.getIntExtra("gap", 60).toLong()
                val first = intent.getIntExtra("first", gap.toInt()).toLong()
                lab.startChain(
                    test, List(intent.getIntExtra("n", 7)) { first + gap * it }, true,
                    listOf(intent.getIntExtra("probe", 0).toLong()).filter { it > 0 },
                    listOf(intent.getIntExtra("control", 0).toLong()).filter { it > 0 },
                    intent.getBooleanExtra("backstop", false),
                )
            }
            "presses" -> lab.startPresses(
                test, intent.getIntExtra("n", 20).toLong(), intent.getIntExtra("gap_ms", 45_000).toLong(),
                intent.getBooleanExtra("cold", true),
            )
            "report" -> File(context.getExternalFilesDir(null), "report.json").writeText(lab.report())
            "clear" -> lab.clearResults()
            "backup" -> BackupWorker.once(context, intent.getStringExtra("period") ?: "now", intent.getIntExtra("tries", 3))
            "ui" -> {
                val ui = LabRuntime.uiApi
                if (ui == null) resultData = "app not open"
                else CoroutineScope(Dispatchers.Main).launch { ui.onCommand(test) }
            }
            else -> LabStore.get(context).event("unknown_command", JSONObject().put("cmd", command ?: ""))
        }
        resultCode = android.app.Activity.RESULT_OK
    }
}
