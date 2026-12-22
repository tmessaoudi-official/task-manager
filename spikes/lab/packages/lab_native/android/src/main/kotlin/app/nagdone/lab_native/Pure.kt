package app.nagdone.lab_native

import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/** Logic without Android, covered by JVM unit tests. */

/** What to do with a chain whose steps may already be past (REM-008, REM-018). Times are epoch milliseconds. */
data class Due(
    /** Step to post as an ordinary fire, or null. */
    val post: Int?,
    /** First and last missed step to announce with one notification, or null. */
    val missed: IntRange?,
    /** Step to arm next, or null when none is left. */
    val next: Int?,
)

const val GRACE_MS = 60_000L

/** Decides for the plan from [nextStep] on. A lone step 0 less than a minute late is an ordinary fire. */
fun decide(plan: List<Long>, nextStep: Int, now: Long): Due {
    val past = (nextStep until plan.size).filter { plan[it] <= now }
    val next = (nextStep until plan.size).firstOrNull { plan[it] > now }
    if (past.isEmpty()) return Due(null, null, next)
    if (past == listOf(0) && now - plan[0] < GRACE_MS) return Due(0, null, next)
    return Due(null, past.first()..past.last(), next)
}

/** The logical day an instant belongs to (DAT-008). */
fun logicalDay(now: Instant, zone: ZoneId, dayStart: LocalTime): LocalDate {
    val local = now.atZone(zone).toLocalDateTime()
    return if (local.toLocalTime() < dayStart) local.toLocalDate().minusDays(1) else local.toLocalDate()
}

/** The next instant at which the logical day changes; a missing local time moves forward by the gap (REM-002). */
fun nextTurn(now: Instant, zone: ZoneId, dayStart: LocalTime): Instant {
    var day = logicalDay(now, zone, dayStart).plusDays(1)
    while (true) {
        val turn = day.atTime(dayStart).atZone(zone).toInstant()
        if (turn > now) return turn
        day = day.plusDays(1)
    }
}

/** Splits a schema file without triggers into single statements, dropping its comments. */
fun splitSql(script: String): List<String> =
    script.lineSequence().joinToString("\n") { it.substringBefore("--") }
        .split(";").map { it.trim() }.filter { it.isNotEmpty() }
