package app.nagdone.lab_native

import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class PureTest {
    private val plan = listOf(1_000_000L, 1_300_000L, 1_900_000L)

    @Test fun nothingDueArmsTheNextStep() = assertEquals(Due(null, null, 0), decide(plan, 0, 999_999))

    @Test fun stepZeroIsOrdinaryWithinTheGrace() {
        assertEquals(Due(0, null, 1), decide(plan, 0, 1_000_000))
        assertEquals(Due(0, null, 1), decide(plan, 0, 1_059_999))
        assertEquals(Due(null, 0..0, 1), decide(plan, 0, 1_060_000))
    }

    @Test fun severalMissedStepsBecomeOneAnnouncement() {
        assertEquals(Due(null, 0..1, 2), decide(plan, 0, 1_400_000))
        assertEquals(Due(null, 1..2, null), decide(plan, 1, 2_000_000))
    }

    @Test fun aFinishedChainHasNothingLeft() = assertEquals(Due(null, null, null), decide(plan, 3, 2_000_000))

    @Test fun logicalDayStartsAtDayStart() {
        val paris = ZoneId.of("Europe/Paris")
        val four = LocalTime.of(4, 0)
        assertEquals(LocalDate.of(2026, 12, 2), logicalDay(Instant.parse("2026-12-03T00:30:00Z"), paris, four))
        assertEquals(LocalDate.of(2026, 12, 3), logicalDay(Instant.parse("2026-12-03T03:00:00Z"), paris, four))
        assertEquals(Instant.parse("2026-12-03T03:00:00Z"), nextTurn(Instant.parse("2026-12-03T00:30:00Z"), paris, four))
        assertEquals(Instant.parse("2026-12-04T03:00:00Z"), nextTurn(Instant.parse("2026-12-03T03:00:00Z"), paris, four))
    }

    @Test fun aDayStartInsideTheGapMovesForward() {
        val turn = nextTurn(Instant.parse("2027-03-27T12:00:00Z"), ZoneId.of("Europe/Paris"), LocalTime.of(2, 30))
        assertEquals(Instant.parse("2027-03-28T01:30:00Z"), turn)
    }

    @Test fun theRealSchemaSplitsIntoItsStatements() {
        val statements = splitSql(File("src/main/assets/schema-native.sql").readText())
        assertEquals(7, statements.count { it.startsWith("CREATE TABLE") })
        assertTrue(statements.first().startsWith("PRAGMA user_version"))
        assertTrue(statements.all { it.startsWith("CREATE") || it.startsWith("PRAGMA") }, statements.toString())
    }
}
