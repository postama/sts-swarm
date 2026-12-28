<script>
  import { onMount, untrack } from "svelte";
  import { characterBadges } from "./entity_meta.js";
  import {
    compatibleEvaluations, pairedEvaluationReport, pairedReportFilename,
    pairedReportJson, pairedReportMarkdown,
  } from "./evaluation_pairs.js";
  import { downloadJson } from "./experiment_export.js";
  import { runProgress, runStatus, short, statusTone } from "./metrics.js";

  let { series, report, session, openFinalPaired, close } = $props();
  let dialog;
  let submitting = $state(false);
  let formError = $state("");
  let exportNotice = $state("");

  const record = $derived(report.finalPanels?.[series.id] ?? null);
  const comparison = $derived(record?.comparison ?? null);
  const baselineEntry = $derived(series.finalEvaluations?.baseline ?? null);
  const candidateEntry = $derived(series.finalEvaluations?.candidate ?? null);
  const hasFinalManifests = $derived(Boolean(baselineEntry || candidateEntry));
  const frozen = $derived(Boolean(comparison || hasFinalManifests));
  let checkpoints = $state([]);
  let inspecting = $state(true);
  let liveCoverage = $state({ status: "checking", ancestryComplete: false });
  let liveIssue = $state(null);

  let startSeed = $state(untrack(() => 2_000_000));
  let evalRuns = $state(untrack(() => series.manifest.eval_runs || 8));
  let simulations = $state(untrack(() => series.manifest.simulations ?? 4));
  let character = $state(untrack(() => series.manifest.character ?? "all"));
  let ascension = $state(untrack(() => series.manifest.ascension ?? 0));

  let baselineRevision = $state("");
  let candidateRevision = $state("");

  $effect(() => {
    if (!baselineRevision && checkpoints.length) baselineRevision = checkpoints[0].model_revision;
    if (!candidateRevision && checkpoints.length > 1) candidateRevision = checkpoints.at(-1).model_revision;
  });

  const draftPanel = $derived({
    start_seed: Number(startSeed),
    eval_runs: Number(evalRuns),
    simulations: Number(simulations),
    character,
    ascension: Number(ascension),
  });

  const activePanel = $derived(record?.panel ?? (baselineEntry ? {
    start_seed: baselineEntry.manifest.eval_start_seed,
    eval_runs: baselineEntry.manifest.eval_runs,
    simulations: baselineEntry.manifest.simulations,
    character: baselineEntry.manifest.character,
    ascension: baselineEntry.manifest.ascension,
  } : null));

  $effect(() => {
    const panel = record?.panel ?? draftPanel;
    const options = {
      panel,
      learnedModels: report.learnedModels,
      checkpoints: { baseline: baselineRevision || undefined, candidate: candidateRevision || undefined },
      record,
    };
    let current = true;
    inspecting = true;
    liveCoverage = { status: "checking", ancestryComplete: false };
    void session.inspectFinalPanel(series.id, options).then((result) => {
      if (!current) return;
      checkpoints = result.checkpoints ?? [];
      if (!baselineRevision && checkpoints.length) baselineRevision = checkpoints[0].model_revision;
      if (!candidateRevision && checkpoints.length > 1) candidateRevision = checkpoints.at(-1).model_revision;
      if (!record && !startSeedInitialized) {
        startSeed = result.suggestedStartSeed;
        startSeedInitialized = true;
      }
      liveCoverage = result.coverage;
      liveIssue = result.issue;
      inspecting = false;
    }).catch(() => {
      if (current) {
        liveCoverage = { status: "unknown", ancestryComplete: false };
        inspecting = false;
      }
    });
    return () => { current = false; };
  });
  let startSeedInitialized = false;

  const ancestryStatus = $derived(
    comparison?.ancestry?.status ?? (frozen ? "unknown" : liveCoverage?.status ?? "unknown"),
  );
  const ancestryComplete = $derived(
    comparison?.ancestry?.complete ?? (frozen ? false : liveCoverage?.ancestryComplete ?? false),
  );

  const conflictError = $derived(report.finalConflicts?.[series.id] ?? null);
  const finalReady = $derived(Boolean(
    !conflictError && baselineEntry && candidateEntry && compatibleEvaluations(baselineEntry, candidateEntry),
  ));
  const finalReport = $derived(
    finalReady ? pairedEvaluationReport(baselineEntry, candidateEntry, { finalPanel: record }) : null,
  );

  onMount(() => dialog.showModal());

  function dismiss(event) {
    event?.preventDefault();
    if (!submitting) close();
  }

  async function reserve(event) {
    event.preventDefault();
    if (submitting || frozen) return;
    formError = "";
    const problem = liveIssue;
    if (problem) {
      formError = problem[1];
      return;
    }
    submitting = true;
    try {
      await session.reserveFinalPanel(series.id, draftPanel);
    } catch (reason) {
      formError = reason.message;
    } finally {
      submitting = false;
    }
  }

  async function startComparison(event) {
    event.preventDefault();
    if (submitting || frozen || !record) return;
    formError = "";
    submitting = true;
    try {
      await session.startFinalComparison(series.id, { baselineRevision, candidateRevision });
    } catch (reason) {
      formError = reason.message;
    } finally {
      submitting = false;
    }
  }

  async function copyFinalReport() {
    if (!finalReport) return;
    try {
      await navigator.clipboard.writeText(pairedReportMarkdown(finalReport));
      exportNotice = "Final report copied.";
    } catch {
      exportNotice = "Could not copy the final report. Check your clipboard permissions.";
    }
  }

  function downloadFinalReport() {
    if (!finalReport) return;
    downloadJson(pairedReportFilename(finalReport), pairedReportJson(finalReport));
  }

  const signed = (value, precision = 2) => {
    if (value == null) return "—";
    const number = Number(value.toFixed(precision));
    return `${number > 0 ? "+" : number < 0 ? "−" : ""}${Math.abs(number).toFixed(precision)}`;
  };
</script>

<dialog id="final-panel-modal" bind:this={dialog} aria-labelledby="final-panel-title" oncancel={dismiss}>
  <header class="modal-head">
    <div>
      <p class="kicker">Reserved held-out evaluation</p>
      <h2 id="final-panel-title">Final panel · {series.label}</h2>
    </div>
    <button type="button" disabled={submitting} onclick={() => dismiss()}>Close</button>
  </header>

  <div class="modal-body">
    {#if formError}
      <p id="final-panel-error" class="notice error" role="alert">{formError}</p>
    {/if}
    {#if conflictError}
      <p id="final-panel-conflict" class="notice error" role="alert">{conflictError}</p>
    {/if}

    {#if !record && !frozen}
      <p class="muted text-sm">
        Reserve a disjoint held-out seed range before running a single frozen baseline–candidate comparison.
        Routine round evaluations stay on the development panel.
      </p>
      <form id="reserve-final-form" class="final-form" onsubmit={reserve}>
        <label>Start seed
          <input id="final-start-seed" type="number" min="0" max={Number.MAX_SAFE_INTEGER} bind:value={startSeed} required />
        </label>
        <label>Runs
          <input id="final-eval-runs" type="number" min="1" max="256" bind:value={evalRuns} required />
        </label>
        <label>MCTS simulations
          <input id="final-simulations" type="number" min="1" max="64" bind:value={simulations} required />
        </label>
        <label>Character
          <select id="final-character" bind:value={character}>
            {#each Object.entries(characterBadges) as [key, { name }]}
              <option value={key}>{key === "all" ? "All four" : name}</option>
            {/each}
          </select>
        </label>
        <label>Ascension
          <input id="final-ascension" type="number" min="0" max="13" bind:value={ascension} required />
        </label>
        <div class="coverage-box col-span-full" data-final-coverage={inspecting ? "checking" : liveCoverage?.status}>
          {#if liveCoverage?.status === "disjoint"}
            <span class="badge emerald">Disjoint</span>
            <span>Seeds {draftPanel.start_seed}–{draftPanel.start_seed + draftPanel.eval_runs - 1} are disjoint from the development panel and all known training ranges.</span>
          {:else if liveCoverage?.status === "unknown"}
            <span class="badge amber">Unknown ancestry</span>
            <span>No known overlap, but checkpoint ancestry is incomplete. Known training and development ranges are still enforced.</span>
          {:else if liveCoverage?.status === "overlap"}
            <span class="badge rose">Overlap</span>
            <span>{liveIssue?.[1]}</span>
          {/if}
        </div>
        <div class="col-span-full flex justify-end gap-2">
          <button id="reserve-final-panel" class="primary" disabled={submitting || inspecting || !report.canSign || liveCoverage?.status === "overlap"}>
            {submitting ? "Reserving…" : "Reserve final panel"}
          </button>
        </div>
      </form>
    {:else}
      <section class="panel-summary" aria-label="Reserved panel settings">
        <h3>Reserved final panel settings</h3>
        <dl>
          <div>
            <dt>Seed range</dt>
            <dd data-final-seeds>{activePanel.start_seed}–{activePanel.start_seed + activePanel.eval_runs - 1} ({activePanel.eval_runs} runs)</dd>
          </div>
          <div>
            <dt>Settings</dt>
            <dd>{activePanel.simulations} sims · {activePanel.character === "all" ? "All characters" : characterBadges[activePanel.character]?.name} · Ascension {activePanel.ascension}</dd>
          </div>
          <div>
            <dt>Ancestry coverage</dt>
            <dd data-final-coverage={ancestryStatus}>
              <span class="badge {ancestryStatus === "disjoint" ? "emerald" : ancestryStatus === "overlap" ? "rose" : "amber"}">
                {ancestryStatus === "disjoint" ? "Disjoint" : ancestryStatus === "overlap" ? "Overlap" : "Unknown (incomplete ancestry)"}
              </span>
            </dd>
          </div>
        </dl>
      </section>

      {#if !frozen}
        <form id="freeze-final-form" class="final-form" onsubmit={startComparison}>
          <p class="muted text-sm col-span-full">
            Freeze the exact baseline and candidate checkpoints before scheduling. Once frozen, this comparison cannot be replaced.
          </p>
          {#if checkpoints.length < 2}
            <p class="muted text-sm col-span-full">At least two compatible checkpoints are needed to run a final comparison.</p>
          {:else}
            <label>Baseline checkpoint
              <select id="final-baseline" bind:value={baselineRevision}>
                {#each checkpoints as cp (cp.model_revision)}
                  <option value={cp.model_revision}>{cp.label}</option>
                {/each}
              </select>
            </label>
            <label>Candidate checkpoint
              <select id="final-candidate" bind:value={candidateRevision}>
                {#each checkpoints as cp (cp.model_revision)}
                  <option value={cp.model_revision}>{cp.label}</option>
                {/each}
              </select>
            </label>
            {#if liveCoverage?.status === "overlap"}
              <p class="notice error col-span-full" role="alert">
                {liveIssue?.[1]}
              </p>
            {:else if liveCoverage?.status === "unknown"}
              <p class="muted text-xs col-span-full" role="status">
                Ancestry coverage is unknown because at least one checkpoint’s ancestry is incomplete. Known training ranges are still checked and this status will be preserved in the final report.
              </p>
            {/if}
            <div class="col-span-full flex justify-end gap-2">
              <button id="start-final-comparison" class="primary"
                disabled={submitting || inspecting || !report.canSign || !baselineRevision || !candidateRevision || baselineRevision === candidateRevision || liveCoverage?.status === "overlap"}>
                {submitting ? "Freezing & scheduling…" : "Freeze checkpoints & run final comparison"}
              </button>
            </div>
          {/if}
        </form>
      {:else}
        <section class="panel-summary" aria-label="Frozen checkpoints">
          <h3>Frozen comparison checkpoints</h3>
          <dl>
            <div>
              <dt>Baseline</dt>
              <dd data-frozen-baseline={comparison?.baseline.model_revision ?? baselineEntry?.manifest.model_revision}>
                {comparison?.baseline.label ?? "Baseline"}
                <code class="font-mono text-xs">{short(comparison?.baseline.model_revision ?? baselineEntry?.manifest.model_revision)}</code>
              </dd>
            </div>
            <div>
              <dt>Candidate</dt>
              <dd data-frozen-candidate={comparison?.candidate.model_revision ?? candidateEntry?.manifest.model_revision}>
                {comparison?.candidate.label ?? "Candidate"}
                <code class="font-mono text-xs">{short(comparison?.candidate.model_revision ?? candidateEntry?.manifest.model_revision)}</code>
              </dd>
            </div>
          </dl>
          <div class="eval-progress">
            {#each [["Baseline", baselineEntry], ["Candidate", candidateEntry]] as [role, entry]}
              <div class="progress-row">
                <span>{role}</span>
                {#if entry}
                  {@const status = runStatus(entry, report.compute)}
                  <span class="muted text-xs">{runProgress(entry.manifest, entry.results.length)}</span>
                  <span class="badge {statusTone(status)}">{status}</span>
                {:else}
                  <span class="muted text-xs">Scheduling…</span>
                {/if}
              </div>
            {/each}
          </div>
        </section>

        {#if finalReport}
          <section class="panel-summary" aria-label="Final comparison summary">
            <h3>Final held-out result</h3>
            <p class="text-sm">
              Mean floors: <strong>{finalReport.overall.baselineMeanFloors?.toFixed(2)}</strong> → <strong>{finalReport.overall.comparisonMeanFloors?.toFixed(2)}</strong>
              (<strong>{signed(finalReport.overall.meanDelta)}</strong> floors ·
              {#if finalReport.overall.confidenceInterval.available}
                95% CI [{signed(finalReport.overall.confidenceInterval.lower)}, {signed(finalReport.overall.confidenceInterval.upper)}]
              {:else}
                95% CI unavailable
              {/if}
              · {finalReport.overall.pairs} matched pairs)
            </p>
            <div class="flex flex-wrap gap-2 mt-3">
              <button id="open-final-report" class="primary" onclick={() => openFinalPaired(series.id)}>Inspect final report</button>
              <button id="copy-final-report" onclick={copyFinalReport}>Copy Markdown</button>
              <button id="export-final-report" onclick={downloadFinalReport}>Export JSON</button>
            </div>
            {#if exportNotice}<p class="muted text-xs mt-2" role="status">{exportNotice}</p>{/if}
          </section>
        {/if}
      {/if}
    {/if}
  </div>
</dialog>

<style>
  dialog {
    inset: 0; width: min(100% - 2rem, 42rem); max-width: none; max-height: calc(100dvh - 2rem);
    margin: auto; padding: 0; background: var(--surface); color: var(--text);
    border: 1px solid var(--border); border-radius: var(--panel-radius);
  }
  dialog::backdrop { background: #0c1516a8; }
  .modal-head {
    display: flex; justify-content: space-between; align-items: start; gap: 1rem;
    padding: 1rem 1.25rem; border-bottom: 1px solid var(--border);
  }
  .modal-head h2 { font: 400 1.25rem/1.3 var(--serif); }
  .modal-body { display: grid; gap: 1rem; padding: 1rem 1.25rem 1.25rem; }
  .final-form { display: grid; grid-template-columns: repeat(auto-fit, minmax(11rem, 1fr)); gap: .8rem; }
  .coverage-box { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem; font-size: .82rem; }
  .panel-summary { border: 1px solid var(--border); border-radius: .5rem; padding: .85rem 1rem; }
  .panel-summary h3 { font-size: .9rem; font-weight: 600; margin-bottom: .5rem; }
  .panel-summary dl { display: grid; grid-template-columns: repeat(auto-fit, minmax(12rem, 1fr)); gap: .6rem 1rem; }
  .panel-summary dt { font-size: .75rem; color: var(--muted); }
  .panel-summary dd { font-size: .85rem; }
  .eval-progress { display: grid; gap: .45rem; margin-top: .75rem; padding-top: .75rem; border-top: 1px solid var(--border); }
  .progress-row { display: flex; align-items: center; justify-content: space-between; gap: .5rem; font-size: .84rem; }
</style>
