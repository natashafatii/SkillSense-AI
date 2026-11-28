package com.skillsense.skillsense_ai

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.SystemClock
import org.webrtc.*
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Video only, bounded encoder; Retell remains the source of replay audio. */
// Allow room for MP4 metadata, queued encoder output and the final sample.
internal const val REPLAY_SEGMENT_ROLLOVER_BYTES = 16L * 1024 * 1024

internal class BoundedVideoRecorder(private val file: File, private val started: (Long?) -> Unit) : VideoSink {
    private val worker = Executors.newSingleThreadExecutor()
    private val busy = AtomicBoolean(false)
    @Volatile private var stopped = false
    private var codec: MediaCodec? = null
    private var muxer: MediaMuxer? = null
    private var muxing = false
    private var track = -1
    private var firstNs = 0L
    private var firstElapsed = 0L
    private var lastUs = 0L
    private var width = 0; private var height = 0
    @Volatile private var failed = false
    @Volatile private var rollover = false
    private var muxedBytes = 0L
    fun healthy(): Boolean = !failed && !stopped && !rollover
    private var notified = false
    private var lastPixels: JavaI420Buffer? = null
    private fun notifyStarted(value: Long?) { if (!notified) { notified=true; started(value) } }
    override fun onFrame(frame: VideoFrame) {
        if (!healthy() || !busy.compareAndSet(false,true)) return
        frame.retain()
        worker.execute {
            try {
                if (healthy()) encode(frame)
            } catch (_: Exception) { failed=true; notifyStarted(null) }
            finally { frame.release(); busy.set(false) }
        }
    }
    private fun encode(frame: VideoFrame) {
        if (codec == null) {
            width=frame.rotatedWidth; height=frame.rotatedHeight
            require(width % 2 == 0 && height % 2 == 0 && width*height<=921600)
            val format=MediaFormat.createVideoFormat("video/avc",width,height)
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT,MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            format.setInteger(MediaFormat.KEY_BIT_RATE,500000)
            format.setInteger(MediaFormat.KEY_FRAME_RATE,24)
            format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL,2)
            codec=MediaCodec.createEncoderByType("video/avc").also { it.configure(format,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE);it.start() }
            muxer=MediaMuxer(file.absolutePath,MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        }
        // A rotation changes the raster dimensions; seal this segment instead of stretching it.
        if(width!=frame.rotatedWidth || height!=frame.rotatedHeight) { failed=true; return }
        val encoder=codec!!
        val index=encoder.dequeueInputBuffer(0)
        if(index<0) { drain(false);return }
        val source=frame.buffer.toI420() ?: throw IllegalStateException()
        val rotated=JavaI420Buffer.allocate(width,height)
        try {
            YuvHelper.I420Rotate(source.dataY,source.strideY,source.dataU,source.strideU,source.dataV,source.strideV,
                rotated.dataY,rotated.strideY,rotated.dataU,rotated.strideU,rotated.dataV,rotated.strideV,
                source.width,source.height,frame.rotation)
            writeImage(encoder,index,rotated)
            lastPixels?.release();rotated.retain();lastPixels=rotated
            if(firstNs==0L) {
                firstNs=frame.timestampNs
                firstElapsed=SystemClock.elapsedRealtime()-(System.nanoTime()-firstNs)/1000000L
            }
            lastUs=(frame.timestampNs-firstNs)/1000L
            encoder.queueInputBuffer(index,0,width*height*3/2,lastUs,0)
            notifyStarted(firstElapsed)
            drain(false)
            if (lastUs >= 225_000_000L) rollover = true
        } finally { source.release();rotated.release() }
    }
    private fun writeImage(encoder: MediaCodec,index: Int,pixels: JavaI420Buffer) {
        val image=encoder.getInputImage(index) ?: throw IllegalStateException()
            try {
                fun plane(input: ByteBuffer,stride: Int,p: android.media.Image.Plane,w: Int,h: Int) {
                    val out=p.buffer
                    for(y in 0 until h) for(x in 0 until w) out.put(y*p.rowStride+x*p.pixelStride,input.get(y*stride+x))
                }
                plane(pixels.dataY,pixels.strideY,image.planes[0],width,height)
                plane(pixels.dataU,pixels.strideU,image.planes[1],width/2,height/2)
                plane(pixels.dataV,pixels.strideV,image.planes[2],width/2,height/2)
            } finally { image.close() }
    }
    private fun drain(end: Boolean) {
        val encoder=codec ?: return
        val info=MediaCodec.BufferInfo()
        val deadline=System.nanoTime()+2000000000L
        while(System.nanoTime()<deadline) {
            val index=encoder.dequeueOutputBuffer(info,if(end)10000 else 0)
            if(index==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track=muxer!!.addTrack(encoder.outputFormat);muxer!!.start();muxing=true
            } else if(index>=0) {
                val buffer=encoder.getOutputBuffer(index)!!
                if(info.size>0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG==0 && muxing) {
                    buffer.position(info.offset)
                    buffer.limit(info.offset + info.size)
                    muxer!!.writeSampleData(track, buffer, info)
                    muxedBytes += info.size
                    if (muxedBytes >= REPLAY_SEGMENT_ROLLOVER_BYTES) rollover = true
                }
                val eos=info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM!=0
                encoder.releaseOutputBuffer(index,false)
                if(eos)return
            } else if(!end)return
        }
    }
    fun stop(done: (Map<String,Any>) -> Unit) {
        stopped=true
        val complete = !failed && firstNs > 0 &&
            (rollover || SystemClock.elapsedRealtime() - firstElapsed - lastUs / 1000L < 350)
        worker.execute {
            try {
                val encoder=codec
                if(encoder!=null) {
                    // A fixed short terminal sample prevents MediaMuxer from
                    // extrapolating a long final frame after an input gap.
                    val pixels=lastPixels
                    val tail=encoder.dequeueInputBuffer(100000)
                    if(tail>=0 && pixels!=null) {
                        writeImage(encoder,tail,pixels);lastUs+=41667L
                        encoder.queueInputBuffer(tail,0,width*height*3/2,lastUs,0)
                    }
                    val index=encoder.dequeueInputBuffer(100000)
                    if(index>=0)encoder.queueInputBuffer(index,0,0,lastUs+41667,MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    drain(true)
                }
            } catch (_:Exception) { failed=true }
            finally {
                try { codec?.stop() } catch (_:Exception) {}
                try { codec?.release() } catch (_:Exception) {}
                try { if(muxing)muxer?.stop() } catch (_:Exception) {failed=true}
                try { muxer?.release() } catch (_:Exception) {}
                lastPixels?.release();lastPixels=null
                notifyStarted(null)
                done(mapOf("path" to file.absolutePath,"mime" to "video/mp4","started_ms" to firstElapsed,
                    "elapsed_ms" to (lastUs/1000L+42L),"capture_complete" to (complete && !failed), "rollover" to (rollover && !failed)))
                worker.shutdown()
            }
        }
    }
}
