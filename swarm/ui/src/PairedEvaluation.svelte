<script>
  import { onMount, tick, untrack } from "svelte";
  import BehaviorPatterns from "./BehaviorPatterns.svelte";
  import CharacterMark from "./CharacterMark.svelte";
  import PairedInspector from "./PairedInspector.svelte";
  import { characterBadges } from "./entity_meta.js";
  import {
    compatibleEvaluations, pairEvaluations, pairedEvaluationReport,
    pairedReportFilename, pairedReportJson, pairedReportMarkdown,
  } from "./evaluation_pairs.js";
  import { downloadJson } from "./experiment_export.js";
  import { seriesPreset, short } from "./metrics.js";

  let {
    session, entries, initial, initialRun, initialCharacter = "", title, close, showDiagnostics,
    panel = "development", finalPanel = null,
  } = $props();
  const isFinal = $derived(panel === "final");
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
  let exportNotice = $state("");
  const rounds = $derived(ids.map((id) => entries.find(({ manifest }) => manifest.id === id)));
  const pairs = $derived(pairEvaluations(...rounds));
  const report = $derived(pairedEvaluationReport(...rounds, isFinal ? { finalPanel } : {}));
  const metrics = $derived(report.metrics);
  const distribution = $derived(report.distribution);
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

  $effect(() => {
    ids[0]; ids[1];
    exportNotice = "";
  });

  const signed = (value, precision = 0) => {
    if (value == null) return "—";
    const number = Number(value.toFixed(precision));
    return `${number > 0 ? "+" : number < 0 ? "−" : ""}${Math.abs(number).toFixed(precision)}`;
  };
  const value = (value, unit) => value == null ? "—" : `${value.toFixed(1)}${unit}`;
  const intervalText = (ci) => ci?.available
    ? `95% CI [${signed(ci.lower, 2)}, ${signed(ci.upper, 2)}]`
    : `95% CI unavailable (n < ${report.method.minimumPairs})`;
  const count = (test) => distribution.reduce((total, { delta, count }) => total + (test(delta) ? count : 0), 0);

  async function copyReport() {
    try {
      await navigator.clipboard.writeText(pairedReportMarkdown(report));
      exportNotice = "Paired report copied.";
    } catch {
      exportNotice = "Could not copy the paired report. Check your clipboard permissions.";
    }
  }

  function downloadReport() {
    downloadJson(pairedReportFilename(report), pairedReportJson(report));
  }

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
      <p class="kicker" data-paired-panel={panel}>{isFinal ? "Final held-out evaluation (frozen)" : "Development held-out evaluation"}</p>
      <h2 id="paired-evaluation-title">{isFinal ? "Final comparison" : "Compare rounds"}</h2>
      <p class="muted">{title && title !== preset ? title + " · " : ""}{preset}</p>
    </div>
  </header>

  <div class="evaluation-body">
    <section aria-label={isFinal ? "Frozen final comparison" : "Round selection"} class="rounds">
      {#if isFinal}
        <div class="text-sm">
          <strong>Baseline:</strong> {report.checkpoints?.baseline?.label ?? "Baseline"}
          <code class="font-mono text-xs">{short(report.checkpoints?.baseline?.model_revision)}</code>
          · <strong>Candidate:</strong> {report.checkpoints?.candidate?.label ?? "Candidate"}
          <code class="font-mono text-xs">{short(report.checkpoints?.candidate?.model_revision)}</code>
          · <span class="badge {report.ancestry?.status === "disjoint" ? "emerald" : "amber"}" data-paired-ancestry={report.ancestry?.status ?? "unknown"}>
            Ancestry: {report.ancestry?.status ?? "unknown"}{report.ancestry?.complete === false ? " (incomplete)" : ""}
          </span>
        </div>
      {:else}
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
      {/if}
      <div class="export-actions">
        <button id="copy-paired-report" disabled={!report.overall.pairs} onclick={copyReport}>Copy Markdown</button>
        <button id="export-paired-report" disabled={!report.overall.pairs} onclick={downloadReport}>Export JSON</button>
      </div>
      {#if exportNotice}
        <p class="muted export-notice" role="status">{exportNotice}</p>
      {/if}
    </section>

    <section class="results" aria-label="Paired results">
      <div>
        <p class="kicker">{metrics[0].label}</p>
        <p class="hero-score">{value(metrics[0].a, "")} <span class="muted">→</span> <em>{value(metrics[0].b, "")}</em></p>
        <p class="paired-delta">
          <strong data-paired-delta>{signed(report.overall.meanDelta, 2)}</strong> floors
          <span class="muted">· <span data-paired-ci>{intervalText(report.overall.confidenceInterval)}</span> · <strong data-paired-count>{report.overall.pairs}</strong> matched {report.overall.pairs === 1 ? "pair" : "pairs"}</span>
        </p>
        <p class="cap-summary muted" data-paired-caps>
          Capped runs: Baseline <strong>{report.overall.caps.baseline}</strong>/{report.overall.pairs}
          · Comparison <strong>{report.overall.caps.comparison}</strong>/{report.overall.pairs}
          · Affected pairs <strong>{report.overall.caps.either}</strong>/{report.overall.pairs}
        </p>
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

    {#if report.byCharacter.length}
      <section class="character-results" aria-labelledby="paired-by-character-title">
        <div class="character-heading">
          <h3 id="paired-by-character-title">By character</h3>
          <p class="muted">Mean comparison − baseline floors, 95% paired Student-t CI, and capped runs per round.</p>
        </div>
        <!-- svelte-ignore a11y_no_noninteractive_tabindex (Keyboard users can scroll the character table.) -->
        <div class="table-scroll" role="region" aria-labelledby="paired-by-character-title" tabindex="0">
          <table class="character-table">
            <thead>
              <tr>
                <th scope="col">Character</th>
                <th scope="col" class="num">Pairs</th>
                <th scope="col" class="num">Baseline → Comparison</th>
                <th scope="col" class="num">Mean Δ floors</th>
                <th scope="col">95% CI</th>
                <th scope="col" class="num">Caps (B / C)</th>
              </tr>
            </thead>
            <tbody>
              {#each report.byCharacter as group (group.character)}
                <tr data-character-row={group.character}>
                  <th scope="row">
                    <span class="seed-identity">
                      <CharacterMark character={group.character} size={18} />
                      <span>{characterBadges[group.character]?.name ?? group.character}</span>
                    </span>
                  </th>
                  <td class="num" data-character-pairs>{group.pairs}</td>
                  <td class="num">{value(group.baselineMeanFloors, "")} → {value(group.comparisonMeanFloors, "")}</td>
                  <td class="num" class:gain={group.meanDelta > 0} class:loss={group.meanDelta < 0} data-character-delta>{signed(group.meanDelta, 2)}</td>
                  <td data-character-ci>{group.confidenceInterval.available
                    ? `[${signed(group.confidenceInterval.lower, 2)}, ${signed(group.confidenceInterval.upper, 2)}]`
                    : `Too few pairs (n < ${report.method.minimumPairs})`}</td>
                  <td class="num" data-character-caps>{group.caps.baseline} / {group.caps.comparison}</td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
      </section>
    {/if}

    <details class="method-notes">
      <summary>Interval method, assumptions &amp; cap policy</summary>
      <p><strong>{report.method.label}:</strong> <code>{report.method.formula}</code>.</p>
      <p><strong>Cap handling:</strong> {report.method.capHandling}</p>
      <ul>
        {#each report.method.assumptions as assumption}
          <li>{assumption}</li>
        {/each}
      </ul>
      <p class="muted">Paired floor statistics and exports are computed from persisted evaluation summaries and remain available after recordings leave the replay window.</p>
    </details>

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
  .export-actions { display:flex; flex-wrap:wrap; gap:.45rem; margin-left:auto; }
  .export-notice { width:100%; font-size:.78rem; margin:0; }
  .results { display:grid; grid-template-columns:1fr 1fr; gap:clamp(1rem,4vw,2.6rem); margin-block:1rem; padding-block:1rem; border-block:1px solid var(--border); }
  .hero-score { font:400 clamp(2.4rem,7vw,4.3rem)/1.15 var(--serif); letter-spacing:-.05em; }
  .hero-score span { font-size:.64em; }
  .paired-delta { font-size:.9rem; margin-top:.15rem; }
  .cap-summary { font-size:.78rem; margin-top:.35rem; }
  .character-results { margin-block:.75rem 1rem; padding-block-end:1rem; border-block-end:1px solid var(--border); }
  .character-heading { display:flex; flex-wrap:wrap; align-items:baseline; justify-content:space-between; gap:.35rem 1rem; margin-bottom:.5rem; }
  .character-heading p { font-size:.78rem; margin:0; }
  .table-scroll { overflow-x:auto; max-width:100%; }
  .character-table { width:100%; border-collapse:collapse; font-size:.82rem; }
  .character-table th,.character-table td { padding:.42rem .55rem; border-top:1px solid var(--border); text-align:left; white-space:nowrap; }
  .character-table thead th { border-top:0; font:600 .67rem var(--mono); letter-spacing:.08em; text-transform:uppercase; color:var(--muted); }
  .character-table .num { text-align:right; font-variant-numeric:tabular-nums; }
  .method-notes { margin-block:0 1rem; padding:.55rem .75rem; border:1px solid var(--border); border-radius:var(--radius, 6px); font-size:.78rem; }
  .method-notes summary { cursor:pointer; font-weight:600; color:var(--secondary); }
  .method-notes p { margin:.45rem 0 0; }
  .method-notes ul { margin:.45rem 0 0 1.1rem; padding:0; display:grid; gap:.25rem; }
  .method-notes code { font-family:var(--mono); font-size:.74rem; overflow-wrap:anywhere; }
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
    .export-actions { margin-left:0; }
    .results { grid-template-columns:1fr; }
    .seed-grid { padding-inline:.25rem; }
    .seed-identity :global(svg) { display:none; }
    .seed-grid small { font-size:.67rem; }
    .seed-grid .availability { font-size:.62rem; }
  }
</style>
