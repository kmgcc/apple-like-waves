import { createSpectrumAnalyzer, recommendedBandCount } from "@apple-like-waves/core";
import { AlwaveCanvasRenderer, WebAudioBridge } from "@apple-like-waves/canvas";

const canvas = document.getElementById("visualizer") as HTMLCanvasElement;
const button = document.getElementById("toggle") as HTMLButtonElement;

const bandCount = Math.min(36, Math.max(6, recommendedBandCount(canvas.clientWidth || 240)));
const renderer = new AlwaveCanvasRenderer(canvas, { bandCount, color: "#ffffff" });

let audioCtx: AudioContext | null = null;
let bridge: WebAudioBridge | null = null;
let analyzer: ReturnType<typeof createSpectrumAnalyzer> | null = null;
let oscillator: OscillatorNode | null = null;
let isPlaying = false;
let lastTime = performance.now();

button.addEventListener("click", async () => {
  if (!audioCtx || !bridge || !analyzer) {
    audioCtx = new AudioContext();
    bridge = new WebAudioBridge({ audioContext: audioCtx, fftSize: 2048 });
    analyzer = createSpectrumAnalyzer({ bandCount, sampleRate: audioCtx.sampleRate });
  }

  if (isPlaying) {
    oscillator?.stop();
    oscillator?.disconnect();
    oscillator = null;
    isPlaying = false;
    button.textContent = "Start Oscillator";
    return;
  }

  if (audioCtx.state === "suspended") {
    await audioCtx.resume();
  }

  oscillator = audioCtx.createOscillator();
  oscillator.type = "triangle";
  oscillator.frequency.value = 180;
  const gain = audioCtx.createGain();
  gain.gain.value = 0.08;
  oscillator.connect(gain);
  bridge.connectSource(gain, audioCtx.destination);
  oscillator.start();

  isPlaying = true;
  button.textContent = "Stop Oscillator";
});

window.addEventListener("resize", () => renderer.resize());

function render(now: number) {
  const dt = Math.max(0.001, Math.min(1 / 30, (now - lastTime) / 1000));
  lastTime = now;

  if (bridge && analyzer) {
    const pcm = bridge.readTimeDomainSamples();
    analyzer.pushSamples(pcm);
    const targets = analyzer.step(dt);
    renderer.render(targets, dt, isPlaying);
  } else {
    renderer.render([], dt, false);
  }

  requestAnimationFrame(render);
}

requestAnimationFrame(render);
