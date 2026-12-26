<script>
  import { onMount, tick } from "svelte";
  import { SvelteMap, SvelteSet } from "svelte/reactivity";
  import Experiments from "./Experiments.svelte";
  import Swarm from "./Swarm.svelte";
  import { swarmCapacity } from "./swarm_metrics.js";
  import Screensaver from "./Screensaver.svelte";
  import Insights from "./Insights.svelte";
  import SwarmIcon from "./SwarmIcon.svelte";
  import WorkerView from "./WorkerView.svelte";
  import { lockedMessage } from "../../signaling/invite.mjs";
  import { createSession, initialSettings, initialWorkerSlots, manual, workerInvite } from "./session.js";
  import { deviceAndSlotCounts, swarmStatus } from "./swarm_status.js";
  import { appearance, setAppearance } from "./theme.svelte.js";
  import { createWakeLockController, shouldHoldWakeLock, wakeLockLabels } from "./wake_lock.js";

  let page = $state(manual ? "settings" : workerInvite ? "swarm" : "experiments");
  let online = $state(navigator.onLine);
  let detail = $state();
  let insightsFrom = $state();
  let form = $state({ ...initialSettings });
  let samples = $state.raw([]);
  let count = $state(initialWorkerSlots.count);
  let inviteUrl = $state("");
  let copyStatus = $state("");
  let mismatchDismissed = $state(false);
  let connection = $derived(swarmStatus(report, { online, contributor: workerInvite && !report.canSign }));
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
  let capacity = $derived(swarmCapacity(report));

  const navigation = [
    { id: "experiments", label: "Experiments" },
    { id: "insights", label: "Insights" },
    { id: "swarm", label: "Swarm" },
  ];

  function navigate(view) {
    page = view;
    detail = undefined;
    inviteUrl = "";
    copyStatus = "";
  }

  async function showDiagnostics() {
    navigate("swarm");
    await tick();
    document.querySelector("#swarm-diagnostics summary")?.focus();
  }

  function updateOnline() {
    online = navigator.onLine;
  }

  function capture() {
    const at = Date.now();
    samples = [...samples.filter((sample) => at - sample.at < 60_000).slice(-59), {
      at, aggregate: capacity.aggregate,
      peers: Object.fromEntries(capacity.devices.filter(({ rate }) => rate != null).map(({ peerId, rate }) => [peerId, rate])),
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
    else void session.reconnectAfterEngineUpdate().then((rejoin) => {
      if (rejoin) void session.connect({ ...form });
    });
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
    inviteUrl = "";
    copyStatus = "";
    let href;
    try {
      href = await session.invite();
    } catch {
      copyStatus = "Could not sign a worker invite.";
      return;
    }
    if (!href || page !== "swarm") return;
    try {
      await navigator.clipboard.writeText(href);
      copyStatus = "Worker invite copied. Open the link in another browser to start contributing.";
    } catch {
      if (page !== "swarm") return;
      inviteUrl = href;
      copyStatus = "Copy the link below and open it in another browser to start contributing.";
      await tick();
      inviteField?.focus();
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

<svelte:window ononline={updateOnline} onoffline={updateOnline} />

{#snippet connectionStatus()}
  <div class="connection-status" role="status">
    <span class="status-label" data-tone={connection.tone}>
      <span class="status-dot" aria-hidden="true"></span>{connection.label}
    </span>
    <span class="status-counts">{deviceAndSlotCounts(report)}</span>
  </div>
{/snippet}

{#snippet screensaverControls()}
  <div class="mt-3 flex flex-wrap items-center gap-x-3 gap-y-2">
    <button id="enter-screensaver" onclick={enterScreensaver}>Fullscreen screensaver</button>
    <p class="muted text-sm" role="status">{wakeLockLabels[wakeLockStatus]}</p>
  </div>
  {#if fullscreenError}<p class="muted mt-2 text-sm" role="status">{fullscreenError}</p>{/if}
{/snippet}

<Screensaver {report} {working} {wakeLockStatus} bind:this={screensaver} />

{#snippet wordmark()}
  <span class="wordmark"><span class="wordmark-icon"><SwarmIcon name="mark" size={26} /></span>Spire Swarm</span>
{/snippet}

<header class="masthead">
  <div class="masthead-inner">
    {#if workerInvite && !report.canSign}
      {@render wordmark()}
      {@render connectionStatus()}
    {:else}
      <a class="skip-link" href="#workspace">Skip to content</a>
      <button class="brand-button" onclick={() => navigate("experiments")}>{@render wordmark()}</button>
      <nav class="primary-nav" aria-label="Primary">
        {#each navigation as item (item.id)}
          <button id={`show-${item.id}`} aria-current={page === item.id ? "page" : undefined}
            onclick={() => navigate(item.id)}><SwarmIcon name={item.id} />{item.label}</button>
        {/each}
      </nav>
      <div class="masthead-tools">
        {@render connectionStatus()}
        <button id="show-settings" class="icon-button" title="Settings" aria-label="Settings"
          aria-current={page === "settings" ? "page" : undefined} onclick={() => navigate("settings")}>
          <SwarmIcon name="settings" />
        </button>
      </div>
    {/if}
  </div>
</header>

{#if workerInvite && !report.canSign}
  <WorkerView {report} {session} {lockedMessage} {screensaverControls}
    slots={initialWorkerSlots} bind:count />
{:else}
  <main class="workspace" id="workspace" tabindex="-1">
    {#if copyStatus}
      <div class="notice" role="status">
        <div class="notice-line">{copyStatus}
          <button class="text-button" aria-label="Dismiss invite notice" onclick={() => { copyStatus = ""; inviteUrl = ""; }}>Dismiss</button>
        </div>
        {#if inviteUrl}
          <input bind:this={inviteField} id="invite-url" aria-label="Worker invite URL" readonly value={inviteUrl} onclick={(event) => event.currentTarget.select()} />
        {/if}
      </div>
    {/if}
    {#if report.locked}
      <div class="notice error" role="alert">{lockedMessage}</div>
    {:else if report.error}
      <div class="notice notice-line error" role="alert">{report.error}
        {#if report.controlFailed}
          <button onclick={() => location.reload()}>Reload swarm</button>
        {:else}
          <button class="text-button" aria-label="Dismiss error" onclick={session.dismissError}>Dismiss</button>
        {/if}
      </div>
    {/if}
    {#if report.engineUpdate.status === "draining"}
      <div class="notice" role="status">Engine update available. Finishing in-flight work before reloading…</div>
    {:else if report.engineUpdate.status === "reloading"}
      <div class="notice" role="status">Reloading onto the updated engine…</div>
    {:else if report.engineUpdate.status === "reload_blocked"}
      <div class="notice notice-line" role="status">
        <span>An engine update is available, but automatic reload loaded the previous engine. Reload manually to retry.</span>
        <button onclick={() => location.reload()}>Reload</button>
      </div>
    {:else if report.engineMismatch && !mismatchDismissed && report.engineUpdate.status === "idle"}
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
        <Experiments {report} {session} {detail} {showDiagnostics} openDetail={(id) => { detail = id; session.select(id); }}
          closeDetail={() => { detail = undefined; }}
          showCompute={async () => { navigate("swarm"); await tick(); document.getElementById("worker-count")?.focus(); }}
          showWorkers={() => { navigate("swarm"); void copyInvite(); }}
          showInsights={(ascension, series) => { navigate("insights"); insightsFrom = { ascension, series }; }} />
      </div>
    {:else if page === "insights"}
      <Insights {report} {session} {showDiagnostics} {analytics} {analyticsRequests} initialFilters={insightsFrom} saveFilters={(filters) => { insightsFrom = filters; }} showExperiments={() => navigate("experiments")} />
    {:else if page === "swarm"}
      <Swarm {report} {session} {capacity} {samples} slots={initialWorkerSlots} bind:count
        {screensaverControls} {copyInvite} showSettings={() => navigate("settings")}
        showExperiment={(id) => { navigate("experiments"); detail = id; session.select(id); }} />
    {:else}
      <header class="page-head">
        <div><h1>Settings</h1><p class="muted">Appearance, connection, and experiment storage.</p></div>
      </header>
      <section class="panel padded">
        <div class="panel-heading"><h2>Appearance</h2></div>
        <label class="appearance-field">Theme
          <select id="appearance" value={appearance.preference}
            onchange={(event) => setAppearance(event.currentTarget.value)}>
            <option value="system">Match device</option>
            <option value="light">Light</option>
            <option value="dark">Dark</option>
          </select>
        </label>
      </section>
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
{/if}
