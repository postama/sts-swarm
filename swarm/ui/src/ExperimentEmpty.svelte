<script>
  let { report, canLaunch, launch, showCompute } = $props();
</script>

<section class="panel notebook-empty" aria-labelledby="empty-title">
  <div class="empty-art" aria-hidden="true">
    <svg viewBox="0 0 460 350" fill="none">
      <defs>
        <pattern id="notebook-grid" width="19" height="19" patternUnits="userSpaceOnUse">
          <path d="M1 1h.1" stroke="var(--control-border)" stroke-width="1.6" stroke-linecap="round"/>
        </pattern>
      </defs>
      <rect x="16" y="12" width="428" height="320" fill="url(#notebook-grid)" opacity=".68"/>
      <g stroke="var(--border)" stroke-width="1.35">
        <path d="m42 306 68-52 24-54 36-11 18-43 29-24 20-79 21 65 30 21 20 62 40 10 17 49 59 56H42Z" fill="var(--surface)"/>
        <path d="m111 254 44 52m15-117 18 50-32 67m62-185 8 94-39 24 19 67m51-198-31 107 38 28-15 63m39-177-24 114 49 63m34-105-20 64 44 41"/>
        <path d="M42 317h382m-340 11h298"/>
      </g>
      <g stroke="var(--accent)" stroke-width="1.45">
        <path d="m150 296 62-63 61-48-61-38 38-45-13-59" stroke-width="2" stroke-dasharray="2 5" stroke-linecap="round"/>
        <path d="m212 233-48-32 48-54m61 38 39 72-100-24m0-86-21-39 46-65" opacity=".55" stroke-dasharray="2 5" stroke-linecap="round"/>
        <g fill="var(--surface)">
          <circle cx="150" cy="296" r="7"/><circle cx="212" cy="233" r="8"/><circle cx="273" cy="185" r="8"/>
          <circle cx="212" cy="147" r="7"/><circle cx="250" cy="102" r="6"/><circle cx="164" cy="201" r="5"/>
          <circle cx="312" cy="257" r="5"/><circle cx="191" cy="108" r="5"/>
        </g>
        <circle cx="237" cy="43" r="11" fill="var(--accent-wash)"/>
        <path d="m237 37 1.5 4.5 4.5 1.5-4.5 1.5L237 49l-1.5-4.5L231 43l4.5-1.5 1.5-4.5Z" fill="var(--accent)"/>
      </g>
      <path d="M338 104v16m-8-8h16M103 145v12m-6-6h12M282 55v8m-4-4h8" stroke="var(--warning)" stroke-width="1.2"/>
    </svg>
  </div>
  <div class="empty-copy">
    <h2 id="empty-title">The first ascent</h2>
    <p class="muted">Train an agent to climb the Spire through repeated self-play. Watch it learn across rounds, then replay the runs that tell the story.</p>
    {#if report.canSign}
      <button id="new-experiment" class="primary" disabled={!canLaunch} onclick={launch}>Launch first experiment <span aria-hidden="true">↗</span></button>
      {#if !report.activeWorkers}
        <button class="text-button" onclick={showCompute}>Set up compute <span aria-hidden="true">→</span></button>
      {/if}
    {:else}
      <p class="muted text-sm" role="status">{report.connecting ? "Connecting to the swarm…" : "Experiments appear here as they sync."}</p>
    {/if}
  </div>
</section>

<style>
  .notebook-empty {
    display: grid; align-items: center; gap: clamp(1rem, 4vw, 4rem); padding: clamp(1.2rem, 5vw, 4rem);
    background: radial-gradient(ellipse at 82% 45%, var(--accent-wash), transparent 65%), var(--surface);
  }
  .empty-copy { grid-row: 1; display: grid; justify-items: start; gap: 1rem; }
  .empty-copy h2 { font-size: clamp(2.35rem, 5.2vw, 4.15rem); line-height: 1; letter-spacing: -.05em; }
  .empty-copy p { max-width: 33ch; line-height: 1.65; }
  .empty-copy .text-button { color: var(--accent); }
  .empty-art svg { width: 100%; max-height: 340px; margin-inline: auto; }
  @media (min-width: 700px) {
    .notebook-empty { grid-template-columns: 1fr 1.1fr; min-height: 25rem; }
    .empty-art { grid-column: 2; }
  }
  @media (max-width: 699px) {
    .empty-art svg { max-height: 190px; }
    .notebook-empty { gap: 0; }
  }
</style>
