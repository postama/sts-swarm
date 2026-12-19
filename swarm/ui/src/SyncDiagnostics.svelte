<script>
  let { report, session, showSettings } = $props();
  let expanded = $state(false);
  let retrieval = $state.raw();
  let activity = $state.raw({});
  const labels = { replay: "Interactive replay", analysis: "Behavioral analysis", model: "Model",
    analytics: "Training Insights", prefetch: "Experience prefetch" };
  $effect(() => {
    if (!expanded) return;
    const sample = () => { activity = session.retrievalActivity(); };
    sample();
    const timer = setInterval(sample, 1000);
    return () => clearInterval(timer);
  });
  let unavailable = $state(false);
  let canReadQueue = $derived(report.canSign && report.otpReady && !report.clearingCache);

  $effect(() => {
    retrieval = undefined;
    unavailable = false;
    if (!expanded || !canReadQueue) return;
    let disposed = false;
    let timer;
    async function sample() {
      try {
        const next = await session.retrievalStatus();
        if (!disposed) { retrieval = next; unavailable = !next; }
      } catch {
        if (!disposed) { retrieval = undefined; unavailable = true; }
      } finally {
        if (!disposed) timer = setTimeout(sample, 15_000);
      }
    }
    void sample();
    return () => { disposed = true; clearTimeout(timer); };
  });
</script>

<section class="panel padded" id="swarm-diagnostics" aria-labelledby="sync-title">
  <h2 id="sync-title">Synchronization &amp; recordings</h2>
  <dl class="sync-readout">
    <div><dt>Metadata</dt><dd>{report.applyingSync ? "Applying incoming records"
      : report.error ? "Swarm reported an error"
      : report.connected ? "Connected · listening for updates"
      : report.joined ? "Waiting for a peer" : report.experiments.length ? "Offline · showing records already loaded here" : "No peer connection"}</dd></div>
    <div><dt>Storage</dt><dd>{report.localStorageStatus} <button class="text-button" onclick={showSettings}>Review storage</button></dd></div>
    <div><dt>Replay evidence</dt><dd>Run summaries may remain after detailed recordings leave the replay window.
      An eligible recording still needs to be in this browser’s cache or retrievable from a peer.</dd></div>
  </dl>
  <details bind:open={expanded}>
    <summary>Technical diagnostics</summary>
    <dl class="sync-readout">
      <div><dt>Experience prefetch</dt><dd>
        {#if retrieval && canReadQueue}
          {retrieval.active} active · {retrieval.pending} pending in this browser
          {#if retrieval.outcome === "quota"}<p>Last attempt could not save the recording. Review browser storage.</p>
          {:else if retrieval.outcome === "error"}<p>Last attempt could not retrieve the recording. Retry from the replay view when a peer is available.</p>{/if}
        {:else}
          {unavailable || !canReadQueue ? "Queue status unavailable" : "Reading local queue…"}
        {/if}
      </dd></div>
      <div><dt>Peer retrievals</dt><dd>
        {Object.entries(activity).filter(([kind]) => labels[kind]).map(([kind, count]) => `${labels[kind]} · ${count}`).join(" / ") || "No active requests"}
      </dd></div>
      {#if report.controlFailed}
        <div><dt>Runtime failure</dt><dd class="break-words text-sm">{session.runtimeDiagnostics()}</dd></div>
      {/if}
      <div><dt>Metadata sent</dt><dd>{report.sync ? `${report.sync.sentManifests} manifests · ${report.sync.sentResults} results · ${report.sync.requests} sync requests observed` : "Unavailable"}</dd></div>
      <div><dt>Engine</dt><dd class="break-all font-mono text-sm">{report.engineVersion ?? "Unavailable"}</dd></div>
      <div><dt>Browser peer ID</dt><dd class="break-all font-mono text-sm">{report.peerId}</dd></div>
    </dl>
  </details>
</section>

<style>
  .sync-readout { display: grid; gap: .8rem; margin: 1rem 0; }
  dd { margin: .2rem 0 0; }
  summary { cursor: pointer; }
</style>
