package app.nagdone.lab_native

import android.content.Context
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.appwidget.CheckBox
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.layout.Column
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.padding
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextDecoration
import androidx.glance.text.TextStyle
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import org.json.JSONArray
import org.json.JSONObject

/** Raised after every change of the rows: a running Glance session recomposes instead of starting again. */
private val version = MutableStateFlow(0)

/** Asks for a redraw. What was really drawn, and when, is recorded by the composition itself as `widget_drawn`. */
suspend fun refreshWidget(context: Context, why: String, facts: JSONObject = JSONObject()) {
    LabStore.get(context).event("widget_$why", facts)
    version.update { it + 1 }
    LabWidget().updateAll(context)
}

/** Up to five rows of the current logical day from the native store, each with a checkbox (AND-009). */
class LabWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val store = LabStore.get(context)
        provideContent {
            val current by version.collectAsState()
            val rows = remember(current) { store.widgetRows() }
            SideEffect {
                store.event(
                    "widget_drawn",
                    JSONObject().put("first", rows.firstOrNull()?.id ?: "")
                        .put("doze", context.getSystemService(PowerManager::class.java).isDeviceIdleMode)
                        .put("done", JSONArray(rows.filter { it.done }.map { it.id })),
                )
            }
            GlanceTheme {
                Column(GlanceModifier.fillMaxSize().background(GlanceTheme.colors.widgetBackground).padding(12.dp)) {
                    Text(
                        "Today",
                        style = TextStyle(color = GlanceTheme.colors.onSurface, fontWeight = FontWeight.Bold),
                    )
                    if (rows.isEmpty()) {
                        Text("Nothing here", style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant))
                    }
                    rows.forEach { row ->
                        if (row.done) {
                            // No checkbox: Android flips one at a second tap, and a ticked row cannot be unticked (AND-009).
                            Text(
                                "✓  ${row.title}",
                                GlanceModifier.fillMaxWidth().padding(vertical = 4.dp),
                                TextStyle(color = GlanceTheme.colors.onSurface, textDecoration = TextDecoration.LineThrough),
                            )
                        } else {
                            CheckBox(
                                checked = false,
                                onCheckedChange = actionRunCallback<TickAction>(actionParametersOf(ROW to row.id)),
                                modifier = GlanceModifier.fillMaxWidth().padding(vertical = 4.dp),
                                text = row.title,
                                style = TextStyle(color = GlanceTheme.colors.onSurface),
                            )
                        }
                    }
                }
            }
        }
    }

    companion object {
        val ROW = ActionParameters.Key<String>("row")
    }
}

/** A tick: one transaction in the native store, then a redraw. The Flutter engine is not involved. */
class TickAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val row = parameters[LabWidget.ROW] ?: return
        val age = SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime()
        if (LabStore.get(context).widgetDone(row)) {
            refreshWidget(context, "tick", JSONObject().put("row", row).put("process_age_ms", age))
        }
    }
}

class LabWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = LabWidget()
}
