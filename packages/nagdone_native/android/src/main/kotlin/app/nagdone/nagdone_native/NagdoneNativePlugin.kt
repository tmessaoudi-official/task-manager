package app.nagdone.nagdone_native

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.app.AlarmManager
import android.app.NotificationManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import java.time.Instant
import java.time.ZoneId

/** Tells an open app that something came or was pressed. All of it runs on the main thread. */
object Live {
    var events: NativeEvents? = null

    fun changed() {
        events?.onInboxChanged {}
    }
}

/** Registered on every Flutter engine of the app, the headless one included (AND-001). */
class NagdoneNativePlugin : FlutterPlugin, ActivityAware, PluginRegistry.NewIntentListener {
    private lateinit var host: NativeHost
    private var binding: ActivityPluginBinding? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        host = NativeHost(binding.applicationContext)
        NativeApi.setUp(binding.binaryMessenger, host)
        Live.events = NativeEvents(binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        NativeApi.setUp(binding.binaryMessenger, null)
        Live.events = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addOnNewIntentListener(this)
        host.activity = binding.activity
        host.route = itemOf(binding.activity.intent)
    }

    override fun onNewIntent(intent: Intent): Boolean {
        val item = itemOf(intent) ?: return false
        Live.events?.onOpenRoute(item) {}
        return true
    }

    /** The item of a tapped notification. An app opened again from the recent ones brings its old intent along. */
    private fun itemOf(intent: Intent?): String? {
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        return intent.data?.takeIf { it.scheme == "nagdone" && it.host == "item" }?.lastPathSegment
    }

    override fun onDetachedFromActivity() {
        binding?.removeOnNewIntentListener(this)
        binding = null
        host.activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        val route = host.route
        onAttachedToActivity(binding)
        host.route = route
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()
}

private class NativeHost(private val context: Context) : NativeApi {
    var activity: Activity? = null
    var route: String? = null
    private val store get() = NativeStore.get(context)

    override fun databaseFolder(): String {
        val folder = context.getDatabasePath("any").parentFile!!
        folder.mkdirs()
        return folder.path
    }

    override fun zoneRules(): ZoneRules {
        val rules = ZoneId.systemDefault().rules
        val start = Instant.now().minusSeconds(YEARS * 366 * DAY)
        val from = mutableListOf(Long.MIN_VALUE)
        val offsets = mutableListOf(rules.getOffset(start).totalSeconds.toLong())
        var change = rules.nextTransition(start)
        while (change != null && change.instant < start.plusSeconds(2 * YEARS * 366 * DAY)) {
            from += change.instant.toEpochMilli()
            offsets += change.offsetAfter.totalSeconds.toLong()
            change = rules.nextTransition(change.instant)
        }
        return ZoneRules(from, offsets)
    }

    override fun schedulerHealth(): PhoneHealth {
        val reminders = Reminders(context)
        reminders.createChannels()
        return PhoneHealth(
            notificationsOn = context.getSystemService(NotificationManager::class.java).areNotificationsEnabled(),
            channelsOpen = reminders.channelsOpen(),
            exactAlarms = context.getSystemService(AlarmManager::class.java).canScheduleExactAlarms(),
            batteryRestricted = context.getSystemService(ActivityManager::class.java).isBackgroundRestricted,
            restrictedBucket = context.getSystemService(UsageStatsManager::class.java).appStandbyBucket >=
                UsageStatsManager.STANDBY_BUCKET_RESTRICTED,
            build = Build.FINGERPRINT,
        )
    }

    override fun askForNotifications() {
        if (Build.VERSION.SDK_INT >= 33) activity?.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
    }

    override fun openSystemScreen(which: SystemScreen) {
        val app = Uri.parse("package:${context.packageName}")
        val screen = when (which) {
            SystemScreen.NOTIFICATIONS ->
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            SystemScreen.EXACT_ALARMS -> Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, app)
            SystemScreen.BATTERY -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            SystemScreen.APP -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app)
        }
        context.startActivity(screen.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    override fun readRunStates(): List<RunState> = store.undecided().map {
        RunState(it.id, it.plan[0].at, it.nextStep.toLong(), it.snoozeCount.toLong())
    }

    override fun readInbox(): List<Press> = store.pending()
    override fun ackInbox(ids: List<String>) = store.ack(ids, System.currentTimeMillis())
    override fun setNativeMeta(entries: Map<String, String>) = store.setMeta(entries)
    override fun syncRuns(runs: List<PlannedChain>) = Reminders(context).sync(runs)
    override fun readDeliveries(sinceMs: Long): List<Fired> = store.deliveries(sinceMs)
    override fun takeLaunchRoute(): String? = route.also { route = null }

    private companion object {
        const val DAY = 86_400L
        const val YEARS = 10L
    }
}
