<script>
  import { entityName } from "./entity_meta.js";
  import { outcomes } from "./replay_trace.js";
  import ReplayIcon from "./ReplayIcon.svelte";

  let { trace, identity, ascension, verifying, verify, auditError } = $props();
  const summary = $derived(trace?.summary);
  const deck = $derived(countItems(summary?.final_deck ?? []));

  function countItems(items) {
    const counts = new Map();
    for (const item of items) {
      const name = entityName(item);
      counts.set(name, (counts.get(name) ?? 0) + 1);
    }
    return [...counts];
  }
</script>

{#if summary}
  <section id="inspector-summary" data-outcome={summary.outcome} aria-label="Run summary">
    <p class="summary-overline">{identity?.name} · Seed {summary.seed} · Ascension {ascension}</p>
    <h2 class:loss={summary.outcome === "lost"}>{outcomes[summary.outcome] ?? summary.outcome}</h2>
    <dl class="summary-stats">
      <div><dt>Final HP</dt><dd id="inspector-hp">{summary.hp}/{summary.max_hp}</dd></div>
      <div><dt>Acts reached</dt><dd id="inspector-acts">{summary.acts_reached}</dd></div>
      <div><dt>Floors cleared</dt><dd>{summary.floors_cleared}</dd></div>
      <div><dt>Decisions</dt><dd id="inspector-decisions">{summary.decisions}</dd></div>
    </dl>
    <details open>
      <summary>Final deck · {summary.final_deck?.length ?? 0}</summary>
      {#if deck.length}
        <ul aria-label="Final deck">
          {#each deck as [name, count] (name)}
            <li><ReplayIcon name="card" size={15} /> <span>{name}</span><span class="count">×{count}</span></li>
          {/each}
        </ul>
      {:else}
        <p class="muted">No cards in the final deck.</p>
      {/if}
    </details>
    <details open>
      <summary>Final relics · {summary.relics?.length ?? 0}</summary>
      {#if summary.relics?.length}
        <ul aria-label="Final relics">
          {#each summary.relics as relic}
            <li><ReplayIcon name="relic" size={15} /> <span>{entityName(relic)}</span></li>
          {/each}
        </ul>
      {:else}
        <p class="muted">No final relics recorded.</p>
      {/if}
    </details>
    <div class="verification">
      <p id="inspector-verification">{trace.verification === "experience_record" ? "Verified against campaign experience" : "Replayed from recorded actions"}</p>
      {#if trace.verification === "recorded_actions"}
        <button id="inspector-verify-model" disabled={verifying} onclick={verify}>Verify with model</button>
      {/if}
      {#if auditError}<p role="alert" class="loss">{auditError}</p>{/if}
    </div>
  </section>
{/if}

<style>
  section { display:grid; gap:.8rem; }
  .summary-overline { color:var(--muted); font:.72rem var(--mono); }
  h2 { font-size:2.05rem; color:var(--accent); }
  .loss { color:var(--danger); }
  .summary-stats { display:grid; grid-template-columns:repeat(4,minmax(0,1fr)); gap:.4rem; }
  dd { margin:.12rem 0 0; font-family:var(--mono); }
  details,.verification { padding-top:.65rem; border-top:1px solid var(--border); }
  details summary { font-size:.82rem; font-weight:600; cursor:pointer; }
  ul { display:grid; grid-template-columns:repeat(2,minmax(0,1fr)); gap:.25rem .7rem; margin-top:.48rem; }
  li { display:flex; align-items:center; gap:.25rem; min-width:0; font-size:.76rem; }
  li :global(svg) { flex:none; color:var(--warning); }
  .count { margin-left:auto; color:var(--muted); font-family:var(--mono); }
  .verification { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:.4rem; font-size:.77rem; }
</style>
