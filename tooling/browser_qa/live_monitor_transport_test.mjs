import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {runInNewContext} from 'node:vm';

const source = readFileSync(new URL('../../web/live_monitor.js', import.meta.url), 'utf8');

test('viewer attaches late audio, renews without replacing the peer, and tolerates transient ICE loss', async () => {
  const timers = new Map();
  let timerId = 0;
  let socket;
  let peer;
  let peers = 0;
  const window = {addEventListener() {}, removeEventListener() {}};
  class WebSocket {
    static OPEN = 1;
    readyState = 1;
    messages = [];
    constructor() { socket = this; }
    send(message) { this.messages.push(JSON.parse(message)); }
    close() { this.readyState = 3; }
  }
  class RTCPeerConnection {
    constructor() { peer = this; peers++; }
    close() {}
  }
  class MediaStream {
    tracks = [];
    addTrack(track) { this.tracks.push(track); }
  }
  const video = {plays: 0, pause() {}, async play() { this.plays++; }};
  const states = [];
  runInNewContext(source, {window, WebSocket, RTCPeerConnection, MediaStream,
    AbortController, performance, setTimeout: (callback, ms) => {
      timers.set(++timerId, {callback, ms});
      return timerId;
    }, clearTimeout: id => timers.delete(id)});
  const connection = window.openSkillSenseMonitor('wss://test.invalid', 'viewer',
    null, null, video, false, false, state => states.push(state),
    async () => 'synthetic-ticket');
  const receive = data => socket.onmessage({data: JSON.stringify(data)});
  await receive({type: 'ready', config: {}});
  await receive({type: 'presence', generation: 'generation-1'});
  peer.ontrack({track: {kind: 'video'}});
  peer.ontrack({track: {kind: 'audio'}});
  assert.equal(video.plays, 1);
  assert.equal(video.srcObject.tracks.length, 2);
  assert.equal(video.muted, true);
  assert.equal(await connection.sound(true), true);
  assert.equal(video.muted, false);

  peer.connectionState = 'disconnected';
  await peer.onconnectionstatechange();
  assert.equal(states.includes('reconnecting'), false);
  assert.equal([...timers.values()].some(timer => timer.ms === 6000), true);
  peer.connectionState = 'connected';
  await peer.onconnectionstatechange();
  assert.equal([...timers.values()].some(timer => timer.ms === 6000), false);

  await receive({type: 'renew'});
  assert.equal(socket.messages.at(-1).type, 'renew');
  assert.equal(socket.messages.at(-1).ticket, 'synthetic-ticket');
  await receive({type: 'presence', generation: 'generation-1'});
  assert.equal(peers, 1);

  peer.connectionState = 'disconnected';
  await peer.onconnectionstatechange();
  [...timers.values()].find(timer => timer.ms === 6000).callback();
  assert.equal(states.at(-1), 'reconnecting');
  assert.equal(socket.readyState, 3);
});
