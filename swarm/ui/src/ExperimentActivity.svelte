<script>
  import CharacterMark from "./CharacterMark.svelte";
  import { characterBadges } from "./entity_meta.js";
  import { seriesWork } from "./experiment_research.js";
  import { seriesPreset, statusTone } from "./metrics.js";

  let { group, report, showCompute, showWorkers, openDetail, highlights, inspect, showInsights, showComparison } = $props();
  let work = $derived(seriesWork(group, report.trainingManifestId));
  let steps = $derived(group.row.roundsTotal <= 12 ? Array.from({ length: group.row.roundsTotal }, (_, i) => i + 1) : []);
  let phaseWork = $derived(work.status === "Training" || work.status === "Training error" || work.preparingEvaluation || work.waitingForNext);
  const tone = (status) => statusTone(status === "Running" ? "Active" : status);
</script>

<section class="panel activity" aria-labelledby="activity-title">
  <div class="activity-state">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h2 id="activity-title" tabindex="-1" class="section-label">Experiment status</h2>
      <span class="badge {tone(work.status)}">{work.status === "Complete" ? "Completed" : work.status}</span>
    </div>
    <div class="activity-identity">
      <CharacterMark character={group.manifest.character} size={26} />
      <h3>{group.label}</h3>
    </div>
    {#if group.manifest.label}<p class="muted text-sm">{seriesPreset(group.manifest)}</p>{/if}
    <p class="round-caption">Round {work.round} of {group.row.roundsTotal} <span class="muted">· {work.phase}</span></p>
    <div class="round-track">
      <p class="muted text-xs">{group.row.roundsCompleted} of {group.row.roundsTotal} rounds trained</p>
      {#if steps.length}
        <div class="route-steps" aria-hidden="true">
          {#each steps as step}
            <span class:trained={step <= group.row.roundsCompleted} class:current={step === work.round}>{step}</span>
          {/each}
        </div>
      {:else}
        <progress class="research-progress" aria-label="Rounds trained" max={group.row.roundsTotal} value={group.row.roundsCompleted}></progress>
      {/if}
    </div>
    {#if work.status === "Queued" && !work.waitingForNext}
      <div class="compute-next">
        <h3>Compute needed</h3>
        <p class="activity-message">Waiting for a compatible worker to run {work.phase === "Held-out evaluation" ? "evaluation" : "self-play"}.</p>
        <p class="muted text-sm">{group.manifest.rounds} {group.manifest.rounds === 1 ? "round" : "rounds"} · {group.rounds.find(({ run }) => run)?.run.manifest.chunk_count ?? "—"} training runs/round{group.manifest.eval_runs ? ` · ${group.manifest.eval_runs} evaluation runs/round` : ""}</p>
        <div class="flex flex-wrap gap-x-4">
          <button class="text-button accent-text" onclick={showCompute}>Set up local compute →</button>
          {#if report.canSign}<button class="text-button" onclick={showWorkers}>Invite workers →</button>{/if}
        </div>
      </div>
    {:else if work.status === "Training"}
      <p class="activity-message">{work.trainingActive ? "Preparing or training the model from completed self-play." : "Self-play complete. Waiting for model training."}</p>
    {:else if work.status === "Training error"}
      <p class="activity-message error">{work.entry.trainingError ?? "Model training needs attention."}</p>
    {:else if work.preparingEvaluation}
      <p class="activity-message">Model trained. Waiting for evaluation to be scheduled.</p>
    {:else if work.waitingForNext}
      <p class="activity-message">Waiting for the next round to be scheduled.</p>
    {/if}
    {#if !phaseWork}
      <div class="workload-progress">
        <p class="muted text-xs">{work.completed} of {work.total} {work.phase === "Held-out evaluation" ? "evaluation" : "training"} runs completed</p>
        <progress class="research-progress" aria-label="Current workload" value={work.completed} max={work.total}></progress>
      </div>
    {/if}
    <div class="flex flex-wrap gap-x-4">
      <button class="text-button accent-text" id="featured-round-details" onclick={() => openDetail(work.entry.manifest.id)}>Round details →</button>
      {#if work.status === "Complete"}
        <button class="text-button" onclick={() => showInsights(group.manifest.ascension, group.id)}>Analytics →</button>
        <button class="text-button" onclick={showComparison}>Compare and export →</button>
      {/if}
    </div>
  </div>
  {#if highlights.length}
    <div class="activity-highlights">
      <h2 id="featured-runs" tabindex="-1">Runs to investigate</h2>
      {#each highlights as highlight (`${highlight.manifest.id}:${highlight.result.chunk_index}`)}
        <article class="highlight">
          <CharacterMark character={highlight.character} />
          <div class="min-w-0">
            <p class="text-sm"><strong>{highlight.label}</strong> <span class="muted">· {characterBadges[highlight.character]?.name}</span></p>
            <p class="highlight-score">{highlight.floors} {highlight.floors === 1 ? "floor" : "floors"} cleared <span class="muted">· {highlight.outcome}</span></p>
            <p class="muted text-xs">Round {highlight.manifest.round} · {highlight.manifest.phase === "eval" ? "Evaluation" : "Training"}</p>
          </div>
          <button class="text-button accent-text" data-highlight-replay
            aria-label={`Replay ${highlight.label.toLowerCase()}, seed ${highlight.seed}`}
            onclick={() => inspect(highlight.manifest, highlight.result.chunk_index)}>Replay ↗</button>
        </article>
      {/each}
    </div>
  {/if}
</section>

<style>
  .activity { min-width: 0; container-type: inline-size; }
  .activity-state, .activity-highlights { padding: clamp(.9rem, 2vw, 1.35rem); }
  .section-label { font: 550 .68rem/1.4 var(--mono); letter-spacing: .085em; text-transform: uppercase; color: var(--muted); }
  .activity-identity { display: flex; align-items: center; gap: .65rem; margin-block: .6rem .25rem; }
  .activity-identity :global(svg) { flex: none; }
  h3 { font: 400 clamp(1.25rem, 2.2vw, 1.75rem)/1.15 var(--serif); overflow-wrap: anywhere; }
  .round-caption { margin-top: .7rem; font-size: .875rem; font-weight: 550; }
  .round-caption span { font-weight: 400; }
  .round-track { margin-block: .75rem; }
  .route-steps { position: relative; display: flex; justify-content: space-between; gap: .1rem; max-width: 25rem; margin-block: .45rem .2rem; }
  .route-steps::before { content: ""; position: absolute; inset: 50% .6rem auto; border-top: 1px dashed var(--control-border); }
  .route-steps span {
    position: relative; display: grid; place-items: center; width: clamp(1.3rem, 3vw, 1.65rem); aspect-ratio: 1;
    font: 400 .7rem/1 var(--mono); border: 1px solid var(--control-border); border-radius: 50%; background: var(--surface);
  }
  .route-steps span.trained { background: var(--accent-wash); color: var(--accent); border-color: var(--accent); }
  .route-steps span.current { background: var(--accent); color: var(--on-accent); border-color: var(--accent); }
  .activity-message { margin-block: .4rem; font-size: .875rem; }
  .compute-next { margin-block: .75rem; border-top: 1px solid var(--border); padding-top: .8rem; }
  .compute-next h3 { font-size: 1.15rem; }
  @container (min-width: 650px) {
    .activity-state:has(.compute-next) { display: grid; column-gap: 1.5rem; grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr); }
    .activity-state:has(.compute-next) > :first-child { grid-column: 1 / -1; margin-bottom: .5rem; }
    .activity-state:has(.compute-next) > :not(.compute-next, :first-child) { grid-column: 1; }
    .compute-next {
      grid-column: 2; grid-row: 2 / span 7; align-self: stretch; margin: 0;
      border-top: 0; border-left: 1px solid var(--border); padding: 1rem clamp(.9rem, 3vw, 2.2rem);
      background: linear-gradient(90deg, var(--warning-wash), transparent);
    }
    .compute-next h3 { font-size: 1.45rem; }
  }
  .activity-highlights { border-top: 1px solid var(--border); }
  .highlight { display: grid; grid-template-columns: auto minmax(0, 1fr) auto; align-items: center; gap: .6rem; padding-block: .65rem; }
  .highlight + .highlight { border-top: 1px solid var(--border); }
  .highlight-score { line-height: 1.5; font-size: .84rem; }
  .highlight button { white-space: nowrap; }
</style>
