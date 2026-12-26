<script>
  import ContributionControls from "./ContributionControls.svelte";
  import LineChart from "./LineChart.svelte";
  import SlotRail from "./SlotRail.svelte";
  import SyncDiagnostics from "./SyncDiagnostics.svelte";
  import { seriesTitle, short, throughputData } from "./metrics.js";
  import { runRateLabel, workStatus } from "./swarm_metrics.js";
  import { inProgressWork } from "./wake_lock.js";

  let { report, session, capacity, samples, count = $bindable(), slots, screensaverControls,
    copyInvite, showSettings, showExperiment } = $props();
  let selectedId = $state();
  let selected = $derived(capacity.devices.find(({ peerId }) => peerId === selectedId));
  let relayUpdating = $derived(capacity.updatingPeers.filter(({ local, connected }) => !local && !connected));
  let recent = $derived(new Set(samples.flatMap(({ peers }) => Object.keys(peers))));
  let disconnected = $derived([...recent].filter((id) =>
    id !== report.peerId && !report.readyPeers.includes(id)));
  let chart = $derived(throughputData(samples.map(({ at, aggregate, peers }) =>
    ({ at, aggregate, peers: selectedId ? { [selectedId]: peers[selectedId] } : {} }))));
  let work = $derived([
    ...inProgressWork(report.experiments),
    ...report.experiments.filter(({ lifecycle, manifest, results }) =>
      lifecycle.status === "paused" && results.length < manifest.chunk_count),
  ]);
</script>

<header class="page-head">
  <div><h1>Swarm</h1><p class="muted">{report.joined ? "In the room" : report.connected ? "Peer connections open" : "Disconnected"} · {capacity.connected} connected peers</p></div>
  <div class="invite-control">
    <button id="invite" disabled={!report.canSign} onclick={copyInvite}>Invite device</button>
    <p class="muted text-sm">Contributor links last 30 days.</p>
  </div>
</header>

<div class="instrument" id="worker-view">
  <section class="panel padded topology" aria-labelledby="topology-title">
    <div class="panel-heading">
      <div><h2 id="topology-title">Browser network</h2><p class="muted text-sm">Direct peer connections from this browser</p></div>
      <span class="badge emerald">{capacity.contributors} contributing</span>
    </div>
    <dl class="capacity-readout">
      <div><dt>Advertised slots</dt><dd class="capacity-value">{capacity.total}</dd><dd class="capacity-caption">{capacity.local} here · {capacity.remote} remote</dd></div>
      <div><dt>Active leases</dt><dd class="capacity-value">{report.leaseCount}</dd><dd class="capacity-caption">Assigned chunks this browser knows about</dd></div>
    </dl>
    {@render node(capacity.devices[0])}
    {#if capacity.connected}
      <ul class="peer-network" class:compact={capacity.connected > 3} style:--peer-count={capacity.connected} aria-label="Directly connected peers">
        {#each capacity.devices.slice(1) as peer (peer.peerId)}
          <li>{@render node(peer)}</li>
        {/each}
      </ul>
    {:else}
      <p class="muted quiet">Invite another browser to add compute to this swarm.</p>
    {/if}
    {#if relayUpdating.length}
      <ul class="divided-list mt-3" aria-label="Updating peers on the relay">
        {#each relayUpdating as peer (peer.peerId)}
          <li class="py-2 text-sm">
            <span title={peer.peerId}>Peer {short(peer.peerId)}</span>
            <span class="badge" title={peer.targetVersion}>Updating to {short(peer.targetVersion)}</span>
          </li>
        {/each}
      </ul>
    {/if}
    {#if disconnected.length}
      <p class="muted text-sm mt-3">Disconnected in recent history
        {#each disconnected as id (id)}
          <button class="text-button" aria-pressed={selectedId === id} onclick={() => { selectedId = id; }}>{short(id)}</button>
        {/each}
      </p>
    {/if}
    {#if selected}
      <div class="device-detail">
        <p><strong>{selected.local ? "This browser" : short(selected.peerId)}</strong> · {selected.runtime ?? "Control connection"} ·
          {selected.leases} active leases · {report.chunkCounts[selected.peerId] ?? 0} recorded chunks</p>
        <p class="muted text-sm">Peer ID <span class="font-mono break-all">{selected.peerId}</span></p>
      </div>
    {:else if selectedId}
      <p class="device-detail muted">Peer {short(selectedId)} is disconnected. Its measured history remains visible briefly.</p>
    {/if}
  </section>

  <div class="local-controls" id="local-contribution">
    <ContributionControls {report} {session} {slots} bind:count {screensaverControls} />
  </div>

  <section class="panel throughput" aria-labelledby="throughput-title">
    <div class="panel-heading">
      <div><h2 id="throughput-title">Throughput</h2><p class="muted text-sm">Completed runs in each trailing 60-second window</p></div>
      <p class="rate"><strong>{runRateLabel(capacity.aggregate)}</strong> runs/min</p>
    </div>
    <LineChart label="Observed swarm throughput in runs per minute" labels={chart.labels} series={chart.series} compact />
    <p class="chart-note muted text-sm">
      {capacity.missingRates ? `${capacity.missingRates} contributing peers have no rate sample yet. ` : ""}
      Select a browser to overlay its history. A rolling rate can stay above zero after a slot goes idle.
    </p>
  </section>

  <section class="panel padded activity-panel" aria-labelledby="work-title">
    <h2 id="work-title">Experiment activity</h2>
    <ul class="divided-list">
      {#each work as entry (entry.manifest.id)}
        {@const manifest = entry.manifest}
        <li class="py-3">
          <button class="text-button text-left break-words" onclick={() => showExperiment(manifest.id)}>{seriesTitle(manifest)}</button>
          <p class="muted text-sm">Round {manifest.round}/{manifest.rounds} · {manifest.phase === "eval" ? "Held-out evaluation" : "Training self-play"}</p>
          <p class="text-sm">{workStatus(entry, capacity.total, report.trainingManifestId)} · {entry.results.length}/{manifest.chunk_count} chunks recorded</p>
        </li>
      {:else}
        <li class="muted py-3">{capacity.total ? "Capacity available for the next experiment." : "No active experiments."}</li>
      {/each}
    </ul>
  </section>
</div>

<SyncDiagnostics {report} {session} {showSettings} />

{#snippet node(peer)}
  <button class="device-node" class:observer={peer.local} aria-pressed={selectedId === peer.peerId}
    onclick={() => { selectedId = selectedId === peer.peerId ? undefined : peer.peerId; }}>
    <span class="node-label"><span class="lamp" class:lit={peer.workers > 0} class:running={peer.local && report.slots?.some(({ status }) => status === "Running")}></span>
      <strong>{peer.local ? "This browser" : short(peer.peerId)}</strong>
    </span>
    <span class="node-measure muted">
      {peer.workers ? `${peer.workers} ${peer.workers === 1 ? "slot" : "slots"} · ${runRateLabel(peer.rate)} runs/min`
        : peer.local && report.initializing ? "Starting workers" : peer.local ? "Compute off" : "No current slot advertisement"}
    </span>
    {#if peer.workers}<SlotRail workers={peer.workers} slots={peer.local ? report.slots : []} />{/if}
    {#if peer.updating}<span class="badge" title={peer.updatingTarget}>Updating</span>{/if}
    {#if !peer.local && peer.leases}<span class="node-measure">{peer.leases} assigned</span>{/if}
  </button>
{/snippet}

<style>
  .instrument { display: grid; grid-template-columns: minmax(0, 1.65fr) minmax(0, 1fr); gap: 1rem; align-items: start; }
  .instrument > :global(.panel), .local-controls > :global(.panel) { margin-bottom: 0; }
  .invite-control { max-width: 16rem; display: grid; gap: .35rem; justify-items: end; text-align: right; }
  .capacity-readout { display: grid; grid-template-columns: 1fr 1fr; gap: 1rem; padding-bottom: 1rem; border-bottom: 1px solid var(--border); margin-bottom: 1.2rem; }
  .capacity-value { font: clamp(1.8rem, 4vw, 3rem)/1.2 var(--mono); margin: .25rem 0; }
  .capacity-caption, .node-measure { font-size: .8rem; color: var(--muted); }
  .device-node { justify-content: stretch; justify-items: start; text-align: left; display: grid; align-content: start; gap: .4rem; width: 100%; height: 100%; padding: .7rem .8rem;
    min-width: 0; position: relative; background: var(--surface-raised); }
  .device-node[aria-pressed="true"] { border-color: var(--chart-1); box-shadow: inset 0 0 0 1px var(--chart-1); }
  .observer { width: min(100%, 18rem); margin-inline: auto; min-height: 4.75rem; }
  .node-label { display: flex; align-items: center; gap: .55rem; }
  .lamp { border: 1px solid var(--control-border); border-radius: 50%; width: .55rem; height: .55rem; }
  @media (prefers-reduced-motion: no-preference) {
    .lamp { transition: background var(--motion), box-shadow var(--motion); }
  }
  .lamp.lit { background: var(--chart-3); border-color: transparent; }
  .lamp.running { background: var(--chart-1); box-shadow: 0 0 8px var(--chart-1); }
  .peer-network { display: grid; grid-template-columns: repeat(var(--peer-count), minmax(0, 1fr)); gap: .55rem; padding-top: 1.15rem; position: relative; }
  .peer-network::before { content: ""; position: absolute; top: 0; left: 50%; height: .55rem; border-left: 1px solid var(--control-border); }
  .peer-network:not(:has(li:only-child))::after { content: ""; position: absolute; top: .55rem; left: 7%; right: 7%; border-top: 1px solid var(--control-border); }
  .peer-network li { position: relative; }
  .peer-network li::before { content: ""; position: absolute; top: -.6rem; left: 50%; height: .6rem; border-left: 1px solid var(--control-border); }
  .peer-network.compact { grid-template-columns: repeat(auto-fit, minmax(min(100%, 8.5rem), 1fr)); }
  .peer-network.compact:not(:has(li:only-child))::after, .peer-network.compact li::before { display: none; }
  .quiet { text-align: center; margin-top: 1rem; font-size: .85rem; }
  .device-detail { padding-top: .75rem; margin-top: .75rem; border-top: 1px solid var(--border); }
  .rate { font: .85rem var(--mono); text-align: right; }
  .rate strong { font-size: 1.45rem; display: block; }
  .chart-note { padding: .3rem 1rem .9rem; }
  :global(#swarm-diagnostics) { margin-top: 1rem; }
  @media (max-width: 720px) {
    .instrument { grid-template-columns: minmax(0, 1fr); }
    .local-controls { order: -1; }
    .invite-control { justify-items: start; text-align: left; gap: 0; }
    .peer-network { grid-template-columns: repeat(auto-fit, minmax(min(100%, 8.5rem), 1fr)); }
    .peer-network:not(:has(li:only-child))::after, .peer-network li::before { display: none; }
  }
</style>
