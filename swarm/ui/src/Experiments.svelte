<script>
  import LineChart from "./LineChart.svelte";
  import RunInspector from "./RunInspector.svelte";
  import { experimentExport, experimentMarkdown } from "./experiment_export.js";
  import { chartMetrics, convergenceData, metricsFor, progressData, runStatus, short, shortExperiment, summary, workloadNames } from "./metrics.js";

  let { report, session, detail, openDetail, closeDetail } = $props();
  let selected = $derived(report.experiments.find(({ manifest }) => manifest.id === detail));
  let inspected = $state();
  let workloadFilter = $state("");
  let chartWorkload = $derived(workloadFilter || report.experiments[0]?.manifest.workload || "combat");
  let overviewChoices = $state({});
  let detailChoices = $state({});
  let overviewMetric = $derived(overviewChoices[chartWorkload] ?? metricsFor(chartWorkload)[0]);
  let chart = $derived(progressData(report.experiments, chartWorkload, overviewMetric));
  let detailWorkload = $derived(selected?.manifest.workload);
  let detailMetric = $derived(detailChoices[detailWorkload] ?? metricsFor(detailWorkload)[0]);
  let convergence = $derived(convergenceData(selected?.results ?? [], detailMetric));
  let active = $derived(report.experiments.filter(({ manifest, lifecycle, results }) =>
    lifecycle.status === "active" && results.length < manifest.chunk_count).length);
  let dialog;
  let workload = $state("combat");
  let exportNotice = $state();
  const chunkSizes = { combat: 64, run: 16, tactical_self_play: 1 };

  function changeWorkload(event) {
    workload = event.currentTarget.value;
    event.currentTarget.form.elements.size.value = chunkSizes[workload];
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
    const href = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2) + "\n"], { type: "application/json" }));
    const link = document.createElement("a");
    link.href = href;
    link.download = `${workload}-${shortExperiment(id)}.json`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(href), 1000);
  }

  async function launch(event) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    const workload = fields.get("workload");
    const tactical = workload === "tactical_self_play" ? {
      model_revision: fields.get("model_revision").trim().toLowerCase(),
      simulations: Number(fields.get("simulations")),
    } : {};
    const published = await session.launch({
      workload, ...tactical, start_seed: Number(fields.get("seed")),
      chunk_size: Number(fields.get("size")), chunk_count: Number(fields.get("count")),
    });
    if (published) dialog.close();
  }
</script>

{#snippet metricControl(id, workload, value, onchange)}
  <label class="gap-1 text-xs">Metric
    <select {id} {value} {onchange} class="py-1.5 text-sm">
      {#each metricsFor(workload) as metric}
        <option value={metric}>{chartMetrics[metric].label}</option>
      {/each}
    </select>
  </label>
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

{#if selected}
  {@const metrics = summary(selected.results)}
  {@const manifest = selected.manifest}
  <button class="mb-4" onclick={closeDetail}>← All experiments</button>
  <header class="page-head">
    <div>
      <h1>{workloadNames[manifest.workload]} experiment</h1>
      <p class="break-all font-mono text-sm muted">{manifest.id}</p>
    </div>
    {@render actions(selected)}
  </header>
  <div class="mb-4 flex flex-wrap items-center gap-2">
    <button id="copy-summary" class="text-sm" onclick={copySummary}>Copy Summary</button>
    <button id="export-json" class="text-sm" onclick={downloadExperiment}>Export JSON</button>
    <span id="export-notice" class="muted text-sm" role="status">{exportNotice?.id === manifest.id ? exportNotice.text : ""}</span>
  </div>
  <dl class="metric-grid">
    <div><dt>Status</dt><dd>{runStatus(selected, report.compute)}</dd></div>
    <div><dt>Win rate</dt><dd>{metrics.win == null ? "—" : `${metrics.win.toFixed(1)}%`}</dd></div>
    <div><dt>Mean terminal HP</dt><dd>{metrics.meanHp?.toFixed(1) ?? "—"}</dd></div>
    <div><dt>Rollouts</dt><dd>{metrics.count}</dd></div>
  </dl>
  <section class="panel" aria-labelledby="convergence-title">
    <div class="panel-heading">
      <div>
        <h2 id="convergence-title">Per-Chunk Convergence</h2>
        <p class="muted">Cumulative across reported chunks in seed order.</p>
      </div>
      {@render metricControl("convergence-metric", detailWorkload, detailMetric,
        (event) => { detailChoices[detailWorkload] = event.currentTarget.value; })}
    </div>
    {#if selected.results.length}
      <LineChart label="Per-Chunk Convergence" labels={convergence.labels} series={convergence.series}
        metric={chartMetrics[detailMetric]} xTitle="Chunk #" />
    {:else}
      <p class="empty">Waiting for the first chunk.</p>
    {/if}
  </section>
  <section class="panel">
    <div class="panel-heading">
      <div>
        <h2>Chunks</h2>
        <p class="muted">{selected.results.length}/{manifest.chunk_count} reported · {selected.durableChunks.length}/{manifest.chunk_count} durable</p>
      </div>
      {#if manifest.model_revision}
        <span class="badge font-mono" title={manifest.model_revision}>Model {short(manifest.model_revision)}</span>
      {/if}
    </div>
    {#if selected.results.length}
      <div class="overflow-x-auto">
        <table aria-label="Experiment chunks">
          <thead><tr><th scope="col">Chunk</th><th scope="col">Seeds</th><th scope="col">Peer</th><th scope="col">Win rate</th>
            <th scope="col">Mean HP</th><th scope="col">Act II / III</th><th scope="col">Storage</th><th scope="col">Digest</th></tr></thead>
          <tbody>
            {#each selected.results.toSorted((a, b) => a.chunk_index - b.chunk_index) as result (result.chunk_index)}
              {@const start = manifest.start_seed + result.chunk_index * manifest.chunk_size}
              {@const stats = summary([result])}
              {@const durable = selected.durableChunks.includes(result.chunk_index)}
              <tr>
                <td>
                  <button type="button" class="text-button" aria-label={`Inspect seed ${start} from chunk ${result.chunk_index + 1}`}
                    onclick={() => { inspected = { manifest, chunk: result.chunk_index }; }}>Inspect</button>
                  <span class="muted ml-1">#{result.chunk_index + 1}</span>
                </td>
                <td>{start}–{start + (manifest.chunk_size - 1)}</td>
                <td class="font-mono" title={result.peer_id}>{short(result.peer_id)}</td>
                <td>{stats.win?.toFixed(1)}%</td><td>{stats.meanHp?.toFixed(1)}</td>
                <td>{manifest.workload === "run" ? `${stats.act_ii} / ${stats.act_iii}` : "—"}</td>
                <td><span class="badge" class:positive={durable}>{durable ? "Durable" : "Reported"}</span></td>
                <td class="font-mono" title={result.digest}>{short(result.digest)}</td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    {:else}
      <p class="empty">Chunk results will appear as workers report progress.</p>
    {/if}
  </section>
{:else}
  <header class="page-head">
    <div><h1>Experiments</h1><p class="muted">Track simulations and tactical self-play in this room.</p></div>
    {#if report.canSign}
      <button id="new-experiment" class="primary" disabled={!report.engineVersion || report.busy || report.initializing}
        onclick={() => dialog.showModal()}>+ New Experiment</button>
    {/if}
  </header>
  <dl class="metric-grid">
    <div><dt>Swarm status</dt><dd><span id="source" class="badge" class:positive={report.source === "live"}>{report.source === "live" ? "Live" : "Stale / store-only"}</span></dd></div>
    <div><dt>Active workers</dt><dd>{report.activeWorkers}</dd></div>
    <div><dt>Aggregate sims/s</dt><dd>{report.simsPerSec.toFixed(1)}</dd></div>
    <div><dt>Active / total experiments</dt><dd>{active} <span class="muted">/</span> {report.experiments.length}</dd></div>
  </dl>
  <section class="panel">
    <div class="panel-heading">
      <h2>Progress Across Runs</h2>
      <div class="grid grid-cols-2 gap-2">
        <label class="gap-1 text-xs">Workload
          <select id="chart-workload" value={chartWorkload} class="py-1.5 text-sm"
            onchange={(event) => { workloadFilter = event.currentTarget.value; }}>
            {#each Object.entries(workloadNames) as [value, name]}
              <option {value}>{name}</option>
            {/each}
          </select>
        </label>
        {@render metricControl("chart-metric", chartWorkload, overviewMetric,
          (event) => { overviewChoices[chartWorkload] = event.currentTarget.value; })}
      </div>
    </div>
    <LineChart label="Progress Across Runs" labels={chart.labels} series={chart.series}
      metric={chartMetrics[overviewMetric]} xTitle="Run / Round #" details={chart.details} />
  </section>
  <section class="panel">
    <div class="panel-heading"><h2>Experiment list</h2><span class="muted text-sm">{report.experiments.length} total</span></div>
    {#each [...report.experiments].reverse() as run (run.manifest.id)}
      {@const status = runStatus(run, report.compute)}
      {@const manifest = run.manifest}
      <article class="experiment-row">
        <div class="min-w-0">
          <button class="text-button" data-experiment={manifest.id}
            onclick={() => openDetail(manifest.id)}>{workloadNames[manifest.workload]} <span class="muted font-mono text-xs">{shortExperiment(manifest.id)}</span></button>
          <div class="mt-1 flex flex-wrap items-center gap-2">
            <span id={manifest.id === report.selectedId ? "lifecycle" : undefined} class="badge" class:positive={["Active", "Complete"].includes(status)}>{status}</span>
            {#if manifest.model_revision}
              <span class="muted font-mono text-xs" title={manifest.model_revision}>Model {short(manifest.model_revision)}</span>
            {/if}
          </div>
        </div>
        <div class="min-w-0">
          <div class="progress-track" role="img" aria-label={`${run.results.length} reported and ${run.durableChunks.length} durable of ${manifest.chunk_count} chunks`}>
            <span class="reported-fill" style:width={`${100 * run.results.length / manifest.chunk_count}%`}></span>
            <span class="durable-fill" style:width={`${100 * run.durableChunks.length / manifest.chunk_count}%`}></span>
          </div>
          <p class="mt-2 flex flex-wrap gap-x-3 text-xs muted">
            <span><i class="dot bg-indigo-400"></i>{run.results.length}/{manifest.chunk_count} reported</span>
            <span><i class="dot bg-emerald-400"></i>{run.durableChunks.length}/{manifest.chunk_count} durable</span>
          </p>
        </div>
        {@render actions(run)}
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
  <div class="panel-heading"><h2 id="new-title">New experiment</h2><button aria-label="Close new experiment" onclick={() => dialog.close()}>Close</button></div>
  <form id="experiment" class="form-grid" onsubmit={launch}>
    <label class="sm:col-span-2">Workload
      <select id="workload" name="workload" onchange={changeWorkload}>
        {#each Object.entries(workloadNames) as [value, name]}
          <option {value}>{name}</option>
        {/each}
      </select>
    </label>
    <label>First seed<input id="seed" name="seed" type="number" min="0" max="9007199254740991" value="101" required /></label>
    <label>Chunks<input id="count" name="count" type="number" min="1" max="1024" value="32" required /></label>
    <label>Rollouts per chunk<input id="size" name="size" type="number" min="1" max={workload === "tactical_self_play" ? 4 : 64} value="64" required /></label>
    {#if workload === "tactical_self_play"}
      <label>Search simulations<input id="simulations" name="simulations" type="number" min="1" max="64" value="4" required /></label>
      <label class="sm:col-span-2">Model revision<input id="model-revision" name="model_revision" pattern={"[0-9a-fA-F]{64}"} required /></label>
    {/if}
    {#if report.error}<p class="error sm:col-span-2" role="alert">{report.error}</p>{/if}
    <button id="launch" class="primary sm:col-span-2" disabled={!report.canSign || report.busy || report.initializing || !report.engineVersion}>Launch experiment</button>
  </form>
</dialog>
