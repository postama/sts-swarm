<script>
  import { tick } from "svelte";
  import { learnedWorkload } from "../../web/protocol.mjs";
  import { defaultArchitecture } from "../../web/tactical_schema.mjs";
  import LineChart from "./LineChart.svelte";
  import RunInspector from "./RunInspector.svelte";
  import { comparisonCells, comparisonColumns, comparisonJson, comparisonMarkdown,
    experimentExport, experimentMarkdown } from "./experiment_export.js";
  import { ascensionsFor, chartMetrics, comparisonData, convergenceData, evalAvailable, filterExperiments,
    formatElapsed, gameplayStats, groupSeries, metricsFor, overlayData, progressData, runProgress, runStatus,
    seedRange, short, shortExperiment, summary, trainingLosses, workloadNames } from "./metrics.js";

  let { report, session, detail, openDetail, closeDetail } = $props();
  let selected = $derived(report.experiments.find(({ manifest }) => manifest.id === detail));
  let inspected = $state();
  let workloadFilter = $state("");
  let chartWorkload = $derived(workloadFilter || report.experiments[0]?.manifest.workload || "tactical_self_play");
  let ascensionChoices = $state({});
  let ascensions = $derived(ascensionsFor(report.experiments, chartWorkload));
  let chartAscension = $derived(ascensions.includes(ascensionChoices[chartWorkload])
    ? ascensionChoices[chartWorkload] : ascensions[0] ?? 0);
  let filtered = $derived(filterExperiments(report.experiments, chartWorkload, chartAscension));
  let groups = $derived(groupSeries(filtered));
  let chartLearned = $derived(learnedWorkload(chartWorkload));
  let sourceChoices = $state({});
  let filterKey = $derived(`${chartWorkload}:${chartAscension}`);
  let chartSource = $derived(sourceChoices[filterKey] ?? (evalAvailable(groups) ? "eval" : "training"));
  let chartAxis = $state("runs");
  let overviewChoices = $state({});
  let detailChoices = $state({});
  let includeLoss = $derived(chartLearned && chartSource === "training");
  let metricKey = $derived(`${chartWorkload}:${chartSource}`);
  let overviewMetric = $derived(overviewChoices[metricKey] ?? metricsFor(chartWorkload, includeLoss)[0]);
  let chart = $derived(chartLearned ? { series: overlayData(groups, overviewMetric, chartSource, chartAxis) } :
    progressData(report.experiments, chartWorkload, overviewMetric, chartAscension));
  let comparison = $derived(comparisonData(groups, chartWorkload, chartAscension, report.compute));
  let comparisonNotice = $state();
  let detailWorkload = $derived(selected?.manifest.workload);
  let detailMetric = $derived(detailChoices[detailWorkload] ?? metricsFor(detailWorkload)[0]);
  let convergence = $derived(convergenceData(selected?.manifest, selected?.results ?? [], detailMetric));
  let active = $derived(report.experiments.filter(({ manifest, lifecycle, results }) =>
    lifecycle.status === "active" && results.length < manifest.chunk_count).length);
  let dialog;
  let launchForm = $state(0);
  let heuristic = $state(false);
  let benchmark = $state("combat");
  let selfPlay = $state("tactical_self_play");
  let workload = $derived(heuristic ? benchmark : selfPlay);
  let availableModels = $derived(report.learnedModels.filter((model) => model.workload === workload));
  let startingChoice = $state();
  let starting = $derived(startingChoice ?? (availableModels.length ? "latest" : "fresh"));
  let revision = $derived(starting === "latest" ? availableModels[0] :
    availableModels.find(({ digest }) => digest === starting));
  let exportNotice = $state();
  let launchError = $state("");
  const defaultRuns = { combat: 512, run: 128, tactical_self_play: 32, campaign_self_play: 8 };
  const batchSizes = { combat: 64, run: 16, tactical_self_play: 4, campaign_self_play: 1 };
  const characterNames = {
    all: "All (4 characters)", ironclad: "Ironclad", silent: "Silent", defect: "Defect", watcher: "Watcher",
  };
  const maxChunks = 1024;

  async function openLaunch() {
    heuristic = false;
    benchmark = "combat";
    selfPlay = "tactical_self_play";
    startingChoice = undefined;
    launchForm++;
    await tick();
    launchError = "";
    dialog.showModal();
  }

  function batchSize(runs, target) {
    // Keep enough independent batches for workers to share small experiments.
    const upper = Math.min(target, Math.max(1, Math.floor(runs / 4)));
    for (let size = upper; size >= Math.ceil(runs / maxChunks); size--) {
      if (runs % size === 0) return size;
    }
  }

  function exportData() {
    return experimentExport(selected, report.compute, report.simsPerSec);
  }

  async function copySummary() {
    const data = exportData();
    const id = data.manifest.id;
    try {
      await navigator.clipboard.writeText(experimentMarkdown(data));
      exportNotice = { id, text: "Summary copied." };
    } catch {
      exportNotice = { id, text: "Could not copy the summary. Check your clipboard permissions." };
    }
  }

  function downloadExperiment() {
    const data = exportData();
    const { id, workload } = data.manifest;
    downloadJson(`${workload}-${shortExperiment(id)}.json`, JSON.stringify(data, null, 2) + "\n");
  }

  function downloadJson(filename, json) {
    const href = URL.createObjectURL(new Blob([json], { type: "application/json" }));
    const link = document.createElement("a");
    link.href = href;
    link.download = filename;
    link.click();
    setTimeout(() => URL.revokeObjectURL(href), 1000);
  }

  async function copyComparison() {
    const key = filterKey;
    try {
      await navigator.clipboard.writeText(comparisonMarkdown(comparison));
      comparisonNotice = { key, text: "Comparison copied." };
    } catch {
      comparisonNotice = { key, text: "Could not copy the comparison. Check your clipboard permissions." };
    }
  }

  function downloadComparison() {
    downloadJson(`${chartWorkload}-a${chartAscension}-comparison.json`, comparisonJson(comparison));
  }

  async function launch(event) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    const runs = Number(fields.get("runs"));
    const size = batchSize(runs, batchSizes[workload]);
    const seed = Number(fields.get("seed"));
    const isLearned = learnedWorkload(workload);
    const rounds = isLearned ? Number(fields.get("rounds")) : 1;
    if (!size) {
      launchError = "Choose a run count that batches evenly, such as " + defaultRuns[workload] + ".";
      return;
    }
    if (seed > Number.MAX_SAFE_INTEGER - (runs * rounds - 1)) {
      launchError = "Lower the start seed or run count so that every seed is in range.";
      return;
    }
    let learning = {};
    if (isLearned) {
      const width = revision?.width ?? Number(fields.get("width"));
      const layers = revision?.layers ?? Number(fields.get("layers"));
      const heads = revision?.heads ?? Number(fields.get("heads"));
      if (width % heads !== 0) {
        launchError = "Heads must divide Width evenly.";
        return;
      }
      const evalRuns = Number(fields.get("eval_runs"));
      const evalSeed = Number(fields.get("eval_start_seed"));
      if (evalRuns && evalSeed > Number.MAX_SAFE_INTEGER - (evalRuns - 1)) {
        launchError = "Lower the eval start seed or eval run count so that every eval seed is in range.";
        return;
      }
      const lastTrainingSeed = seed + (runs * rounds - 1);
      if (evalRuns && evalSeed <= lastTrainingSeed && evalSeed + (evalRuns - 1) >= seed) {
        launchError = `Eval seeds must be outside the training range (${seed}–${lastTrainingSeed}).`;
        return;
      }
      const label = fields.get("label").trim();
      learning = {
        width, layers, heads, rounds, starting: fields.get("starting"),
        simulations: Number(fields.get("simulations")), learning_rate: Number(fields.get("learning_rate")),
        eval_runs: evalRuns, eval_start_seed: evalSeed, ...(label ? { label } : {}),
      };
    }
    launchError = "";
    const published = await session.launch({
      workload, ...learning,
      ...(workload === "campaign_self_play" ? { character: fields.get("character") } : {}),
      ascension: Number(fields.get("ascension")),
      start_seed: seed, chunk_size: size, chunk_count: runs / size,
    });
    if (published) dialog.close();
  }
</script>

{#snippet configBadges(manifest)}
  <span class="badge">A{manifest.ascension ?? 0}</span>
  {#if manifest.workload === "campaign_self_play"}
    <span class="badge">{characterNames[manifest.character]}</span>
  {/if}
  {#if manifest.round}
    <span class="badge">W{manifest.width}·D{manifest.layers}·H{manifest.heads}</span>
    <span class="badge">lr {manifest.learning_rate}</span>
    <span class="badge">{manifest.phase === "eval" ? "Eval" : `Round ${manifest.round}/${manifest.rounds}`}</span>
  {/if}
{/snippet}

{#snippet metricControl(id, workload, value, onchange, rounds = false)}
  <label class="gap-1 text-xs">Metric
    <select {id} {value} {onchange} class="py-1.5 text-sm">
      {#each metricsFor(workload, rounds) as metric}
        <option value={metric}>{chartMetrics[metric].label}</option>
      {/each}
    </select>
  </label>
{/snippet}

{#snippet stats(metrics, workload, className, training = undefined)}
  <dl class={className} aria-label="Gameplay stats">
    {#each gameplayStats(metrics, workload) as [label, value]}
      <div><dt>{label}</dt><dd>{value}</dd></div>
    {/each}
    {#each trainingLosses(training) as [label, value]}
      <div><dt>{label}</dt><dd>{value.toFixed(4)}</dd></div>
    {/each}
  </dl>
{/snippet}

{#snippet actions(run)}
  {@const id = run.manifest.id}
  {@const selectedRun = id === report.selectedId}
  {@const enabled = !report.busy && !report.initializing && run.results.length < run.manifest.chunk_count && run.lifecycle.status !== "canceled"}
  {#if report.canSign}
    <div class="flex flex-wrap gap-2">
      {#if run.lifecycle.status === "paused"}
        <button id={selectedRun ? "resume" : undefined} disabled={!enabled}
          onclick={() => session.lifecycle(id, "active")}>Resume</button>
      {:else}
        <button id={selectedRun ? "pause" : undefined} disabled={!enabled}
          onclick={() => session.lifecycle(id, "paused")}>Pause</button>
      {/if}
      <button id={selectedRun ? "cancel" : undefined} class="danger" disabled={!enabled}
        onclick={() => session.lifecycle(id, "canceled")}>Cancel</button>
    </div>
  {/if}
{/snippet}

{#if report.trainingStatus}
  <p class="mb-4" id="training-status" role="status">{report.trainingStatus}</p>
{/if}

{#if selected}
  {@const metrics = summary(selected.results)}
  {@const manifest = selected.manifest}
  <button class="mb-4" onclick={closeDetail}>← All experiments</button>
  <header class="page-head">
    <div>
      <h1>{workloadNames[manifest.workload]} experiment</h1>
      {#if manifest.label}<p class="break-words">{manifest.label}</p>{/if}
      <p class="break-all font-mono text-sm muted">{manifest.id}</p>
      <p class="flex flex-wrap items-center gap-2">
        <span class="badge">{runStatus(selected, report.compute)}</span>
        {@render configBadges(manifest)}
        <strong>{runProgress(manifest, metrics.count)}</strong>
        {#if report.storageEnabled}
          <span class="badge">{selected.durableChunks.length * manifest.chunk_size} / {manifest.chunk_count * manifest.chunk_size} durable</span>
        {/if}
      </p>
    </div>
    {@render actions(selected)}
  </header>
  <div class="mb-4 flex flex-wrap items-center gap-2">
    <button id="copy-summary" class="text-sm" onclick={copySummary}>Copy Summary</button>
    <button id="export-json" class="text-sm" onclick={downloadExperiment}>Export JSON</button>
    <span id="export-notice" class="muted text-sm" role="status">{exportNotice?.id === manifest.id ? exportNotice.text : ""}</span>
  </div>
  {#if selected.trainingError}<p class="error" role="alert">{selected.trainingError}</p>{/if}
  {@render stats(metrics, manifest.workload, "metric-grid", selected.training)}
  <section class="panel" aria-labelledby="convergence-title">
    <div class="panel-heading">
      <div>
        <h2 id="convergence-title">Convergence</h2>
        <p class="muted">Cumulative results in seed order.</p>
      </div>
      {@render metricControl("convergence-metric", detailWorkload, detailMetric,
        (event) => { detailChoices[detailWorkload] = event.currentTarget.value; })}
    </div>
    {#if selected.results.length}
      <LineChart label="Convergence" labels={convergence.labels} series={convergence.series}
        metric={chartMetrics[detailMetric]} xTitle="Seed range" />
    {:else}
      <p class="empty">Waiting for results.</p>
    {/if}
  </section>
  <section class="panel">
    <div class="panel-heading">
      <div>
        <h2>Results by seed range</h2>
      </div>
      {#if manifest.model_revision}
        <span class="badge font-mono" title={manifest.model_revision}>Model {short(manifest.model_revision)}</span>
      {/if}
    </div>
    {#if selected.results.length}
      <div class="overflow-x-auto">
        <table aria-label="Experiment results">
          <thead><tr><th scope="col">Seed range</th><th scope="col">Peer</th>
            {#each gameplayStats(metrics, manifest.workload) as [label]}
              <th scope="col">{label}</th>
            {/each}
            {#if report.storageEnabled}<th scope="col">Storage</th>{/if}
            <th scope="col">Digest</th></tr></thead>
          <tbody>
            {#each selected.results.toSorted((a, b) => a.chunk_index - b.chunk_index) as result (result.chunk_index)}
              {@const seeds = seedRange(manifest, result.chunk_index)}
              {@const stats = summary([result])}
              {@const durable = selected.durableChunks.includes(result.chunk_index)}
              <tr>
                <td>
                  <button type="button" class="text-button" aria-label={`Inspect ${seeds.toLowerCase()}`}
                    onclick={() => { inspected = { manifest, chunk: result.chunk_index }; }}>{seeds}</button>
                </td>
                <td class="font-mono" title={result.peer_id}>{short(result.peer_id)}</td>
                {#each gameplayStats(stats, manifest.workload) as [, value]}
                  <td>{value}</td>
                {/each}
                {#if report.storageEnabled}
                  <td><span class="badge" class:positive={durable}>{durable ? "Durable" : "Reported"}</span></td>
                {/if}
                <td class="font-mono" title={result.digest}>{short(result.digest)}</td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {:else}
      <p class="empty">Results will appear as workers finish runs.</p>
    {/if}
  </section>
{:else}
  <header class="page-head">
    <div><h1>Experiments</h1><p class="muted">Track simulations and self-play in this room.</p></div>
    {#if report.canSign}
      <button id="new-experiment" class="primary" disabled={!report.engineVersion || report.busy || report.initializing}
        onclick={openLaunch}>+ New Experiment</button>
    {/if}
  </header>
  <dl class="metric-grid">
    <div><dt>Swarm status</dt><dd><span id="source" class="badge" class:positive={report.source === "live"}>{report.source === "live" ? "Live" : "Stale / store-only"}</span></dd></div>
    <div><dt>Active workers</dt><dd>{report.activeWorkers}</dd></div>
    <div><dt>Aggregate sims/s</dt><dd>{report.simsPerSec.toFixed(1)}</dd></div>
    <div><dt>Active / total experiments</dt><dd>{active} <span class="muted">/</span> {report.experiments.length}</dd></div>
  </dl>
  <section class="panel" aria-labelledby="progress-title">
    <div class="panel-heading">
      <h2 id="progress-title">Progress Across Runs</h2>
      <div class="grid w-full grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-5">
        <label class="gap-1 text-xs">Workload
          <select id="chart-workload" value={chartWorkload} class="py-1.5 text-sm"
            onchange={(event) => { workloadFilter = event.currentTarget.value; }}>
            {#each Object.entries(workloadNames) as [value, name]}
              <option {value}>{name}</option>
            {/each}
          </select>
        </label>
        <label class="gap-1 text-xs">Ascension
          <select id="chart-ascension" value={chartAscension} class="py-1.5 text-sm"
            onchange={(event) => { ascensionChoices[chartWorkload] = Number(event.currentTarget.value); }}>
            {#each ascensions.length ? ascensions : [0] as level}
              <option value={level}>A{level}</option>
            {/each}
          </select>
        </label>
        {#if chartLearned}
          <label class="gap-1 text-xs">Source
            <select id="chart-source" value={chartSource} class="py-1.5 text-sm"
              onchange={(event) => { sourceChoices[filterKey] = event.currentTarget.value; }}>
              <option value="eval">Held-out Eval</option>
              <option value="training">Training Self-Play</option>
            </select>
          </label>
          <label class="gap-1 text-xs">X-axis
            <select id="chart-axis" bind:value={chartAxis} class="py-1.5 text-sm">
              <option value="runs">Cumulative Runs</option>
              <option value="elapsed">Elapsed Time</option>
            </select>
          </label>
        {/if}
        {@render metricControl("chart-metric", chartWorkload, overviewMetric,
          (event) => { overviewChoices[metricKey] = event.currentTarget.value; }, includeLoss)}
      </div>
    </div>
    {#key chartLearned}
      <LineChart label="Progress Across Runs" labels={chart.labels} series={chart.series}
        metric={chartMetrics[overviewMetric]} linear={chartLearned}
        xTitle={chartLearned ? (chartAxis === "elapsed" ? "Elapsed Time" : "Cumulative Runs") : "Run / Round #"}
        xFormat={chartLearned && chartAxis === "elapsed" ? formatElapsed : undefined} details={chart.details} />
    {/key}
    {#if chartLearned && !chart.series.length}
      <p class="empty">{chartSource === "eval" ? "No completed held-out evaluations at this Ascension." : "No training results for this selection."}</p>
    {/if}
  </section>
  <section class="panel" aria-labelledby="comparison-title">
    <div class="panel-heading">
      <h2 id="comparison-title">Experiment Comparison</h2>
      <div class="flex flex-wrap gap-2">
        <button id="copy-comparison" class="text-sm" onclick={copyComparison}>Copy Markdown</button>
        <button id="export-comparison" class="text-sm" onclick={downloadComparison}>Export JSON</button>
      </div>
      <span class="muted text-sm empty:hidden" role="status">{comparisonNotice?.key === filterKey ? comparisonNotice.text : ""}</span>
    </div>
    {#if comparison.rows.length}
      <!-- svelte-ignore a11y_no_noninteractive_tabindex (Keyboard users can scroll the comparison table.) -->
      <div class="overflow-x-auto" role="region" aria-label="Experiment Comparison table" tabindex="0">
        <table aria-labelledby="comparison-title" class="text-xs">
          <thead><tr>{#each comparisonColumns as column}<th scope="col">{column}</th>{/each}</tr></thead>
          <tbody>
            {#each comparison.rows as row (row.seriesId)}
              <tr data-series={row.seriesId} class="align-top">
                <th scope="row" class="whitespace-normal">
                  <button class="text-button min-w-28 max-w-52 text-left break-words" title={row.seriesId}
                    onclick={() => openDetail(row.latestRound)}>{row.label}</button>
                </th>
                {#each comparisonCells(row).slice(1) as cell}
                  <td>{#each [cell].flat() as line}<div>{line}</div>{/each}</td>
                {/each}
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {:else}
      <p class="empty">No series for this workload and Ascension.</p>
    {/if}
  </section>
  <section class="panel">
    <div class="panel-heading"><h2>Experiment list</h2><span class="muted text-sm">{report.experiments.length} total</span></div>
    {#each [...report.experiments].reverse() as run (run.manifest.id)}
      {@const status = runStatus(run, report.compute)}
      {@const manifest = run.manifest}
      {@const metrics = summary(run.results)}
      {@const progress = runProgress(manifest, metrics.count)}
      <article class="experiment-row">
        <div class="min-w-0">
          <button class="text-button max-w-full break-words" data-experiment={manifest.id}
            onclick={() => openDetail(manifest.id)}>{manifest.label || workloadNames[manifest.workload]} <span class="muted font-mono text-xs">{shortExperiment(manifest.id)}</span></button>
          <div class="mt-1 flex flex-wrap items-center gap-2">
            <span id={manifest.id === report.selectedId ? "lifecycle" : undefined} class="badge" class:positive={["Active", "Complete"].includes(status)}>{status}</span>
            {@render configBadges(manifest)}
            {#if manifest.model_revision}
              <span class="muted font-mono text-xs" title={manifest.model_revision}>Model {short(manifest.model_revision)}</span>
            {/if}
          </div>
        </div>
        <div class="min-w-0">
          <div class="progress-track" role="img" aria-label={progress}>
            <span class="reported-fill" style:width={`${100 * metrics.count / (manifest.chunk_count * manifest.chunk_size)}%`}></span>
            {#if report.storageEnabled}
              <span class="durable-fill" style:width={`${100 * run.durableChunks.length / manifest.chunk_count}%`}></span>
            {/if}
          </div>
          <p class="mt-2 flex flex-wrap gap-x-3 text-xs muted">
            <span>{progress}</span>
            {#if report.storageEnabled}
              <span><i class="dot bg-emerald-400"></i>{run.durableChunks.length * manifest.chunk_size} / {manifest.chunk_count * manifest.chunk_size} durable</span>
            {/if}
          </p>
        </div>
        {@render actions(run)}
        {#if run.trainingError}<p class="error col-span-full" role="alert">{run.trainingError}</p>{/if}
        {@render stats(metrics, manifest.workload, "col-span-full flex flex-wrap gap-x-5 gap-y-2", run.training)}
      </article>
    {:else}
      <p class="empty">No experiments in this room yet.</p>
    {/each}
  </section>
{/if}

{#if inspected}
  <RunInspector {session} manifest={inspected.manifest} chunk={inspected.chunk} close={() => { inspected = undefined; }} />
{/if}

<dialog bind:this={dialog} aria-labelledby="new-title">
  <div class="panel-heading"><h2 id="new-title">{workloadNames[workload]}</h2><button aria-label="Close new experiment" onclick={() => dialog.close()}>Close</button></div>
  {#key launchForm}
  <form id="experiment" class="grid grid-cols-2 gap-3" onsubmit={launch} oninput={() => { launchError = ""; }}>
    {#if !heuristic}
      <label class="col-span-2">Self-play workload
        <select id="self-play-workload" bind:value={selfPlay} onchange={() => { startingChoice = undefined; }}>
          <option value="tactical_self_play">Tactical Self-Play</option>
          <option value="campaign_self_play">Full-Run Self-Play</option>
        </select>
      </label>
    {/if}
    {#if workload === "campaign_self_play"}
      <label>Character
        <select id="character" name="character" value="all">
          {#each Object.entries(characterNames) as [key, name]}
            <option value={key}>{name}</option>
          {/each}
        </select>
      </label>
    {/if}
    {#key workload}
      <label>{heuristic ? "Runs" : "Runs per round"}<input id="runs" name="runs" type="number" min="1" max={maxChunks * batchSizes[workload]} value={defaultRuns[workload]} required /></label>
    {/key}
    <label>Ascension<input id="ascension" name="ascension" type="number" min="0" max="13" value="0" required /></label>
    {#if !heuristic}
      <label>Rounds<input id="rounds" name="rounds" type="number" min="1" max="20" value="3" required /></label>
      <label>Simulations<input id="simulations" name="simulations" type="number" min="1" max="64" value="4" required /></label>
        <label class="col-span-2">Starting weights<select id="starting" name="starting" value={starting}
          onchange={(event) => { startingChoice = event.currentTarget.value; }}>
          <option value="fresh">Fresh random</option>
          {#if availableModels.length}
            <option value="latest">Continue from latest ({short(availableModels[0].digest)})</option>
            {#each availableModels as { digest, round } (digest)}
              <option value={digest}>Continue from {short(digest)} · Round {round}</option>
            {/each}
          {/if}
        </select></label>
      {#key revision}
        <fieldset class="col-span-2 grid grid-cols-3 gap-2" disabled={Boolean(revision)}>
          <label>Width<input id="width" name="width" type="number" min="8" max="128" step="2" value={(revision ?? defaultArchitecture).width} required /></label>
          <label>Depth<input id="layers" name="layers" type="number" min="1" max="4" value={(revision ?? defaultArchitecture).layers} required /></label>
          <label>Heads<input id="heads" name="heads" type="number" min="1" max="8" value={(revision ?? defaultArchitecture).heads} required /></label>
        </fieldset>
      {/key}
      <label>Learning rate<input id="learning-rate" name="learning_rate" type="number" min="0.00001" max="0.1" step="any" value="0.003" required /></label>
      <label>Label <input id="experiment-label" name="label" placeholder="Optional" maxlength="48" /></label>
      {#key selfPlay}
        <fieldset class="col-span-2 grid grid-cols-2 gap-2">
          <legend class="mb-2 text-sm font-semibold">Held-out Eval</legend>
          <label>Eval runs<input id="eval-runs" name="eval_runs" type="number" min="0" max="256" value={selfPlay === "campaign_self_play" ? 8 : 16} required /></label>
          <label>Eval start seed<input id="eval-start-seed" name="eval_start_seed" type="number" min="0" max="9007199254740991" value="1000000" required /></label>
        </fieldset>
      {/key}
    {/if}
    <details class="col-span-2">
      <summary class="cursor-pointer text-sm muted">Heuristic benchmarks</summary>
      <label class="mt-3 flex items-center gap-2">
        <input id="heuristic-benchmark" class="size-4" type="checkbox" bind:checked={heuristic} />
        Use a heuristic benchmark
      </label>
      {#if heuristic}
        <label class="mt-2">Workload
          <select id="workload" bind:value={benchmark}>
            <option value="combat">Combat</option>
            <option value="run">Campaign</option>
          </select>
        </label>
      {/if}
    </details>
    <details class="col-span-2">
      <summary class="cursor-pointer text-sm muted">Advanced</summary>
      <div class="mt-3 grid gap-3">
        <label>Start seed<input id="seed" name="seed" type="number" min="0" max="9007199254740991" value="101" required /></label>
      </div>
    </details>
    {#if launchError || report.error}<p class="error col-span-2" role="alert">{launchError || report.error}</p>{/if}
    <button id="launch" class="primary col-span-2" disabled={!report.canSign || report.busy || report.initializing || !report.engineVersion}>Launch experiment</button>
  </form>
  {/key}
</dialog>
