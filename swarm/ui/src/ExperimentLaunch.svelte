<script>
  import { onMount, tick } from "svelte";
  import { maxSeriesRounds } from "../../web/protocol.mjs";
  import { defaultArchitecture } from "../../web/tactical_schema.mjs";
  import CharacterMark from "./CharacterMark.svelte";
  import { characterBadges } from "./entity_meta.js";
  import { launchIssue, launchWorkload } from "./experiment_launch.js";
  import { short } from "./metrics.js";

  let { report, session, canLaunch, launched } = $props();
  let dialog;
  let advanced = $state();
  let viewportHeight = $state();
  let keyboardInset = $state(0);
  let generation = $state(0);
  let character = $state("all");
  let rounds = $state(3);
  let runs = $state(8);
  let evalRuns = $state(8);
  let startingChoice = $state();
  let models = $derived(report.learnedModels);
  let starting = $derived(startingChoice === "fresh" || models.some(({ digest }) => digest === startingChoice)
    ? startingChoice : models.length ? "latest" : "fresh");
  let revision = $derived(starting === "latest" ? models[0] : models.find(({ digest }) => digest === starting));
  let workload = $derived(launchWorkload(rounds, runs, evalRuns));
  let issue = $state();
  let submitting = $state(false);
  const number = new Intl.NumberFormat();

  function sizeToViewport() {
    const viewport = window.visualViewport;
    viewportHeight = viewport?.height;
    keyboardInset = viewport ? Math.max(0, window.innerHeight - viewport.height - viewport.offsetTop) : 0;
  }

  onMount(() => {
    const viewport = window.visualViewport;
    viewport?.addEventListener("resize", sizeToViewport);
    viewport?.addEventListener("scroll", sizeToViewport);
    return () => {
      viewport?.removeEventListener("resize", sizeToViewport);
      viewport?.removeEventListener("scroll", sizeToViewport);
    };
  });

  export async function open() {
    character = "all";
    rounds = 3;
    runs = 8;
    evalRuns = 8;
    startingChoice = undefined;
    issue = undefined;
    generation++;
    await tick();
    sizeToViewport();
    dialog.showModal();
  }

  async function showIssue(field, message) {
    issue = { id: field.id, message };
    if (advanced.contains(field)) advanced.open = true;
    await tick();
    field.focus();
    field.scrollIntoView({ block: "nearest" });
  }

  async function launch(event) {
    event.preventDefault();
    if (!canLaunch || submitting) return;
    const form = event.currentTarget;
    const invalid = [...form.elements].find((field) => field.willValidate && !field.validity.valid);
    if (invalid) {
      await showIssue(invalid, invalid.validationMessage);
      return;
    }
    const fields = new FormData(form);
    const numeric = (name) => Number(fields.get(name));
    const label = fields.get("label").trim();
    const config = {
      character, starting, rounds: numeric("rounds"), chunk_count: numeric("runs"), ascension: numeric("ascension"),
      start_seed: numeric("seed"), simulations: numeric("simulations"), learning_rate: numeric("learning_rate"),
      width: revision?.width ?? numeric("width"), layers: revision?.layers ?? numeric("layers"),
      heads: revision?.heads ?? numeric("heads"), eval_runs: numeric("eval_runs"),
      eval_start_seed: numeric("eval_start_seed"), ...(label ? { label } : {}),
    };
    const problem = launchIssue(config);
    if (problem) {
      await showIssue(form.querySelector(`#${problem[0]}`), problem[1]);
      return;
    }
    issue = undefined;
    submitting = true;
    try {
      if (await session.launch(config)) {
        launched(config.ascension);
        dialog.close();
      }
    } finally {
      submitting = false;
    }
  }
</script>

<svelte:window onresize={sizeToViewport} />
{#snippet fieldError(id)}
  {#if issue?.id === id}<span id={`${id}-error`} class="error text-xs" role="alert">{issue.message}</span>{/if}
{/snippet}
{#snippet field(id, label, name, value, min, max, step = 1)}
  <label>{label}
    <input {id} {name} {value} {min} {max} {step} type="number" required
      aria-invalid={issue?.id === id || undefined} aria-describedby={issue?.id === id ? `${id}-error` : undefined} />
    {@render fieldError(id)}
  </label>
{/snippet}

<dialog class="launch-dialog" bind:this={dialog} aria-labelledby="new-title"
  style:--launch-height={viewportHeight ? `${viewportHeight}px` : undefined}
  style:--keyboard-inset={`${keyboardInset}px`}
  oncancel={(event) => { if (submitting) event.preventDefault(); }}
  onclick={(event) => { if (event.target === dialog && !submitting) dialog.close(); }}>
  <div class="launch-header">
    <div><h2 id="new-title">New experiment</h2><p class="muted text-xs mt-1">Full-run self-play</p></div>
    <button type="button" aria-label="Close new experiment" disabled={submitting} onclick={() => dialog.close()}>Close</button>
  </div>
  {#key generation}
    <form id="experiment" novalidate onsubmit={launch} oninput={() => { issue = undefined; }}>
      <div class="launch-fields">
        <label class="col-span-full">Experiment name <input id="experiment-label" name="label" placeholder="Optional" maxlength="48" /></label>
        <fieldset class="col-span-full min-w-0">
          <legend class="mb-2 text-sm font-medium">Character</legend>
          <div class="character-options">
            {#each Object.entries(characterBadges) as [key, { name, color }]}
              <label style:--character-color={color}>
                <input class="sr-only" type="radio" name="character" value={key} bind:group={character} />
                <span><CharacterMark character={key} />{key === "all" ? "All four" : name}</span>
              </label>
            {/each}
          </div>
        </fieldset>
        <div class="launch-trio col-span-full">
          {@render field("ascension", "Ascension", "ascension", 0, 0, 13)}
          <label>Rounds
            <input id="rounds" name="rounds" type="number" min="1" max={maxSeriesRounds} bind:value={rounds} required
              aria-invalid={issue?.id === "rounds" || undefined} aria-describedby={issue?.id === "rounds" ? "rounds-error" : undefined} />
            {@render fieldError("rounds")}
          </label>
          <label>Runs per round
            <input id="runs" name="runs" type="number" min="1" max="1024" bind:value={runs} required
              aria-invalid={issue?.id === "runs" || undefined} aria-describedby={issue?.id === "runs" ? "runs-error" : undefined} />
            {@render fieldError("runs")}
          </label>
        </div>
        <label class="col-span-full">Starting model
          {#key models.map(({ digest }) => digest).join(",")}
            <select id="starting" value={starting} onchange={(event) => { startingChoice = event.currentTarget.value; }}>
              <option value="fresh">Fresh weights</option>
              {#if models.length}
                <option value="latest">Continue from latest ({short(models[0].digest)})</option>
                {#each models as { digest, round } (digest)}
                  <option value={digest}>Continue from round {round} ({short(digest)})</option>
                {/each}
              {/if}
            </select>
          {/key}
          {#if revision}
            <span class="muted text-xs">Inherits width {revision.width}, depth {revision.layers}, and {revision.heads} attention heads.</span>
          {/if}
        </label>
        <details class="launch-advanced col-span-full" bind:this={advanced}>
          <summary>Advanced configuration <span class="muted text-xs">{evalRuns || "No"} held-out runs per round</span></summary>
          <div class="advanced-groups">
            <fieldset><legend>Search</legend>
              {@render field("simulations", "MCTS simulations", "simulations", 4, 1, 64)}
            </fieldset>
            <fieldset><legend>Model</legend>
              {#key revision}
                <fieldset class="launch-trio" disabled={Boolean(revision)} aria-label="Architecture">
                  {@render field("width", "Width", "width", (revision ?? defaultArchitecture).width, 8, 128, 2)}
                  {@render field("layers", "Depth", "layers", (revision ?? defaultArchitecture).layers, 1, 4)}
                  {@render field("heads", "Heads", "heads", (revision ?? defaultArchitecture).heads, 1, 8)}
                </fieldset>
              {/key}
              {@render field("learning-rate", "Learning rate", "learning_rate", 0.003, 0.00001, 0.1, "any")}
            </fieldset>
            <fieldset><legend>Evaluation</legend>
              <div class="grid grid-cols-2 gap-3">
                <label>Held-out runs
                  <input id="eval-runs" name="eval_runs" type="number" min="0" max="256" bind:value={evalRuns} required
                    aria-invalid={issue?.id === "eval-runs" || undefined} aria-describedby={issue?.id === "eval-runs" ? "eval-runs-error" : undefined} />
                  {@render fieldError("eval-runs")}
                </label>
                {@render field("eval-start-seed", "Evaluation start seed", "eval_start_seed", 1000000, 0, Number.MAX_SAFE_INTEGER)}
              </div>
            </fieldset>
            <fieldset><legend>Reproducibility</legend>
              {@render field("seed", "Training start seed", "seed", 101, 0, Number.MAX_SAFE_INTEGER)}
            </fieldset>
          </div>
        </details>
        <div class="launch-workload col-span-full" aria-live="polite">
          {#if workload}
            <p><strong>{number.format(workload.total)} total runs</strong></p>
            <p>{number.format(workload.training)} training + {number.format(workload.heldOut)} evaluation</p>
          {:else}
            <p>Enter valid run and round counts to see the workload.</p>
          {/if}
        </div>
        {#if !report.activeWorkers}
          <p class="col-span-full muted text-sm">The experiment will wait for a worker. This browser starts compute only if you opt in.</p>
        {/if}
      </div>
      <div class="launch-footer">
        {#if report.error}
          <div class="notice-line error text-sm" role="alert">{report.error}
            <button type="button" class="text-button" onclick={session.dismissError}>Dismiss</button>
          </div>
        {/if}
        <button id="launch" class="primary w-full" disabled={!canLaunch || submitting}>{submitting ? "Launching…" : "Launch experiment"}</button>
      </div>
    </form>
  {/key}
</dialog>

<style>
  .launch-dialog {
    bottom: var(--keyboard-inset);
    max-height: min(90dvh, calc(var(--launch-height, 100dvh) - .5rem));
  }
  .launch-header h2 { font-size: 1.65rem; }
  .launch-trio { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: .65rem; }
  .character-options { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: .3rem; }
  .character-options label { cursor: pointer; }
  .character-options span {
    display: grid; gap: .35rem; place-items: center; padding: .55rem .1rem;
    border: 1px solid var(--border); border-radius: var(--radius); font-size: clamp(.67rem, 2.8vw, .78rem);
  }
  .character-options span:hover { background: var(--surface-raised); }
  .character-options input:checked + span {
    border-color: var(--character-color);
    background: color-mix(in srgb, var(--character-color) 12%, var(--surface));
  }
  .character-options input:focus-visible + span { outline: 2px solid var(--focus); outline-offset: 2px; }
  .launch-advanced { border-block: 1px solid var(--border); }
  .launch-advanced summary { cursor: pointer; padding: .8rem 0; font-weight: 550; font-size: .875rem; }
  .launch-advanced summary span { margin-left: .45rem; font-weight: 400; }
  .advanced-groups { display: grid; gap: .85rem; margin-bottom: 1rem; }
  .advanced-groups > fieldset { display: grid; gap: .5rem; padding: .5rem .65rem .65rem; border: 1px solid var(--border); border-radius: var(--radius); }
  .advanced-groups > fieldset > legend { margin-left: -.2rem; padding-inline: .2rem; color: var(--muted); font-size: .8rem; }
  input[aria-invalid="true"] { border-color: var(--danger); }
  .launch-workload { padding: .65rem .8rem; background: var(--accent-wash); border-radius: var(--radius); font-size: .875rem; }
  .launch-workload strong { color: var(--accent); }
</style>
