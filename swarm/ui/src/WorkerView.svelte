<script>
  import LineChart from "./LineChart.svelte";
  import { formatThroughput, rate, shortExperiment, throughputData, workloadName } from "./metrics.js";

  let { report, session, samples, connectionStatus, lockedMessage, screensaverControls, maxSlots, count = $bindable() } = $props();
  let changingSlots = $state(false);
  let device = $derived(report.compute.find(({ peerId }) => peerId === report.peerId));
  let deviceRate = $derived(device ? rate(device) : 0);
  let activeWork = $derived(report.experiments.filter(({ manifest, lifecycle }) =>
    lifecycle.status === "active" && report.slots?.some(({ manifestId }) => manifestId === manifest.id)));
  let chart = $derived.by(() => {
    const { labels, series } = throughputData(samples.map(({ at, aggregate, peers }) =>
      ({ at, aggregate, peers: { [report.peerId]: peers[report.peerId] ?? 0 } })));
    return { labels, series: [
      { ...series[0], label: "Swarm Total" },
      ...series.slice(1).map((line) => ({ ...line, label: "This Device" })),
    ] };
  });

  const settings = new URL("/", location.origin);
  settings.search = location.search;
  settings.searchParams.delete("mode");
  settings.searchParams.delete("invite");
  settings.searchParams.set("manual", "1");

  async function changeSlots(event) {
    count = Number(event.currentTarget.value);
    if (!report.workers) return;
    changingSlots = true;
    try {
      await session.stop();
      await session.start(count);
    } finally {
      changingSlots = false;
    }
  }

  async function pause() {
    changingSlots = true;
    try {
      await session.stop();
    } finally {
      changingSlots = false;
    }
  }
</script>

<main id="contributor-view" class="mx-auto w-full max-w-4xl px-4 pb-10 sm:px-7">
  <header class="page-head">
    <div><p class="muted">Spire Swarm</p><h1>Contributor</h1></div>
    {@render connectionStatus()}
  </header>

  {#if report.locked}
    <section class="panel padded" role="alert">
      <p id="status">{lockedMessage}</p>
      <a class="mt-3 inline-block underline" href={settings.href}>Open Settings</a>
    </section>
  {:else}
    <dl class="panel padded grid grid-cols-2 gap-4 sm:grid-cols-3">
      <div><dt>This Device sims/s</dt><dd class="text-xl tabular-nums">{formatThroughput(deviceRate)}</dd></div>
      <div><dt>Swarm Total sims/s</dt><dd class="text-xl tabular-nums">{formatThroughput(report.simsPerSec)}</dd></div>
      <div>
        <dt>Runs / Chunks Contributed</dt>
        <dd id="contribution-totals" class="text-xl tabular-nums">{report.contributedRuns} / {report.chunkCounts[report.peerId] ?? 0}</dd>
        <dd class="muted text-sm">This session</dd>
      </div>
    </dl>

    <section class="panel padded">
      <div class="panel-heading">
        <div>
          <h2>Browser compute</h2>
          <p id="status" class="muted" role="status">{report.error || (report.initializing || changingSlots
            ? "Starting worker slots…" : report.workers ? "Contributing to the swarm" : "Compute is paused")}</p>
        </div>
      </div>
      <div class="flex flex-wrap items-end gap-3">
        <label>Worker slots
          <select id="worker-count" value={count} onchange={changeSlots}
            disabled={!report.joined || report.busy || report.initializing || changingSlots}>
            {#each Array.from({ length: maxSlots }, (_, index) => index + 1) as slots}
              <option value={slots}>{slots}</option>
            {/each}
          </select>
        </label>
        {#if report.workers}
          <button id="stop-contributing" disabled={changingSlots || report.initializing} onclick={pause}>Pause Contributing</button>
        {:else}
          <button id="start-contributing" class="primary" disabled={!report.joined || report.busy || report.initializing || changingSlots}
            onclick={() => session.start(count)}>Resume Contributing</button>
        {/if}
      </div>
      {@render screensaverControls()}
    </section>

    <section class="panel">
      <div class="panel-heading"><div><h2>Throughput <span class="muted">(sims/s)</span></h2><p class="muted">60-second rolling rate</p></div></div>
      <LineChart label="This device and swarm simulation throughput" labels={chart.labels} series={chart.series} />
    </section>

    <div class="grid gap-x-4 sm:grid-cols-2">
      <section class="panel padded">
        <div class="panel-heading"><h2>Worker slots</h2></div>
        {#if report.chunkWarning}<p class="muted" role="status">{report.chunkWarning}</p>{/if}
        <ul class="divide-y divide-slate-800">
          {#each report.slots ?? [] as slot, index}
            <li class="flex flex-wrap justify-between gap-2 py-2">
              <span>Slot {index + 1}</span><span class="muted">{slot.status} · {formatThroughput(slot.rate)} sims/s</span>
            </li>
          {:else}
            <li class="muted">No local slots are running.</li>
          {/each}
        </ul>
      </section>
      <section class="panel padded">
        <div class="panel-heading"><h2>Active experiments</h2></div>
        <ul class="divide-y divide-slate-800">
          {#each activeWork as { manifest, results } (manifest.id)}
            <li class="py-2">
              <p class="break-words">{manifest.label || shortExperiment(manifest.series_id)}</p>
              <p class="muted text-sm">{workloadName} · Round {manifest.round}/{manifest.rounds}
                {manifest.phase === "eval" ? " · Evaluation" : ""}</p>
              <p class="muted text-sm">{results.length}/{manifest.chunk_count} chunks complete</p>
            </li>
          {:else}
            <li class="muted">No experiments assigned to this device.</li>
          {/each}
        </ul>
      </section>
    </div>
  {/if}
</main>
