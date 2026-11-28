// QA-only in-process loopback. No provider calls, account data, or production entry.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:skillsense_ai/services/media/camera_adapter.dart';
import 'package:skillsense_ai/services/media/camera_adapter_native.dart';
import 'package:skillsense_ai/services/media/native_interview_media.dart';
void main()=>runApp(const MaterialApp(home:Probe()));
class Probe extends StatefulWidget {const Probe({super.key});@override State<Probe> createState()=>_Probe();}
class _Probe extends State<Probe>{
 final camera=AndroidCameraAdapter();final renderer=RTCVideoRenderer();String status='Run native monitor probe';bool running=false;
 Future<String> description(RTCPeerConnection peer)async{
  for(var i=0;i<150;i++){
   if(peer.iceGatheringState==RTCIceGatheringState.RTCIceGatheringStateComplete)return(await peer.getLocalDescription())!.sdp!;
   await Future<void>.delayed(const Duration(milliseconds:100));
  }throw TimeoutException('Local ICE gathering');
 }
 Future<void> run()async{
  if(running)return;running=true;setState(()=>status='Checking native monitor loopback');
  final result=<String,dynamic>{'fixture':'one emulator; synthetic voice loopback, no provider calls'};
  RTCPeerConnection? voiceA,voiceB,viewer;MediaStream? mic;NativeCameraLease? lease;String? recording;
  try{
   await renderer.initialize();
   voiceA=await createPeerConnection({'iceServers':[]});voiceB=await createPeerConnection({'iceServers':[]});
   mic=await navigator.mediaDevices.getUserMedia({'audio':true,'video':false});
   String? agent;
   voiceA.onTrack=(event){if(event.track.kind=='audio')agent=event.track.id;};
   voiceB.onTrack=(event){event.track.enabled=false;};
   final track=mic.getAudioTracks().single;
   await voiceA.addTrack(track,mic);await voiceB.addTrack(track,mic);
   await voiceA.setLocalDescription(await voiceA.createOffer());
   await voiceB.setRemoteDescription(RTCSessionDescription(await description(voiceA),'offer'));
   await voiceB.setLocalDescription(await voiceB.createAnswer());
   await voiceA.setRemoteDescription(RTCSessionDescription(await description(voiceB),'answer'));
   for(var i=0;i<100 && agent==null;i++){await Future<void>.delayed(const Duration(milliseconds:100));}
   if(agent==null)throw StateError('Synthetic voice not available');
   await camera.openCamera();lease=await camera.acquireMediaSource();
   final started=await nativeInterviewMedia.invokeMapMethod<String,dynamic>('recordStart',{'id':'00000000-0000-4000-8000-000000000002','key':lease.key});recording=started!['id'] as String;
   await nativeInterviewMedia.invokeMethod<void>('publisherStart',{'id':'local-qa','key':lease.key,'microphone':track.id,'agent':agent,'microphone_muted':false,'config':{'iceServers':[],'iceTransportPolicy':'all'}});
   Map<String,dynamic>? publisher;
   for(var i=0;i<150;i++){
    publisher=await nativeInterviewMedia.invokeMapMethod<String,dynamic>('publisherState',{'id':'local-qa'});
    if(publisher?['gathering']=='complete')break;
    await Future<void>.delayed(const Duration(milliseconds:100));
   }
   result['offer_shape']=(publisher?['media_sections'] as List? ?? []).join(',');
   result['offer_directions']=(publisher?['directions'] as List? ?? []).join(',');
   viewer=await createPeerConnection({'iceServers':[]});
   viewer.onTrack=(event){if(event.track.kind=='audio')event.track.enabled=false;if(event.streams.isNotEmpty)renderer.srcObject=event.streams.first;};
   await viewer.setRemoteDescription(RTCSessionDescription(publisher!['sdp'] as String,'offer'));
   for(final t in await viewer.getTransceivers()){await t.setDirection(TransceiverDirection.RecvOnly);}
   await viewer.setLocalDescription(await viewer.createAnswer());
   await nativeInterviewMedia.invokeMethod<void>('publisherAnswer',{'id':'local-qa','sdp':await description(viewer)});
   await Future<void>.delayed(const Duration(seconds:5));
   final sample=await camera.encodeJpeg(CaptureLimits());result['analysis_during_monitor_and_recording']=sample!=null;
   final stats=await viewer.getStats();
   result['inbound']=stats.where((s)=>s.type=='inbound-rtp').map((s)=>{'kind':s.values['kind']??s.values['mediaType'],'bytes':s.values['bytesReceived'],'frames':s.values['framesDecoded'],'packets':s.values['packetsReceived']}).toList();
   result['viewer_connected']=viewer.connectionState==RTCPeerConnectionState.RTCPeerConnectionStateConnected;
   result['render_width']=renderer.videoWidth;result['render_height']=renderer.videoHeight;
   final file=await nativeInterviewMedia.invokeMapMethod<String,dynamic>('recordStop',{'id':recording});recording=null;
   final directory=await getTemporaryDirectory();await File(file!['path'] as String).copy('${directory.path}/native_monitor_probe.mp4');await File(file['path'] as String).delete();result['encoded_elapsed_ms']=file['elapsed_ms'];
   await nativeInterviewMedia.invokeMethod<void>('publisherStop',{'id':'local-qa'});
   await viewer.close();await viewer.dispose();viewer=null;
   result['voice_still_connected_after_monitor_leave']=voiceA.connectionState==RTCPeerConnectionState.RTCPeerConnectionStateConnected;
   result['primary_microphone_still_enabled']=track.enabled;
   result['camera_still_ready_after_monitor_leave']=camera.cameraReady;
   setState(()=>status='Native monitor probe saved');
  }catch(error){result['failure']=error is PlatformException ? error.code:error.runtimeType.toString();if(mounted)setState(()=>status='Native monitor probe failed');}
  finally{
   if(recording!=null){try{await nativeInterviewMedia.invokeMethod<void>('recordStop',{'id':recording});}catch(_){}}
   try{await nativeInterviewMedia.invokeMethod<void>('publisherStop',{'id':'local-qa'});}catch(_){}
   await viewer?.close();await viewer?.dispose();await voiceA?.close();await voiceA?.dispose();await voiceB?.close();await voiceB?.dispose();
   for(final t in mic?.getTracks()??<MediaStreamTrack>[]){await t.stop();}await mic?.dispose();await lease?.close();camera.stop();
   final directory=await getTemporaryDirectory();await File('${directory.path}/native_monitor_probe.json').writeAsString(jsonEncode(result));running=false;
  }
 }
 @override void dispose(){camera.dispose();unawaited(renderer.dispose());super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:Column(children:[FilledButton(onPressed:run,child:Text(status)),Expanded(child:RTCVideoView(renderer))])));
}
