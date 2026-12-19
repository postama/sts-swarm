<script>
  import { onMount } from "svelte";
  import { rate, shortExperiment } from "./metrics.js";
  import { runRateLabel, runsPerMinute } from "./swarm_metrics.js";
  import { inProgressWork, wakeLockLabels } from "./wake_lock.js";

  let { report, working, wakeLockStatus } = $props();
  let overlay;
  let fullscreenMode;
  let visible = $state(false);
  let idleTimer;
  let moveTimer;
  let pointer;

  const interval = 30_000;
  const positions = [[12, 16], [75, 67], [74, 15], [18, 73], [45, 42]];
  let position = $state(positions.length - 1);

  const training = $derived(working && report.canSign && report.trainingActive);
  const device = $derived(report.compute.find(({ peerId }) => peerId === report.peerId));
  const work = $derived.by(() => {
    if (!working) return;
    const experiments = report.experiments;
    if (training) {
      const entry = experiments.find(({ manifest }) => manifest.id === report.trainingManifestId);
      if (entry) return entry;
    }
    return experiments.find(({ manifest, lifecycle }) => lifecycle.status === "active" &&
      report.slots?.some(({ manifestId }) => manifestId === manifest.id)) ?? inProgressWork(experiments)[0];
  });

  function isFullscreen() {
    return document.fullscreenElement != null || fullscreenMode?.matches;
  }

  function move() {
    position = (position + 1) % positions.length;
  }

  function show() {
    if (!isFullscreen() || visible) return;
    clearTimeout(idleTimer);
    pointer = undefined;
    move();
    if (!overlay.open) overlay.showModal();
    visible = true;
    moveTimer = setInterval(move, interval);
  }

  function hide() {
    if (!visible) return;
    overlay?.close();
    visible = false;
    clearInterval(moveTimer);
  }

  function arm() {
    clearTimeout(idleTimer);
    if (isFullscreen() && !visible) idleTimer = setTimeout(show, interval);
  }

  export async function enter() {
    if (!isFullscreen()) await document.documentElement.requestFullscreen();
    show();
  }

  function fullscreenChanged() {
    pointer = undefined;
    if (!isFullscreen()) hide();
    arm();
  }

  function activity(event) {
    if (!isFullscreen()) return;
    if (visible) {
      // Consume the dismissing input while preserving the browser's fullscreen shortcuts.
      if (event.key !== "F11" && event.key !== "Escape") event.preventDefault();
      event.stopPropagation();
      hide();
    }
    arm();
  }

  function pointerMoved(event) {
    const { clientX, clientY } = event;
    if (!pointer) {
      pointer = { clientX, clientY };
      return;
    }
    if (Math.hypot(clientX - pointer.clientX, clientY - pointer.clientY) <= 8) return;
    pointer = { clientX, clientY };
    activity(event);
  }

  onMount(() => {
    fullscreenMode = window.matchMedia("(display-mode: fullscreen)");
    const events = new AbortController();
    const { signal } = events;
    fullscreenMode.addEventListener("change", fullscreenChanged, { signal });
    document.addEventListener("fullscreenchange", fullscreenChanged, { signal });
    window.addEventListener("pointermove", pointerMoved, { capture: true, signal });
    for (const type of ["pointerdown", "keydown", "touchstart", "wheel"]) {
      window.addEventListener(type, activity, { capture: true, passive: false, signal });
    }
    fullscreenChanged();
    return () => {
      events.abort();
      clearTimeout(idleTimer);
      hide();
    };
  });
</script>

<dialog id="screensaver" class="screensaver" aria-label="Fullscreen screensaver" bind:this={overlay}
  oncancel={(event) => { event.preventDefault(); hide(); arm(); }}>
  {#if visible}
    <div class="screensaver-readout" style:--x={`${positions[position][0]}%`} style:--y={`${positions[position][1]}%`}>
      {#if training}
        <p>{work ? `Training Round ${work.manifest.round}/${work.manifest.rounds}` : report.trainingStatus}</p>
      {:else if working && (report.workers > 0 || report.initializing)}
        <p>Contributing · {report.workers} slots · {runRateLabel(device ? runsPerMinute(rate(device)) : null)} runs/min</p>
      {:else if working}
        <p>Experiment in progress</p>
      {:else}
        <p>Idle — sleep allowed</p>
      {/if}
      {#if work}
        {@const { manifest, results } = work}
        <p>{manifest.label || shortExperiment(manifest.series_id)}</p>
        <p>Round {manifest.round}/{manifest.rounds} · {results.length}/{manifest.chunk_count} chunks</p>
      {:else if working && device}
        <p>{report.contributedRuns} runs contributed this session</p>
      {/if}
      <p>{wakeLockLabels[wakeLockStatus]}</p>
    </div>
  {/if}
</dialog>
