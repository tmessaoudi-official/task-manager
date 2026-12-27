package app.nagdone.nagdone_native

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Every alarm ends here. None of this starts the Flutter engine (REM-008). */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val run = NativeStore.get(context).run(intent.data?.lastPathSegment ?: return) ?: return
        if (run.decided || run.nextFireAt != intent.getLongExtra(Reminders.PLANNED, -1)) return
        Reminders(context).settle()
    }
}

/** Done and Snooze on a notification, handled here to the end (REM-010); Dart learns of it when the app is open. */
class PressReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val run = intent.data?.lastPathSegment ?: return
        when (intent.data?.host) {
            Reminders.DONE -> Reminders(context).done(run)
            Reminders.SNOOZE -> Reminders(context).snooze(run)
        }
    }
}

/** Restart, update, clock, zone, exact-alarm permission: arm again from the native store (REM-007). */
class SystemReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val reminders = Reminders(context)
        // Both empty the notification shade.
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            reminders.repostAll()
        }
        reminders.settle()
        Live.changed()
    }
}
