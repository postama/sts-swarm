<script>
  import { onMount } from "svelte";
  import CharacterMark from "./CharacterMark.svelte";
  import CombatScene from "./CombatScene.svelte";
  import ReplayControls from "./ReplayControls.svelte";
  import RetrievalProgress from "./RetrievalProgress.svelte";
  import ReplayIcon from "./ReplayIcon.svelte";
  import RoomDecision from "./RoomDecision.svelte";
  import RunRoute from "./RunRoute.svelte";
  import RunSummary from "./RunSummary.svelte";
  import { campaignCharacter, characterBadges } from "./entity_meta.js";
  import { PlaybackClock } from "./playback_clock.svelte.js";
  import { floorLocation, floorResources, outcomes, replayError, roomNames, roomTitle, stepLabel } from "./replay_trace.js";
  import { RunPlayback } from "./run_playback.svelte.js";

  let { showDiagnostics, session, manifest, chunk, close, compare, initialTrace, initialStep, backLabel = "Experiments" } = $props();
  const playback = new RunPlayback();
  const clock = new PlaybackClock(playback);
  const seed = $derived(manifest.start_seed + chunk);
  const character = $derived(campaignCharacter(manifest.character, seed));
  const identity = $derived(characterBadges[character]);
  const floor = $derived(playback.activeFloor);
  const turn = $derived(playback.activeTurn);
  const step = $derived(playback.step);
  const last = $derived(trace && step && !playback.canStepForward);
  const positionLabel = $derived(turn ? `Turn ${turn.number}${step.phase === "enemy" ? " · Enemy turn" : ""}`
    : floor ? floorLocation(floor) : "");
  let dialog;
  let title;
  let scene = $state();
  const sceneKey = $derived(`${playback.activeFloorIndex}:${step?.phase === "room"}`);
  let summaryButton;
  let trace = $state.raw();
  let drawer = $state(false);
  let error = $state();
  let auditError = $state("");
  let pending = $state("");
  let progress = $state.raw();
  let streamed = $state.raw();
  let auditedFloors = $state(0);
  let request;

  onMount(() => {
    dialog.showModal();
    title.focus({ preventScroll: true });
    if (initialTrace) {
      trace = initialTrace;
      playback.complete(trace.floors);
      playback.jumpToStep(initialStep);
    } else void load();
    return () => {
      clock.pause();
      request?.abort();
    };
  });

  $effect(() => {
    // Reset scrolling when changing rooms or switching between encounter and room decisions.
    if (sceneKey && scene) scene.scrollTop = 0;
  });

  function move(method, index) {
    if (!trace) return;
    clock.pause();
    playback[method](index);
  }

  function toggleDrawer() {
    clock.pause();
    drawer = !drawer;
  }

  function dismiss(event) {
    event?.preventDefault();
    clock.pause();
    request?.abort();
    dialog.close();
    close();
  }

  function cancel(event) {
    event.preventDefault();
    if (drawer) {
      drawer = false;
      summaryButton?.focus();
    } else dismiss();
  }

  function keydown(event) {
    if (!trace || event.altKey || event.ctrlKey || event.metaKey ||
        event.target.closest("button, input, select, textarea, summary, a, [contenteditable], [role=button]")) return;
    const method = {
      ArrowLeft: event.shiftKey ? "previousTurn" : "stepBack",
      ArrowRight: event.shiftKey ? "nextTurn" : "stepForward",
      Home: "restart", End: "finish",
    }[event.key];
    if (event.key === " " || method) {
      event.preventDefault();
      if (method) move(method);
      else if (!event.repeat) clock.toggle();
    }
  }

  async function load(mode = "playback") {
    request?.abort();
    const { signal } = request = new AbortController();
    clock.pause();
    pending = mode;
    progress = undefined;
    error = undefined;
    auditError = "";
    streamed = undefined;
    auditedFloors = 0;

    try {
      const completed = await session.inspect(manifest.id, chunk, seed, {
        mode, signal,
        onProgress: (status) => { if (!signal.aborted) progress = status; },
        onFloor: (entry) => {
          if (signal.aborted) return;
          streamed = entry;
          auditedFloors++;
        },
      });
      if (signal.aborted) return;
      playback.complete(completed.floors);
      trace = completed;
    } catch (reason) {
      if (signal.aborted) return;
      if (mode === "verify") auditError = reason.message;
      else error = replayError(reason.message);
    } finally {
      if (!signal.aborted) { pending = ""; progress = undefined; }
    }
  }
</script>

<svelte:document onvisibilitychange={() => { if (document.hidden) clock.pause(); }} />

<dialog id="run-inspector" bind:this={dialog} aria-labelledby="inspector-title" oncancel={cancel} onkeydown={keydown}>
  <header class="masthead" class:with-compare={compare}>
    <button class="back" aria-label="Close run inspector" title={`Back to ${backLabel} (Escape)`} onclick={dismiss}><ReplayIcon name="back" size={19} /><span>{backLabel}</span></button>
    <div class="run-id">
      <CharacterMark {character} size={26} />
      <div><h2 id="inspector-title" bind:this={title} tabindex="-1">{identity?.name ?? "Run Inspector"}</h2><p>Seed {seed} <span>· Ascension {manifest.ascension ?? 0}</span></p></div>
    </div>
    {#if compare}
      <button class="compare-run" onclick={() => { clock.pause(); compare({ trace, step: playback.index }); }}>Compare seed</button>
    {/if}
    <button class="summary-toggle" bind:this={summaryButton} aria-expanded={drawer} aria-controls="replay-drawer"
      disabled={!trace} onclick={toggleDrawer}>Run details</button>
  </header>

  {#if trace}
    <aside id="replay-drawer" hidden={!drawer} class="summary-drawer" aria-label="Run details">
      <div class="drawer-header"><h3>Run details</h3><button aria-label="Close run details" onclick={() => { drawer = false; summaryButton?.focus(); }}><ReplayIcon name="close" size={18} /></button></div>
      {#if pending === "verify"}
        <p class="audit-progress" role="status" data-audited-floors={auditedFloors}>
          Auditing seed {seed}{streamed ? ` · ${floorLocation(streamed)} · ${roomTitle(streamed)}` : "…"}
          {#if auditedFloors} · {auditedFloors} floors reconstructed{/if}
          {#if streamed?.combat} · {streamed.combat.turns.length} {streamed.combat.turns.length === 1 ? "turn" : "turns"}{/if}
        </p>
      {/if}
      {#if pending === "verify"}
        <RetrievalProgress status={progress} cancel={() => { request.abort(); pending = ""; progress = undefined; }} />
      {/if}
      <RunSummary {trace} {identity} ascension={manifest.ascension ?? 0} verifying={pending === "verify"}
        verify={() => load("verify")} {auditError} />
    </aside>
  {/if}

  {#if floor}
    <div class="run-workspace">
      <RunRoute floors={playback.floors} active={playback.activeFloorIndex} outcome={trace?.summary?.outcome}
        jump={(index) => move("jumpToEncounter", index)} />
      <section aria-label="Active encounter" class="replay-scene" bind:this={scene}>
        <header class="encounter-heading">
          <div class="encounter-name">
            <p class="encounter-kicker" id="inspector-location">{floorLocation(floor)} · {roomNames[floor.kind] ?? floor.kind}</p>
            <h2 id="inspector-floor-title">{roomTitle(floor)}</h2>
          </div>
          <div class="resources" aria-label="Run HUD">
            {#each floorResources(floor) as resource (resource.icon)}
              {#if resource.before != null}
                <span class="resource" title={`${resource.label} at floor entry`}>
                  <ReplayIcon name={resource.icon} size={17} /> <strong>{resource.before}</strong>
                  <span>{resource.icon === "heart" ? "HP" : resource.label}</span>
                </span>
              {/if}
            {/each}
            {#if floor.before}<span class="resource-timing">At entry</span>{/if}
          </div>
        </header>

        {#if turn && step.phase !== "room"}
          <CombatScene {floor} {character} {turn} action={step.action} phase={step.phase} {move} />
        {:else}
          <RoomDecision {floor} action={step.action} />
        {/if}

        <div class="scene-notes">
          <div class="floor-totals" aria-label="Recorded floor totals">
            {#if floor.before && floor.after}
              <span>Floor totals</span>
              {#each floorResources(floor) as resource (resource.icon)}
                {#if resource.before != null && resource.after != null}
                  <span class:loss={resource.icon === "heart" && resource.after < resource.before}>
                    <ReplayIcon name={resource.icon} size={14} />{resource.before} → {resource.after}
                    {resource.icon === "heart" ? "HP" : "gold"}
                  </span>
                {/if}
              {/each}
            {/if}
          </div>
          <details class="diagnostics">
            <summary>Trace details</summary>
            {#if (turn?.actions ?? floor.decisions)?.length}
              <ol>
                {#each (turn?.actions ?? floor.decisions) as entry, index}
                  <li>
                    <button aria-current={step.actionIndex === index ? "step" : undefined}
                      onclick={() => move("jumpToAction", index)}>{entry.label ?? stepLabel(entry, floor)}</button>
                  </li>
                {/each}
              </ol>
            {/if}
            <pre>{JSON.stringify({ room: floor.room, decision: step.action, enemyBefore: turn?.enemy_before, enemyAfter: turn?.enemy_after }, null, 2)}</pre>
          </details>
        </div>
        {#if last}
          <div class="run-end" class:loss={trace.summary.outcome === "lost"}>
            <strong>{outcomes[trace.summary.outcome] ?? trace.summary.outcome}</strong>
            <span>{trace.summary.floors_cleared} floors cleared · {trace.summary.hp}/{trace.summary.max_hp} final HP</span>
            <button onclick={toggleDrawer}>View run summary</button>
          </div>
        {/if}
      </section>
    </div>
  {:else}
    <div class="waiting">
      <div class="waiting-mark"><ReplayIcon name="neow" size={43} /></div>
      {#if error}
        <div role="alert"><h2>{error.title}</h2><p>{error.detail}</p></div>
        <button onclick={() => load()}>Try again</button>
        {#if showDiagnostics}<button class="text-button" onclick={showDiagnostics}>Swarm diagnostics</button>{/if}
      {:else if trace}
        <h2>No floors in this replay</h2>
        <p>The recorded run summary is available in Run details.</p>
      {:else}
        <h2>{progress?.attempt || progress?.stage === "waiting" ? "Retrieving recording" : "Opening run"}</h2>
        <p>Seed {seed} · Round {manifest.round}</p>
        <RetrievalProgress status={progress} cancel={dismiss} {showDiagnostics} />
      {/if}
    </div>
  {/if}

  <ReplayControls {playback} {clock} {move} {positionLabel} ready={Boolean(trace && floor)} retry={error ? () => load() : undefined} />
</dialog>

<style>
  .compare-run { white-space:nowrap; font-size:.75rem; }
  dialog { inset:0; width:100%; height:100dvh; max-height:none; max-width:none; margin:0; padding:0; border:0; border-radius:0; overflow:hidden; background:var(--page); }
  dialog[open] { display:grid; grid-template-rows:auto minmax(0,1fr) auto; }
  .masthead { display:grid; grid-template-columns:minmax(0,1fr) auto minmax(0,1fr); align-items:center; gap:.6rem; padding:max(.35rem,env(safe-area-inset-top)) clamp(.65rem,2.4vw,2rem) .35rem; background:var(--surface); border-bottom:1px solid var(--border); }
  .back { justify-self:start; border-color:transparent; padding-inline:.4rem; }
  .masthead.with-compare { grid-template-columns:auto minmax(0,1fr) auto auto; }
  .run-id { display:flex; align-items:center; gap:.54rem; }
  .run-id h2 { margin:0; font-size:1.23rem; outline:none; }
  .run-id p { font:.68rem var(--mono); color:var(--muted); }
  .summary-toggle { justify-self:end; font-size:.77rem; white-space:nowrap; }
  .summary-drawer { position:absolute; z-index:2; top:3.5rem; right:clamp(.45rem,2vw,1.5rem); width:min(30rem,calc(100% - .9rem)); max-height:calc(100% - 9.5rem); overflow:auto; overscroll-behavior:contain; padding:.75rem 1rem 1rem; background:var(--surface); border:1px solid var(--border); border-radius:.5rem; box-shadow:var(--shadow); }
  .drawer-header { display:flex; align-items:center; justify-content:space-between; gap:.5rem; margin-bottom:.5rem; }
  .drawer-header h3 { font:.72rem var(--mono); text-transform:uppercase; letter-spacing:.12em; color:var(--muted); }
  .drawer-header button { border:0; padding:.35rem; }
  .audit-progress { color:var(--accent); font-size:.78rem; margin-bottom:.55rem; }
  .run-workspace { display:grid; grid-template-columns:minmax(12.8rem,17.5vw) minmax(0,1fr); min-height:0; }
  .replay-scene { width:100%; min-height:0; overflow:auto; overscroll-behavior:contain; padding:clamp(.65rem,2.4vw,2.4rem) clamp(.65rem,3.6vw,3.5rem) .7rem; }
  .encounter-heading { display:flex; justify-content:space-between; align-items:flex-end; gap:.45rem 1rem; margin-bottom:.75rem; }
  .encounter-kicker { color:var(--muted); font:600 .71rem var(--mono); text-transform:uppercase; letter-spacing:.12em; }
  .encounter-heading h2 { margin-top:.13em; font-size:clamp(1.8rem,4.4vw,4.1rem); line-height:1.02; letter-spacing:-.047em; }
  .resources { display:flex; align-items:center; flex-wrap:wrap; justify-content:flex-end; gap:.28rem .7rem; color:var(--secondary); }
  .resource { display:inline-flex; align-items:center; gap:.22rem; white-space:nowrap; font:.76rem var(--mono); }
  .resource:first-child :global(svg) { color:var(--danger); }
  .resource:nth-child(2) :global(svg) { color:var(--warning); }
  .resource-timing { color:var(--muted); font-size:.68rem; white-space:nowrap; }
  .scene-notes { display:flex; justify-content:space-between; align-items:start; flex-wrap:wrap; gap:.3rem 1rem; margin-top:.75rem; padding-top:.42rem; border-top:1px solid var(--border); color:var(--muted); font:.7rem var(--mono); }
  .floor-totals { display:flex; align-items:center; flex-wrap:wrap; gap:.3rem .8rem; }
  .floor-totals span { display:flex; align-items:center; gap:.23rem; }
  .loss { color:var(--danger); }
  .diagnostics { min-width:0; max-width:100%; }
  .diagnostics[open] { flex-basis:100%; }
  summary { cursor:pointer; }
  .diagnostics ol { list-style:decimal; padding-left:1.3rem; margin-top:.35rem; }
  .diagnostics button { min-height:2rem; padding:.15rem .3rem; border-color:transparent; background:transparent; font:inherit; text-align:left; }
  .diagnostics button[aria-current] { color:var(--accent); font-weight:bold; }
  pre { max-height:15rem; overflow:auto; margin-top:.4rem; padding:.5rem; background:var(--surface-raised); }
  .run-end { display:flex; flex-wrap:wrap; align-items:center; gap:.4rem .75rem; padding:.4rem .7rem; margin-top:.65rem; border:1px solid var(--border); background:var(--accent-wash); color:var(--accent); }
  .run-end.loss { color:var(--danger); background:var(--danger-wash); }
  .run-end strong { font:600 1.16rem var(--serif); }
  .run-end span { font-size:.78rem; }
  .run-end button { margin-left:auto; }
  .waiting { display:grid; align-content:center; justify-items:center; text-align:center; gap:.55rem; padding:1rem; overflow:auto; }
  .waiting-mark { color:var(--warning); background:var(--warning-wash); display:grid; place-items:center; width:4.5rem; height:4.5rem; border-radius:50%; }
  .waiting h2 { font-size:clamp(1.6rem,4vw,3rem); }
  .waiting p { color:var(--muted); font-size:.88rem; max-width:34rem; }
  @media(max-width:880px) {
    .run-workspace { grid-template-columns:minmax(0,1fr); grid-template-rows:auto minmax(0,1fr); }
  }
  @media(max-width:560px) {
    .back span { display:none; }
    .masthead { grid-template-columns:2.4rem minmax(0,1fr) auto; }
    .summary-toggle { padding-inline:.47rem; }
    .run-id h2 { font-size:1.12rem; }
    .run-id p { font-size:.62rem; }
    .run-id :global(svg) { width:1.25rem; flex:none; }
    .encounter-heading { flex-wrap:wrap; align-items:flex-start; margin-bottom:.45rem; }
    .resources { justify-content:flex-start; }
    .encounter-kicker { font-size:.61rem; }
    .resource { font-size:.67rem; }
    .resource-timing { font-size:.63rem; }
  }
</style>
