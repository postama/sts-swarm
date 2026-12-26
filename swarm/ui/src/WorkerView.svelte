<script>
  import ContributionControls from "./ContributionControls.svelte";
  import { seriesPreset, seriesTitle } from "./metrics.js";
  import { inProgressWork } from "./wake_lock.js";
  import { initialSettings } from "./session.js";

  let { report, session, lockedMessage, screensaverControls, slots, count = $bindable() } = $props();
  let work = $derived(inProgressWork(report.experiments));

  const settings = new URL("/", location.origin);
  settings.searchParams.set("room", initialSettings.room);
  settings.searchParams.set("signaling", initialSettings.signaling);
  settings.searchParams.set("manual", "1");
</script>

<main id="contributor-view" class="mx-auto w-full max-w-4xl px-4 pb-10 sm:px-7">
  <header class="page-head">
    <div>
      <h1>Contributor</h1>
      <p class="muted">{report.joined || report.connected ? "Connected to the swarm" : report.connecting ? "Connecting to the swarm…" : "Swarm connection unavailable"}</p>
    </div>
  </header>

  {#if report.engineUpdate.status === "reload_blocked"}
    <div class="notice notice-line" role="status">
      <span>An engine update is available. Reload manually to retry.</span>
      <button onclick={() => location.reload()}>Reload</button>
    </div>
  {/if}

  {#if report.locked}
    <section class="panel padded" role="alert">
      <p id="status">{lockedMessage}</p>
      <a class="mt-3 inline-block underline" href={settings.href}>Open connection setup</a>
    </section>
  {:else}
    <ContributionControls {report} {session} {slots} bind:count {screensaverControls} contributor />

    <section class="panel padded">
      <h2>Current work</h2>
      <ul class="divided-list">
        {#each work as { manifest, results } (manifest.id)}
          {@const assigned = report.slots?.some(({ manifestId }) => manifestId === manifest.id)}
          <li class="py-3">
            <p class="break-words">{seriesTitle(manifest)}</p>
            <p class="muted text-sm">{#if seriesTitle(manifest) !== seriesPreset(manifest)}{seriesPreset(manifest)} · {/if}Full-Run Self-Play · Round {manifest.round}/{manifest.rounds}
              · {manifest.phase === "eval" ? "Held-out evaluation" : "Self-play"}</p>
            <p class="muted text-sm">{assigned ? "Assigned here · " : ""}{results.length}/{manifest.chunk_count} chunks recorded</p>
          </li>
        {:else}
          <li class="muted py-3">Waiting for an active experiment.</li>
        {/each}
      </ul>
    </section>
  {/if}
</main>
