package app.nagdone.lab_native

import android.app.ActivityManager
import android.app.Application
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.os.Process
import android.os.SystemClock
import android.provider.Settings
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

/**
 * The only door to native.db (DAT-006, REM-013): one object, one connection, one call at a time.
 * The spec's own tables come from the spec's schema file; the lab's measurements live beside them in lab_* tables.
 */
class LabStore private constructor(private val context: Context) {
    private val db: SQLiteDatabase

    init {
        val file = context.getDatabasePath("native.db")
        file.parentFile?.mkdirs()
        val params = SQLiteDatabase.OpenParams.Builder()
            .addOpenFlags(SQLiteDatabase.CREATE_IF_NECESSARY)
            .setJournalMode("WAL")
            .setSynchronousMode("FULL")
            .build()
        db = SQLiteDatabase.openDatabase(file, params)
        if (db.version == 0) {
            val schema = context.assets.open("schema-native.sql").bufferedReader().readText()
            tx {
                splitSql(schema).forEach(db::execSQL)
                LAB_TABLES.forEach(db::execSQL)
            }
        }
    }

    @Synchronized
    fun <T> tx(body: SQLiteDatabase.() -> T): T {
        db.beginTransaction()
        try {
            val result = db.body()
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }

    /** Once per process: when it started, and how the earlier ones ended. Android itself keeps only the last few ends. */
    private fun recordStart() {
        event("process_start", JSONObject().put("age_ms", SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime()))
        val seen = meta("last_exit")?.toLong() ?: 0
        val exits = context.getSystemService(ActivityManager::class.java)
            .getHistoricalProcessExitReasons(context.packageName, 0, 0)
            .filter { it.timestamp > seen }.sortedBy { it.timestamp }
        exits.forEach {
            event(
                "exit",
                JSONObject().put("ended_at", it.timestamp).put("reason", it.reason).put("text", exitText(it.description))
                    .put("process", it.processName),
            )
        }
        exits.lastOrNull()?.let { setMeta("last_exit", it.timestamp.toString()) }
    }

    /** The system's own words may name anything, so only the known ones are kept. */
    private fun exitText(description: String?): String =
        listOf("remove task", "kill background", "stop ").firstOrNull { description.orEmpty().contains(it, true) }?.trim()
            ?: if (description.isNullOrEmpty()) "" else "other"

    fun boot(): Int = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)

    fun event(kind: String, data: JSONObject = JSONObject()) = tx {
        insertOrThrow("lab_event", null, ContentValues().apply {
            put("at", System.currentTimeMillis())
            put("elapsed", SystemClock.elapsedRealtime())
            put("boot", boot())
            put("pid", Process.myPid())
            put("kind", kind)
            put("data", data.toString())
        })
    }

    fun meta(key: String): String? = tx { one("SELECT value FROM lab_meta WHERE id = ?", key) { getString(0) } }

    fun setMeta(key: String, value: String?) = tx {
        if (value == null) delete("lab_meta", "id = ?", arrayOf(key))
        else execSQL("INSERT OR REPLACE INTO lab_meta (id, value) VALUES (?, ?)", arrayOf(key, value))
    }

    // Chains (SPK-001)

    class Run(
        val id: String,
        val itemId: String,
        val title: String,
        val plan: List<Long>,
        val nextStep: Int,
        val nextFireAt: Long?,
        val silent: Boolean,
        val decided: Boolean,
    )

    fun putRun(id: String, itemId: String, title: String, plan: List<Long>, silent: Boolean) = tx {
        val steps = JSONArray()
        plan.forEachIndexed { i, at ->
            steps.put(JSONObject().put("step", i).put("fire_at", at).put("channel", if (silent) "gentle" else "loud"))
        }
        delete("run_state", "id = ?", arrayOf(id))
        insertOrThrow("run_state", null, ContentValues().apply {
            put("id", id)
            put("item_id", itemId)
            put("item_kind", "task")
            put("title", title)
            put("level", if (silent) "whisper" else "nag")
            put("plan_json", steps.toString())
            put("next_step", 0)
            put("next_fire_at", plan[0])
            put("floating", 0)
            put("planned_zone", ZoneId.systemDefault().id)
            put("updated_at", System.currentTimeMillis())
        })
    }

    fun run(id: String): Run? = runs("WHERE id = ?", id).firstOrNull()

    fun liveRuns(): List<Run> = runs("WHERE decided IS NULL AND next_fire_at IS NOT NULL ORDER BY next_fire_at")

    private fun runs(where: String, vararg args: String): List<Run> = tx {
        all("SELECT id, item_id, title, plan_json, next_step, next_fire_at, level, decided FROM run_state $where", *args) {
            val steps = JSONArray(getString(3))
            Run(
                id = getString(0),
                itemId = getString(1),
                title = getString(2),
                plan = List(steps.length()) { steps.getJSONObject(it).getLong("fire_at") },
                nextStep = getInt(4),
                nextFireAt = if (isNull(5)) null else getLong(5),
                silent = getString(6) == "whisper",
                decided = !isNull(7),
            )
        }
    }

    /** After a post: the delivery row and the next step, in one transaction (REM-008). */
    fun delivered(run: Run, step: Int, plannedAt: Long, firedAt: Long, next: Int?, exact: Boolean, catchUp: Boolean) = tx {
        insertOrThrow("deliveries", null, ContentValues().apply {
            put("id", UUID.randomUUID().toString())
            put("run_id", run.id)
            put("step", step)
            put("planned_at", plannedAt)
            put("fired_at", firedAt)
            put("late_by_ms", firedAt - plannedAt)
            put("channel", if (run.silent) "gentle" else "loud")
            put("exact", if (exact) 1 else 0)
            put("catch_up", if (catchUp) 1 else 0)
        })
        moveTo(run.id, next ?: run.plan.size, next?.let { run.plan[it] })
        if (next == null) inbox("system", "chain_ended", run.id, run.itemId)
    }

    fun setArmed(id: String, exact: Boolean) = tx {
        execSQL("UPDATE run_state SET armed = 1, exact = ? WHERE id = ?", arrayOf<Any>(if (exact) 1 else 0, id))
    }

    fun dropRun(id: String) = tx { delete("run_state", "id = ?", arrayOf(id)) }

    private fun SQLiteDatabase.moveTo(id: String, step: Int, at: Long?) = update(
        "run_state",
        ContentValues().apply {
            put("next_step", step)
            put("next_fire_at", at)
            put("armed", 0)
            put("updated_at", System.currentTimeMillis())
        },
        "id = ?", arrayOf(id),
    )

    /** One row per alarm that reached the app, whatever its kind: exact, control or backstop. */
    fun fire(test: String, step: Int, kind: String, plannedAt: Long, plannedElapsed: Long, plannedBoot: Int, data: JSONObject) = tx {
        insertOrThrow("lab_fire", null, ContentValues().apply {
            put("test", test)
            put("step", step)
            put("kind", kind)
            put("planned_at", plannedAt)
            put("planned_elapsed", plannedElapsed)
            put("planned_boot", plannedBoot)
            put("fired_at", System.currentTimeMillis())
            put("fired_elapsed", SystemClock.elapsedRealtime())
            put("boot", boot())
            put("data", data.toString())
        })
    }

    // Action inbox (SPK-002)

    private fun SQLiteDatabase.inbox(source: String, action: String, runId: String?, itemId: String?): String {
        val id = UUID.randomUUID().toString()
        insertOrThrow("action_inbox", null, ContentValues().apply {
            put("id", id)
            put("at", System.currentTimeMillis())
            put("source", source)
            put("action", action)
            put("run_id", runId)
            put("item_id", itemId)
        })
        return id
    }

    /** Done on a notification (REM-010): every run of the task ends and one action is queued, in one transaction. */
    fun done(itemId: String): Pair<String, List<String>> = tx {
        val runs = all("SELECT id FROM run_state WHERE item_id = ? AND decided IS NULL", itemId) { getString(0) }
        execSQL(
            "UPDATE run_state SET decided = 'done', next_fire_at = NULL, armed = 0, updated_at = ? WHERE item_id = ?",
            arrayOf<Any>(System.currentTimeMillis(), itemId),
        )
        execSQL("UPDATE widget_rows SET done = 1 WHERE id = ?", arrayOf(itemId))
        inbox("notification", "done", runs.firstOrNull(), itemId) to runs
    }

    fun press(id: String, test: String, sentElapsed: Long, receivedElapsed: Long, receiverUs: Long, processAgeMs: Long) = tx {
        insertOrThrow("lab_press", null, ContentValues().apply {
            put("id", id)
            put("test", test)
            put("boot", boot())
            put("pid", Process.myPid())
            put("sent_elapsed", sentElapsed)
            put("received_elapsed", receivedElapsed)
            put("receiver_us", receiverUs)
            put("process_age_ms", processAgeMs)
            put("process", Application.getProcessName())
        })
    }

    fun pending(limit: Int): List<InboxAction> = tx {
        all("SELECT id, at, action, item_id FROM action_inbox WHERE acked_at IS NULL ORDER BY at, rowid LIMIT $limit") {
            InboxAction(getString(0), getLong(1), getString(2), getString(3))
        }
    }

    fun ack(ids: List<String>) = tx {
        ids.forEach { id ->
            execSQL("UPDATE action_inbox SET acked_at = ? WHERE id = ?", arrayOf<Any>(System.currentTimeMillis(), id))
            execSQL("UPDATE lab_press SET acked_elapsed = ? WHERE id = ?", arrayOf<Any>(SystemClock.elapsedRealtime(), id))
        }
    }

    // Widget (SPK-008)

    fun dayStart(): LocalTime = LocalTime.parse(
        tx { one("SELECT value FROM native_meta WHERE id = 'day_start'") { getString(0) } } ?: "04:00",
    )

    fun setWidget(rows: List<WidgetRow>, dayStart: LocalTime) = tx {
        execSQL("INSERT OR REPLACE INTO native_meta (id, value) VALUES ('day_start', ?)", arrayOf(dayStart.toString()))
        delete("widget_rows", null, null)
        val today = logicalDay(Instant.now(), ZoneId.systemDefault(), dayStart)
        rows.forEach {
            insertOrThrow("widget_rows", null, ContentValues().apply {
                put("id", it.id)
                put("day", today.plusDays(it.day).toString())
                put("position", it.position)
                put("title", it.title)
            })
        }
    }

    class Row(val id: String, val title: String, val done: Boolean)

    fun widgetRows(): List<Row> {
        val today = logicalDay(Instant.now(), ZoneId.systemDefault(), dayStart()).toString()
        return tx {
            all("SELECT id, title, done FROM widget_rows WHERE day = ? ORDER BY position LIMIT 5", today) {
                Row(getString(0), getString(1), getInt(2) == 1)
            }
        }
    }

    /** A tick on the widget. False when the row is gone or already ticked, so that a second tap queues nothing. */
    fun widgetDone(id: String): Boolean = tx {
        val changed = update("widget_rows", ContentValues().apply { put("done", 1) }, "id = ? AND done = 0", arrayOf(id))
        if (changed == 1) inbox("widget", "done", null, id)
        changed == 1
    }

    // Bluetooth (SPK-003): the address stays here, reports carry the number only.

    fun deviceNumber(address: String): Int = tx {
        execSQL("INSERT OR IGNORE INTO lab_device (address) VALUES (?)", arrayOf(address))
        one("SELECT rowid FROM lab_device WHERE address = ?", address) { getInt(0) }!!
    }

    fun backupStartedAt(): Long? =
        tx { one("SELECT at FROM lab_event WHERE kind = 'backup_started' ORDER BY rowid DESC LIMIT 1") { getLong(0) } }

    /** Days with a good backup and the app never opened, since the latest start of that test (SPK-007). */
    fun backupDays(): Int = tx {
        one(
            """SELECT count(DISTINCT date(at / 1000, 'unixepoch', 'localtime')) FROM lab_event WHERE kind = 'backup'
               AND rowid > (SELECT max(rowid) FROM lab_event WHERE kind = 'backup_started')
               AND data LIKE '%"ok":true%' AND data LIKE '%"opened_since_boot":false%'""",
        ) { getInt(0) } ?: 0
    }

    // Results

    fun integrity(): String = tx { all("PRAGMA integrity_check") { getString(0) } }.joinToString("; ")

    fun engineFacts(): JSONObject = tx {
        JSONObject()
            .put("sqlite", one("SELECT sqlite_version()") { getString(0) })
            .put("journal_mode", one("PRAGMA journal_mode") { getString(0) })
            .put("user_version", version)
    }

    fun table(name: String): JSONArray = tx {
        val out = JSONArray()
        all("SELECT * FROM $name ORDER BY rowid") {
            val row = JSONObject()
            for (i in 0 until columnCount) {
                row.put(
                    getColumnName(i),
                    when (getType(i)) {
                        Cursor.FIELD_TYPE_NULL -> JSONObject.NULL
                        Cursor.FIELD_TYPE_INTEGER -> getLong(i)
                        else -> getString(i).let { if (getColumnName(i) == "data") JSONObject(it) else it }
                    },
                )
            }
            out.put(row)
        }
        out
    }

    fun clear() = tx {
        listOf(
            "run_state", "deliveries", "action_inbox", "widget_rows", "native_meta",
            "lab_event", "lab_fire", "lab_press", "lab_device",
        ).forEach { delete(it, null, null) }
        delete("lab_meta", "id NOT IN ('folder', 'last_exit')", null)
    }

    private inline fun <T> SQLiteDatabase.all(sql: String, vararg args: String, read: Cursor.() -> T): List<T> =
        rawQuery(sql, args).use { c -> buildList { while (c.moveToNext()) add(c.read()) } }

    private inline fun <T> SQLiteDatabase.one(sql: String, vararg args: String, read: Cursor.() -> T): T? =
        all(sql, *args, read = read).firstOrNull()

    companion object {
        private val LAB_TABLES = listOf(
            """CREATE TABLE lab_event (at INTEGER NOT NULL, elapsed INTEGER NOT NULL, boot INTEGER NOT NULL,
               pid INTEGER NOT NULL, kind TEXT NOT NULL, data TEXT NOT NULL)""",
            """CREATE TABLE lab_fire (test TEXT NOT NULL, step INTEGER NOT NULL, kind TEXT NOT NULL,
               planned_at INTEGER NOT NULL, planned_elapsed INTEGER NOT NULL, planned_boot INTEGER NOT NULL,
               fired_at INTEGER NOT NULL, fired_elapsed INTEGER NOT NULL, boot INTEGER NOT NULL, data TEXT NOT NULL)""",
            """CREATE TABLE lab_press (id TEXT NOT NULL PRIMARY KEY, test TEXT NOT NULL, boot INTEGER NOT NULL,
               pid INTEGER NOT NULL, sent_elapsed INTEGER NOT NULL, received_elapsed INTEGER NOT NULL,
               receiver_us INTEGER NOT NULL, process_age_ms INTEGER NOT NULL, process TEXT NOT NULL,
               acked_elapsed INTEGER)""",
            "CREATE TABLE lab_meta (id TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)",
            "CREATE TABLE lab_device (address TEXT NOT NULL PRIMARY KEY)",
        )

        @Volatile private var instance: LabStore? = null

        fun get(context: Context): LabStore =
            instance ?: synchronized(this) {
                instance ?: LabStore(context.applicationContext).also {
                    it.recordStart()
                    instance = it
                }
            }
    }
}
