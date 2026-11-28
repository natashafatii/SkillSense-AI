package com.skillsense.skillsense_ai

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.ArrayDeque

/** Bounded PCM copies only. Never modifies or retains the provider's buffers. */
internal class MonitorAudioBuffer {
    private val samples = ArrayDeque<Short>()
    @Synchronized fun offer(data: ByteBuffer, bits: Int, rate: Int, channels: Int, frames: Int) {
        if (bits != 16 || rate !in 8000..96000 || channels !in 1..2 || frames <= 0) return
        val input = data.duplicate().order(ByteOrder.nativeOrder()).asShortBuffer()
        if (input.remaining() < frames * channels) return
        val count = (frames.toLong() * 48000 / rate).toInt().coerceAtMost(4800)
        for (i in 0 until count) {
            val index = (i.toLong() * rate / 48000).toInt().coerceAtMost(frames - 1) * channels
            var value = 0
            for (channel in 0 until channels) value += input.get(index + channel).toInt()
            samples.addLast((value / channels).toShort())
        }
        while (samples.size > 4800) samples.removeFirst()
    }
    @Synchronized fun take(): Int = if (samples.isEmpty()) 0 else samples.removeFirst().toInt()
    @Synchronized fun read(count: Int): ShortArray = ShortArray(count.coerceIn(0,4800)) { if(samples.isEmpty()) 0 else samples.removeFirst() }
    @Synchronized fun clear() = samples.clear()
    @Synchronized fun size() = samples.size
}

/**
 * With hardware recording off, this SDK passes zero for the bytes read and
 * positions the buffer at its limit. It submits capacity bytes to native WebRTC
 * after the callback returns, so replace the entire external frame.
 */
internal fun writeMonitorPcm(
    buffer: ByteBuffer,
    candidate: MonitorAudioBuffer,
    agent: MonitorAudioBuffer,
    microphoneEnabled: Boolean,
) {
    val output = buffer.duplicate().order(ByteOrder.nativeOrder())
    output.clear()
    val samples = output.asShortBuffer()
    val count = samples.remaining()
    val microphone = if (microphoneEnabled) candidate.read(count) else null
    val remote = agent.read(count)
    for (index in 0 until count) {
        val sum = (microphone?.getOrNull(index)?.toInt() ?: 0) +
            (remote.getOrNull(index)?.toInt() ?: 0)
        samples.put(sum.coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort())
    }
}
