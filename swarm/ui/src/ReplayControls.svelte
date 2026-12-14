<script>
  import ReplayIcon from "./ReplayIcon.svelte";
  import { speeds } from "./playback_clock.svelte.js";

  let { playback, clock, move, positionLabel, ready, retry } = $props();
</script>

<footer aria-label="Playback controls">
  <div class="transport">
    <button id="inspector-replay" aria-label={ready ? "Restart run" : "Retry replay"} title={ready ? "Restart run (Home)" : "Retry replay"}
      disabled={!ready && !retry} onclick={() => ready ? move("restart") : retry()}><ReplayIcon name="restart" size={17} /></button>
    <button aria-label="Previous turn" title="Previous turn (Shift + Left)" disabled={!ready || !playback.canPreviousTurn}
      onclick={() => move("previousTurn")}><ReplayIcon name="previousTurn" size={17} /></button>
    <button id="inspector-step-back" aria-label="Previous action" title="Previous action (Left)" disabled={!ready || !playback.canStepBack}
      onclick={() => move("stepBack")}><ReplayIcon name="previous" size={17} /></button>
    <button id="inspector-play" class="play-button" aria-label={clock.playing ? "Pause" : "Play"} title={clock.playing ? "Pause (Space)" : "Play (Space)"}
      disabled={!ready || (!clock.playing && !playback.canStepForward)} onclick={() => clock.toggle()}><ReplayIcon name={clock.playing ? "pause" : "play"} size={18} /></button>
    <button id="inspector-step-forward" aria-label="Next action" title="Next action (Right)" disabled={!ready || !playback.canStepForward}
      onclick={() => move("stepForward")}><ReplayIcon name="next" size={17} /></button>
    <button aria-label="Next turn" title="Next turn (Shift + Right)" disabled={!ready || !playback.canNextTurn}
      onclick={() => move("nextTurn")}><ReplayIcon name="nextTurn" size={17} /></button>
  </div>
  <div class="progress">
    <label for="inspector-scrubber"><span>{positionLabel || "Run progress"}</span><span>{playback.length ? `${playback.index + 1} / ${playback.length}` : ""}</span></label>
    <input type="range" id="inspector-scrubber" aria-label="Replay step" aria-valuetext={positionLabel} min="0"
      max={Math.max(0, playback.length - 1)} value={Math.max(0, playback.index)} disabled={!ready || playback.length < 2}
      oninput={(event) => move("jumpToStep", event.currentTarget.valueAsNumber)} />
  </div>
  <select id="inspector-speed" aria-label="Playback speed" value={clock.speed} onchange={(event) => clock.setSpeed(Number(event.currentTarget.value))}>
    {#each speeds as speed (speed)}<option value={speed}>{speed}×</option>{/each}
  </select>
</footer>

<style>
  footer { display:grid; grid-template-columns:auto minmax(6rem,1fr) auto; align-items:center; gap:clamp(.5rem,2vw,2rem); padding:.56rem clamp(.6rem,3vw,2rem) max(.56rem, env(safe-area-inset-bottom)); background:var(--surface); border-top:1px solid var(--border); }
  .transport { display:flex; gap:.25rem; }
  button { width:2.75rem; padding:0; border-color:transparent; color:var(--secondary); }
  .play-button { border-color:var(--accent); background:var(--accent); color:var(--on-accent); }
  .play-button:hover:not(:disabled) { background:color-mix(in srgb,var(--accent),var(--text) 13%); }
  label { display:flex; justify-content:space-between; gap:.4rem; color:var(--muted); font:.68rem var(--mono); }
  label span:last-child { flex:none; }
  input { height:1.5rem; display:block; padding:0; margin:0; border:0; background:transparent; cursor:pointer; }
  select { min-height:2.75rem; width:auto; padding:.25rem .42rem; font:.78rem var(--mono); }
  @media (max-width:640px) {
    footer { grid-template-columns:1fr auto; gap:0 .5rem; }
    .progress { grid-row:1; grid-column:1 / -1; }
    .transport { gap:.14rem; }
    button { width:clamp(2.08rem,11vw,2.75rem); }
  }
</style>
