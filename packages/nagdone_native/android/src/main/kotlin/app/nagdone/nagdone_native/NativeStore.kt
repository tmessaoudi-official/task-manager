package app.nagdone.nagdone_native

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import java.time.LocalTime
import java.time.ZoneId
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

/** One row of `run_state`. */
class RunRow(
    val id: String,
    val itemId: String,
    val title: String,
    val detail: String,
    val level: String,
    val plan: List<Step>,
    val nextStep: Int,
    val nextFireAt: Long?,
    val snoozeCount: Int,
    val zone: String,
    val decided: Boolean,
    val armed: Boolean,
)

/** The only door to the native store (DAT-006, REM-013): one object, one connection, one call at a time. */
class NativeStore private constructor(context: Context) {
    private val db: SQLiteDatabase = try {
        open(context)
    } catch (_: SQLiteException) {
        // The store is disposable: Dart fills it again (DAT-012).
        context.deleteDatabase(NAME)
        open(context)
    }

    private fun open(context: Context): SQLiteDatabase {
        val file = context.getDatabasePath(NAME)
        file.parentFile?.mkdirs()
        val params = SQLiteDatabase.OpenParams.Builder()
            .addOpenFlags(SQLiteDatabase.CREATE_IF_NECESSARY)
            .setJournalMode("WAL")
            .setSynchronousMode("FULL")
            .build()
        val opened = SQLiteDatabase.openDatabase(file, params)
        try {
            when (opened.version) {
                0 -> {
                    val schema = context.assets.open("schema-native.sql").bufferedReader().use { it.readText() }
                    opened.beginTransaction()
                    try {
                        splitSql(schema).forEach(opened::execSQL)
                        opened.setTransactionSuccessful()
                    } finally {
                        opened.endTransaction()
                    }
                }
                1 -> Unit
                else -> throw SQLiteException("version ${opened.version}")
            }
        } catch (error: SQLiteException) {
            opened.close()
            throw error
        }
        return opened
    }

    @Synchronized
    private fun <T> tx(body: SQLiteDatabase.() -> T): T {
        db.beginTransaction()
        try {
            val result = db.body()
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }

    // Runs -------------------------------------------------------------------------------------------------------------

    fun run(id: String): RunRow? = runs("WHERE id = ?", id).firstOrNull()
    fun undecided(): List<RunRow> = runs("WHERE decided IS NULL ORDER BY next_fire_at")
    fun all(): List<RunRow> = runs("")

    private fun runs(where: String, vararg args: String): List<RunRow> = tx {
        all(
            "SELECT id, item_id, title, detail, level, plan_json, next_step, next_fire_at, snooze_count, planned_zone, " +
                "decided, armed FROM run_state $where",
            *args,
        ) {
            RunRow(
                getString(0), getString(1), getString(2), getString(3), getString(4), readPlan(getString(5)), getInt(6),
                if (isNull(7)) null else getLong(7), getInt(8), getString(9), !isNull(10), getInt(11) == 1,
            )
        }
    }

    /**
     * Makes the rows say what Dart planned (REM-005) and returns those that went. A row with a press that Dart has not
     * applied yet is ahead of Dart and stays as it is.
     */
    fun replace(runs: List<PlannedChain>, now: Long): List<RunRow> {
        val before = all().associateBy { it.id }
        return tx {
            val pressed = all("SELECT run_id, item_id, action FROM action_inbox WHERE acked_at IS NULL") {
                Triple(getString(0), getString(1), getString(2))
            }
            val aheadRuns = pressed.map { it.first }.toSet()
            val aheadItems = pressed.filter { it.third == "done" }.map { it.second }.toSet()
            val wanted = runs.map { it.id }.toSet()
            val gone = before.values.filter { it.id !in wanted && it.id !in aheadRuns && it.itemId !in aheadItems }
            gone.forEach { delete("run_state", "id = ?", arrayOf(it.id)) }
            for (run in runs) {
                if (run.id in aheadRuns || run.itemId in aheadItems) continue
                val plan = run.steps.map { Step(it.atMs, it.channel) }
                val old = before[run.id]
                val row = ContentValues().apply {
                    put("item_id", run.itemId)
                    put("title", run.title)
                    put("detail", run.detail)
                    put("level", run.level)
                    put("updated_at", now)
                }
                if (old != null && !old.decided && old.plan == plan) {
                    update("run_state", row, "id = ?", arrayOf(run.id))
                    continue
                }
                val fired = one("SELECT max(fired_at) FROM deliveries WHERE run_id = ?", run.id) {
                    if (isNull(0)) null else getLong(0)
                }
                val next = firstStep(plan, fired, isNew = old == null, now)
                row.apply {
                    put("id", run.id)
                    put("item_kind", "task")
                    put("plan_json", writePlan(plan))
                    put("next_step", next)
                    put("next_fire_at", plan.getOrNull(next)?.at)
                    put("snooze_count", run.snoozeCount)
                    put("planned_zone", ZoneId.systemDefault().id)
                }
                delete("run_state", "id = ?", arrayOf(run.id))
                insertOrThrow("run_state", null, row)
            }
            delete("deliveries", "fired_at < ?", arrayOf("${now - KEEP_MS}"))
            delete("action_inbox", "acked_at < ?", arrayOf("${now - KEEP_MS}"))
            gone
        }
    }

    fun hasFired(id: String): Boolean = tx { one("SELECT 1 FROM deliveries WHERE run_id = ? LIMIT 1", id) { true } } ?: false

    /** After a post: the delivery and the next step, in one transaction (REM-008). */
    fun delivered(run: RunRow, due: Due, now: Long, exact: Boolean) = tx {
        val step = due.post!!
        val plannedAt = run.plan[due.missedFrom ?: step].at
        insertOrThrow("deliveries", null, ContentValues().apply {
            put("id", UUID.randomUUID().toString())
            put("run_id", run.id)
            put("step", step)
            put("planned_at", plannedAt)
            put("fired_at", now)
            put("late_by_ms", now - plannedAt)
            put("channel", run.plan[step].channel)
            put("exact", if (exact) 1 else 0)
            put("catch_up", if (due.missedFrom == null) 0 else 1)
        })
        update("run_state", next(run, due.next).apply { put("next_step", due.next ?: run.plan.size) }, "id = ?", arrayOf(run.id))
        Unit
    }

    /** Nothing could be posted: the step stays open and is announced once it can be. */
    fun waitFor(run: RunRow, step: Int?) = tx {
        update("run_state", next(run, step), "id = ?", arrayOf(run.id))
        Unit
    }

    private fun next(run: RunRow, step: Int?) = ContentValues().apply { put("next_fire_at", step?.let { run.plan[it].at }) }

    fun setArmed(id: String, armed: Boolean, exact: Boolean) = tx {
        execSQL(
            "UPDATE run_state SET armed = ?, exact = ? WHERE id = ?",
            arrayOf<Any>(if (armed) 1 else 0, if (exact) 1 else 0, id),
        )
    }

    /** The phone is in another zone: what has not come yet keeps its time on the clock (REM-007). */
    fun moveTo(zone: ZoneId) = undecided().filter { it.zone != zone.id && it.nextStep == 0 && !it.isSnoozed }.forEach {
        val plan = moved(it.plan, ZoneId.of(it.zone), zone)
        tx {
            update(
                "run_state",
                ContentValues().apply {
                    put("plan_json", writePlan(plan))
                    put("next_fire_at", plan[0].at)
                    put("planned_zone", zone.id)
                },
                "id = ?", arrayOf(it.id),
            )
        }
    }

    private val RunRow.isSnoozed get() = snoozeCount > 0

    // Presses ----------------------------------------------------------------------------------------------------------

    /** Done on a notification (REM-010): every run of the task ends and one action is queued, in one transaction. */
    fun done(run: RunRow, now: Long) = tx {
        execSQL(
            "UPDATE run_state SET decided = 'done', next_fire_at = NULL, armed = 0, updated_at = ? WHERE item_id = ?",
            arrayOf<Any>(now, run.itemId),
        )
        inbox("done", run, now, null)
    }

    /** Snooze on a notification. A second press before the reminder has come again changes nothing. */
    fun snooze(run: RunRow, now: Long, until: Long, plan: List<Step>): Boolean = tx {
        val changed = update(
            "run_state",
            ContentValues().apply {
                put("plan_json", writePlan(plan))
                put("next_step", 0)
                put("next_fire_at", until)
                put("snooze_count", run.snoozeCount + 1)
                put("snoozed_until", until)
                put("updated_at", now)
            },
            "id = ? AND next_step > 0 AND decided IS NULL", arrayOf(run.id),
        )
        if (changed == 1) {
            val payload = JSONObject().put("until", until)
            if (run.snoozeCount == 0) payload.put("step0", run.plan[0].at)
            inbox("snooze", run, now, payload)
        }
        changed == 1
    }

    private fun SQLiteDatabase.inbox(action: String, run: RunRow, now: Long, payload: JSONObject?) {
        insertOrThrow("action_inbox", null, ContentValues().apply {
            put("id", UUID.randomUUID().toString())
            put("at", now)
            put("source", "notification")
            put("action", action)
            put("run_id", run.id)
            put("item_id", run.itemId)
            put("payload", payload?.toString())
        })
    }

    fun pending(): List<Press> = tx {
        all("SELECT id, at, action, run_id, item_id, payload FROM action_inbox WHERE acked_at IS NULL ORDER BY at, rowid") {
            val payload = if (isNull(5)) JSONObject() else JSONObject(getString(5))
            fun time(name: String) = if (payload.has(name)) payload.getLong(name) else null
            Press(
                getString(0), getLong(1), if (getString(2) == "done") PressKind.DONE else PressKind.SNOOZE,
                getString(3), getString(4), time("until"), time("step0"),
            )
        }
    }

    fun ack(ids: List<String>, now: Long) = tx {
        ids.forEach { execSQL("UPDATE action_inbox SET acked_at = ? WHERE id = ?", arrayOf<Any>(now, it)) }
    }

    fun deliveries(since: Long): List<Fired> = tx {
        all(
            "SELECT run_id, planned_at, fired_at, catch_up FROM deliveries WHERE fired_at >= ? ORDER BY fired_at DESC", "$since",
        ) { Fired(getString(0), getLong(1), getLong(2), getInt(3) == 1) }
    }

    // Settings ---------------------------------------------------------------------------------------------------------

    fun meta(key: String): String? = tx { one("SELECT value FROM native_meta WHERE id = ?", key) { getString(0) } }

    fun time(key: String): LocalTime = LocalTime.parse(meta(key) ?: "00:00")

    fun setMeta(entries: Map<String, String>) = tx {
        entries.forEach { (key, value) ->
            execSQL("INSERT OR REPLACE INTO native_meta (id, value) VALUES (?, ?)", arrayOf(key, value))
        }
    }

    private fun readPlan(json: String): List<Step> = JSONArray(json).let { steps ->
        List(steps.length()) { i -> steps.getJSONObject(i).let { Step(it.getLong("fire_at"), it.getString("channel")) } }
    }

    private fun writePlan(plan: List<Step>): String = JSONArray().apply {
        plan.forEachIndexed { i, step ->
            put(JSONObject().put("step", i).put("fire_at", step.at).put("channel", step.channel))
        }
    }.toString()

    private inline fun <T> SQLiteDatabase.all(sql: String, vararg args: String, read: Cursor.() -> T): List<T> =
        rawQuery(sql, args).use { c -> buildList { while (c.moveToNext()) add(c.read()) } }

    private inline fun <T> SQLiteDatabase.one(sql: String, vararg args: String, read: Cursor.() -> T): T? =
        all(sql, *args, read = read).firstOrNull()

    companion object {
        private const val NAME = "native.db"
        private const val KEEP_MS = 90 * 86_400_000L

        @Volatile private var instance: NativeStore? = null

        fun get(context: Context): NativeStore = instance ?: synchronized(this) {
            instance ?: NativeStore(context.applicationContext).also { instance = it }
        }
    }
}
