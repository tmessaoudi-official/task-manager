package app.nagdone.lab_native

import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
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

const val CONTROL = "control"
const val EXACT = "exact"
const val BACKSTOP = "backstop"
const val TURN = "turn"
const val BACKSTOP_MS = 180_000L

private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)
private fun notifications(context: Context) = context.getSystemService(NotificationManager::class.java)

fun launchIntent(context: Context): PendingIntent = PendingIntent.getActivity(
    context, 0,
    context.packageManager.getLaunchIntentForPackage(context.packageName)!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
    FLAGS,
)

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
        .put("exact_allowed", alarms(context).canScheduleExactAlarms())
        .put("notifications_allowed", notifications(context).areNotificationsEnabled())
        .put("process_age_ms", SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime())
        .put("ui_open", LabRuntime.uiApi != null)
}

private fun alarmIntent(context: Context, kind: String, run: String, step: Int, plannedAt: Long): PendingIntent {
    val name = if (kind == CONTROL) "$kind/$run/$step" else "$kind/$run"
    val intent = Intent(context, AlarmReceiver::class.java)
        .setData(Uri.parse("lab://$name"))
        .putExtra("kind", kind)
        .putExtra("run", run)
        .putExtra("step", step)
        .putExtra("planned_at", plannedAt)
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
    val fire = alarmIntent(context, EXACT, run.id, run.nextStep, at)
    if (exact) {
        manager.setAlarmClock(AlarmManager.AlarmClockInfo(at, launchIntent(context)), fire)
    } else {
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, fire)
    }
    if (store.meta("backstop:$runId") != null) {
        manager.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, at + BACKSTOP_MS, alarmIntent(context, BACKSTOP, run.id, run.nextStep, at + BACKSTOP_MS),
        )
    }
    store.setArmed(run.id, exact)
}

/** The comparison alarm: an ordinary inexact one. If it is on time too, the test condition was not really active. */
fun armControl(context: Context, runId: String, step: Int, at: Long) =
    alarms(context).set(AlarmManager.RTC_WAKEUP, at, alarmIntent(context, CONTROL, runId, step, at))

fun cancelRun(context: Context, run: LabStore.Run) {
    val manager = alarms(context)
    manager.cancel(alarmIntent(context, EXACT, run.id, 0, 0))
    manager.cancel(alarmIntent(context, BACKSTOP, run.id, 0, 0))
    run.plan.indices.forEach { manager.cancel(alarmIntent(context, CONTROL, run.id, it, 0)) }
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
    alarms(context).setAlarmClock(AlarmManager.AlarmClockInfo(at, launchIntent(context)), press)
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
        val due = decide(run.plan, run.nextStep, now)
        // An alarm that is due this very moment may still be on its way: only the armed step decides, once.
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
    note(context, run.id, run.title, text, run.silent, donePress(context, "by_hand", run.itemId, 0))
}

fun note(context: Context, tag: String, title: String, text: String, silent: Boolean, done: PendingIntent?) {
    createChannels(context)
    val builder = Notification.Builder(context, if (silent) "gentle" else "loud")
        .setSmallIcon(android.R.drawable.ic_popup_reminder)
        .setContentTitle(title)
        .setContentText(text)
        .setContentIntent(launchIntent(context))
    done?.let { builder.addAction(Notification.Action.Builder(null, "Done", it).build()) }
    notifications(context).notify(tag, 1, builder.build())
}

fun unnote(context: Context, tag: String) = notifications(context).cancel(tag, 1)
