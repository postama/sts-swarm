<script>
  import { tick } from "svelte";
  import { SvelteSet } from "svelte/reactivity";
  import { defaultArchitecture } from "../../web/tactical_schema.mjs";
  import { characterBadges } from "./entity_meta.js";
  import LineChart from "./LineChart.svelte";
  import RunInspector from "./RunInspector.svelte";
  import { comparisonCells, comparisonColumns, comparisonJson, comparisonMarkdown, downloadJson,
    experimentExport, experimentMarkdown } from "./experiment_export.js";
  import { ascensionsFor, chartMetrics, comparisonData, convergenceData, evalAvailable, filterExperiments,
    formatElapsed, gameplayStats, groupSeries, latestEvaluation, metricsFor, overlayData, runProgress, runStatus,
    seedRange, seriesLifecycleRuns, short, shortExperiment, statusTone, summary, trainingLosses, workloadNames } from "./metrics.js";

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
  let sourceChoices = $state({});
  let filterKey = $derived(`${chartWorkload}:${chartAscension}`);
  let chartSource = $derived(sourceChoices[filterKey] ?? (evalAvailable(groups) ? "eval" : "training"));
  let chartAxis = $state("runs");
  let overviewChoices = $state({});
  let detailChoices = $state({});
  let includeLoss = $derived(chartSource === "training");
  let metricKey = $derived(`${chartWorkload}:${chartSource}`);
  let overviewMetric = $derived(overviewChoices[metricKey] ?? metricsFor(chartWorkload, includeLoss)[0]);
  let series = $derived(overlayData(groups, overviewMetric, chartSource, chartAxis));
  let comparison = $derived(comparisonData(groups, chartWorkload, chartAscension, report.compute));
  let comparisonNotice = $state();
  let seriesCards = $derived(groups.map((group, index) => ({ ...group, row: comparison.rows[index] })).reverse());
  const expanded = new SvelteSet();
  let updatingSeries = $state(false);
  let dismissedTrainingError = $state();
  let trainingNoticeShown = $state(true);
  $effect(() => {
    report.trainingStatus;
    trainingNoticeShown = true;
  });
  let canLaunch = $derived(report.canSign && report.engineVersion && !report.busy && !report.initializing);
  let detailWorkload = $derived(selected?.manifest.workload);
  let detailMetric = $derived(detailChoices[detailWorkload] ?? metricsFor(detailWorkload)[0]);
  let convergence = $derived(selected && convergenceData(selected.manifest, selected.results, detailMetric));
  let active = $derived(report.experiments.filter(({ manifest, lifecycle, results }) =>
    lifecycle.status === "active" && results.length < manifest.chunk_count).length);
  let dialog;
  let launchForm = $state(0);
  let workload = $state("tactical_self_play");
  let availableModels = $derived(report.learnedModels.filter((model) => model.workload === workload));
  let startingChoice = $state();
  let starting = $derived(startingChoice === "fresh" || availableModels.some(({ digest }) => digest === startingChoice)
    ? startingChoice : availableModels.length ? "latest" : "fresh");
  let revision = $derived(starting === "latest" ? availableModels[0] :
    availableModels.find(({ digest }) => digest === starting));
  let exportNotice = $state();
  let launchError = $state("");
  const defaultRuns = { tactical_self_play: 32, campaign_self_play: 8 };
  const batchSizes = { tactical_self_play: 4, campaign_self_play: 1 };
  const maxChunks = 1024;

  async function openLaunch() {
    workload = "tactical_self_play";
    startingChoice = undefined;
    launchForm++;
    await tick();
    launchError = "";
    dialog.showModal();
  }

  async function updateSeries(runs, status) {
    updatingSeries = true;
    try {
      for (const run of runs) {
        if (run.lifecycle.status !== status && await session.lifecycle(run.manifest.id, status) === false) break;
      }
    } finally {
      updatingSeries = false;
    }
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
    const rounds = Number(fields.get("rounds"));
    if (!size) {
      launchError = "Choose a run count that batches evenly, such as " + defaultRuns[workload] + ".";
      return;
    }
    if (seed > Number.MAX_SAFE_INTEGER - (runs * rounds - 1)) {
      launchError = "Lower the start seed or run count so that every seed is in range.";
      return;
    }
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
    const learning = {
      width, layers, heads, rounds, starting,
      simulations: Number(fields.get("simulations")), learning_rate: Number(fields.get("learning_rate")),
      eval_runs: evalRuns, eval_start_seed: evalSeed, ...(label ? { label } : {}),
    };
    launchError = "";
    const ascension = Number(fields.get("ascension"));
    const published = await session.launch({
      workload, ...learning,
      ...(workload === "campaign_self_play" ? { character: fields.get("character") } : {}),
      ascension,
      start_seed: seed, chunk_size: size, chunk_count: runs / size,
    });
    if (published) {
      workloadFilter = workload;
      ascensionChoices[workload] = ascension;
      dialog.close();
    }
  }
</script>

{#snippet configBadges(manifest)}
  <span class="badge">A{manifest.ascension ?? 0}</span>
  {#if manifest.workload === "campaign_self_play"}
    <span class="badge">{characterBadges[manifest.character].name}</span>
  {/if}
  <span class="badge">W{manifest.width}·D{manifest.layers}·H{manifest.heads}</span>
  <span class="badge">lr {manifest.learning_rate}</span>
{/snippet}

{#snippet metricControl(id, workload, value, onchange, rounds = false)}
  {@const metrics = metricsFor(workload, rounds)}
  <label class="gap-1 text-xs">Metric
    {#key metrics.join(",")}
      <select {id} {value} {onchange} class="py-1.5">
        {#each metrics as metric}
          <option value={metric}>{chartMetrics[metric].label}</option>
        {/each}
      </select>
    {/key}
  </label>
{/snippet}

{#snippet stats(metrics, workload, className, training = undefined)}
  <dl class={className} aria-label="Gameplay stats">
    {#each gameplayStats(metrics, workload) as [label, value]}
      <div><dt>{label}</dt><dd>{value}</dd></div>
    {/each}
    {#each trainingLosses(training) as [label, value]}
      <div><dt>{label}</dt><dd>{value?.toFixed(4) ?? "—"}</dd></div>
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

{#if report.trainingStatus && trainingNoticeShown}
  <div class="notice notice-line" role="status">
    <span id="training-status">{report.trainingStatus}</span>
    <button class="text-button" onclick={() => { trainingNoticeShown = false; }}>Dismiss</button>
  </div>
{/if}

{#if selected}
  {@const metrics = summary(selected.results)}
  {@const manifest = selected.manifest}
  {@const status = selected.trainingError ? "Training error" : runStatus(selected, report.compute)}
  <button class="text-button mt-2" onclick={closeDetail}>← All experiments</button>
  <header class="page-head">
    <div>
      <h1>{workloadNames[manifest.workload]} experiment</h1>
      {#if manifest.label}<p class="break-words">{manifest.label}</p>{/if}
      <p class="break-all font-mono text-sm muted">{manifest.id}</p>
      <p class="flex flex-wrap items-center gap-2">
        <span class="badge {statusTone(status)}">{status}</span>
        <span class="badge" class:indigo={manifest.phase === "eval"}>{manifest.phase === "eval" ? "Eval" : "Train"} · Round {manifest.round}/{manifest.rounds}</span>
        {@render configBadges(manifest)}
        <strong>{runProgress(manifest, metrics.count)}</strong>
      </p>
    </div>
    {@render actions(selected)}
  </header>
  <div class="mb-4 flex flex-wrap items-center gap-2">
    <button id="copy-summary" class="text-sm" onclick={copySummary}>Copy Summary</button>
    <button id="export-json" class="text-sm" onclick={downloadExperiment}>Export JSON</button>
    {#if exportNotice?.id === manifest.id}
      <div class="notice-line text-sm muted" role="status"><span id="export-notice">{exportNotice.text}</span>
        <button class="text-button" onclick={() => { exportNotice = undefined; }}>Dismiss</button>
      </div>
    {/if}
  </div>
  {#if selected.trainingError && dismissedTrainingError !== `${manifest.id}:${selected.trainingError}`}
    <div class="notice notice-line error mb-4" role="alert">{selected.trainingError}
      <button class="text-button" onclick={() => { dismissedTrainingError = `${manifest.id}:${selected.trainingError}`; }}>Dismiss</button>
    </div>
  {/if}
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
      <p class="empty"><span class:loading={status === "Active"}>Waiting for results.</span></p>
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
      <!-- svelte-ignore a11y_no_noninteractive_tabindex (Keyboard users can scroll seed results.) -->
      <div class="table-scroll" role="region" aria-label="Results by seed range" tabindex="0">
        <table aria-label="Experiment results">
          <thead><tr><th scope="col">Seed range</th><th scope="col">Peer</th>
            {#each gameplayStats(metrics, manifest.workload) as [label]}
              <th scope="col">{label}</th>
            {/each}
            <th scope="col">Digest</th></tr></thead>
          <tbody>
            {#each selected.results.toSorted((a, b) => a.chunk_index - b.chunk_index) as result (result.chunk_index)}
              {@const seeds = seedRange(manifest, result.chunk_index)}
              {@const stats = summary([result])}
              <tr>
                <td>
                  <button type="button" class="text-button" aria-label={`Inspect ${seeds.toLowerCase()}`}
                    onclick={() => { inspected = { manifest, chunk: result.chunk_index }; }}>{seeds}</button>
                </td>
                <td class="font-mono" title={result.peer_id}>{short(result.peer_id)}</td>
                {#each gameplayStats(stats, manifest.workload) as [, value]}
                  <td>{value}</td>
                {/each}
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
    <div><h1>Experiments</h1><p class="muted">Track self-play experiments</p></div>
    {#if report.canSign}
      <button id="new-experiment" class="primary" disabled={!canLaunch}
        onclick={openLaunch}>+ New Experiment</button>
    {/if}
  </header>
  <dl class="metric-grid">
    <div><dt>Swarm status</dt><dd><span id="source" class="badge {report.source === "live" ? "emerald" : "slate"}">{report.source === "live" ? "Live" : "Stale"}</span></dd></div>
    <div><dt>Active workers</dt><dd>{report.activeWorkers}</dd></div>
    <div><dt>Aggregate sims/s</dt><dd>{report.simsPerSec.toFixed(1)}</dd></div>
    <div><dt>Active / total experiments</dt><dd>{active} <span class="muted">/</span> {report.experiments.length}</dd></div>
  </dl>
  <div class="series-filters" role="group" aria-label="Experiment filters">
    <label class="gap-1 text-xs">Workload
      <select id="chart-workload" value={chartWorkload} class="py-1.5"
        onchange={(event) => { workloadFilter = event.currentTarget.value; }}>
        {#each Object.entries(workloadNames) as [value, name]}
          <option {value}>{name}</option>
        {/each}
      </select>
    </label>
    <label class="gap-1 text-xs">Ascension
      {#key ascensions.join(",")}
        <select id="chart-ascension" value={chartAscension} class="py-1.5"
          onchange={(event) => { ascensionChoices[chartWorkload] = Number(event.currentTarget.value); }}>
          {#each ascensions.length ? ascensions : [0] as level}
            <option value={level}>A{level}</option>
          {/each}
        </select>
      {/key}
    </label>
  </div>
  <section class="panel" aria-labelledby="series-title">
    <div class="panel-heading"><h2 id="series-title">Experiment series</h2><span class="muted text-sm">{groups.length} series</span></div>
    {#each seriesCards as { id, manifest, rounds, row } (id)}
      {@const controls = seriesLifecycleRuns(rounds)}
      {@const paused = controls.every(({ lifecycle }) => lifecycle.status === "paused")}
      {@const status = controls.length && paused ? "Paused" : row.status}
      {@const evaluation = latestEvaluation(rounds)}
      {@const evalStats = evaluation ? gameplayStats(summary(evaluation.evaluation.results), manifest.workload)
        .filter(([label]) => ["Win %", "Mean Floors", "Mean HP"].includes(label)) : []}
      {@const isOpen = expanded.has(id)}
      <article class="series-card" data-experiment-series={id}>
        <div class="series-heading">
          <button type="button" class="series-toggle" aria-expanded={isOpen} aria-controls={`rounds-${id}`}
            onclick={() => { if (isOpen) expanded.delete(id); else expanded.add(id); }}>
            <svg aria-hidden="true" width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5"><path d="m6 4 4 4-4 4" /></svg>
            <span class="min-w-0 break-words">
              <span class="block font-semibold">{manifest.label || "Series"}</span>
              <span class="muted block font-mono text-xs" title={id}>{shortExperiment(id)}</span>
            </span>
          </button>
          <div class="flex flex-wrap items-center gap-2">
            <span class="badge {statusTone(status)}">{status}</span>
            {@render configBadges(manifest)}
          </div>
          <div class="min-w-0">
            <p class="mb-1 text-xs muted">{row.roundsCompleted} / {row.roundsTotal} rounds trained</p>
            <progress class="series-progress" aria-label="Rounds trained" max={row.roundsTotal} value={row.roundsCompleted}></progress>
          </div>
          <p class="series-summary">
            {#if evalStats.length}
              Eval R{evaluation.round} · {evalStats.map(([label, value]) => `${label.replace(" %", "")} ${value}`).join(" · ")}
            {:else}
              {manifest.eval_runs ? "Awaiting eval results" : "Eval off"}
            {/if}
            {#each row.losses as [label, value]}
              <span>· {label} {value?.toFixed(4) ?? "—"}</span>
            {:else}
              <span>· No training loss yet</span>
            {/each}
          </p>
          {#if report.canSign && controls.length}
            <div class="series-actions" aria-label="Series actions">
              <button disabled={report.busy || report.initializing || updatingSeries} data-series-action={paused ? "resume" : "pause"}
                onclick={() => updateSeries(controls, paused ? "active" : "paused")}>{paused ? "Resume" : "Pause"}</button>
              <button class="danger" disabled={report.busy || report.initializing || updatingSeries} data-series-action="cancel"
                onclick={() => updateSeries(controls, "canceled")}>Cancel</button>
            </div>
          {/if}
        </div>
        <ul id={`rounds-${id}`} class="series-rounds" hidden={!isOpen}>
          {#if isOpen}
            {#each rounds as { round, run, evaluation } (round)}
              {#each [run, evaluation].filter(Boolean) as entry (entry.manifest.id)}
                {@const phase = entry.manifest.phase === "eval" ? "Eval" : "Train"}
                {@const status = entry.trainingError ? "Training error" : runStatus(entry, report.compute)}
                <li>
                  <button class="text-button round-link" data-experiment={entry.manifest.id}
                    onclick={() => openDetail(entry.manifest.id)}>
                    <span>Round {round} <span class="badge" class:indigo={phase === "Eval"}>{phase}</span></span>
                    <span class="muted text-xs">{runProgress(entry.manifest, summary(entry.results).count)}</span>
                    <span class="badge {statusTone(status)}">{status}</span>
                  </button>
                </li>
              {/each}
            {/each}
          {/if}
        </ul>
      </article>
    {:else}
      <div class="empty">
        {#if report.connecting}
          <p class="loading" role="status">Connecting to the swarm…</p>
        {:else if report.experiments.length}
          <p>No experiments match this workload and Ascension.</p>
        {:else}
          <p>No experiments yet</p>
          {#if report.canSign}
            <button class="primary mt-3" disabled={!canLaunch} onclick={openLaunch}>Launch an experiment</button>
          {:else}
            <p class="mt-1">Experiments will appear when their manifests sync.</p>
          {/if}
        {/if}
      </div>
    {/each}
  </section>
  <section class="panel" aria-labelledby="progress-title">
    <div class="panel-heading">
      <h2 id="progress-title">Progress Across Runs</h2>
      <div class="chart-filters">
        <label class="gap-1 text-xs">Source
          <select id="chart-source" value={chartSource} class="py-1.5"
            onchange={(event) => { sourceChoices[filterKey] = event.currentTarget.value; }}>
            <option value="eval">Held-out Eval</option>
            <option value="training">Training</option>
          </select>
        </label>
        <label class="gap-1 text-xs">X-axis
          <select id="chart-axis" bind:value={chartAxis} class="py-1.5">
            <option value="runs">Total Runs</option>
            <option value="elapsed">Elapsed Time</option>
          </select>
        </label>
        {@render metricControl("chart-metric", chartWorkload, overviewMetric,
          (event) => { overviewChoices[metricKey] = event.currentTarget.value; }, includeLoss)}
      </div>
    </div>
    {#if series.length}
      <LineChart label="Progress Across Runs" {series} metric={chartMetrics[overviewMetric]} linear
        xTitle={chartAxis === "elapsed" ? "Elapsed Time" : "Cumulative Runs"}
        xFormat={chartAxis === "elapsed" ? formatElapsed : undefined} />
    {:else}
      <p class="empty">{chartSource === "eval" ? "No completed held-out evaluations at this Ascension." : "No training results for this selection."}</p>
    {/if}
  </section>
  <section class="panel" aria-labelledby="comparison-title">
    <div class="panel-heading">
      <h2 id="comparison-title">Experiment Comparison</h2>
      <div class="flex flex-wrap gap-2">
        <button id="copy-comparison" class="text-sm" onclick={copyComparison} disabled={!comparison.rows.length}>Copy Markdown</button>
        <button id="export-comparison" class="text-sm" onclick={downloadComparison} disabled={!comparison.rows.length}>Export JSON</button>
      </div>
      {#if comparisonNotice?.key === filterKey}
        <div class="notice-line w-full text-sm muted" role="status">{comparisonNotice.text}
          <button class="text-button" onclick={() => { comparisonNotice = undefined; }}>Dismiss</button>
        </div>
      {/if}
    </div>
    {#if comparison.rows.length}
      <!-- svelte-ignore a11y_no_noninteractive_tabindex (Keyboard users can scroll the comparison table.) -->
      <div class="table-scroll" role="region" aria-label="Experiment Comparison table" tabindex="0">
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
{/if}

{#if inspected}
  <RunInspector {session} manifest={inspected.manifest} chunk={inspected.chunk} close={() => { inspected = undefined; }} />
{/if}

<dialog class="launch-dialog" bind:this={dialog} aria-labelledby="new-title"
  onclick={(event) => { if (event.target === dialog) dialog.close(); }}>
  <div class="launch-header"><h2 id="new-title">{workloadNames[workload]}</h2><button aria-label="Close new experiment" onclick={() => dialog.close()}>Close</button></div>
  {#key launchForm}
  <form id="experiment" onsubmit={launch} oninput={() => { launchError = ""; }}>
    <div class="launch-fields">
      <label class="col-span-2">Self-play workload
        <select id="self-play-workload" bind:value={workload} onchange={() => { startingChoice = undefined; }}>
          <option value="tactical_self_play">Tactical Self-Play</option>
          <option value="campaign_self_play">Full-Run Self-Play</option>
        </select>
      </label>
      {#if workload === "campaign_self_play"}
        <label>Character
          <select id="character" name="character" value="all">
            {#each Object.entries(characterBadges) as [key, { name }]}
              <option value={key}>{name}</option>
            {/each}
          </select>
        </label>
      {/if}
      {#key workload}
        <label>Runs per round<input id="runs" name="runs" type="number" min="1" max={maxChunks * batchSizes[workload]} value={defaultRuns[workload]} required /></label>
      {/key}
      <label>Ascension<input id="ascension" name="ascension" type="number" min="0" max="13" value="0" required /></label>
      <label>Rounds<input id="rounds" name="rounds" type="number" min="1" max="20" value="3" required /></label>
      <label>Simulations<input id="simulations" name="simulations" type="number" min="1" max="64" value="4" required /></label>
      <label class="col-span-2">Starting weights
        {#key availableModels.map(({ digest }) => digest).join(",")}
          <select id="starting" value={starting} onchange={(event) => { startingChoice = event.currentTarget.value; }}>
            <option value="fresh">Fresh random</option>
            {#if availableModels.length}
              <option value="latest">Continue from latest ({short(availableModels[0].digest)})</option>
              {#each availableModels as { digest, round } (digest)}
                <option value={digest}>Continue from {short(digest)} · Round {round}</option>
              {/each}
            {/if}
          </select>
        {/key}
      </label>
      {#key revision}
        <fieldset class="col-span-2 grid grid-cols-3 gap-2" disabled={Boolean(revision)}>
          <label>Width<input id="width" name="width" type="number" min="8" max="128" step="2" value={(revision ?? defaultArchitecture).width} required /></label>
          <label>Depth<input id="layers" name="layers" type="number" min="1" max="4" value={(revision ?? defaultArchitecture).layers} required /></label>
          <label>Heads<input id="heads" name="heads" type="number" min="1" max="8" value={(revision ?? defaultArchitecture).heads} required /></label>
        </fieldset>
      {/key}
      <label>Learning rate<input id="learning-rate" name="learning_rate" type="number" min="0.00001" max="0.1" step="any" value="0.003" required /></label>
      <label>Label <input id="experiment-label" name="label" placeholder="Optional" maxlength="48" /></label>
      {#key workload}
        <fieldset class="col-span-2 grid grid-cols-2 gap-2">
          <legend class="mb-2 text-sm font-semibold">Held-out Eval</legend>
          <label>Eval runs<input id="eval-runs" name="eval_runs" type="number" min="0" max="256" value={workload === "campaign_self_play" ? 8 : 16} required /></label>
          <label>Eval start seed<input id="eval-start-seed" name="eval_start_seed" type="number" min="0" max="9007199254740991" value="1000000" required /></label>
        </fieldset>
      {/key}
      <details class="col-span-2">
        <summary class="cursor-pointer text-sm muted">Advanced</summary>
        <div class="mt-3 grid gap-3">
          <label>Start seed<input id="seed" name="seed" type="number" min="0" max="9007199254740991" value="101" required /></label>
        </div>
      </details>
    </div>
    <div class="launch-footer">
      {#if launchError || report.error}
        <div class="notice-line error text-sm" role="alert">{launchError || report.error}
          <button type="button" class="text-button" onclick={() => { launchError = ""; session.dismissError(); }}>Dismiss</button>
        </div>
      {/if}
      <button id="launch" class="primary w-full" disabled={!canLaunch}>{report.busy ? "Launching…" : "Launch experiment"}</button>
    </div>
  </form>
  {/key}
</dialog>
