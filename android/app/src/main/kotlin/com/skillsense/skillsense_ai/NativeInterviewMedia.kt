package com.skillsense.skillsense_ai

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import java.io.ByteArrayOutputStream
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.audio.LocalAudioTrack
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.webrtc.*
import org.webrtc.audio.JavaAudioDeviceModule
import java.io.File
import java.nio.ByteBuffer
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.locks.LockSupport

/** No camera or microphone acquisition. CameraX frames and Retell tracks are borrowed. */
class NativeInterviewMedia(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "skillsense/interview_media")
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private val releases = Executors.newFixedThreadPool(2)
    private var source: VideoSource? = null
    private var video: VideoTrack? = null
    private var sourceKey: String? = null
    private var latest: JavaI420Buffer? = null
    private var latestRotation = 0
    private var latestNs = 0L
    private var publisher: Publisher? = null
    private var recording: BoundedVideoRecorder? = null
    private var recordingFile: File? = null
    private var recordingStart = 0L
    private var recordingKey: String? = null
    private var disposed = false
    init {
        // Private, finalized files cannot be resumed after process/engine loss.
        work.execute {
            context.cacheDir.listFiles()?.filter { Regex("replay-[a-f0-9-]{36}\\.mp4").matches(it.name) }?.forEach { it.delete() }
        }
        channel.setMethodCallHandler { call, result ->
            // One worker serializes native state and bounds the Dart caller's single in-flight frame.
            work.execute {
                try {
                    if (disposed) throw IllegalStateException()
                    val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                    when (call.method) {
                        "clock" -> reply(result, SystemClock.elapsedRealtime())
                        "sourceStart" -> {
                            val key = args["key"] as String
                            if (sourceKey != key) {
                                stopSource()
                                val factory = FlutterWebRTCPlugin.sharedSingleton.peerConnectionFactory
                                source = factory.createVideoSource(false).also { it.capturerObserver.onCapturerStarted(true) }
                                video = factory.createVideoTrack(UUID.randomUUID().toString(), source)
                                sourceKey = key
                            }
                            reply(result, true)
                        }
                        "sourceFrame" -> {
                            if (args["key"] == sourceKey) feed(args)
                            reply(result, null)
                        }
                        "sourceJpeg" -> {
                            if (args["key"] != sourceKey) reply(result,null)
                            else reply(result,jpeg())
                        }
                        "sourceStop" -> {
                            if (args["key"] == sourceKey) stopSource()
                            reply(result, null)
                        }
                        "publisherStart" -> {
                            publisher?.close()
                            if (args["key"] != sourceKey || video == null) throw IllegalStateException()
                            publisher = Publisher(args)
                            publisher!!.offer(result)
                        }
                        "publisherAnswer" -> {
                            val p = requirePublisher(args)
                            p.pc.setRemoteDescription(description(result), SessionDescription(SessionDescription.Type.ANSWER, args["sdp"] as String))
                        }
                        "publisherMute" -> { requirePublisher(args).muted = args["muted"] == true; reply(result,null) }
                        "publisherState" -> {
                            val p = requirePublisher(args)
                            val sdp=p.pc.localDescription?.description
                            val sections=sdp?.replace("\r\n","\n")?.split("\nm=")?.drop(1) ?: emptyList()
                            reply(result, mapOf("connection" to p.pc.connectionState().name.lowercase(),
                                "gathering" to p.pc.iceGatheringState().name.lowercase(), "sdp" to sdp,
                                "media_sections" to sections.map { it.substringBefore(' ') },
                                "directions" to sections.map { it.lineSequence().filter { line -> line in listOf("a=sendonly","a=recvonly","a=sendrecv","a=inactive") }.joinToString(",") },
                                "frame_count" to p.frames))
                        }
                        "publisherStop" -> {
                            if (args["id"] == publisher?.id) { publisher?.close(); publisher = null }
                            reply(result, null)
                        }
                        "recordStart" -> {
                            if (args["key"] != sourceKey || video == null || recording != null) throw IllegalStateException()
                            val key = args["id"] as String
                            require(Regex("[a-f0-9-]{36}").matches(key))
                            val file = File(context.cacheDir, "replay-$key.mp4")
                            val recorder = BoundedVideoRecorder(file) { anchor ->
                                if (anchor != null) reply(result,mapOf("id" to key,"started_ms" to anchor))
                                else main.post { result.error("media_unavailable","Video encoder did not start.",null) }
                            }
                            recording = recorder; recordingFile = file; recordingKey = key
                            video!!.addSink(recorder)
                        }
                        "recordState" -> {
                            reply(result,args["id"] == recordingKey && recording?.healthy() == true)
                        }
                        "recordStop" -> {
                            if (args["id"] != recordingKey) throw IllegalStateException()
                            stopRecording(result)
                        }
                        "recordDelete" -> {
                            val name = args["name"] as String
                            if (!Regex("replay-[a-f0-9-]{36}\\.mp4").matches(name)) throw IllegalArgumentException()
                            File(context.cacheDir, name).delete(); reply(result, null)
                        }
                        else -> main.post { result.notImplemented() }
                    }
                } catch (_: Exception) {
                    // Never reflect paths, SDP, track IDs, media, or provider credentials.
                    main.post { result.error("media_unavailable", "Native interview media is unavailable.", null) }
                }
            }
        }
    }
    private fun reply(result: MethodChannel.Result, value: Any?) { main.post { result.success(value) } }
    private fun description(result: MethodChannel.Result) = object : SdpObserver {
        override fun onCreateSuccess(sdp: SessionDescription) { reply(result, sdp.description) }
        override fun onSetSuccess() { reply(result, null) }
        override fun onCreateFailure(error: String) { main.post { result.error("media_unavailable", "Negotiation failed.", null) } }
        override fun onSetFailure(error: String) = onCreateFailure(error)
    }
    private fun requirePublisher(args: Map<*, *>): Publisher {
        val p = publisher ?: throw IllegalStateException()
        if (p.id != args["id"]) throw IllegalStateException()
        return p
    }
    private fun feed(args: Map<*, *>) {
        val width = (args["width"] as Number).toInt(); val height = (args["height"] as Number).toInt()
        val rotation = (args["rotation"] as Number).toInt()
        if (width !in 2..1280 || height !in 2..1280 || width * height > 921600 || rotation !in listOf(0,90,180,270)) return
        val planes = args["planes"] as List<*>
        if (planes.size != 3 && planes.size != 1) return
        val frame = JavaI420Buffer.allocate(width, height)
        fun copyPlane(index: Int, target: ByteBuffer, stride: Int, w: Int, h: Int) {
            val plane = planes[index] as Map<*, *>
            val bytes = plane["bytes"] as ByteArray
            val row = (plane["row"] as Number).toInt(); val pixel = (plane["pixel"] as? Number)?.toInt() ?: 1
            require(row > 0 && pixel > 0 && (h - 1) * row + (w - 1) * pixel < bytes.size)
            for (y in 0 until h) for (x in 0 until w) target.put(y * stride + x, bytes[y * row + x * pixel])
        }
        try {
            if (planes.size == 3) {
                copyPlane(0, frame.dataY, frame.strideY, width, height)
                copyPlane(1, frame.dataU, frame.strideU, (width+1)/2, (height+1)/2)
                copyPlane(2, frame.dataV, frame.strideV, (width+1)/2, (height+1)/2)
            } else {
                val bytes = (planes[0] as Map<*, *>)["bytes"] as ByteArray
                require(width % 2 == 0 && height % 2 == 0 && bytes.size >= width * height * 3 / 2)
                for (y in 0 until height) for (x in 0 until width) frame.dataY.put(y * frame.strideY + x, bytes[y * width + x])
                for (y in 0 until height/2) for (x in 0 until width/2) {
                    val i = width * height + y * width + x * 2
                    frame.dataV.put(y * frame.strideV + x, bytes[i]); frame.dataU.put(y * frame.strideU + x, bytes[i+1])
                }
            }
            latest?.release(); frame.retain(); latest=frame; latestRotation=rotation; latestNs=System.nanoTime()
            val videoFrame = VideoFrame(frame, rotation, latestNs)
            source?.capturerObserver?.onFrameCaptured(videoFrame)
            publisher?.frame(videoFrame)
        } finally { frame.release() }
    }
    private fun jpeg(): Map<String,Any>? {
        val frame=latest ?: return null
        if(System.nanoTime()-latestNs>500000000L)return null
        val width=frame.width;val height=frame.height
        val bytes=ByteArray(width*height*3/2)
        for(y in 0 until height)for(x in 0 until width)bytes[y*width+x]=frame.dataY.get(y*frame.strideY+x)
        for(y in 0 until height/2)for(x in 0 until width/2){
            val i=width*height+y*width+x*2
            bytes[i]=frame.dataV.get(y*frame.strideV+x);bytes[i+1]=frame.dataU.get(y*frame.strideU+x)
        }
        val out=ByteArrayOutputStream()
        YuvImage(bytes,ImageFormat.NV21,width,height,null).compressToJpeg(Rect(0,0,width,height),85,out)
        val original=BitmapFactory.decodeByteArray(out.toByteArray(),0,out.size()) ?: return null
        val rotated=if(latestRotation==0)original else Bitmap.createBitmap(original,0,0,width,height,Matrix().apply { postRotate(latestRotation.toFloat()) },true)
        val normalized=ByteArrayOutputStream()
        try { rotated.compress(Bitmap.CompressFormat.JPEG,85,normalized) }
        finally { if(rotated!==original)rotated.recycle();original.recycle() }
        return mapOf("jpeg" to normalized.toByteArray(),"age_ms" to ((System.nanoTime()-latestNs)/1000000L))
    }
    private fun stopRecording(result: MethodChannel.Result?) {
        val recorder = recording; val file = recordingFile; val start = recordingStart; val id = recordingKey
        recording = null; recordingFile = null; recordingKey = null
        val end = SystemClock.elapsedRealtime()
        if (recorder == null || file == null) { if (result != null) reply(result, null); return }
        video?.removeSink(recorder)
        recorder.stop { metadata ->
            if (result != null) reply(result, metadata + mapOf("id" to (id ?: "")))
            else file.delete()
        }
    }
    private fun stopSource() {
        publisher?.close(); publisher = null
        latest?.release(); latest=null; latestNs=0
        stopRecording(null)
        source?.capturerObserver?.onCapturerStopped(); video?.dispose(); video = null; source?.dispose(); source = null; sourceKey = null
    }
    fun dispose() {
        channel.setMethodCallHandler(null)
        work.execute { disposed = true; stopSource(); releases.shutdown(); work.shutdown() }
    }
    private inner class Publisher(args: Map<*, *>) {
        val id = args["id"] as String
        private val microphone = FlutterWebRTCPlugin.sharedSingleton.getLocalTrack(args["microphone"] as String) as LocalAudioTrack
        private val agent = FlutterWebRTCPlugin.sharedSingleton.getRemoteTrack(args["agent"] as String) as AudioTrack
        private val candidatePcm = MonitorAudioBuffer(); private val agentPcm = MonitorAudioBuffer()
        @Volatile private var closed = false
        @Volatile var muted = args["microphone_muted"] == true
        private fun micEnabled(): Boolean = !closed && !muted
        private val micSink = AudioTrackSink { b, bits, rate, channels, frames, _ ->
            if (micEnabled()) candidatePcm.offer(b,bits,rate,channels,frames) else candidatePcm.clear()
        }
        private val agentSink = AudioTrackSink { b, bits, rate, channels, frames, _ -> agentPcm.offer(b,bits,rate,channels,frames) }
        private var nextTick = System.nanoTime()
        private val adm = JavaAudioDeviceModule.builder(context).setSampleRate(48000)
            .setUseHardwareAcousticEchoCanceler(false).setUseHardwareNoiseSuppressor(false)
            .setAudioBufferCallback { buffer, _, _, _, _, _ ->
                val now = System.nanoTime()
                if (now - nextTick > 100000000L) nextTick = now
                LockSupport.parkNanos((nextTick - now).coerceAtLeast(0)); nextTick += 10000000L
                if (!micEnabled()) candidatePcm.clear()
                writeMonitorPcm(buffer, candidatePcm, agentPcm, micEnabled())
                System.nanoTime()
            }.createAudioDeviceModule().also { it.setAudioRecordEnabled(false) }
        private val factory = PeerConnectionFactory.builder().setAudioDeviceModule(adm)
            .setVideoEncoderFactory(DefaultVideoEncoderFactory(com.cloudwebrtc.webrtc.utils.EglUtils.getRootEglBaseContext(), true, true))
            .setVideoDecoderFactory(DefaultVideoDecoderFactory(com.cloudwebrtc.webrtc.utils.EglUtils.getRootEglBaseContext())).createPeerConnectionFactory()
        private val audioSource = factory.createAudioSource(MediaConstraints())
        private val mixed = factory.createAudioTrack(UUID.randomUUID().toString(), audioSource)
        private val outgoingSource = factory.createVideoSource(false).also {
            it.adaptOutputFormat(640, 480, 15)
            it.capturerObserver.onCapturerStarted(true)
        }
        private val outgoingVideo=factory.createVideoTrack(UUID.randomUUID().toString(),outgoingSource)
        var frames=0L
        fun frame(frame: VideoFrame) {
            if (closed) return
            frames++
            outgoingSource.capturerObserver.onFrameCaptured(frame)
        }
        val pc: PeerConnection
        init {
            val raw = args["config"] as Map<*, *>
            val servers = (raw["iceServers"] as List<*>).map { entry ->
                val e = entry as Map<*, *>; val urls = e["urls"]
                PeerConnection.IceServer.builder(if (urls is String) listOf(urls) else (urls as List<*>).map { it as String })
                    .setUsername(e["username"] as? String ?: "").setPassword(e["credential"] as? String ?: "").createIceServer()
            }
            val config = PeerConnection.RTCConfiguration(servers).also {
                it.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN
                it.iceTransportsType = if (raw["iceTransportPolicy"] == "relay") PeerConnection.IceTransportsType.RELAY else PeerConnection.IceTransportsType.ALL
            }
            pc = factory.createPeerConnection(config, object : PeerConnection.Observer {
                override fun onSignalingChange(s: PeerConnection.SignalingState) {}
                override fun onIceConnectionChange(s: PeerConnection.IceConnectionState) {}
                override fun onIceConnectionReceivingChange(receiving: Boolean) {}
                override fun onIceGatheringChange(s: PeerConnection.IceGatheringState) {}
                override fun onIceCandidate(c: IceCandidate) {}
                override fun onIceCandidatesRemoved(c: Array<out IceCandidate>) {}
                override fun onAddStream(s: MediaStream) {}
                override fun onRemoveStream(s: MediaStream) {}
                override fun onDataChannel(c: DataChannel) {}
                override fun onRenegotiationNeeded() {}
                override fun onAddTrack(r: RtpReceiver, streams: Array<out MediaStream>) {}
            }) ?: throw IllegalStateException()
            microphone.addSink(micSink); agent.addSink(agentSink)
            val init = RtpTransceiver.RtpTransceiverInit(RtpTransceiver.RtpTransceiverDirection.SEND_ONLY, listOf("monitor"))
            val videoSender = requireNotNull(pc.addTransceiver(outgoingVideo, init)).sender
            val parameters = videoSender.parameters
            parameters.encodings.forEach {
                it.maxBitrateBps = 550_000
                it.maxFramerate = 15
            }
            videoSender.setParameters(parameters)
            requireNotNull(pc.addTransceiver(mixed, init))
        }
        fun offer(result: MethodChannel.Result) {
            pc.createOffer(object : SdpObserver {
                override fun onCreateSuccess(sdp: SessionDescription) {
                    pc.setLocalDescription(object : SdpObserver {
                        override fun onSetSuccess() { reply(result, null) }
                        override fun onCreateSuccess(s: SessionDescription) {}
                        override fun onCreateFailure(error: String) { main.post { result.error("media_unavailable", "Negotiation failed.", null) } }
                        override fun onSetFailure(error: String) = onCreateFailure(error)
                    }, sdp)
                }
                override fun onSetSuccess() {}
                override fun onCreateFailure(error: String) { main.post { result.error("media_unavailable", "Negotiation failed.", null) } }
                override fun onSetFailure(error: String) = onCreateFailure(error)
            }, MediaConstraints())
        }
        fun close() {
            if (closed) return
            closed = true
            candidatePcm.clear(); agentPcm.clear()
            // SDK/ADM shutdown must never block CameraX analysis or replay.
            releases.execute {
                microphone.removeSink(micSink)
                try { if (!agent.isDisposed) agent.removeSink(agentSink) } catch (_: Exception) {}
                try { pc.close(); pc.dispose() } catch (_: Exception) {}
                try { outgoingSource.capturerObserver.onCapturerStopped();outgoingVideo.dispose();outgoingSource.dispose() } catch (_: Exception) {}
                try { mixed.dispose(); audioSource.dispose() } catch (_: Exception) {}
                try { factory.dispose(); adm.release() } catch (_: Exception) {}
            }
        }
    }
}
