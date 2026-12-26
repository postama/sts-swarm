<script>
  import SlotRail from "./SlotRail.svelte";
  import { runRateLabel, runsPerMinute } from "./swarm_metrics.js";

  let { report, session, slots, count = $bindable(), contributor = false, screensaverControls } = $props();
  let changing = $state(false);
  let paused = $state(false);
  let running = $derived(report.slots?.filter(({ status }) => status === "Running").length ?? 0);
  let inFlight = $derived(report.inFlightJobs ?? running);
  let updateStatus = $derived(report.engineUpdate?.status ?? "idle");
  let local = $derived(report.compute.find(({ peerId }) => peerId === report.peerId));
  let rate = $derived(local ? runsPerMinute(local.slotSimsPerSec.reduce((total, rate) => total + rate, 0)) : null);
  let disabled = $derived(report.busy || report.initializing || changing || report.locked || report.clearingCache ||
    updateStatus !== "idle");

  async function stop(restart) {
    changing = true;
    try {
      await session.stop();
      paused = !restart;
      if (restart) await session.start(count);
    } finally {
      changing = false;
    }
  }
</script>

<section class="panel padded contribution" aria-labelledby="contribution-title">
  <h2 id="contribution-title">{contributor ? "Your contribution" : "This browser"}</h2>
  <p id="status" class="muted" role="status">
    {#if updateStatus === "draining"}
      Engine update · {inFlight} in-flight {inFlight === 1 ? "job" : "jobs"} remaining
    {:else if updateStatus === "reloading"}
      Reloading onto the updated engine…
    {:else}
      {report.error || (changing || report.initializing ? "Updating worker slots…" : report.workers
      ? running ? `${running} of ${report.workers} slots running` : `${report.workers} slots ready · waiting for work`
      : contributor && !report.joined ? "Waiting for a connection"
      : paused || contributor ? "Compute is paused" : "Compute is off")}
    {/if}
  </p>
  {#if report.workers || report.initializing}
    <div class="my-3"><SlotRail workers={report.slots?.length ?? report.workers} slots={report.slots} /></div>
  {/if}
  {#if report.workers || report.contributedRuns || contributor}
    <dl class="contribution-readout">
      <div><dt>Runs contributed</dt><dd id="contribution-totals">{report.contributedRuns}</dd></div>
      <div><dt>Runs/min</dt><dd>{runRateLabel(rate)}</dd></div>
    </dl>
    <p class="muted text-sm">{report.chunkCounts[report.peerId] ?? 0} recorded chunks this session · 60-second rate</p>
  {:else}
    <p class="muted my-3">Contributing uses this browser’s processing resources and may increase power use.</p>
  {/if}
  {#if report.controlFailed}
    {#if contributor}<button onclick={() => location.reload()}>Reload swarm</button>{/if}
  {:else}
    <div class="flex flex-wrap items-end gap-3 mt-4">
      <label>Worker slots
        <select id="worker-count" bind:value={count} disabled={disabled}>
          {#each Array.from({ length: slots.max }, (_, index) => index + 1) as available}
            <option value={available}>{available}{available === slots.suggested ? " · suggested" : ""}</option>
          {/each}
        </select>
      </label>
      {#if report.workers}
        {#if count !== report.workers}
          <button disabled={disabled} onclick={() => stop(true)}>Restart with {count} slots</button>
        {/if}
        <button id="stop-contributing" disabled={disabled} onclick={() => stop(false)}>Pause contributing</button>
      {:else}
        <button id="start-contributing" class="primary" disabled={disabled || !report.publicKey || (contributor && !report.joined)}
          onclick={() => session.start(count)}>{paused || contributor ? "Resume contributing" : "Start contributing"}</button>
      {/if}
    </div>
    {#if updateStatus === "idle" && report.workers && (running || count !== report.workers)}
      <p class="muted text-sm mt-2">Pausing or restarting interrupts unfinished runs. They can be reassigned when their leases expire.</p>
    {/if}
    {#if report.chunkWarning}<p class="mt-3 muted break-words" role="status">{report.chunkWarning}</p>{/if}
    {@render screensaverControls()}
    {#if report.slots?.length}
      <details class="mt-4">
        <summary>Local slot details</summary>
        <ul class="divided-list">
          {#each report.slots as slot, index}
            {@const manifest = report.experiments.find(({ manifest }) => manifest.id === slot.manifestId)?.manifest}
            <li class="py-2">
              Slot {index + 1} · {slot.status} · {runRateLabel(runsPerMinute(slot.rate))} runs/min
              {#if manifest}<span class="muted"> · Round {manifest.round} · {manifest.phase === "eval" ? "Evaluation" : "Self-play"}</span>{/if}
            </li>
          {/each}
        </ul>
        {#if report.replacementBoots}<p class="muted">{report.replacementBoots} worker replacements</p>{/if}
      </details>
    {/if}
  {/if}
</section>

<style>
  .contribution-readout { display: flex; gap: 1.5rem; margin-top: .65rem; }
  dd { font: 1.4rem var(--mono); margin: .15rem 0; }
  summary { cursor: pointer; }
</style>
