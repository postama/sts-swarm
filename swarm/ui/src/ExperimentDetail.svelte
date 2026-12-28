<script>
  import CharacterMark from "./CharacterMark.svelte";
  import LineChart from "./LineChart.svelte";
  import { characterBadges } from "./entity_meta.js";
  import { buildProvenance, downloadJson, experimentExport, experimentMarkdown } from "./experiment_export.js";
  import { runIdentity } from "./experiment_research.js";
  import { chartMetrics, convergenceData, evalPanelLabel, gameplayStats, metricsFor, runStatus,
    seriesPreset, seriesTitle, shortExperiment, statusTone, summary, trainingLosses } from "./metrics.js";

  let { run, report, inspect, back, administration, showInsights, compare } = $props();
  let metric = $state("total_floors");
  let exportNotice = $state();
  let manifest = $derived(run.manifest);
  let total = $derived(summary(run.results));
  let status = $derived(run.trainingError ? "Training error" : runStatus(run, report.compute));
  let chart = $derived(convergenceData(manifest, run.results, metric));
  let ordered = $derived(run.results.toSorted((a, b) => a.chunk_index - b.chunk_index));
  let exportContext = $derived({
    experiments: report.experiments,
    heldOutCoverage: report.heldOutCoverage,
    runtime: { engineVersion: report.engineVersion, rustWasmSha256: report.rustWasmSha256 },
  });
  let provenance = $derived(buildProvenance(manifest, exportContext));

  async function copySummary() {
    try {
      await navigator.clipboard.writeText(experimentMarkdown(experimentExport(run, report.compute, exportContext)));
      exportNotice = "Summary copied.";
    } catch {
      exportNotice = "Could not copy the summary. Check your clipboard permissions.";
    }
  }

  function downloadExperiment() {
    const data = experimentExport(run, report.compute, exportContext);
    downloadJson(`${manifest.workload}-${shortExperiment(manifest.id)}.json`, JSON.stringify(data, null, 2) + "\n");
  }
</script>

{@render back()}
<header class="page-head detail-head">
  <div>
    <div class="detail-identity">
      <CharacterMark character={manifest.character} size={34} />
      <h1>{seriesTitle(manifest)}</h1>
    </div>
    {#if manifest.label}<p class="muted">{seriesPreset(manifest)}</p>{/if}
    <p class="flex flex-wrap items-center gap-2">
      <span class="badge {statusTone(status)}">{status}</span>
      <span>{manifest.eval_panel === "final" ? evalPanelLabel(manifest) : `Round ${manifest.round} of ${manifest.rounds} · ${evalPanelLabel(manifest)}`}</span>
    </p>
  </div>
</header>
{#if run.trainingError}
  <p class="notice error mb-4" role="alert">{run.trainingError}</p>
{/if}
{#if total.count}
  <section class="panel detail-results" aria-label="Gameplay performance">
    <div class="round-result">
      <p><strong>{total.meanFloors?.toFixed(1)}</strong> <span>Mean floors cleared</span></p>
      <p class="muted text-sm">{total.count} of {manifest.chunk_count} runs completed</p>
    </div>
    {#if compare}<button class="text-button accent-text" onclick={compare}>Compare rounds</button>{/if}
    <dl class="detail-stats" aria-label="Gameplay stats">
      {#each gameplayStats(total).slice(1) as [label, value]}
        <div><dt>{label}</dt><dd>{value}</dd></div>
      {/each}
    </dl>
  </section>
  <section class="panel" aria-labelledby="convergence-title">
    <div class="panel-heading">
      <div><h2 id="convergence-title">Round performance</h2><p class="muted">Cumulative results in seed order.</p></div>
      <label class="gap-1 text-xs">Metric
        <select id="convergence-metric" bind:value={metric}>
          {#each metricsFor() as option}<option value={option}>{chartMetrics[option].label}</option>{/each}
        </select>
      </label>
    </div>
    <LineChart label="Convergence" labels={chart.labels} series={chart.series} metric={chartMetrics[metric]} xTitle="Seed" />
  </section>
{/if}

<section class="panel" aria-labelledby="round-runs-title">
  <div class="panel-heading">
    <h2 id="round-runs-title">Individual runs</h2>
    <span class="muted text-sm">{run.results.length} of {manifest.chunk_count} completed</span>
  </div>
  {#if ordered.length}
    <ul class="run-list">
      {#each ordered as result (result.chunk_index)}
        {@const entry = runIdentity(manifest, result)}
        {@const stats = gameplayStats(summary([result]))}
        <li>
          <div class="run-primary">
            <CharacterMark character={entry.character} size={22} />
            <div class="min-w-0">
              <h3>{characterBadges[entry.character]?.name} <span class="muted">· Seed {entry.seed}</span></h3>
              <p><strong>{entry.floors ?? "—"}</strong> {entry.floors === 1 ? "floor" : "floors"} cleared · <span class:won={entry.outcome === "Victory"}>{entry.outcome}</span></p>
            </div>
            <button type="button" class="text-button accent-text" aria-label={`Replay seed ${entry.seed}`}
              onclick={() => inspect(manifest, result.chunk_index)}>Replay ↗</button>
          </div>
          <details class="run-technical">
            <summary>Run metrics and record</summary>
            <dl>
              {#each stats as [label, value]}<div><dt>{label}</dt><dd>{value}</dd></div>{/each}
              <div><dt>Peer</dt><dd class="font-mono">{result.peer_id}</dd></div>
              <div><dt>Digest</dt><dd class="font-mono">{result.digest}</dd></div>
            </dl>
          </details>
        </li>
      {/each}
    </ul>
  {:else}
    <p class="empty">{status === "Canceled" ? "This round was canceled before any runs finished." : "Results appear here as workers finish runs."}</p>
  {/if}
</section>

<details class="panel detail-config">
  <summary>Configuration and diagnostics</summary>
  {#if report.trainingStatus && (report.trainingManifestId ?? report.selectedId) === manifest.id}
    <p id="training-status" class="detail-diagnostic muted text-sm" role="status">{report.trainingStatus}</p>
  {/if}
  <dl>
    <div><dt>Architecture</dt><dd>Width {manifest.width} · Depth {manifest.layers} · Heads {manifest.heads}</dd></div>
    <div><dt>Launch mode</dt><dd>{provenance.launchMode} · optimizer {provenance.optimizerState}</dd></div>
    {#if provenance.launchMode === "fresh"}
      <div><dt>Initialization seed</dt><dd>{provenance.seeds.initSeed}</dd></div>
    {:else if provenance.launchMode === "resume"}
      <div><dt>Parent checkpoint</dt><dd class="font-mono">{provenance.parentModelRevision}</dd></div>
    {/if}
    <div><dt>Search and learning rate</dt><dd>{manifest.simulations} MCTS simulations · {manifest.learning_rate}</dd></div>
    <div><dt>Start seed</dt><dd>{manifest.start_seed}</dd></div>
    <div><dt>Held-out evaluation</dt><dd>{manifest.eval_runs ? `${manifest.eval_runs} runs from seed ${manifest.eval_start_seed} (${provenance.heldOutCoverage.status})` : "Off"}</dd></div>
    {#each trainingLosses(run.training) as [label, value]}<div><dt>{label}</dt><dd>{value?.toFixed(4) ?? "—"}</dd></div>{/each}
    <div><dt>Round identifier</dt><dd class="font-mono">{manifest.id}</dd></div>
    <div><dt>Series identifier</dt><dd class="font-mono">{manifest.series_id}</dd></div>
    {#if manifest.model_revision}<div><dt>Starting model revision</dt><dd class="font-mono">{manifest.model_revision}</dd></div>{/if}
  </dl>
</details>

<section class="panel padded" aria-labelledby="round-actions-title">
  <div class="panel-heading"><h2 id="round-actions-title">Exports and actions</h2></div>
  <div class="flex flex-wrap gap-2">
    <button id="copy-summary" onclick={copySummary}>Copy Markdown</button>
    <button id="export-json" onclick={downloadExperiment}>Export JSON</button>
    <button onclick={() => showInsights(manifest.ascension, manifest.series_id)}>Open analytics →</button>
    {@render administration()}
  </div>
  {#if exportNotice}
    <div class="notice notice-line muted" role="status"><span id="export-notice">{exportNotice}</span>
      <button class="text-button" onclick={() => { exportNotice = undefined; }}>Dismiss</button>
    </div>
  {/if}
</section>

<style>
  .detail-head { margin-top: .45rem; }
  .detail-identity { display: flex; align-items: center; gap: .7rem; }
  .detail-identity h1 { overflow-wrap: anywhere; }
  .detail-identity :global(svg) { flex: none; }
  .detail-results { display: grid; grid-template-columns: minmax(0, 1fr); }
  .round-result { padding: clamp(.9rem, 2vw, 1.4rem); }
  .round-result p:first-child { display: flex; flex-wrap: wrap; align-items: baseline; gap: .6rem; }
  .round-result strong { color: var(--accent); font: 400 clamp(2.75rem, 6vw, 4.5rem)/1 var(--serif); letter-spacing: -.055em; }
  .round-result span { font: 400 clamp(1.05rem, 2vw, 1.4rem)/1.2 var(--serif); }
  .detail-stats { display: flex; flex-wrap: wrap; gap: .7rem 1.5rem; border-top: 1px solid var(--border); padding: .8rem clamp(.9rem, 2vw, 1.4rem); }
  .detail-stats dd { font: 400 1.2rem/1 var(--serif); }
  .run-list li { border-top: 1px solid var(--border); padding: .5rem clamp(.9rem, 2vw, 1.4rem); }
  .run-primary { display: grid; grid-template-columns: auto minmax(0, 1fr) auto; align-items: center; gap: .6rem; }
  .run-primary h3 { font-size: .9rem; font-weight: 600; overflow-wrap: anywhere; }
  .run-primary h3 span { font-size: .8rem; font-weight: 400; }
  .run-primary p { font-size: .84rem; }
  .run-primary button { white-space: nowrap; }
  .won { color: var(--accent); }
  .run-technical summary { padding-block: .4rem; font-size: .77rem; color: var(--muted); cursor: pointer; }
  .detail-diagnostic { padding: 0 clamp(.9rem, 2vw, 1.4rem) .75rem; }
  .detail-config summary { padding: .9rem clamp(.9rem, 2vw, 1.4rem); font: 400 1.2rem/1.3 var(--serif); cursor: pointer; }
  :is(.detail-config, .run-technical) dl {
    display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 13rem), 1fr)); gap: .7rem 1rem;
    padding: .75rem clamp(.9rem, 2vw, 1.4rem); border-top: 1px solid var(--border);
  }
  :is(.detail-config, .run-technical) dd { font-size: .8rem; overflow-wrap: anywhere; }
</style>
