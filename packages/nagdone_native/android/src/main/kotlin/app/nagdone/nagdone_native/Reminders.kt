package app.nagdone.nagdone_native

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.text.format.DateFormat
import java.time.ZoneId
import java.util.Date
import java.util.Locale

/** Alarms and notifications, with no Dart running (REM-005 to REM-010, REM-018). */
class Reminders(private val context: Context) {
    private val store = NativeStore.get(context)
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)

    fun sync(runs: List<PlannedChain>) {
        val now = System.currentTimeMillis()
        val known = store.all().filter { !it.decided }.map { it.id }.toSet()
        store.replace(runs, now).forEach(::silence)
        // A completion that was undone gets its last notification back, without a sound.
        store.undecided().filter { it.id !in known && store.hasFired(it.id) }.forEach(::repost)
        settle()
    }

    /** Posts what is due or was missed, then holds one alarm for each of the earliest runs. */
    fun settle() {
        store.moveTo(ZoneId.systemDefault())
        val now = System.currentTimeMillis()
        val exact = alarms.canScheduleExactAlarms()
        for (run in store.undecided()) {
            val due = decide(run.plan, run.nextStep, now)
            if (due.post == null) continue
            if (canPost(run.plan[due.post].channel)) {
                post(run, due.post, due.missedFrom)
                store.delivered(run, due, System.currentTimeMillis(), exact)
                Live.changed()
            } else {
                store.waitFor(run, due.next)
            }
        }
        val waiting = store.undecided().filter { it.nextFireAt != null }
        waiting.drop(ALARMS).filter { it.armed }.forEach {
            alarms.cancel(fire(it.id, 0))
            store.setArmed(it.id, armed = false, exact)
        }
        for (run in waiting.take(ALARMS)) {
            val at = run.nextFireAt!!
            // Only an alarm clock is never moved by the system; the phone shows the earliest as its next alarm.
            if (exact) alarms.setAlarmClock(AlarmManager.AlarmClockInfo(at, open(run.itemId)), fire(run.id, at))
            else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, fire(run.id, at))
            store.setArmed(run.id, armed = true, exact)
        }
    }

    /** A restart and an update empty the shade: what had come and has no answer comes back, silently (REM-007). */
    fun repostAll() = store.undecided().forEach(::repost)

    private fun repost(run: RunRow) {
        val last = run.nextStep - 1
        if (last >= 0 && canPost(run.plan[last].channel)) post(run, last, null, silent = true)
    }

    fun done(runId: String) {
        val run = store.run(runId) ?: return
        if (!run.decided) store.done(run, System.currentTimeMillis())
        store.all().filter { it.itemId == run.itemId }.forEach(::silence)
        settle()
        Live.changed()
    }

    fun snooze(runId: String) {
        val run = store.run(runId) ?: return
        val now = System.currentTimeMillis()
        val until = now + SNOOZE_MS
        val chain = planChain(run.level, until, store.time("quiet_start"), store.time("quiet_end"), ZoneId.systemDefault())
        if (!store.snooze(run, now, until, if (run.plan.size == 1) chain.take(1) else chain)) return
        silence(run)
        settle()
        Live.changed()
    }

    private fun silence(run: RunRow) {
        alarms.cancel(fire(run.id, 0))
        notifications.cancel(run.id, NOTE)
    }

    // Notifications ----------------------------------------------------------------------------------------------------

    /** The texts in the language chosen in the app, which can differ from that of the phone. */
    private val texts: Context by lazy {
        val language = store.meta("language") ?: return@lazy context
        val configuration = android.content.res.Configuration(context.resources.configuration)
        configuration.setLocale(Locale.forLanguageTag(language))
        context.createConfigurationContext(configuration)
    }

    fun createChannels() = notifications.createNotificationChannels(
        CHANNELS.map { (id, name) ->
            val importance =
                if (id == "quiet") NotificationManager.IMPORTANCE_LOW else NotificationManager.IMPORTANCE_HIGH
            NotificationChannel(id + VERSION, texts.getString(name), importance).apply {
                enableVibration(id != "quiet")
                if (id == "alarm") {
                    setSound(
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
                        AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build(),
                    )
                }
            }
        },
    )

    fun channelsOpen() = CHANNELS.keys.none(::isBlocked)

    private fun isBlocked(channel: String) =
        notifications.getNotificationChannel(channel + VERSION)?.importance == NotificationManager.IMPORTANCE_NONE

    private fun canPost(channel: String) = notifications.areNotificationsEnabled() && !isBlocked(channel)

    private fun post(run: RunRow, step: Int, missedFrom: Int?, silent: Boolean = false) {
        createChannels()
        val missed = missedFrom?.let {
            texts.getString(R.string.missed, DateFormat.getTimeFormat(texts).format(Date(run.plan[it].at)))
        }
        val note = Notification.Builder(context, run.plan[step].channel + VERSION)
            .setSmallIcon(R.drawable.ic_reminder)
            .setContentTitle(run.title)
            .setContentText(listOfNotNull(missed, run.detail.ifEmpty { null }).joinToString(" · "))
            .setCategory(if (run.level == "alarm") Notification.CATEGORY_ALARM else Notification.CATEGORY_REMINDER)
            .setWhen(run.plan[step].at)
            .setShowWhen(true)
            .setOngoing(run.level == "alarm")
            .setContentIntent(open(run.itemId))
            .addAction(button(R.string.done, DONE, run.id))
            .addAction(button(R.string.snooze, SNOOZE, run.id))
        // In a group whose summary alone may sound, and which has none, a notification stays silent.
        if (silent) note.setGroup("silent").setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)
        notifications.notify(run.id, NOTE, note.build())
    }

    private fun button(text: Int, action: String, runId: String) =
        Notification.Action.Builder(null, texts.getString(text), press(action, runId)).build()

    private fun press(action: String, runId: String): PendingIntent = PendingIntent.getBroadcast(
        context, 0, Intent(context, PressReceiver::class.java).setData(Uri.parse("nagdone://$action/$runId")), FLAGS,
    )

    /** The planned time is no part of what makes two of these the same, so a new one replaces the old. */
    private fun fire(runId: String, at: Long): PendingIntent = PendingIntent.getBroadcast(
        context, 0,
        Intent(context, AlarmReceiver::class.java).setData(Uri.parse("nagdone://fire/$runId")).putExtra(PLANNED, at), FLAGS,
    )

    /** Opens the item itself, never through a receiver (AND-007). */
    private fun open(itemId: String): PendingIntent {
        val main = context.packageManager.getLaunchIntentForPackage(context.packageName)!!.component
        val intent = Intent().setComponent(main).setData(Uri.parse("nagdone://item/$itemId"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(context, 0, intent, FLAGS)
    }

    companion object {
        const val PLANNED = "planned_at"
        const val DONE = "done"
        const val SNOOZE = "snooze"
        private const val NOTE = 1
        private const val ALARMS = 40
        private const val SNOOZE_MS = 600_000L
        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        /** A channel's sound is fixed for ever: version 1 is for the app's own tones (AND-006), this one uses the phone's. */
        private const val VERSION = "_v0"
        private val CHANNELS = mapOf(
            "quiet" to R.string.channel_quiet, "gentle" to R.string.channel_gentle, "firm" to R.string.channel_firm,
            "insistent" to R.string.channel_insistent, "urgent" to R.string.channel_urgent, "alarm" to R.string.channel_alarm,
        )
    }
}
