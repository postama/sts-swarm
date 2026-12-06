<script>
  import { onMount, tick } from "svelte";
  import { SvelteMap, SvelteSet } from "svelte/reactivity";
  import Experiments from "./Experiments.svelte";
  import LineChart from "./LineChart.svelte";
  import Trends from "./Trends.svelte";
  import { formatThroughput, rate, short, throughputData } from "./metrics.js";
  import { createSession, initialSettings, initialWorkerSlots, manual, workerInvite } from "./session.js";

  let page = $state(manual ? "settings" : workerInvite ? "contribute" : "experiments");
  let detail = $state();
  let form = $state({ ...initialSettings });
  let samples = $state.raw([]);
  let count = $state(initialWorkerSlots.count);
  let inviteUrl = $state("");
  let copyStatus = $state("");
  let inviteField = $state();
  let report = $state.raw();
  const session = createSession(() => { report = session.snapshot(); });
  report = session.snapshot();
  const analytics = new SvelteMap();
  const analyticsRequests = new SvelteSet();
  $effect(() => { if (report.clearingCache) analytics.clear(); });
  let chart = $derived(throughputData(samples));
  let recentPeers = $derived([...new Map(samples.flatMap(({ workers }) =>
    workers.map((peer) => [peer.peerId, peer]))).values()]);
  let workerCards = $derived([
    ...report.compute,
    ...recentPeers.filter((peer) => !report.compute.some(({ peerId }) => peerId === peer.peerId)),
  ]);

  const navigation = [
    { id: "experiments", label: "Experiments", icon: "▤" },
    { id: "trends", label: "Trends", icon: "↗" },
    { id: "workers", label: "Workers", icon: "⌁" },
    { id: "contribute", label: "Contribute", icon: "◉" },
    { id: "settings", label: "Settings", icon: "⚙" },
  ];

  function navigate(view) {
    page = view;
    detail = undefined;
  }

  function capture() {
    samples = [...samples.slice(-59), {
      at: Date.now(), workers: report.compute, aggregate: report.simsPerSec,
      peers: Object.fromEntries(report.compute.map((peer) => [peer.peerId, rate(peer)])),
    }];
  }

  onMount(() => {
    window.swarmStatus = workerInvite ? session.diagnostics : session.snapshot;
    capture();
    const timer = setInterval(capture, 1000);
    if (!manual) void session.connect({ ...form });
    if (import.meta.env.PROD && "serviceWorker" in navigator) {
      void navigator.serviceWorker.register("/control-sw.js").catch((reason) =>
        console.warn("Swarm shell cache unavailable", reason));
    }
    return () => clearInterval(timer);
  });

  async function copyInvite() {
    inviteUrl = session.invite();
    if (!inviteUrl) return;
    try {
      await navigator.clipboard.writeText(inviteUrl);
      copyStatus = "Worker invite copied.";
    } catch {
      copyStatus = "Select and copy the link below.";
      await tick();
      inviteField?.select();
    }
  }

  async function downloadBackup() {
    const backup = await session.backup();
    const href = URL.createObjectURL(new Blob([JSON.stringify(backup)], { type: "application/json" }));
    const link = document.createElement("a");
    link.href = href;
    link.download = `${backup.room}-admin-key.json`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(href), 1000);
  }

  function changeRoom(event) {
    form.room = event.currentTarget.value;
    if (form.room !== report.room) form.admin = "";
  }

  function connect(event) {
    event.preventDefault();
    if (!report.publicKey) {
      void session.connect({ ...form });
      return;
    }
    localStorage.setItem(`spire-ice:${new URL(form.signaling).origin}/${form.room}`, form.ice);
    const url = new URL(location.href);
    url.searchParams.set("room", form.room);
    url.searchParams.set("signaling", form.signaling);
    if (form.admin.trim()) url.searchParams.set("admin", form.admin.trim());
    else if (form.room === report.room && form.signaling === initialSettings.signaling) url.searchParams.set("admin", report.publicKey);
    else url.searchParams.delete("admin");
    url.searchParams.delete("manual");
    location.assign(url);
  }
</script>

{#snippet inviteButton()}
  <button id="invite" disabled={!report.publicKey} onclick={copyInvite}>Copy Worker Invite</button>
{/snippet}

<div class="layout">
  <aside class="sidebar">
    <div class="brand"><span class="brand-icon" aria-hidden="true">∴</span><span>Spire Swarm</span></div>
    <nav aria-label="Swarm">
      {#each navigation as item (item.id)}
        <button id={`show-${item.id}`} class:current={page === item.id} aria-current={page === item.id ? "page" : undefined}
          onclick={() => navigate(item.id)}><span aria-hidden="true">{item.icon}</span>{item.label}</button>
      {/each}
    </nav>
    <div class="sidebar-room"><span class="connection-dot" class:online={report.joined}></span>Room <strong>{report.room}</strong></div>
  </aside>

  <main class="workspace">
    <div class="topbar">
      <div class="flex min-w-0 items-center gap-2"><span class="connection-dot" class:online={report.joined}></span>
        <span class="truncate">{report.room}</span><span class="muted">· {report.joined ? "Connected" : report.busy ? "Connecting" : "Offline"}</span>
      </div>
      {#if page !== "workers"}{@render inviteButton()}{/if}
    </div>
    {#if copyStatus}
      <div class="notice" role="status">
        {copyStatus}
        {#if copyStatus !== "Worker invite copied."}
          <input bind:this={inviteField} id="invite-url" aria-label="Worker invite URL" readonly value={inviteUrl} onclick={(event) => event.currentTarget.select()} />
        {/if}
      </div>
    {/if}
    {#if report.error}<p class="notice error" role="alert">{report.error}</p>{/if}
    {#if report.engineMismatch}<p id="engine-mismatch" class="notice" role="status">Peer on different engine — reload that tab</p>{/if}

    {#if page === "experiments"}
      <div id="experiments">
        <Experiments {report} {session} {detail} openDetail={(id) => { detail = id; session.select(id); }}
          closeDetail={() => { detail = undefined; }} />
      </div>
    {:else if page === "trends"}
      <Trends {report} {session} {analytics} {analyticsRequests} />
    {:else if page === "workers"}
      <div id="worker-view">
        <header class="page-head">
          <div><h1>Workers</h1><p class="muted">Monitor connected peers and their simulation throughput.</p></div>
          {@render inviteButton()}
        </header>
        <section class="panel">
          <div class="panel-heading">
            <div><h2>Per-Worker Throughput <span class="muted">(sims/s)</span></h2><p class="muted">60-second rolling rate</p></div>
          </div>
          <LineChart label="Aggregate and per-worker simulation throughput" labels={chart.labels} series={chart.series} />
        </section>
        <section class="grid gap-4 sm:grid-cols-2 xl:grid-cols-3" aria-label="Compute peers">
          {#each workerCards as peer (peer.peerId)}
            {@const live = report.compute.some(({ peerId }) => peerId === peer.peerId)}
            <article class="panel worker-card">
              <div class="flex items-center justify-between gap-3">
                <h2 class="font-mono" title={peer.peerId}>{short(peer.peerId)}</h2>
                <span class="badge" class:positive={live}>{live ? "Live" : "Stale"}</span>
              </div>
              <p class="muted mt-2">{peer.runtime}{peer.peerId === report.peerId ? " · This browser" : ""}</p>
              <dl class="mt-4 grid grid-cols-3 gap-2">
                <div><dt>Slots</dt><dd>{peer.workers}</dd></div>
                <div><dt>sims/s</dt><dd>{live ? formatThroughput(rate(peer)) : "—"}</dd></div>
                <div><dt>Chunks</dt><dd>{report.chunkCounts[peer.peerId] ?? 0}</dd></div>
              </dl>
            </article>
          {:else}
            <p class="panel empty sm:col-span-2 xl:col-span-3">No worker peers have connected yet.</p>
          {/each}
        </section>
      </div>
    {:else if page === "contribute"}
      <header class="page-head">
        <div><h1>Contribute</h1><p class="muted">Run simulation chunks from this room in your browser.</p></div>
      </header>
      <section class="panel padded">
        <div class="panel-heading">
          <div><h2>Browser compute</h2><p id="status" class="muted" role="status">{report.error || (report.initializing ? "Booting Popcorn workers…" : report.workers ? "Contributing to this room" : "Compute is off")}</p></div>
          <span class="badge" class:positive={report.workers > 0}>{report.workers ? "Enabled" : "Off"}</span>
        </div>
        <div class="flex flex-wrap items-end gap-3">
          <label>Worker slots<select id="worker-count" bind:value={count} disabled={report.workers > 0 || report.initializing}>
            {#each Array.from({ length: initialWorkerSlots.max }, (_, index) => index + 1) as slots}
              <option value={slots}>{slots}</option>
            {/each}
          </select></label>
          {#if report.workers}
            <button id="stop-contributing" onclick={() => session.stop()}>Stop contributing</button>
          {:else}
            <button id="start-contributing" class="primary" disabled={!report.publicKey || report.busy || report.initializing}
              onclick={() => session.start(count)}>Start contributing</button>
          {/if}
        </div>
      </section>
      <section class="panel padded" aria-label="Local worker slots">
        <div class="panel-heading">
          <div><h2>Worker slots</h2><p class="muted">{report.replacementBoots ?? 0} VM replacements</p></div>
          {#if report.workers}
            <span class="badge" class:positive={report.matchedChunks > 0}>
              {report.mismatches ? "Parity mismatch" : report.matchedChunks > 0 ? `Parity · ${report.matchedChunks} matched` : "Engine matched"}
            </span>
          {/if}
        </div>
        {#if report.chunkWarning}<p class="muted" role="status">{report.chunkWarning}</p>{/if}
        <ul class="divide-y divide-slate-800">
          {#each report.slots ?? [] as slot, index}
            <li class="flex flex-wrap justify-between gap-3 py-3">
              <span>Slot {index + 1}</span><span class="muted">{slot.status} · {formatThroughput(slot.rate)} sims/s</span>
            </li>
          {:else}
            <li class="muted py-3">No local slots are running.</li>
          {/each}
        </ul>
      </section>
    {:else}
      <header class="page-head">
        <div><h1>Settings</h1><p class="muted">Manage room connectivity and signing keys.</p></div>
      </header>
      <section id="debug" class="panel padded">
        <div class="panel-heading"><h2>Connection</h2></div>
        <form id="connect" class="form-grid" onsubmit={connect}>
          <label>Room<input id="room" value={form.room} oninput={changeRoom} pattern={"[A-Za-z0-9_\\-]{1,64}"} required /></label>
          <label>Signaling URL<input id="signaling" bind:value={form.signaling} type="url" pattern="wss?://.+" required /></label>
          <label class="sm:col-span-2">ICE server override (JSON)
            <textarea id="ice" bind:value={form.ice} placeholder="Automatic" rows="3"></textarea>
          </label>
          <label class="sm:col-span-2">Ed25519 public key
            <input id="admin" value={form.admin || (form.room === report.room ? report.publicKey ?? "" : "")}
              oninput={(event) => { form.admin = event.currentTarget.value; }}
              class="font-mono" pattern={"[0-9a-f]{64}"} placeholder="Automatic for a new control room" />
          </label>
          <div class="sm:col-span-2"><button id="join" class="primary" disabled={report.busy || report.initializing}>
            {report.publicKey ? "Reconnect with settings" : "Connect"}
          </button></div>
        </form>
      </section>
      <section class="panel padded">
        <div class="panel-heading"><h2>Admin keys</h2></div>
        <p class="muted mb-4">{report.hasBackup ? "This browser can sign commands for the room. Keep the private backup secure." : "Import the room’s admin backup to sign commands."}</p>
        <div class="flex flex-wrap gap-3">
          <button id="backup" disabled={!report.hasBackup} onclick={downloadBackup}>Back up key</button>
          <label class="file-button">Import key<input id="key-file" type="file" accept=".json,application/json"
            onchange={(event) => { const input = event.currentTarget; void session.importKey(input.files[0]); input.value = ""; }} /></label>
        </div>
      </section>
      <section class="panel padded">
        <div class="panel-heading"><h2>Engine version</h2></div>
        <p id="engine" class="break-all font-mono text-sm">{report.engineVersion ?? "Unavailable"}</p>
      </section>
      <section class="panel padded">
        <div class="panel-heading"><h2>Experiment storage</h2></div>
        <p class="mb-3" id="local-storage-status" role="status">{report.localStorageStatus}</p>
        <button id="clear-local-cache" disabled={!report.canClearCache}
          onclick={session.clearLocalCache}>Clear local cache</button>
        <p class="footer-note">Remote HTTP/R2 · {report.storageStatus}</p>
      </section>
    {/if}
  </main>
</div>
