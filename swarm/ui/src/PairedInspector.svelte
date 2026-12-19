<script>
  import { onMount, untrack } from "svelte";
  import CharacterMark from "./CharacterMark.svelte";
  import CombatScene from "./CombatScene.svelte";
  import ReplayIcon from "./ReplayIcon.svelte";
  import RoomDecision from "./RoomDecision.svelte";
  import RunInspector from "./RunInspector.svelte";
  import { characterBadges } from "./entity_meta.js";
  import { PlaybackClock, speeds } from "./playback_clock.svelte.js";
  import { alignReplays } from "./replay_alignment.js";
  import { floorLocation, outcomes, roomTitle, stepLabel } from "./replay_trace.js";
  import RetrievalProgress from "./RetrievalProgress.svelte";
  import { loadPairedReplays } from "./paired_replays.js";
  import { RunPlayback } from "./run_playback.svelte.js";

  let { showDiagnostics, session, pairs, pair, initialRun, initialPosition, evidenceIndex, evidenceCount, moveEvidence, choose, close } = $props();
  const labels = ["Baseline", "Comparison"];
  const runs = $derived([pair.baseline, pair.comparison]);
  const replayKey = $derived(JSON.stringify(runs.map(({ manifest, result }) => [manifest.id, result.digest])));
  let view = $state.raw([]);
  let retrieval = $state.raw([]);
  let retry = $state(0);
  let position = $state(0);
  let side = $state(0);
  let independent = $state.raw([]);
  let inspected = $state.raw();
  let dialog;
  let title;
  let activeRoute = $state();
  let routeTrack = $state();
  let scene = $state();
  const ready = $derived(view.length === 2 && view.every((entry) => !entry.pending));
  const alignment = $derived(ready ? alignReplays(...view.map((entry) => entry.playback)) : undefined);
  const beat = $derived(alignment?.timeline[position]);
  const floor = $derived(beat && alignment.route[beat.routeIndex]);
  const divergent = $derived(Boolean(floor?.floors.every(Boolean) && !floor.equivalent));
  const positions = $derived(beat?.positions.map((step, index) => independent[index] ?? step));
  const location = $derived(floorLocation(floor?.floors.find(Boolean)));
  const hasBoth = $derived(view.every((entry) => Boolean(entry.trace)));
  const previousDifference = $derived(alignment?.differences.findLast((index) => index < position));
  const nextDifference = $derived(alignment?.differences.find((index) => index > position));
  const previousTurn = $derived.by(() => {
    const timeline = alignment?.timeline;
    const currentStart = timeline?.findLastIndex((beat, index) => index <= position && beat.boundary);
    return timeline?.findLastIndex((beat, index) => index < currentStart && beat.boundary) ?? -1;
  });
  const nextTurn = $derived(alignment?.timeline.findIndex((beat, index) => index > position && beat.boundary) ?? -1);
  const firstDifference = $derived(alignment?.differences[0]);
  const clock = new PlaybackClock({
    get canStepForward() {
      return Boolean(beat && position < alignment.timeline.length - 1 &&
        (!hasBoth || floor.equivalent || floor.floors.some((entry) => !entry)));
    },
    get step() {
      return view.find((entry, index) => beat?.steps[index] != null)?.playback?.step ?? {};
    },
    stepForward() { position++; },
  });

  onMount(() => {
    dialog.showModal();
    title.focus({ preventScroll: true });
  });

  $effect(() => {
    if (!replayKey) return;
    const selected = untrack(() => runs);
    const attempt = retry;
    const controller = new AbortController();
    const { signal } = controller;
    const previous = initialRun;
    const evidencePosition = initialPosition;
    const reuse = selected.map((run, index) => {
      if (previous?.manifest.id === run.manifest.id && previous.chunk === run.result.chunk_index) {
        if (previous.step != null) side = index;
        return previous.trace;
      }
    });
    view = selected.map(() => ({ pending: true }));
    retrieval = [];
    position = 0;
    independent = [];
    void loadPairedReplays(session, selected, {
      signal, reuse,
      progress(index, status) {
        // The queued notification can arrive synchronously during this effect.
        const next = [...untrack(() => retrieval)];
        next[index] = status;
        retrieval = next;
      },
      update(index, entry) {
        const playback = entry.trace ? new RunPlayback() : undefined;
        playback?.complete(entry.trace.floors);
        view = view.map((item, i) => i === index ? { ...entry, playback } : item);
        if (view.every((item) => !item.pending) && !view[side].playback && view[1 - side].playback) side = 1 - side;
        if (evidencePosition != null && view.every((item) => item.playback)) {
          position = evidencePosition;
        } else if (attempt === 0 && previous?.step != null && view.every((item) => !item.pending)) {
          const match = selected.findIndex((run) => run.manifest.id === previous.manifest.id &&
            run.result.chunk_index === previous.chunk);
          const index = match < 0 ? -1 : alignReplays(...view.map((item) => item.playback)).timeline
            .findIndex(({ steps }) => steps[match] === previous.step);
          if (index >= 0) position = index;
        }
      },
    });
    return () => {
      controller.abort();
      clock.pause();
    };
  });

  $effect(() => {
    if (positions) positions.forEach((index, side) => view[side].playback?.jumpToStep(index));
  });

  function revealFloor() {
    if (!activeRoute || !routeTrack) return;
    const selected = activeRoute.getBoundingClientRect();
    const track = routeTrack.getBoundingClientRect();
    if (selected.left < track.left) routeTrack.scrollLeft += selected.left - track.left - 4;
    else if (selected.right > track.right) routeTrack.scrollLeft += selected.right - track.right + 4;
  }

  $effect(revealFloor);

  $effect(() => {
    if (floor && scene) scene.scrollTop = 0;
  });

  function move(index) {
    clock.pause();
    if (alignment?.timeline[index]) {
      independent = [];
      position = index;
    }
  }

  function moveSide(which, step) {
    const playback = view[which]?.playback;
    if (playback?.steps[step]?.floor !== floor.indices[which]) return;
    clock.pause();
    const next = independent.slice();
    next[which] = step;
    independent = next;
  }

  function jumpTurn(which, turn) {
    if (divergent) {
      return moveSide(which, view[which].playback.steps.findIndex((step) =>
        step.floor === floor.indices[which] && step.turn === turn));
    }
    const index = alignment.timeline.findIndex((entry) => entry.routeIndex === beat.routeIndex &&
      entry.steps[which] != null && view[which].playback.steps[entry.steps[which]].turn === turn);
    move(index);
  }

  function openRun(which) {
    clock.pause();
    const run = runs[which];
    inspected = { manifest: run.manifest, chunk: run.result.chunk_index,
      trace: view[which].trace, step: positions?.[which] };
  }

  function dismiss(event) {
    event?.preventDefault();
    close();
  }

  function keydown(event) {
    if (event.altKey || event.ctrlKey || event.metaKey ||
        event.target.closest("button, input, select, textarea, summary, a, [contenteditable]")) return;
    const jumps = {
      ArrowLeft: event.shiftKey ? previousTurn : position - 1,
      ArrowRight: event.shiftKey ? nextTurn : position + 1,
      Home: 0, End: alignment?.timeline.length - 1,
      PageUp: alignment?.route[beat?.routeIndex - 1]?.start,
      PageDown: alignment?.route[beat?.routeIndex + 1]?.start,
    };
    if (event.key in jumps || event.key === " ") {
      event.preventDefault();
      if (event.key in jumps) move(jumps[event.key]);
      else if (!event.repeat) clock.toggle();
    }
  }

  function floorResult(entry) {
    if (entry.combat) {
      const count = entry.combat.turns.length;
      return `${outcomes[entry.combat.outcome] ?? "Encounter recorded"} · ${count} ${count === 1 ? "turn" : "turns"}`;
    }
    const decision = entry.decisions?.findLast(({ kind }) => ["event", "rest", "smith", "remove", "buy"].includes(kind));
    return decision ? stepLabel(decision, entry) : entry.cleared ? "Room cleared" : "Room recorded";
  }
</script>

<svelte:window onresize={revealFloor} />
<svelte:document onvisibilitychange={() => { if (document.hidden) clock.pause(); }} />

<dialog id="paired-inspector" bind:this={dialog} aria-labelledby="paired-inspector-title" oncancel={dismiss} onkeydown={keydown}>
  <header class="mast">
    <button onclick={() => dismiss()} class="text-button back"><ReplayIcon name="back" size={18} /><span>Paired results</span></button>
    <div class="identity">
      <CharacterMark character={pair.character} size={25} />
      <div>
        <h2 id="paired-inspector-title" bind:this={title} tabindex="-1">{characterBadges[pair.character].name}</h2>
        <p class="muted">Round {runs[0].manifest.round} → {runs[1].manifest.round} · Ascension {runs[0].manifest.ascension}</p>
      </div>
    </div>
    <label class="seed-picker">Seed
      <select aria-label="Replay seed" value={pair.seed} onchange={(event) => { clock.pause(); choose(Number(event.currentTarget.value)); }}>
        {#each pairs as item (item.id)}
          <option value={item.seed}>{item.seed} · {characterBadges[item.character].name}</option>
        {/each}
      </select>
    </label>
    {#if evidenceIndex != null && evidenceCount > 1}
      <div class="evidence-nav" aria-label="Matching examples">
        <button aria-label="Previous example" disabled={evidenceIndex === 0}
          onclick={() => moveEvidence(evidenceIndex - 1)}>←</button>
        <span>{evidenceIndex + 1} / {evidenceCount} examples</span>
        <button aria-label="Next example" disabled={evidenceIndex + 1 === evidenceCount}
          onclick={() => moveEvidence(evidenceIndex + 1)}>→</button>
      </div>
    {/if}
  </header>

  <main class="work-area" bind:this={scene}>
    {#if floor}
      <section class="route-section" aria-label="Route comparison">
        <div class="route-heading">
          <div>
            <p class="kicker">{location}</p>
            <h3>{floor.equivalent ? roomTitle(floor.floors[0]) : floor.floors.every(Boolean) ? "Different recorded rooms or encounters" : roomTitle(floor.floors.find(Boolean))}</h3>
            <p class="muted context">
              {#if floor.floors.every(Boolean)}
                {floor.equivalent ? "Corresponding recorded encounter" : "Same route position · separate recordings"}
              {:else if hasBoth}Recorded on one route
              {:else}Route from the available replay{/if}
            </p>
          </div>
          <div class="group">
            <button aria-label="Previous floor" title="Previous floor (Page Up)" disabled={beat.routeIndex === 0}
              onclick={() => move(alignment.route[beat.routeIndex - 1]?.start)}><ReplayIcon name="back" /></button>
            <button aria-label="Next floor" title="Next floor (Page Down)" disabled={beat.routeIndex === alignment.route.length - 1}
              onclick={() => move(alignment.route[beat.routeIndex + 1]?.start)}><ReplayIcon name="arrow" /></button>
          </div>
        </div>
        <nav class="route" bind:this={routeTrack} aria-label="Jump to recorded floor">
          {#each alignment.route as row, index (index)}
            {@const recorded = row.floors.find(Boolean)}
            {#snippet token()}
              <span class="route-token" class:split={hasBoth && !row.equivalent}>
                {#each (row.equivalent || !hasBoth ? [recorded] : row.floors) as room, side (side)}
                  {#if room}<ReplayIcon name={room.kind} size={17} />
                  {:else}<span aria-hidden="true">—</span>{/if}
                {/each}
              </span>
              <span>{recorded.floor ? `${recorded.act}·${recorded.floor}` : "Start"}</span>
            {/snippet}
            {#if index === beat.routeIndex}
              <button bind:this={activeRoute} aria-current="step" onclick={() => move(row.start)}
                aria-label={floorLocation(recorded) + " · " + row.floors.map((room) => room ? roomTitle(room) : "No matching floor").join(" / ")}>
                {@render token()}
              </button>
            {:else}
              <button onclick={() => move(row.start)}
                aria-label={floorLocation(recorded) + " · " + row.floors.map((room) => room ? roomTitle(room) : "No matching floor").join(" / ")}>
                {@render token()}
              </button>
            {/if}
          {/each}
        </nav>
      </section>
    {/if}

    <section class="paired-totals" aria-label="Side-by-side outcomes">
      {#each runs as run, index (index)}
        {@const entry = floor?.floors[index]}
        {@const before = entry?.before?.hp}
        {@const after = entry?.after?.hp}
        {@const total = Math.max(before ?? 0, after ?? 0, view[index]?.trace?.summary?.max_hp ?? 0, 1)}
        <div class="outcome" class:active={side === index}>
          <p class="kicker">{labels[index]} · Round {run.manifest.round}</p>
          <h4>{entry ? roomTitle(entry) : run.outcome}</h4>
          <p class="floor-result">
            {#if entry}{floorResult(entry)}
            {:else if floor && view[index]?.trace}
              {#if alignment.route.slice(beat.routeIndex + 1).some((row) => row.floors[index])}No room at this position
              {:else}Not reached{/if}
            {:else}{run.floors} floors cleared{/if}
          </p>
          {#if entry?.room && floor.floors.every(Boolean) && floor.floors[0].room !== floor.floors[1].room}
            <p class="destination muted">Destination {entry.room}</p>
          {/if}
          {#if before != null && after != null}
            <p class="hp-label"><ReplayIcon name="heart" size={15} /> {before} → {after} HP <span class="muted">· floor totals</span></p>
            <div class="hp" aria-hidden="true">
              <span style:width={`${100 * after / total}%`}></span>
              <span class="lost" style:width={`${100 * Math.max(0, before - after) / total}%`}></span>
            </div>
          {/if}
          {#if floor}<p class="run-result muted">Run {run.outcome.toLowerCase()} · {run.floors} floors cleared</p>{/if}
          {#if view[index]?.trace}<button class="text-button single-link" onclick={() => openRun(index)}>Open run ↗</button>{/if}
        </div>
      {/each}
    </section>

    <div class="scene-switch" role="group" aria-label="Detailed scene">
      {#each runs as run, index (index)}
        <button aria-pressed={side === index} onclick={() => { clock.pause(); side = index; }}>Round {run.manifest.round}</button>
      {/each}
    </div>

    {#if beat?.differences.length}
      <p class="difference"><strong>Recorded differences</strong> {beat.differences.join(" · ")}</p>
    {:else if ready && hasBoth && !alignment.differences.length}
      <p class="no-differences">No differences found in comparable recorded fields.</p>
    {/if}

    <div class="scenes">
      {#each runs as run, index (index)}
        {@const entry = view[index]}
        {@const current = positions?.[index] != null ? entry.playback : undefined}
        <section class="scene" class:active={side === index} aria-label={`Round ${run.manifest.round} scene`}>
          {#if entry?.pending || !entry}
            <div class="scene-message">
              <h4>Loading Round {run.manifest.round} replay</h4>
              <RetrievalProgress status={retrieval[index]} {showDiagnostics} />
            </div>
          {:else if entry.error}
            <div class="scene-message" role="alert">
              <h4>{entry.error.title}</h4><p>{entry.error.detail}</p>
              <button onclick={() => { retry++; }}>Retry replays</button>
              {#if showDiagnostics}<button class="text-button" onclick={showDiagnostics}>Swarm diagnostics</button>{/if}
            </div>
          {:else if current?.step}
            {#if divergent}
              <div class="independent" aria-label={`Round ${run.manifest.round} action controls`}>
                <span>Inspect this room separately</span>
                <button aria-label={`Previous recorded action in Round ${run.manifest.round}`}
                  disabled={current.steps[current.index - 1]?.floor !== floor.indices[index]}
                  onclick={() => moveSide(index, current.index - 1)}><ReplayIcon name="previous" size={16} /></button>
                <button aria-label={`Next recorded action in Round ${run.manifest.round}`}
                  disabled={current.steps[current.index + 1]?.floor !== floor.indices[index]}
                  onclick={() => moveSide(index, current.index + 1)}><ReplayIcon name="next" size={16} /></button>
              </div>
            {/if}
            {#if independent[index] == null && beat.steps[index] == null}
              <p class="hold">Holding the previous recorded position{#if current.activeFloor?.combat?.outcome && !current.canNextTurn} · {outcomes[current.activeFloor.combat.outcome]}{/if}</p>
            {/if}
            {#if current.activeTurn}
              <CombatScene floor={current.activeFloor} character={pair.character} turn={current.activeTurn}
                action={current.activeAction} phase={current.step.phase}
                turnSelectId={`paired-turn-${index}`} move={(_, turn) => jumpTurn(index, turn)} />
            {:else}
              <RoomDecision floor={current.activeFloor} action={current.activeAction} />
            {/if}
          {:else}
            <div class="scene-message">
              <h4>{!ready ? "Replay ready" : floor?.floors[index] ? "Waiting at this boundary" : "No recorded step here"}</h4>
              <p>{!ready ? "The other replay is still loading." : `${run.outcome} · ${run.floors} floors cleared`}</p>
            </div>
          {/if}
        </section>
      {/each}
    </div>
  </main>

  <footer>
    <div class="transport">
      <div class="group">
        <button aria-label="Restart comparison" title="Restart (Home)" disabled={!beat} onclick={() => move(0)}><ReplayIcon name="restart" /></button>
        <button aria-label="Previous turn" title="Previous turn (Shift + Left)" disabled={previousTurn < 0} onclick={() => move(previousTurn)}><ReplayIcon name="previousTurn" /></button>
        <button aria-label="Previous action" title="Previous action (Left)" disabled={!position} onclick={() => move(position - 1)}><ReplayIcon name="previous" /></button>
        <button class="primary" aria-label={clock.playing ? "Pause comparison" : "Play comparison"} title="Play or pause (Space)"
          disabled={!clock.playing && !clock.cursor.canStepForward} onclick={() => clock.toggle()}><ReplayIcon name={clock.playing ? "pause" : "play"} /></button>
        <button aria-label="Next action" title="Next action (Right)" disabled={!beat || position === alignment.timeline.length - 1}
          onclick={() => move(position + 1)}><ReplayIcon name="next" /></button>
        <button aria-label="Next turn" title="Next turn (Shift + Right)" disabled={nextTurn < 0} onclick={() => move(nextTurn)}><ReplayIcon name="nextTurn" /></button>
        <select aria-label="Comparison playback speed" value={clock.speed} onchange={(event) => clock.setSpeed(Number(event.currentTarget.value))}>
          {#each speeds as speed (speed)}<option value={speed}>{speed}×</option>{/each}
        </select>
      </div>
      <div class="group difference-controls">
        <button disabled={firstDifference == null || position === firstDifference} onclick={() => move(firstDifference)}>First difference</button>
        <button aria-label="Previous difference" title="Previous difference" disabled={previousDifference == null} onclick={() => move(previousDifference)}>← <span>Previous</span></button>
        <button aria-label="Next difference" title="Next difference" disabled={nextDifference == null} onclick={() => move(nextDifference)}><span>Next</span> →</button>
      </div>
    </div>
    <label class="scrubber">
      <input type="range" aria-label="Scrub comparison" min="0" max={Math.max(0, (alignment?.timeline.length ?? 0) - 1)}
        value={position} disabled={!beat} oninput={(event) => move(Number(event.currentTarget.value))} />
      <span>{beat ? position + 1 : 0} / {alignment?.timeline.length ?? 0}</span>
    </label>
  </footer>
</dialog>

{#if inspected}
  <RunInspector {session} {showDiagnostics} manifest={inspected.manifest} chunk={inspected.chunk}
    initialTrace={inspected.trace} initialStep={inspected.step} backLabel="Comparison"
    close={() => { inspected = undefined; }} />
{/if}

<style>
  dialog { inset:0; width:100%; height:100dvh; max-width:none; max-height:none; margin:0; padding:0; border:0; border-radius:0;
    background:var(--page); color:var(--text); overflow:hidden; }
  dialog[open] { display:grid; grid-template-rows:auto minmax(0,1fr) auto; }
  .mast,footer { background:var(--surface); padding:.6rem clamp(.65rem,3vw,2.5rem); }
  .mast { display:flex; align-items:center; justify-content:space-between; gap:.6rem; border-bottom:1px solid var(--border); }
  .back,.identity,.group,.hp-label { display:flex; align-items:center; gap:.38rem; }
  .identity { gap:.65rem; }
  h2 { outline:none; font:400 clamp(1.4rem,4vw,2rem)/1.05 var(--serif); }
  .identity p,.seed-picker,.context { font-size:.78rem; }
  .seed-picker { display:grid; gap:.2rem; color:var(--secondary); }
  .work-area { overflow:auto; overscroll-behavior:contain; }
  .route-section,.paired-totals,.scenes,.difference,.no-differences,.scene-switch { max-width:100rem; margin-inline:auto; }
  .route-section { padding:.75rem clamp(.65rem,3vw,2rem) .3rem; }
  .route-heading { display:flex; justify-content:space-between; align-items:center; gap:.5rem; }
  .route-heading h3 { font:400 clamp(1.32rem,3vw,2.1rem)/1.1 var(--serif); margin:.15rem 0; }
  .kicker { font:600 .66rem var(--mono); letter-spacing:.08em; text-transform:uppercase; color:var(--muted); }
  .route { display:flex; gap:.4rem; overflow:auto; scrollbar-width:thin; padding:.45rem .2rem; }
  .route button { flex:0 0 auto; min-width:3.3rem; display:grid; justify-items:center; gap:.2rem; font:.67rem var(--mono); padding:.25rem; border-color:transparent; background:transparent; }
  .route button[aria-current=step] { border-color:var(--accent); background:var(--accent-wash); color:var(--accent); }
  .route-token { display:flex; align-items:center; justify-content:center; border:1px solid var(--border); border-radius:2rem;
    min-height:1.75rem; min-width:1.75rem; background:var(--surface); }
  .route-token.split { gap:.26rem; padding-inline:.2rem; border-style:dashed; color:var(--warning); }
  .paired-totals,.scenes { display:grid; grid-template-columns:repeat(2,minmax(0,1fr)); }
  .paired-totals { background:var(--surface); border-block:1px solid var(--border); }
  .outcome { min-width:0; padding:.55rem clamp(.55rem,3vw,2rem); }
  .outcome + .outcome,.scene + .scene { border-left:1px solid var(--border); }
  .outcome h4 { font:400 clamp(1rem,2.1vw,1.42rem)/1.13 var(--serif); margin:.18rem 0; }
  .run-result { font-size:.7rem; }
  .destination { font:.68rem var(--mono); overflow-wrap:anywhere; }
  .floor-result,.hp-label,.single-link { font-size:.8rem; }
  .hp-label { color:var(--accent); }
  .hp { display:flex; height:.28rem; max-width:12rem; background:var(--surface-raised); margin-block:.18rem; border-radius:.3rem; overflow:hidden; }
  .hp span { background:var(--accent); }
  .hp .lost { background:repeating-linear-gradient(115deg,var(--danger) 0 2px,transparent 2px 4px); }
  .single-link { color:var(--accent); padding-left:0; }
  .scene-switch { display:none; }
  .difference,.no-differences,.hold { font-size:.78rem; padding:.43rem .72rem; }
  .difference { background:var(--warning-wash); color:var(--warning); }
  .difference strong { margin-right:.35rem; }
  .no-differences,.hold,.scene-message p { color:var(--muted); }
  .scene { min-width:0; }
  .independent { display:flex; align-items:center; gap:.3rem; color:var(--muted); font-size:.74rem; padding:.35rem .68rem; }
  .independent button { display:grid; place-items:center; min-width:2.1rem; padding:.25rem; }
  .scene-message { padding:1rem; }
  .scene-message h4 { font:400 1.25rem var(--serif); }
  .scene-message p { margin:.3rem 0; }
  .scene :global(.decision-scene) { padding:.75rem; gap:.6rem; grid-template-columns:minmax(3rem,.6fr) minmax(0,1fr); }
  .scene :global(.decision-scene h3) { font-size:clamp(1.25rem,2.6vw,2.7rem); }
  .scene :global(.combat-content) { padding-inline:clamp(.35rem,2vw,1rem); }
  footer { border-top:1px solid var(--border); }
  .transport { display:flex; justify-content:space-between; flex-wrap:wrap; gap:.35rem; }
  .transport button,.route-heading button { display:grid; place-items:center; min-width:2.5rem; min-height:2.35rem; padding:.25rem .42rem; }
  .difference-controls button { display:flex; gap:.25rem; font-size:.78rem; }
  .mast:has(.evidence-nav) { flex-wrap:wrap; }
  .evidence-nav { display:flex; align-items:center; gap:.45rem; font:.7rem var(--mono); }
  .evidence-nav button { padding-inline:.55rem; }
  .scrubber { display:flex; align-items:center; gap:.55rem; margin-top:.25rem; font:.7rem var(--mono); }
  .scrubber input { width:100%; min-width:0; padding:0; }
  .scrubber span { white-space:nowrap; }
  @media(max-width:900px) {
    .paired-totals { position:sticky; top:0; z-index:1; }
    .scenes { display:block; }
    .scene { display:none; }
    .scene.active { display:block; border-left:0; }
    .scene-switch { display:flex; gap:.35rem; padding:.4rem .65rem; }
    .scene-switch button[aria-pressed=true] { background:var(--accent-wash); color:var(--accent); border-color:var(--accent); }
    .outcome.active { box-shadow:inset 0 -2px var(--accent); }
  }
  @media(max-width:540px) {
    .back span,.identity :global(svg) { display:none; }
    .mast { justify-content:start; }
    .seed-picker { margin-left:auto; font-size:.65rem; }
    .seed-picker select { max-width:min(11rem,47vw); font-size:.72rem; padding:.25rem; }
    .identity p { font-size:.65rem; }
    .transport .group { gap:.22rem; }
    .transport button { min-width:2.35rem; }
    .transport select { padding:.25rem; }
    .difference-controls button { min-height:1.8rem; }
  }
</style>
