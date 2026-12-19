<script>
  import { onMount, tick, untrack } from "svelte";
  import BehaviorPatterns from "./BehaviorPatterns.svelte";
  import CharacterMark from "./CharacterMark.svelte";
  import PairedInspector from "./PairedInspector.svelte";
  import { characterBadges } from "./entity_meta.js";
  import { compatibleEvaluations, floorDistribution, pairedMetrics, pairEvaluations } from "./evaluation_pairs.js";
  import { seriesPreset } from "./metrics.js";

  let { session, entries, initial, initialRun, initialCharacter = "", title, close, showDiagnostics } = $props();
  const preset = $derived(seriesPreset(initial[0].manifest));
  const defaults = untrack(() => initial.map(({ manifest }) => manifest.id));
  let ids = $state(defaults);
  let activeSeed = $state(untrack(() => initialRun?.seed));
  let dialog;
  let evidenceOrigin;
  let sort = $state("magnitude");
  let character = $state(untrack(() => initialCharacter));
  let evidence = $state.raw();
  let seedQuery = $state("");
  const rounds = $derived(ids.map((id) => entries.find(({ manifest }) => manifest.id === id)));
  const pairs = $derived(pairEvaluations(...rounds));
  const metrics = $derived(pairedMetrics(pairs));
  const distribution = $derived(floorDistribution(pairs));
  const maxCount = $derived(Math.max(1, ...distribution.map(({ count }) => count)));
  const characters = $derived([...new Set([
    ...pairs.map((pair) => pair.character), ...(initialCharacter ? [initialCharacter] : []),
  ])]);
  const analyzedPairs = $derived(pairs.filter((pair) => !character || pair.character === character));
  const selection = $derived(pairs.find(({ seed }) => seed === activeSeed));
  const filtered = $derived(pairs.filter((pair) => (!character || pair.character === character) &&
    String(pair.seed).includes(seedQuery.trim()) && (sort !== "unchanged" || pair.delta === 0))
    .sort((a, b) => ({
      magnitude: Math.abs(b.delta) - Math.abs(a.delta), improve: b.delta - a.delta, regress: a.delta - b.delta,
    })[sort] ?? a.seed - b.seed));

  onMount(() => dialog.showModal());

  const signed = (value, precision = 0) => {
    if (value == null) return "—";
    const number = Number(value.toFixed(precision));
    return `${number > 0 ? "+" : number < 0 ? "−" : ""}${Math.abs(number).toFixed(precision)}`;
  };
  const value = (value, unit) => value == null ? "—" : `${value.toFixed(1)}${unit}`;
  const count = (test) => distribution.reduce((total, { delta, count }) => total + (test(delta) ? count : 0), 0);

  function replayStatus(run) {
    return session.replayAvailability(run.result.digest) ? "In replay window" : "Outside replay window";
  }

  function openEvidence(examples, index) {
    if (!evidence) evidenceOrigin = { scroll: dialog.scrollTop, trigger: document.activeElement };
    evidence = { examples, index };
    activeSeed = examples[index].seed;
  }

  async function closeInspector() {
    activeSeed = undefined;
    evidence = undefined;
    const origin = evidenceOrigin;
    evidenceOrigin = undefined;
    if (!origin) return;
    await tick();
    dialog.scrollTop = origin.scroll;
    origin.trigger?.focus({ preventScroll: true });
  }

  function dismiss(event) {
    event?.preventDefault();
    close();
  }
</script>

<dialog id="paired-evaluation" bind:this={dialog} aria-labelledby="paired-evaluation-title" oncancel={dismiss}>
  <header class="masthead">
    <button class="text-button" onclick={() => dismiss()}>← Back</button>
    <div>
      <p class="kicker">Held-out evaluation</p>
      <h2 id="paired-evaluation-title">Compare rounds</h2>
      <p class="muted">{title && title !== preset ? title + " · " : ""}{preset}</p>
    </div>
  </header>

  <div class="evaluation-body">
    <section aria-label="Round selection" class="rounds">
      {#each rounds as round, side (side)}
        <label>{side === 0 ? "Baseline" : "Comparison"}
          <select aria-label={side === 0 ? "Baseline round" : "Comparison round"} value={ids[side]}
            onchange={(event) => { ids[side] = event.currentTarget.value; }}>
            {#each entries as entry (entry.manifest.id)}
              {#if entry === round || compatibleEvaluations(entry, rounds[1 - side])}
                <option value={entry.manifest.id}>Round {entry.manifest.round}</option>
              {/if}
            {/each}
          </select>
        </label>
      {/each}
      <button onclick={() => { ids = ids.toReversed(); }}>Swap rounds</button>
    </section>

    <section class="results" aria-label="Paired results">
      <div>
        <p class="kicker">{metrics[0].label}</p>
        <p class="hero-score">{value(metrics[0].a, "")} <span class="muted">→</span> <em>{value(metrics[0].b, "")}</em></p>
        <p>{signed(metrics[0].delta, 1)} floors <span class="muted">· <strong data-paired-count>{pairs.length}</strong> paired seeds</span></p>
        <dl class="secondary-metrics">
          {#each metrics.slice(1) as metric (metric.label)}
            <div>
              <dt>{metric.label}</dt>
              <dd>{value(metric.a, metric.unit)} → {value(metric.b, metric.unit)} <small>({signed(metric.delta, 1)}{metric.deltaUnit})</small></dd>
            </div>
          {/each}
        </dl>
      </div>
      <div class="distribution">
        <h3>Change by seed</h3>
        <p class="muted">Floors cleared in comparison minus baseline.</p>
        <div class="frequency" aria-label="Distribution of paired floor differences">
          {#each distribution as { delta, count }, index (delta)}
            <div class="bin" title={`${signed(delta)} floors · ${count} seeds`}>
              <div style:--bar={`${100 * count / maxCount}%`}
                class:gain={delta > 0} class:loss={delta < 0}></div>
              <small>{distribution.length <= 11 || index === 0 || index === distribution.length - 1 || delta === 0 ? signed(delta) : " "}</small>
            </div>
          {/each}
        </div>
        <p class="distribution-labels">
          <span><strong>{count((delta) => delta > 0)}</strong> Improved</span>
          <span><strong>{count((delta) => delta === 0)}</strong> Unchanged</span>
          <span><strong>{count((delta) => delta < 0)}</strong> Regressed</span>
        </p>
      </div>
    </section>

    {#if rounds.every(Boolean)}
      {#key JSON.stringify([...ids, character])}
        <BehaviorPatterns {session} pairs={analyzedPairs} {rounds} inspecting={Boolean(selection)} {openEvidence} />
      {/key}
    {/if}

    <p class="muted note">Replay-window labels show eligibility. Opening a recording checks this browser’s cache and can request the recording from peers.
      {#if showDiagnostics}<button class="text-button" onclick={showDiagnostics}>Swarm diagnostics</button>{/if}
    </p>

    <section class="seeds" aria-labelledby="paired-seeds-title">
      <div class="seed-header">
        <h3 id="paired-seeds-title">Paired seeds</h3>
        <div class="filters">
          <label>Sort or filter
            <select bind:value={sort}>
              <option value="magnitude">Largest change</option>
              <option value="improve">Largest improvement</option>
              <option value="regress">Largest regression</option>
              <option value="unchanged">Unchanged floors</option>
              <option value="seed">Seed order</option>
            </select>
          </label>
          <label>Character
            <select bind:value={character}>
              <option value="">All characters</option>
              {#each characters as id (id)}<option value={id}>{characterBadges[id].name}</option>{/each}
            </select>
          </label>
          <label>Find seed <input type="search" inputmode="numeric" bind:value={seedQuery} /></label>
        </div>
      </div>
      <div class="seed-grid headings" aria-hidden="true">
        <span>Seed / character</span><span>Baseline</span><span>Comparison</span><span>Δ floors</span>
      </div>
      <ul class="seed-list" aria-label="Select a paired seed">
        {#each filtered as pair (pair.id)}
          <li>
            <button class="seed-grid" data-pair-seed={pair.seed} onclick={() => { activeSeed = pair.seed; }}>
              <span class="seed-identity"><CharacterMark character={pair.character} size={21} />
                <span><strong>{pair.seed}</strong><small>{characterBadges[pair.character].name}</small></span>
              </span>
              {#each [pair.baseline, pair.comparison] as run (run.manifest.id)}
                <span><strong>{run.floors}</strong><small>{run.outcome}</small><small class="availability">{replayStatus(run)}</small></span>
              {/each}
              <strong class:gain={pair.delta > 0} class:loss={pair.delta < 0}>{signed(pair.delta)} <span aria-hidden="true">→</span></strong>
            </button>
          </li>
        {:else}
          <li class="muted p-3">No paired seeds match these filters.</li>
        {/each}
      </ul>
      <p class="muted note">Matching seeds share a starting setup. Later choices can lead to different rooms, offers, and combat states.</p>
    </section>
  </div>
</dialog>

{#if selection}
  <PairedInspector {session} {showDiagnostics} {pairs} pair={selection} {initialRun} initialPosition={evidence?.examples[evidence.index].position}
    evidenceIndex={evidence?.index} evidenceCount={evidence?.examples.length}
    moveEvidence={(index) => openEvidence(evidence.examples, index)}
    choose={(seed) => { evidenceOrigin = undefined; evidence = undefined; activeSeed = seed; }}
    close={closeInspector} />
{/if}

<style>
  dialog { inset:0; width:min(100% - 2rem, 69rem); max-width:none; max-height:calc(100dvh - 2rem); margin:auto; padding:0;
    background:var(--surface); color:var(--text); border:1px solid var(--border); border-radius:var(--panel-radius); }
  dialog::backdrop { background:#0c1516a8; }
  .masthead,.evaluation-body { padding:clamp(.85rem,3vw,1.8rem); }
  .masthead { display:flex; align-items:start; gap:clamp(.6rem,2vw,1.5rem); border-bottom:1px solid var(--border);
    background:radial-gradient(ellipse at right top,var(--accent-wash),transparent 65%); }
  .masthead button { white-space:nowrap; }
  h2 { font:400 clamp(1.7rem,5vw,2.65rem)/1.08 var(--serif); margin:.2rem 0; }
  h3 { font:400 1.4rem/1.1 var(--serif); }
  .kicker,.headings { font:600 .67rem var(--mono); letter-spacing:.09em; text-transform:uppercase; color:var(--muted); }
  .rounds,.filters,.seed-header { display:flex; flex-wrap:wrap; align-items:end; gap:.65rem; }
  .rounds label,.filters label { display:grid; gap:.22rem; font-size:.75rem; color:var(--secondary); }
  .rounds button { margin-left:.15rem; }
  .results { display:grid; grid-template-columns:1fr 1fr; gap:clamp(1rem,4vw,2.6rem); margin-block:1rem; padding-block:1rem; border-block:1px solid var(--border); }
  .hero-score { font:400 clamp(2.4rem,7vw,4.3rem)/1.15 var(--serif); letter-spacing:-.05em; }
  .hero-score span { font-size:.64em; }
  em,.gain { color:var(--accent); font-style:normal; }
  .loss { color:var(--danger); }
  .secondary-metrics { display:flex; gap:.45rem 1.2rem; flex-wrap:wrap; margin:.75rem 0 0; }
  dt,.note,.distribution p { color:var(--muted); font-size:.78rem; }
  dd { margin:0; font-size:.87rem; }
  .frequency { display:flex; align-items:end; justify-content:center; gap:clamp(1px,.45vw,.3rem); margin:.6rem 0; height:4rem; }
  .bin { display:grid; grid-template-rows:1fr auto; align-items:end; flex:1; min-width:0; max-width:3rem; height:100%; text-align:center; }
  .bin div { background:var(--muted); height:var(--bar); min-height:3px; border-radius:3px 3px 0 0; }
  .bin div.gain { background:var(--accent); }
  .bin div.loss { background:var(--danger); }
  .distribution-labels { display:flex; justify-content:space-between; flex-wrap:wrap; gap:.3rem; }
  .seed-header { justify-content:space-between; }
  .seed-header input { width:7.5rem; }
  .seed-grid { display:grid; grid-template-columns:1.25fr 1fr 1fr .62fr; align-items:center; gap:.45rem; padding:.5rem .65rem; text-align:left; width:100%; }
  .headings { margin-top:.65rem; }
  .seed-list { list-style:none; padding:0; margin:0; max-height:19rem; overflow:auto; border-block:1px solid var(--border); }
  .seed-list li + li { border-top:1px solid var(--border); }
  .seed-list button { border:0; border-radius:0; }
  .seed-list button:hover { background:var(--accent-wash); }
  .seed-grid small { display:block; font-size:.74rem; color:var(--muted); }
  .seed-identity { display:flex; align-items:center; gap:.45rem; }
  .note { margin-top:.7rem; }
  @media(max-width:650px) {
    dialog { width:100%; max-width:none; max-height:100dvh; height:100dvh; border:0; border-radius:0; }
    .results { grid-template-columns:1fr; }
    .seed-grid { padding-inline:.25rem; }
    .seed-identity :global(svg) { display:none; }
    .seed-grid small { font-size:.67rem; }
    .seed-grid .availability { font-size:.62rem; }
  }
</style>
