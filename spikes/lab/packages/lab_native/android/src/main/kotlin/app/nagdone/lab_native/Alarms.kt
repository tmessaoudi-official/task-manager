package app.nagdone.lab_native

import android.Manifest.permission.BLUETOOTH_CONNECT
import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.usage.UsageStatsManager
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import org.json.JSONObject

const val PROBE = "probe"
const val EXACT = "exact"
const val CONTROL = "control"
const val BACKSTOP = "backstop"
const val TURN = "turn"
const val BACKSTOP_MS = 180_000L

private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)
private fun notifications(context: Context) = context.getSystemService(NotificationManager::class.java)

/** What the system says about the app at this instant; stored with every fire, so that a condition is shown, not assumed. */
fun snapshot(context: Context): JSONObject {
    val power = context.getSystemService(PowerManager::class.java)
    return JSONObject()
        .put("doze", power.isDeviceIdleMode)
        .put("light_doze", if (Build.VERSION.SDK_INT >= 33) power.isDeviceLightIdleMode else JSONObject.NULL)
        .put("screen_on", power.isInteractive)
        .put("locked", context.getSystemService(KeyguardManager::class.java).isKeyguardLocked)
        .put("charging", context.getSystemService(BatteryManager::class.java).isCharging)
        .put("power_save", power.isPowerSaveMode)
        .put("bucket", context.getSystemService(UsageStatsManager::class.java).appStandbyBucket)
        .put(
            "background_restricted",
            context.getSystemService(android.app.ActivityManager::class.java).isBackgroundRestricted,
        )
        .put("unrestricted_battery", power.isIgnoringBatteryOptimizations(context.packageName))
        .put("bluetooth_allowed", context.checkSelfPermission(BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED)
        .put("bluetooth_on", context.getSystemService(BluetoothManager::class.java)?.adapter?.isEnabled == true)
        .put("exact_allowed", alarms(context).canScheduleExactAlarms())
        .put("notifications_allowed", notifications(context).areNotificationsEnabled())
        .put("process_age_ms", SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime())
        .put("ui_open", LabRuntime.uiApi != null)
}

private fun alarmIntent(
    context: Context, kind: String, run: String, step: Int, plannedAt: Long, exact: Boolean = false, slot: Int = 0,
): PendingIntent {
    val name = "$kind/$run/$slot"
    val intent = Intent(context, AlarmReceiver::class.java)
        .setData(Uri.parse("lab://$name"))
        .putExtra("kind", kind)
        .putExtra("run", run)
        .putExtra("step", step)
        .putExtra("planned_at", plannedAt)
        .putExtra("armed_exact", exact)
        .putExtra("planned_elapsed", SystemClock.elapsedRealtime() + plannedAt - System.currentTimeMillis())
        .putExtra("planned_boot", LabStore.get(context).boot())
    return PendingIntent.getBroadcast(context, 0, intent, FLAGS)
}

/** Arms the next fire of a run: one exact alarm at a time (REM-005), or an inexact pair without the permission (REM-006). */
fun armRun(context: Context, runId: String) {
    val store = LabStore.get(context)
    val run = store.run(runId) ?: return
    val at = run.nextFireAt ?: return
    val manager = alarms(context)
    val exact = manager.canScheduleExactAlarms()
    val fire = alarmIntent(context, EXACT, run.id, run.nextStep, at, exact)
    if (exact) {
        // No intent to show: a tap on the phone's "next alarm" line would open the app and spoil the tests that need it closed.
        manager.setAlarmClock(AlarmManager.AlarmClockInfo(at, null), fire)
    } else {
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, fire)
    }
    if (store.meta("backstop:$runId") != null) {
        manager.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, at + BACKSTOP_MS, alarmIntent(context, BACKSTOP, run.id, run.nextStep, at + BACKSTOP_MS),
        )
    }
    seconds(store, "probes:$runId").forEachIndexed { slot, before ->
        val probeAt = at - before * 1000
        if (probeAt > System.currentTimeMillis()) {
            // Exact, because an inexact one may be held until Doze is over; unlike an alarm clock it does not end Doze.
            val probe = alarmIntent(context, PROBE, run.id, run.nextStep, probeAt, slot = slot)
            if (exact) manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, probeAt, probe)
            else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, probeAt, probe)
        }
    }
    seconds(store, "controls:$runId").forEachIndexed { slot, before ->
        val controlAt = at - before * 1000
        if (controlAt > System.currentTimeMillis()) {
            // A plain alarm, which a restricted app or a sleeping phone may not get in time: its lateness is the control.
            val control = alarmIntent(context, CONTROL, run.id, run.nextStep, controlAt, slot = slot)
            if (exact) manager.setExact(AlarmManager.RTC_WAKEUP, controlAt, control)
            else manager.set(AlarmManager.RTC_WAKEUP, controlAt, control)
        }
    }
    store.setArmed(run.id, exact)
}

private fun seconds(store: LabStore, key: String): List<Long> =
    store.meta(key)?.split(",")?.filter { it.isNotEmpty() }?.map { it.toLong() } ?: emptyList()

fun cancelRun(context: Context, run: LabStore.Run) {
    val manager = alarms(context)
    manager.cancel(alarmIntent(context, EXACT, run.id, 0, 0))
    manager.cancel(alarmIntent(context, BACKSTOP, run.id, 0, 0))
    for (kind in listOf(PROBE, CONTROL)) {
        seconds(LabStore.get(context), "${kind}s:${run.id}").indices.forEach {
            manager.cancel(alarmIntent(context, kind, run.id, 0, 0, slot = it))
        }
    }
    notifications(context).cancel(run.id, 1)
}

fun armTurn(context: Context, at: Long) {
    val manager = alarms(context)
    val intent = alarmIntent(context, TURN, "widget", 0, at)
    if (manager.canScheduleExactAlarms()) manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
    else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
}

/** An exact alarm that is itself the press on Done: with the app closed, the press is what starts the process. */
fun armPress(context: Context, test: String, itemId: String, at: Long) {
    val press = donePress(context, test, itemId, SystemClock.elapsedRealtime() + at - System.currentTimeMillis())
    alarms(context).setAlarmClock(AlarmManager.AlarmClockInfo(at, null), press)
}

fun donePress(context: Context, test: String, itemId: String, sentElapsed: Long): PendingIntent {
    val intent = Intent(context, ActionReceiver::class.java)
        .setData(Uri.parse("lab://done/$itemId"))
        .putExtra("test", test)
        .putExtra("item", itemId)
        .putExtra("sent_elapsed", sentElapsed)
    return PendingIntent.getBroadcast(context, 0, intent, FLAGS)
}

/** Re-arms every live chain and announces what was missed (REM-007, REM-018). */
fun rearmAll(context: Context, why: String) {
    val store = LabStore.get(context)
    val now = System.currentTimeMillis()
    val missedRuns = store.liveRuns().count { run ->
        // While the backstop is being measured, opening the app must not repair what it is there to repair.
        if (why == "app_open" && store.meta("backstop:${run.id}") != null && now < run.plan.last() + 2 * BACKSTOP_MS) {
            store.event("opened_early", JSONObject().put("test", run.id))
            return@count false
        }
        val due = decide(run.plan, run.nextStep, now)
        due.post?.let { post(context, run, it, null) }
        due.missed?.let { post(context, run, it.last, run.plan[it.first]) }
        val step = due.post ?: due.missed?.last
        if (step != null) {
            val plannedAt = due.missed?.let { run.plan[it.first] } ?: run.plan[step]
            store.delivered(run, step, plannedAt, System.currentTimeMillis(), due.next, exact = false, catchUp = due.missed != null)
        }
        armRun(context, run.id)
        step != null
    }
    store.event("rearm", snapshot(context).put("why", why).put("runs_behind", missedRuns))
}

fun createChannels(context: Context) = notifications(context).createNotificationChannels(
    listOf(
        NotificationChannel("loud", "Lab reminders", NotificationManager.IMPORTANCE_HIGH),
        NotificationChannel("gentle", "Lab, silent", NotificationManager.IMPORTANCE_LOW),
    ),
)

private val clock = DateTimeFormatter.ofPattern("HH:mm:ss")
fun clockText(at: Long): String =
    LocalTime.ofInstant(java.time.Instant.ofEpochMilli(at), ZoneId.systemDefault()).format(clock)

fun post(context: Context, run: LabStore.Run, step: Int, missedAt: Long?) {
    val text = if (missedAt == null) "Fire ${step + 1} of ${run.plan.size}, planned ${clockText(run.plan[step])}"
    else "Missed at ${clockText(missedAt)}"
    // No Done and no tap target: either would end the test it belongs to.
    note(context, run.id, run.title, text, run.silent, null)
}

fun note(context: Context, tag: String, title: String, text: String, silent: Boolean, done: PendingIntent?) {
    createChannels(context)
    val builder = Notification.Builder(context, if (silent) "gentle" else "loud")
        .setSmallIcon(android.R.drawable.ic_popup_reminder)
        .setContentTitle(title)
        .setContentText(text)
    done?.let { builder.addAction(Notification.Action.Builder(null, "Done", it).build()) }
    notifications(context).notify(tag, 1, builder.build())
}

/** Tells the user when the days alone are over, so that nobody opens the app to look (SPK-001, SPK-007). */
fun noteAlone(context: Context, openedSinceBoot: Boolean) {
    val store = LabStore.get(context)
    val started = store.backupStartedAt() ?: return
    val firing = store.run("three_days")?.nextFireAt != null
    // A backup that never works must not keep the user waiting for ever.
    val enough = store.backupFiles() >= 3 || !firing && System.currentTimeMillis() - started > 3 * 86_400_000L
    if (enough && !firing) {
        note(context, "backup", "Lab: the three days are done", "You can open the app now.", true, null)
    } else if (!enough && openedSinceBoot && System.currentTimeMillis() - started > 3_600_000) {
        note(context, "backup", "Lab: restart the phone now", "The three days have not begun yet.", true, null)
    }
}

fun unnote(context: Context, tag: String) = notifications(context).cancel(tag, 1)
