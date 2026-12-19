<script>
  let { status, cancel, showDiagnostics, compact = false } = $props();
  let now = $state(0);
  let started = $derived(status?.started);
  let detailed = $derived(started != null && now - started >= 650);
  let message = $derived({
    queued: "Waiting for the replay worker",
    opening: "Opening the replay worker",
    checking: "Checking this browser’s storage",
    waiting: "Waiting for a connected peer with the recording",
    requesting: status?.attempt > 1 ? "Requesting the recording again" : "Requesting from a connected browser",
    interrupted: "The peer disconnected. Waiting for a new request.",
    receiving: "Receiving from a connected browser",
    verifying: "Verifying the received recording",
    saving: "Saving the verified recording",
    reconstructing: "Checking the recording and reconstructing gameplay",
    audit: "Verifying gameplay with the pinned model",
  }[status?.stage]);

  $effect(() => {
    if (started == null) return;
    now = performance.now();
    const timer = setInterval(() => { now = performance.now(); }, 250);
    return () => clearInterval(timer);
  });
</script>

{#if detailed && message}
  <div class="progress-detail" data-retrieval-stage={status.stage}>
    <p role="status">{status.model ? "Pinned model · " : ""}{message}</p>
    {#if !compact}
      {#if status.stage === "receiving"}
        <progress aria-label="Recording parts received" value={status.received} max={status.parts}></progress>
        <p>{status.received} of {status.parts} parts received</p>
      {/if}
      <p class="muted">Elapsed {((now - started) / 1000).toFixed(1)} seconds
        {#if status.attempt > 1} · Attempt {status.attempt}{/if}
      </p>
      {#if cancel || (showDiagnostics && status.stage === "waiting")}
        <div class="actions">
          {#if cancel}<button onclick={cancel}>Cancel</button>{/if}
          {#if showDiagnostics && status.stage === "waiting"}<button class="text-button" onclick={showDiagnostics}>View Swarm</button>{/if}
        </div>
      {/if}
    {/if}
  </div>
{/if}

<style>
  .progress-detail { display:grid; gap:.35rem; max-width: min(28rem, 100%); }
  p { margin:0; }
  progress { width:100%; height:.55rem; accent-color:var(--accent); }
  .actions { display:flex; flex-wrap:wrap; gap:.5rem; justify-content:center; }
</style>
