package com.skillsense.skillsense_ai
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.*
import org.junit.Test
class MonitorAudioBufferTest {
    private fun pcm(vararg values: Short): ByteBuffer = ByteBuffer.allocate(values.size*2).order(ByteOrder.nativeOrder()).also { b -> values.forEach { b.putShort(it) }; b.flip() }
    @Test fun copiesAndDoesNotMutateProviderBuffer() {
        val queue=MonitorAudioBuffer(); val data=pcm(100,200,300)
        queue.offer(data,16,48000,1,3)
        assertEquals(0,data.position()); data.putShort(0,999)
        assertEquals(100,queue.take());assertEquals(200,queue.take());assertEquals(300,queue.take());assertEquals(0,queue.take())
    }
    @Test fun mixesStereoAndResamplesWithBoundedMemory() {
        val queue=MonitorAudioBuffer()
        queue.offer(pcm(100,300,200,400),16,24000,2,2)
        assertEquals(200,queue.take());assertEquals(200,queue.take());assertEquals(300,queue.take());assertEquals(300,queue.take())
        val large=ByteBuffer.allocate(9600*2).order(ByteOrder.nativeOrder())
        repeat(3){queue.offer(large,16,48000,1,9600)}
        assertEquals(4800,queue.size());queue.clear();assertEquals(0,queue.size())
    }
    @Test fun blockReadsAreBoundedAndClearHasNoStaleAudio() {
        val queue=MonitorAudioBuffer();queue.offer(pcm(10,20,30),16,48000,1,3)
        assertArrayEquals(shortArrayOf(10,20,30,0),queue.read(4))
        queue.offer(pcm(900),16,48000,1,1);queue.clear()
        assertArrayEquals(shortArrayOf(0,0),queue.read(2));assertEquals(4800,queue.read(9999).size)
    }
    @Test fun overwritesExternalAdmSilenceWhenTheCursorIsAtTheEnd() {
        val candidate = MonitorAudioBuffer()
        val agent = MonitorAudioBuffer()
        val output = ByteBuffer.allocateDirect(8).order(ByteOrder.nativeOrder())
        output.position(output.capacity())
        candidate.offer(pcm(1200, 0, 30000), 16, 48000, 1, 3)
        agent.offer(pcm(0, -1800, 15000), 16, 48000, 1, 3)
        writeMonitorPcm(output, candidate, agent, true)
        assertEquals(8, output.position())
        assertEquals(1200, output.getShort(0).toInt())
        assertEquals(-1800, output.getShort(2).toInt())
        assertEquals(32767, output.getShort(4).toInt())
        assertEquals(0, output.getShort(6).toInt())
        candidate.offer(pcm(1200), 16, 48000, 1, 1)
        agent.offer(pcm(700), 16, 48000, 1, 1)
        writeMonitorPcm(output, candidate, agent, false)
        assertEquals(700, output.getShort(0).toInt())
    }
    @Test fun invalidFormatOrTruncatedInputCannotLeakOldMemory() {
        val queue=MonitorAudioBuffer()
        queue.offer(pcm(900),32,48000,1,1);queue.offer(pcm(900),16,48000,2,1)
        assertEquals(0,queue.take())
    }
}
