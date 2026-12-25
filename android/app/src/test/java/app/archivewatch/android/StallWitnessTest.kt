package app.archivewatch.android

import app.archivewatch.android.app.StallWitness
import app.archivewatch.android.app.StallWitness.Cost
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

/**
 * The name is the whole report: Play lists it with every thread, and some of its reports keep
 * 15 characters. If one of these fails, the next ANR says nothing, as the last thirty did.
 */
class StallWitnessTest {
    private val stack = arrayOf(
        StackTraceElement("android.graphics.HardwareRenderer", "nSetStopped", null, -2),
        StackTraceElement("android.view.ViewRootImpl", "setWindowStopped", "ViewRootImpl.java", 2300),
        StackTraceElement("app.archivewatch.android.ui.Nav", "push", "Nav.kt", 12),
    )

    @Test
    fun `says how long, where the time went, and whose code`() {
        val name = StallWitness.name(3_140, Cost(1_000_000_000, 0, 10), Cost(1_520_000_000, 130_000_000, 52), 40, stack)
        assertEquals("AW m31c5q1f42 l0 android/graphics/HardwareRenderer/nSetStopped:-2 < app/archivewatch/android/ui/Nav/push:12", name)
    }

    /** The kernel keeps a name's LAST 15 characters when it holds a dot or an at sign. */
    @Test
    fun `holds no dot or at sign, so the numbers are what survives a cut`() {
        val odd = arrayOf(StackTraceElement("a.b@c", "d.e", "F.kt", 1))
        val name = StallWitness.name(6_200, Cost(0, 0, 0), Cost(1_200_000_000, 3_900_000_000, 21), 0, odd)
        assertFalse(name, name.contains('.') || name.contains('@'))
        assertEquals("AW m62c12q39f21", name.take(15))
    }

    @Test
    fun `a box that hides its scheduler numbers still names the code`() {
        assertEquals("AW m20 l5 app/archivewatch/android/ui/Nav/push:12",
            StallWitness.name(2_000, null, null, 500, stack.drop(2).toTypedArray()))
    }
}
