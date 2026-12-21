<script>
  import { tick } from "svelte";
  import { SvelteSet } from "svelte/reactivity";
  import CharacterMark from "./CharacterMark.svelte";
  import ExperimentActivity from "./ExperimentActivity.svelte";
  import ExperimentDetail from "./ExperimentDetail.svelte";
  import ExperimentEmpty from "./ExperimentEmpty.svelte";
  import ExperimentPerformance from "./ExperimentPerformance.svelte";
  import { highlightedRuns, seriesResult, seriesWork } from "./experiment_research.js";
  import { finalPanelConflict } from "./experiment_launch.js";
  import ExperimentLaunch from "./ExperimentLaunch.svelte";
  import FinalPanelModal from "./FinalPanelModal.svelte";
  import { compatibleEvaluations, defaultEvaluationPair, evaluationRounds } from "./evaluation_pairs.js";
  import RunInspector from "./RunInspector.svelte";
  import { maxSeriesRounds } from "../../web/protocol.mjs";
  import { comparisonCells, comparisonColumns, comparisonJson, comparisonMarkdown, downloadJson } from "./experiment_export.js";
  import { ascensionsFor, comparisonData, evalAvailable, filterExperiments, groupSeries, metricsFor, overlayData,
    runProgress, runStatus, seriesLifecycleRuns, seriesPreset, shortExperiment, statusTone } from "./metrics.js";

  let { report, session, detail, openDetail, closeDetail, showCompute, showWorkers, showDiagnostics, showInsights } = $props();
  let selected = $derived(report.experiments.find(({ manifest }) => manifest.id === detail));
  let inspected = $state.raw();
  let paired = $state.raw();
  let finalModalSeriesId = $state();
  const allSeries = $derived(groupSeries(report.experiments));
  const finalModalSeries = $derived(allSeries.find(({ id }) => id === finalModalSeriesId));
  const evaluations = $derived(new Map(allSeries.map(({ id, rounds }) => [id, evaluationRounds(rounds)])));
  const eligible = $derived(new Set([...evaluations].filter(([, entries]) => defaultEvaluationPair(entries)).map(([id]) => id)));
  const pairedEntries = $derived.by(() => {
    if (!paired) return [];
    if (paired.panel === "final") {
      const group = allSeries.find(({ id }) => id === paired.series);
      return [group?.finalEvaluations?.baseline, group?.finalEvaluations?.candidate].filter(Boolean);
    }
    return evaluations.get(paired.series) ?? [];
  });
  const inspectedPair = $derived(inspected && pairFor(inspected.manifest.series_id, inspected.manifest.id));
  let ascensionChoice = $state();
  let ascensions = $derived(ascensionsFor(report.experiments));
  let chartAscension = $derived(ascensions.includes(ascensionChoice) ? ascensionChoice : ascensions[0] ?? 0);
  let filtered = $derived(filterExperiments(report.experiments, chartAscension));
  let groups = $derived(groupSeries(filtered));
  let sourceChoices = $state({});
  let filterKey = $derived(chartAscension);
  let chartSource = $derived(sourceChoices[filterKey] ?? (evalAvailable(groups) ? "eval" : "training"));
  let chartAxis = $state("runs");
  let overviewChoices = $state({});
  let overviewMetric = $derived(overviewChoices[chartSource] ?? metricsFor()[0]);
  let series = $derived(overlayData(groups, overviewMetric, chartSource, chartAxis));
  let comparisonContext = $derived({
    experiments: report.experiments,
    runtime: { engineVersion: report.engineVersion, rustWasmSha256: report.rustWasmSha256 },
  });
  let comparison = $derived(comparisonData(groups, chartAscension, report.compute, comparisonContext));
  let comparisonNotice = $state();
  let seriesCards = $derived(groups.map((group, index) => ({
    ...group, row: comparison.rows[index], result: seriesResult(group.rounds),
  })).reverse());
  let focusChoice = $state();
  let focused = $derived(seriesCards.find(({ id }) => id === focusChoice) ??
    seriesCards.find(({ row }) => ["Active", "Training", "Eval active"].includes(row.status)) ??
    seriesCards.find(({ row }) => ["Queued", "Eval queued", "Awaiting eval"].includes(row.status)) ?? seriesCards[0]);
  let highlights = $derived(focused ? highlightedRuns(focused.rounds) : []);
  let hasRuns = $derived(filtered.some(({ results }) => results.length));
  let comparisonOpen = $state(false);
  let overviewScroll = 0;
  let overviewTrigger;
  let backButton = $state();
  let detailSeries = $derived.by(() => {
    if (!selected) return;
    const { series_id, ascension } = selected.manifest;
    const [group] = groupSeries(report.experiments.filter(({ manifest }) => manifest.series_id === series_id));
    return { ...group, row: comparisonData([group], ascension, report.compute, comparisonContext).rows[0] };
  });
  let extensionError = $state();
  const expanded = new SvelteSet();
  let updatingSeries = $state(false);
  let canLaunch = $derived(report.canSign && report.engineVersion && !report.busy && !report.initializing);
  let launchDialog = $state();

  async function viewRound(id) {
    overviewScroll = window.scrollY;
    overviewTrigger = document.activeElement?.id;
    openDetail(id);
    await tick();
    window.scrollTo(0, 0);
    backButton?.focus({ preventScroll: true });
  }

  async function returnToOverview() {
    closeDetail();
    await tick();
    if (overviewTrigger) document.getElementById(overviewTrigger)?.focus({ preventScroll: true });
    window.scrollTo(0, overviewScroll);
  }

  function openReplay(manifest, chunk) {
    inspected = { manifest, chunk };
  }

  function pairFor(series, anchorId) {
    const entries = evaluations.get(series) ?? [];
    const anchor = entries.find(({ manifest }) => manifest.id === anchorId);
    if (anchorId && !anchor) return;
    return defaultEvaluationPair(entries, anchor);
  }

  function compareRounds(series, anchor, initialRun) {
    const initial = pairFor(series, anchor);
    if (!initial) return;
    paired = { series, panel: "development", initial, initialRun, title: allSeries.find(({ id }) => id === series)?.label };
    if (initialRun) inspected = undefined;
  }

  function openFinalPaired(seriesId) {
    const group = allSeries.find(({ id }) => id === seriesId);
    const baseline = group?.finalEvaluations?.baseline;
    const candidate = group?.finalEvaluations?.candidate;
    const finalPanel = report.finalPanels?.[seriesId] ?? null;
    if (finalPanelConflict(finalPanel, baseline, candidate) || report.finalConflicts?.[seriesId]) return;
    if (!baseline || !candidate || !compatibleEvaluations(baseline, candidate)) return;
    finalModalSeriesId = undefined;
    paired = {
      series: seriesId,
      panel: "final",
      finalPanel,
      initial: [baseline, candidate],
      title: group.label,
    };
  }

  function finalPanelButtonLabel(group) {
    const rec = report.finalPanels?.[group.id];
    const base = group.finalEvaluations?.baseline;
    const cand = group.finalEvaluations?.candidate;
    if (finalPanelConflict(rec, base, cand) || report.finalConflicts?.[group.id]) return "Final conflict";
    if (base && cand && compatibleEvaluations(base, cand)) return "Final report";
    if (rec?.comparison || base || cand) return "Final running";
    if (rec?.panel) return "Final reserved";
    return "Final panel";
  }

  function closePaired() {
    if (paired.initialRun) inspected = paired.initialRun;
    paired = undefined;
  }

  function focusSection(id, block = "start") {
    const target = document.getElementById(id);
    target?.scrollIntoView({ block });
    target?.focus({ preventScroll: true });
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

  function canExtend({ rounds, row }) {
    return report.canSign && row.status === "Complete" && row.roundsTotal < maxSeriesRounds &&
      rounds.every(({ run, evaluation }) => run?.lifecycle.status !== "canceled" &&
        (!run?.manifest.eval_runs || (evaluation && evaluation.lifecycle.status !== "canceled" &&
          evaluation.results.length === evaluation.manifest.chunk_count)));
  }

  async function addRounds(event, seriesId) {
    event.preventDefault();
    extensionError = undefined;
    const rounds = event.currentTarget.elements.extraRounds.valueAsNumber;
    try {
      await session.extendSeries(seriesId, rounds);
    } catch (reason) {
      extensionError = { seriesId, message: reason.message };
    }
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
    downloadJson(`campaign_self_play-a${chartAscension}-comparison.json`, comparisonJson(comparison));
  }

</script>

{#snippet actions(run)}
  {@const id = run.manifest.id}
  {@const selectedRun = id === report.selectedId}
  {@const enabled = !report.busy && !report.initializing}
  {#if report.canSign && run.results.length < run.manifest.chunk_count && run.lifecycle.status !== "canceled"}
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

{#snippet addRoundsControl(seriesId, roundsTotal)}
  <div>
    <form class="flex flex-wrap items-center gap-2" data-extend-series={seriesId} onsubmit={(event) => addRounds(event, seriesId)}>
      <input name="extraRounds" type="number" aria-label="Additional rounds" class="w-18"
        min="1" max={maxSeriesRounds - roundsTotal} value={Math.min(5, maxSeriesRounds - roundsTotal)} required />
      <button disabled={!canLaunch}>+ Add Rounds</button>
    </form>
    {#if extensionError?.seriesId === seriesId}
      <p class="error mt-1 text-sm" role="alert">{extensionError.message}</p>
    {/if}
  </div>
{/snippet}

{#if selected}
  {#key selected.manifest.id}
    <ExperimentDetail run={selected} {report} inspect={openReplay} {showInsights}
      compare={pairFor(selected.manifest.series_id, selected.manifest.id) ?
        () => compareRounds(selected.manifest.series_id, selected.manifest.id) : undefined}>
      {#snippet back()}
        <button class="text-button mt-2" bind:this={backButton} onclick={returnToOverview}>← All experiments</button>
      {/snippet}
      {#snippet administration()}
        {@render actions(selected)}
        {#if detailSeries && canExtend(detailSeries)}
          {@render addRoundsControl(detailSeries.id, detailSeries.row.roundsTotal)}
        {/if}
      {/snippet}
    </ExperimentDetail>
  {/key}
{:else}
  <header class="page-head">
    <h1>Experiments</h1>
    {#if seriesCards.length}
      <div class="overview-controls">
        {#key ascensions.join(",")}
          <label class="text-xs">Ascension
            <select id="chart-ascension" value={chartAscension}
              onchange={(event) => { ascensionChoice = Number(event.currentTarget.value); }}>
              {#each ascensions as level}<option value={level}>{level}</option>{/each}
            </select>
          </label>
        {/key}
        {#if finalModalSeries}
  <FinalPanelModal series={finalModalSeries} {report} {session} {openFinalPaired}
    close={() => { finalModalSeriesId = undefined; }} />
{/if}

{#if report.canSign}
          <button id="new-experiment" class="primary" disabled={!canLaunch}
            onclick={() => launchDialog.open()}>New experiment <span aria-hidden="true">+</span></button>
        {/if}
      </div>
    {/if}
  </header>
  {#if !focused}
    <ExperimentEmpty {report} {canLaunch} launch={() => launchDialog.open()} {showCompute} />
  {:else}
    <div class="research-overview" class:has-performance={hasRuns}>
      {#snippet activity()}
        <ExperimentActivity group={focused} {report} {showCompute} {showWorkers} openDetail={viewRound}
          {highlights} inspect={openReplay} {showInsights}
          showComparison={async () => {
            comparisonOpen = true;
            await tick();
            focusSection("comparison-title");
          }} />
      {/snippet}
      {#if focused.row.status !== "Complete"}{@render activity()}{/if}
      {#if hasRuns}
        <ExperimentPerformance {series} {chartSource} {chartAxis} metric={overviewMetric} focus={focused.id}
          showRuns={highlights.length && focused.row.status === "Complete" ? () => focusSection("featured-runs") : undefined}
          compareRounds={(id) => eligible.has(id) ? () => compareRounds(id) : undefined}
          changeFocus={(id) => { focusChoice = id; }}
          changeSource={(source) => { sourceChoices[filterKey] = source; }}
          changeAxis={(axis) => { chartAxis = axis; }}
          changeMetric={(metric) => { overviewChoices[chartSource] = metric; }} />
      {/if}
      {#if focused.row.status === "Complete"}{@render activity()}{/if}
    </div>
    <section class="panel series-log" aria-labelledby="series-title">
      <div class="panel-heading">
        <h2 id="series-title">Experiment notebook</h2>
        <span class="muted text-sm">{seriesCards.length} series</span>
      </div>
      {#each seriesCards as group (group.id)}
        {@const { id, manifest, rounds, row, result, title } = group}
        {@const controls = seriesLifecycleRuns(rounds)}
        {@const paused = controls.length > 0 && controls.every(({ lifecycle }) => lifecycle.status === "paused")}
        {@const work = seriesWork(group, report.trainingManifestId)}
        {@const status = paused ? "Paused" : work.status}
        {@const isOpen = expanded.has(id)}
        <article class="notebook-series" data-experiment-series={id}>
          <div class="notebook-row">
            <div class="notebook-identity">
              <CharacterMark character={manifest.character} size={25} />
              <div class="min-w-0">
                <h3>{title}</h3>
                <p class="muted text-xs break-words">
                  {manifest.label ? seriesPreset(manifest) : `Round ${work.round} of ${row.roundsTotal}`}{group.label !== title ? ` · ${shortExperiment(id)}` : ""}
                </p>
              </div>
            </div>
            <div class="notebook-result">
              <span class="badge {statusTone(status === "Running" ? "Active" : status)}">{status === "Complete" ? "Completed" : status}</span>
              {#if result}
                <p><strong>{result.meanFloors?.toFixed(1)}</strong> mean floors <span class="muted">· {result.entry.manifest.phase === "eval" ? "Eval" : "Training"} R{result.entry.manifest.round}</span></p>
              {:else}
                <p class="muted">{work.phase} · {work.completed}/{work.total} runs</p>
              {/if}
            </div>
            <div class="notebook-links">
              {#if eligible.has(id)}
                <button type="button" class="text-button accent-text" data-compare-rounds={id}
                  onclick={() => compareRounds(id)}>Compare rounds</button>
              {/if}
              {#if report.canSign || report.finalPanels?.[id] || group.finalEvaluations?.baseline || group.finalEvaluations?.candidate}
                <button type="button" class="text-button" data-final-panel={id}
                  onclick={() => { finalModalSeriesId = id; }}>{finalPanelButtonLabel(group)}</button>
              {/if}
              {#if seriesCards.length > 1}
                <button type="button" class="text-button" aria-pressed={focused.id === id}
                  onclick={() => { focusChoice = id; focusSection("activity-title", "center"); }}>
                  {focused.id === id ? "In focus" : "Focus"}
                </button>
              {/if}
              <button type="button" class="text-button" aria-expanded={isOpen} aria-controls={`rounds-${id}`}
                onclick={() => { if (isOpen) expanded.delete(id); else expanded.add(id); }}>
                Rounds <span aria-hidden="true">{isOpen ? "⌃" : "⌄"}</span>
              </button>
              <button type="button" class="text-button accent-text" id={`details-${id}`}
                onclick={() => viewRound(work.entry.manifest.id)}>Details →</button>
            </div>
          </div>
          {#if (report.canSign && controls.length) || canExtend(group)}
            <div class="notebook-actions" aria-label="Series actions">
              {#if report.canSign && controls.length}
                <button disabled={report.busy || report.initializing || updatingSeries} data-series-action={paused ? "resume" : "pause"}
                  onclick={() => updateSeries(controls, paused ? "active" : "paused")}>{paused ? "Resume" : "Pause"}</button>
                <button class="danger" disabled={report.busy || report.initializing || updatingSeries} data-series-action="cancel"
                  onclick={() => updateSeries(controls, "canceled")}>Cancel</button>
              {/if}
              {#if canExtend(group)}{@render addRoundsControl(id, row.roundsTotal)}{/if}
            </div>
          {/if}
          <ul id={`rounds-${id}`} class="series-rounds" hidden={!isOpen}>
            {#if isOpen}
              {#each rounds as { round, run, evaluation } (round)}
                {#each [run, evaluation].filter(Boolean) as entry (entry.manifest.id)}
                  {@const evalPhase = entry.manifest.phase === "eval"}
                  {@const roundStatus = entry.trainingError ? "Training error" : runStatus(entry, report.compute)}
                  <li>
                    <button class="text-button round-link" id={`round-${entry.manifest.id}`} data-experiment={entry.manifest.id}
                      onclick={() => viewRound(entry.manifest.id)}>
                      <span>Round {round} <span class="badge" class:indigo={evalPhase}>{evalPhase ? "Dev eval" : "Training"}</span></span>
                      <span class="muted text-xs">{runProgress(entry.manifest, entry.results.length)}</span>
                      <span class="badge {statusTone(roundStatus)}">{roundStatus}</span>
                    </button>
                  </li>
                {/each}
              {/each}
              {#each [group.finalEvaluations?.baseline, group.finalEvaluations?.candidate].filter(Boolean) as entry (entry.manifest.id)}
                {@const finalStatus = runStatus(entry, report.compute)}
                <li>
                  <button class="text-button round-link" id={`round-${entry.manifest.id}`} data-experiment={entry.manifest.id}
                    onclick={() => viewRound(entry.manifest.id)}>
                    <span>Final panel <span class="badge indigo">{entry.manifest.eval_role === "baseline" ? "Final · Baseline" : "Final · Candidate"}</span></span>
                    <span class="muted text-xs">{runProgress(entry.manifest, entry.results.length)}</span>
                    <span class="badge {statusTone(finalStatus)}">{finalStatus}</span>
                  </button>
                </li>
              {/each}
            {/if}
          </ul>
        </article>
      {/each}
    </section>
  <details class="panel comparison" bind:open={comparisonOpen}>
    <summary id="comparison-title">Experiment comparison <span class="muted text-sm">{seriesCards.length} series · Markdown and JSON</span></summary>
    {#if comparisonOpen}
    <div class="panel-heading">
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
                    onclick={() => viewRound(row.latestRound)}>{row.label}</button>
                </th>
                {#each comparisonCells(row).slice(1) as cell}
                  <td>{#each [cell].flat() as line}<div>{line}</div>{/each}</td>
                {/each}
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {/if}
    {/if}
  </details>
  {/if}
{/if}

{#if paired}
  {#await import("./PairedEvaluation.svelte")}
    <p role="status" class="muted">Opening paired evaluation…</p>
  {:then { default: PairedEvaluation }}
    <PairedEvaluation {session} {showDiagnostics} entries={pairedEntries} initial={paired.initial} initialRun={paired.initialRun}
      panel={paired.panel ?? "development"} finalPanel={paired.finalPanel ?? null}
      title={paired.title} close={closePaired} />
  {:catch}
    <p role="alert">Paired evaluation could not be opened. <button onclick={closePaired}>Back</button></p>
  {/await}
{/if}

{#if inspected}
  {#key inspected}
    <RunInspector {session} {showDiagnostics} manifest={inspected.manifest} chunk={inspected.chunk} initialTrace={inspected.trace}
      initialStep={inspected.step} close={() => { inspected = undefined; }}
      compare={inspectedPair ? (position) => compareRounds(inspected.manifest.series_id, inspected.manifest.id, {
        ...inspected, ...position, seed: inspected.manifest.start_seed + inspected.chunk,
      }) : undefined} />
  {/key}
{/if}

{#if finalModalSeries}
  <FinalPanelModal series={finalModalSeries} {report} {session} {openFinalPaired}
    close={() => { finalModalSeriesId = undefined; }} />
{/if}

{#if report.canSign}
  <ExperimentLaunch bind:this={launchDialog} {report} {session} {canLaunch}
    launched={(ascension) => { ascensionChoice = ascension; }} />
{/if}

<style>
  .overview-controls { display: flex; align-items: end; flex-wrap: wrap; gap: .7rem; }
  .overview-controls label { gap: .2rem; }
  .overview-controls select { min-width: 6rem; }
  .research-overview { display: grid; gap: var(--section-gap); margin-bottom: var(--section-gap); }
  .research-overview > :global(.panel) { margin-bottom: 0; }
  @media (min-width: 1000px) {
    .research-overview.has-performance { grid-template-columns: minmax(0, 1.65fr) minmax(0, 1fr); align-items: start; }
    .research-overview :global(.performance) { grid-area: 1 / 1; }
    .research-overview.has-performance :global(.activity) { grid-area: 1 / 2; }
  }
  .notebook-series + .notebook-series, .notebook-series:first-of-type { border-top: 1px solid var(--border); }
  .notebook-row { display: grid; gap: .5rem 1rem; padding: .85rem clamp(.9rem, 2vw, 1.3rem) .45rem; align-items: center; }
  .notebook-identity { display: flex; align-items: center; gap: .65rem; }
  .notebook-identity :global(svg) { flex: none; }
  .notebook-identity h3 { font: 400 clamp(1.12rem, 2vw, 1.35rem)/1.2 var(--serif); overflow-wrap: anywhere; }
  .notebook-result { display: flex; align-items: center; flex-wrap: wrap; gap: .45rem .65rem; font-size: .82rem; }
  .notebook-actions, .notebook-links { display: flex; flex-wrap: wrap; align-items: center; gap: .45rem .8rem; }
  .notebook-actions { padding: 0 clamp(.9rem, 2vw, 1.3rem) .8rem; }
  .notebook-links [aria-pressed="true"] { color: var(--accent); }
  .comparison summary { padding: .9rem clamp(.9rem, 2vw, 1.3rem); cursor: pointer; font: 400 1.25rem/1.4 var(--serif); }
  .comparison summary span { margin-left: .5rem; font-family: var(--sans); }
  @media (min-width: 850px) {
    .notebook-row { grid-template-columns: minmax(12rem, 1.15fr) minmax(10rem, 1fr) auto; }
    .notebook-links { justify-content: end; }
  }
</style>
