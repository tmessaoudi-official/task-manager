package app.nagdone.nagdone_native

import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId

/** Logic without Android, covered by JVM unit tests. Times are epoch milliseconds. */

data class Step(val at: Long, val channel: String)

private val CHAINS = mapOf(
    "whisper" to listOf(0 to "quiet"),
    "nudge" to listOf(0 to "gentle", 10 to "firm", 30 to "firm"),
    "nag" to listOf(
        0 to "gentle", 5 to "firm", 15 to "firm", 30 to "insistent", 60 to "insistent", 120 to "urgent", 240 to "urgent",
    ),
    "alarm" to listOf(0, 2, 5, 10, 15, 20, 30).map { it to "alarm" },
)

/** The same as `planChain` in Dart (NAG-003 to NAG-005), for a snooze pressed with no Dart running. */
fun planChain(level: String, start: Long, quietStart: LocalTime, quietEnd: LocalTime, zone: ZoneId): List<Step> {
    val chain = CHAINS.getValue(level)
    val steps = mutableListOf<Step>()
    chain.forEachIndexed { i, (minutes, channel) ->
        var at = start
        if (i > 0) {
            at = steps.last().at + (minutes - chain[i - 1].first) * 60_000L
            if (level != "alarm") at = afterQuiet(at, quietStart, quietEnd, zone)
        }
        steps += Step(at, channel)
    }
    return steps
}

private fun afterQuiet(at: Long, start: LocalTime, end: LocalTime, zone: ZoneId): Long {
    val wall = Instant.ofEpochMilli(at).atZone(zone).toLocalDateTime()
    // Whole minutes, as in Dart.
    val minute = LocalTime.of(wall.hour, wall.minute)
    val quiet = if (start <= end) minute >= start && minute < end else minute >= start || minute < end
    if (!quiet) return at
    val endWall = wall.toLocalDate().plusDays(if (end <= minute) 1 else 0).atTime(end)
    val held = endWall.atZone(zone).toInstant().toEpochMilli()
    // In the hour that a clock change repeats, the first quiet_end can be over already: take the second.
    return if (held < at) at + Duration.between(wall, endWall).toMillis() else held
}

/** The same times on the clock in another zone, by the gap and overlap rule of REM-002, which is that of java.time. */
fun moved(plan: List<Step>, from: ZoneId, to: ZoneId): List<Step> = plan.map {
    it.copy(at = Instant.ofEpochMilli(it.at).atZone(from).toLocalDateTime().atZone(to).toInstant().toEpochMilli())
}

/** What to do with a chain whose steps may already be past (REM-008, REM-018). */
data class Due(
    /** Step to post, or null. */
    val post: Int?,
    /** The earliest step that was missed, when what is posted is an announcement of missed ones. */
    val missedFrom: Int?,
    /** Step to arm next, or null when none is left. */
    val next: Int?,
)

const val GRACE_MS = 60_000L

/** Decides for the plan from [nextStep] on. One step less than a minute late is an ordinary fire. */
fun decide(plan: List<Step>, nextStep: Int, now: Long): Due {
    val left = nextStep until plan.size
    val past = left.filter { plan[it].at <= now }
    val next = left.firstOrNull { plan[it].at > now }
    if (past.isEmpty()) return Due(null, null, next)
    val onTime = past.size == 1 && now - plan[past[0]].at < GRACE_MS
    return Due(past.last(), if (onTime) null else past.first(), next)
}

private const val DAY_MS = 86_400_000L

/**
 * The first step still to post when Dart brings a new plan: later than the last fire of that run, and for a run that was
 * not in the store no older than a day, so that a rebuilt store does not announce what is days old (REM-005, REM-018).
 */
fun firstStep(plan: List<Step>, lastFired: Long?, isNew: Boolean, now: Long): Int {
    val after = maxOf(lastFired ?: Long.MIN_VALUE, if (isNew) now - DAY_MS else Long.MIN_VALUE)
    return plan.indexOfFirst { it.at > after }.let { if (it < 0) plan.size else it }
}

/** Splits a schema file without triggers into single statements, dropping its comments. */
fun splitSql(script: String): List<String> =
    script.lineSequence().joinToString("\n") { it.substringBefore("--") }
        .split(";").map { it.trim() }.filter { it.isNotEmpty() }
