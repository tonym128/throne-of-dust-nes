"use strict";
// Plays the emulator's sound: blocks of samples arrive from play.js; keeps at most 150 ms queued.
class Pcm extends AudioWorkletProcessor {
  constructor() {
    super();
    this.q = []; this.at = 0; this.queued = 0;
    this.port.onmessage = ({ data }) => {
      if (data === "clear") { this.q = []; this.at = 0; this.queued = 0; return; }
      this.q.push(data); this.queued += data.length;
      while (this.queued > sampleRate * 0.15 && this.q.length > 1) {
        this.queued -= this.q.shift().length - this.at; this.at = 0;
      }
    };
  }
  process(_, [[out]]) {
    let i = 0;
    while (i < out.length && this.q.length) {
      const b = this.q[0], n = Math.min(out.length - i, b.length - this.at);
      out.set(b.subarray(this.at, this.at + n), i);
      i += n; this.at += n; this.queued -= n;
      if (this.at === b.length) { this.q.shift(); this.at = 0; }
    }
    out.fill(0, i);
    return true;
  }
}
registerProcessor("pcm", Pcm);
