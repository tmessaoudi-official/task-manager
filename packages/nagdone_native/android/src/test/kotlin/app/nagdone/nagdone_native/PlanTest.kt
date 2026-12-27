package app.nagdone.nagdone_native

import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class PlanTest {
    private val utc: ZoneId = ZoneOffset.UTC
    private fun at(text: String) = Instant.parse(text).toEpochMilli()

    private fun corpus(): File =
        generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "docs/spec/corpus/nag-plan.tsv") }.first { it.exists() }

    /** NAG-003 to NAG-005: the rows that the Dart planner passes too. */
    @Test
    fun plansOfTheCorpus() {
        val day = LocalDate.parse("2026-12-02")
        val rows = corpus().readLines().filter { it.isNotEmpty() && !it.startsWith("#") }.drop(1).map { it.split("\t") }
        assertTrue(rows.size >= 14)
        for ((id, level, start, quietStart, quietEnd, plan) in rows.map { Row(it) }) {
            val steps = planChain(
                level, day.atTime(LocalTime.parse(start)).toInstant(ZoneOffset.UTC).toEpochMilli(),
                LocalTime.parse(quietStart), LocalTime.parse(quietEnd), utc,
            )
            val text = steps.joinToString(", ") {
                val wall = Instant.ofEpochMilli(it.at).atZone(utc)
                "d${wall.toLocalDate().toEpochDay() - day.toEpochDay()} ${wall.toLocalTime()}/${it.channel}"
            }
            assertEquals(plan, text, id)
        }
    }

    private class Row(private val cells: List<String>) {
        operator fun component1() = cells[0]
        operator fun component2() = cells[1]
        operator fun component3() = cells[2]
        operator fun component4() = cells[3]
        operator fun component5() = cells[4]
        operator fun component6() = cells[5]
    }

    @Test
    fun quietHoursOverClockChanges() {
        val paris = ZoneId.of("Europe/Paris")
        fun second(start: String, from: String, to: String) =
            planChain("nudge", at(start), LocalTime.parse(from), LocalTime.parse(to), paris)[1].at
        assertEquals(at("2027-03-28T05:00:00Z"), second("2027-03-27T20:55:00Z", "22:00", "07:00"))
        assertEquals(at("2027-03-28T01:30:00Z"), second("2027-03-27T20:55:00Z", "22:00", "02:30"))
        assertEquals(at("2027-10-31T01:30:00Z"), second("2027-10-31T01:00:00Z", "22:00", "02:30"))
    }

    /** REM-007: 09:00 stays 09:00. */
    @Test
    fun anotherZoneKeepsTheClock() {
        val plan = listOf(Step(at("2026-12-02T08:00:00Z"), "gentle"), Step(at("2026-12-02T08:10:00Z"), "firm"))
        assertEquals(
            listOf(at("2026-12-02T14:00:00Z"), at("2026-12-02T14:10:00Z")),
            moved(plan, ZoneId.of("Europe/Paris"), ZoneId.of("America/New_York")).map { it.at },
        )
    }

    private val plan = listOf(0L, 600_000L, 1_800_000L).map { Step(it, "gentle") }

    /** REM-008, REM-018. */
    @Test
    fun whatIsDue() {
        assertEquals(Due(null, null, 0), decide(plan, 0, -1))
        assertEquals(Due(0, null, 1), decide(plan, 0, 0))
        assertEquals(Due(0, null, 1), decide(plan, 0, 59_999))
        assertEquals(Due(0, 0, 1), decide(plan, 0, 60_000))
        assertEquals(Due(1, null, 2), decide(plan, 1, 600_005))
        assertEquals(Due(1, 0, 2), decide(plan, 0, 600_005))
        assertEquals(Due(2, 1, null), decide(plan, 1, 9_000_000))
        assertEquals(Due(null, null, null), decide(plan, 3, 9_000_000))
    }

    /** REM-005: a rebuilt store does not announce what is days old, and an undone completion does not ring again. */
    @Test
    fun whereANewPlanStarts() {
        val day = 86_400_000L
        assertEquals(0, firstStep(plan, null, isNew = true, now = day - 1))
        assertEquals(3, firstStep(plan, null, isNew = true, now = 3 * day))
        assertEquals(0, firstStep(plan, null, isNew = false, now = 3 * day))
        assertEquals(1, firstStep(plan, 5, isNew = true, now = 10))
        assertEquals(3, firstStep(plan, 1_800_100, isNew = false, now = 1_800_200))
    }

    @Test
    fun schemaIsSplit() {
        val schema = File("src/main/assets/schema-native.sql").readText()
        assertEquals(7, splitSql(schema).count { it.startsWith("CREATE TABLE") })
        assertTrue(splitSql(schema).none { "--" in it })
    }
}
