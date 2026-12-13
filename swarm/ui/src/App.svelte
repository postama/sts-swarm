<script>
  import { onMount, tick } from "svelte";
  import { SvelteMap, SvelteSet } from "svelte/reactivity";
  import Experiments from "./Experiments.svelte";
  import LineChart from "./LineChart.svelte";
  import Screensaver from "./Screensaver.svelte";
  import Trends from "./Trends.svelte";
  import WorkerView from "./WorkerView.svelte";
  import { lockedMessage } from "../../signaling/invite.mjs";
  import { formatThroughput, rate, short, throughputData } from "./metrics.js";
  import { createSession, initialSettings, initialWorkerSlots, manual, workerInvite } from "./session.js";
  import { createWakeLockController, shouldHoldWakeLock, wakeLockLabels } from "./wake_lock.js";

  let page = $state(manual ? "settings" : workerInvite ? "contribute" : "experiments");
  let detail = $state();
  let form = $state({ ...initialSettings });
  let samples = $state.raw([]);
  let count = $state(initialWorkerSlots.count);
  let inviteUrl = $state("");
  let copyStatus = $state("");
  let mismatchDismissed = $state(false);
  let connection = $derived(report.locked ? "Locked" : report.joined ? "Connected" : report.connecting ? "Connecting" : "Offline");
  $effect(() => { if (!report.engineMismatch) mismatchDismissed = false; });
  let inviteField = $state();
  let report = $state.raw();
  const session = createSession(() => { report = session.snapshot(); });
  report = session.snapshot();
  let wakeLockStatus = $state("idle");
  let working = $derived(shouldHoldWakeLock(report));
  let wakeLock = $state.raw();
  let screensaver = $state();
  let fullscreenError = $state("");
  $effect(() => { void wakeLock?.sync(working); });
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
    { id: "experiments", label: "Experiments", icon: "M5 3h8l3 3v11H5z M12 3v4h4 M8 10h5 M8 13h5" },
    { id: "trends", label: "Trends", icon: "M3 16V4 M3 16h14 M6 12l4-4 3 2 4-5 M13 5h4v4" },
    { id: "workers", label: "Workers", icon: "M2 10h4l2-5 4 10 2-5h4" },
    { id: "contribute", label: "Contribute", icon: "M11 2 4 11h5l-1 7 8-10h-6z" },
    { id: "settings", label: "Settings", icon: "M8 3h4l.5 2 1.5.9 2-.6 2 3.4-1.5 1.4v1.8l1.5 1.4-2 3.4-2-.6-1.5.9-.5 2H8l-.5-2-1.5-.9-2 .6-2-3.4 1.5-1.4v-1.8L2 8.7l2-3.4 2 .6L7.5 5z M12 11a2 2 0 1 1-4 0 2 2 0 0 1 4 0Z" },
  ];

  function navigate(view) {
    page = view;
    detail = undefined;
  }

  function capture() {
    const at = Date.now();
    samples = [...samples.filter((sample) => at - sample.at < 60_000).slice(-59), {
      at, workers: report.compute, aggregate: report.simsPerSec,
      peers: Object.fromEntries(report.compute.map((peer) => [peer.peerId, rate(peer)])),
    }];
  }

  onMount(() => {
    wakeLock = createWakeLockController({ navigator, document, onChange: (status) => { wakeLockStatus = status; } });
    wakeLockStatus = wakeLock.status();
    window.swarmStatus = workerInvite ? session.diagnostics : session.snapshot;
    window.swarmRenewLeases = (nowMs) => session.renewComputeLeases(nowMs);
    capture();
    const timer = setInterval(capture, 1000);
    if (!manual) void session.connect({ ...form });
    if (import.meta.env.PROD && "serviceWorker" in navigator) {
      void navigator.serviceWorker.register("/control-sw.js").catch((reason) =>
        console.warn("Swarm shell cache unavailable", reason));
    }
    return () => {
      clearInterval(timer);
      void wakeLock.destroy();
    };
  });

  async function enterScreensaver() {
    fullscreenError = "";
    try {
      await screensaver.enter();
    } catch {
      fullscreenError = "Could not enter fullscreen.";
    }
  }

  async function copyInvite() {
    try {
      inviteUrl = await session.invite();
    } catch {
      inviteUrl = "";
      copyStatus = "Could not sign a Worker Invite.";
      return;
    }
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

  function changeChannel(event) {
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
    if (form.room !== report.room || form.signaling !== initialSettings.signaling) url.searchParams.delete("invite");
    url.searchParams.delete("manual");
    location.assign(url);
  }
</script>

{#snippet connectionStatus()}
  <div class="connection-status" role="status">
    <span class="badge {report.joined ? "emerald" : report.connecting ? "amber" : "rose"}">
      <span class="status-dot" aria-hidden="true"></span>{connection}
    </span>
    <span>{report.connected} {report.connected === 1 ? "peer" : "peers"}</span>
  </div>
{/snippet}

{#snippet inviteButton()}
  <button id="invite" disabled={!report.canSign} onclick={copyInvite}><span class="md:hidden">Copy invite</span><span class="hidden md:inline">Copy Worker Invite</span></button>
{/snippet}

{#snippet screensaverControls()}
  <div class="mt-3 flex flex-wrap items-center gap-x-3 gap-y-2">
    <button onclick={enterScreensaver}>Fullscreen screensaver</button>
    <p class="muted text-sm" role="status">{wakeLockLabels[wakeLockStatus]}</p>
  </div>
  {#if fullscreenError}<p class="muted mt-2 text-sm" role="status">{fullscreenError}</p>{/if}
{/snippet}

<Screensaver {report} {working} {wakeLockStatus} bind:this={screensaver} />

{#if workerInvite && !report.canSign}
  <WorkerView {report} {session} {samples} {connectionStatus} {lockedMessage} {screensaverControls}
    maxSlots={initialWorkerSlots.max} bind:count />
{:else}
<div class="layout">
  <aside class="sidebar">
    <div class="brand"><span class="brand-icon" aria-hidden="true">∴</span><span>Spire Swarm</span></div>
    <nav aria-label="Swarm">
      {#each navigation as item (item.id)}
        <button id={`show-${item.id}`} class:current={page === item.id} aria-current={page === item.id ? "page" : undefined}
          onclick={() => navigate(item.id)}><svg aria-hidden="true" width="20" height="20" viewBox="0 0 20 20" fill="none"
            stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d={item.icon} /></svg>
          {item.label}</button>
      {/each}
    </nav>
    <div class="sidebar-connection">{@render connectionStatus()}</div>
  </aside>

  <main class="workspace">
    <div class={["topbar", page === "workers" && "workers-topbar"]}>
      <div class="md:hidden">{@render connectionStatus()}</div>
      {#if page !== "workers"}{@render inviteButton()}{/if}
    </div>
    {#if copyStatus}
      <div class="notice" role="status">
        <div class="notice-line">{copyStatus}
          <button class="text-button" aria-label="Dismiss invite notice" onclick={() => { copyStatus = ""; }}>Dismiss</button>
        </div>
        {#if inviteUrl && copyStatus !== "Worker invite copied."}
          <input bind:this={inviteField} id="invite-url" aria-label="Worker invite URL" readonly value={inviteUrl} onclick={(event) => event.currentTarget.select()} />
        {/if}
      </div>
    {/if}
    {#if report.locked}
      <div class="notice error" role="alert">{lockedMessage}</div>
    {:else if report.error}
      <div class="notice notice-line error" role="alert">{report.error}
        <button class="text-button" aria-label="Dismiss error" onclick={session.dismissError}>Dismiss</button>
      </div>
    {/if}
    {#if report.engineMismatch && !mismatchDismissed}
      <div id="engine-mismatch" class="notice notice-line" role="status">
        <span>A peer is using a different engine version. Reload to check for updates.</span>
        <div class="flex gap-3">
          <button onclick={() => location.reload()}>Reload</button>
          <button class="text-button" aria-label="Dismiss engine notice" onclick={() => { mismatchDismissed = true; }}>Dismiss</button>
        </div>
      </div>
    {/if}

    {#if page === "experiments"}
      <div id="experiments">
        <Experiments {report} {session} {detail} openDetail={(id) => { detail = id; session.select(id); }}
          closeDetail={() => { detail = undefined; }} />
      </div>
    {:else if page === "trends"}
      <Trends {report} {session} {analytics} {analyticsRequests} showExperiments={() => navigate("experiments")} />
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
                <span class="badge {live ? "emerald" : "slate"}">{live ? "Live" : "Stale"}</span>
              </div>
              <p class="muted mt-2">{peer.runtime}{peer.peerId === report.peerId ? " · This browser" : ""}</p>
              <dl class="mt-4 grid grid-cols-3 gap-2">
                <div><dt>Slots</dt><dd>{peer.workers}</dd></div>
                <div><dt>sims/s</dt><dd>{live ? formatThroughput(rate(peer)) : "—"}</dd></div>
                <div><dt>Chunks</dt><dd>{report.chunkCounts[peer.peerId] ?? 0}</dd></div>
              </dl>
            </article>
          {:else}
            <div class="panel empty sm:col-span-2 xl:col-span-3">
              <p>No worker peers have connected yet.</p>
              <button class="mt-3" onclick={() => navigate("contribute")}>Contribute from this browser</button>
            </div>
          {/each}
        </section>
      </div>
    {:else if page === "contribute"}
      <header class="page-head">
        <div><h1>Contribute</h1><p class="muted">Run self-play simulations in this browser.</p></div>
      </header>
      <section class="panel padded">
        <div class="panel-heading">
          <div><h2>Browser compute</h2><p id="status" class="muted" class:loading={report.initializing} role="status">{report.error || (report.initializing ? "Booting Popcorn workers…" : report.workers ? "Contributing to the swarm" : "Compute is off")}</p></div>
          <span class="badge {report.workers ? "emerald" : report.initializing ? "amber" : "slate"}">{report.workers ? "Active" : report.initializing ? "Starting" : "Off"}</span>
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
        {@render screensaverControls()}
      </section>
      <section class="panel padded" aria-label="Local worker slots">
        <div class="panel-heading">
          <div><h2>Worker slots</h2><p class="muted">{report.replacementBoots ?? 0} VM replacements</p></div>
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
        <div><h1>Settings</h1><p class="muted">Manage your connection and signing keys.</p></div>
      </header>
      <section id="debug" class="panel padded">
        <div class="panel-heading"><h2>Connection</h2></div>
        <form id="connect" class="form-grid" onsubmit={connect}>
          <label>Swarm channel<input id="room" value={form.room} oninput={changeChannel} pattern={"[A-Za-z0-9_\\-]{1,64}"} required /></label>
          <label>Signaling URL<input id="signaling" bind:value={form.signaling} type="url" pattern="wss?://.+" required /></label>
          <label class="sm:col-span-2">ICE server override (JSON)
            <textarea id="ice" bind:value={form.ice} placeholder="Automatic" rows="3"></textarea>
          </label>
          <label class="sm:col-span-2">Ed25519 public key
            <input id="admin" value={form.admin || (form.room === report.room ? report.publicKey ?? "" : "")}
              oninput={(event) => { form.admin = event.currentTarget.value; }}
              class="font-mono" pattern={"[0-9a-f]{64}"} placeholder="Automatic for a new swarm channel" />
          </label>
          <div class="sm:col-span-2"><button id="join" class="primary" disabled={report.busy || report.initializing}>
            {report.publicKey ? "Reconnect with settings" : "Connect"}
          </button></div>
        </form>
      </section>
      <section class="panel padded">
        <div class="panel-heading"><h2>Admin keys</h2></div>
        <p class="muted mb-4">{report.hasBackup ? "This browser can sign commands. Keep the private backup secure." : "Import this swarm’s admin key to sign commands."}</p>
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
        <button id="clear-local-cache" class="danger" disabled={!report.canClearCache}
          onclick={() => {
            if (window.confirm("Clear experiments and results from this browser’s cache?")) void session.clearLocalCache();
          }}>{report.clearingCache ? "Clearing cache…" : "Clear local cache"}</button>
      </section>
    {/if}
  </main>
</div>
{/if}
