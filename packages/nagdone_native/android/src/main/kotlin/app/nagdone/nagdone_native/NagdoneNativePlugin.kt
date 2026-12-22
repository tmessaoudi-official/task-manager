package app.nagdone.nagdone_native

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin

/** Registered on every Flutter engine of the app, the headless one included (AND-001). */
class NagdoneNativePlugin : FlutterPlugin {
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) =
        NativeApi.setUp(binding.binaryMessenger, SystemScreens(binding.applicationContext))

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) =
        NativeApi.setUp(binding.binaryMessenger, null)
}

private class SystemScreens(private val context: Context) : NativeApi {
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
}
