<script>
  import { onMount, tick } from "svelte";
  import { defaultArchitecture } from "../../web/tactical_schema.mjs";
  import CharacterMark from "./CharacterMark.svelte";
  import { characterBadges } from "./entity_meta.js";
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
  let evalStartSeed = $state(1000000);
  let startSeed = $state(101);
  let initSeed = $state(101);
  let modeChoice = $state("fresh");
  let resumeChoice = $state("latest");
  let models = $derived(report.learnedModels);
  let launchMode = $derived(modeChoice === "resume" && models.length ? "resume" : "fresh");
  let starting = $derived(
    launchMode === "fresh"
      ? "fresh"
      : (resumeChoice === "latest" || models.some(({ digest }) => digest === resumeChoice) ? resumeChoice : "latest"),
  );
  let revision = $derived(
    launchMode === "resume"
      ? (starting === "latest" ? models[0] : models.find(({ digest }) => digest === starting))
      : undefined,
  );
  let workload = $derived(
    [rounds, runs, evalRuns].every(Number.isSafeInteger) && rounds > 0 && runs > 0 && evalRuns >= 0
      ? { training: rounds * runs, heldOut: rounds * evalRuns, total: rounds * (runs + evalRuns) }
      : undefined,
  );
  let coverage = $state({ status: "checking" });
  let issue = $state();
  let submitting = $state(false);
  const number = new Intl.NumberFormat();
  const maxSeriesRounds = $derived(report.protocol?.maxSeriesRounds ?? 200);

  $effect(() => {
    const config = {
      start_seed: startSeed,
      chunk_count: runs,
      rounds,
      eval_runs: evalRuns,
      eval_start_seed: evalStartSeed,
      launch_mode: launchMode,
      parent_model_revision: revision?.digest,
    };
    let current = true;
    coverage = { status: "checking" };
    void session.heldOutSeedCoverage(config).then((value) => {
      if (current) coverage = value;
    }).catch(() => {
      if (current) coverage = { status: "unknown" };
    });
    return () => { current = false; };
  });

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
    evalStartSeed = 1000000;
    startSeed = 101;
    initSeed = 101;
    modeChoice = "fresh";
    resumeChoice = "latest";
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
      character,
      launch_mode: launchMode,
      starting,
      ...(launchMode === "fresh"
        ? { init_seed: numeric("init_seed") }
        : { parent_model_revision: revision?.digest }),
      rounds: numeric("rounds"), chunk_count: numeric("runs"), ascension: numeric("ascension"),
      start_seed: numeric("seed"), simulations: numeric("simulations"), learning_rate: numeric("learning_rate"),
      width: revision?.width ?? numeric("width"), layers: revision?.layers ?? numeric("layers"),
      heads: revision?.heads ?? numeric("heads"), eval_runs: numeric("eval_runs"),
      eval_start_seed: numeric("eval_start_seed"), ...(label ? { label } : {}),
    };
    const problem = await session.validateLaunch(config);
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
        <fieldset class="col-span-full min-w-0">
          <legend class="mb-2 text-sm font-medium">Starting point</legend>
          <div class="mode-options">
            <label>
              <input class="sr-only" type="radio" name="launch_mode" value="fresh" checked={launchMode === "fresh"}
                onchange={() => { modeChoice = "fresh"; }} />
              <span>Fresh weights</span>
            </label>
            <label class:disabled={!models.length}>
              <input class="sr-only" type="radio" name="launch_mode" value="resume" checked={launchMode === "resume"}
                disabled={!models.length} onchange={() => { modeChoice = "resume"; }} />
              <span>Resume checkpoint</span>
            </label>
          </div>
          {#if launchMode === "fresh"}
            <p class="muted text-xs mt-2">Starts with freshly initialized weights (from the initialization seed) and fresh optimizer state.</p>
          {:else}
            <label class="mt-2">Parent checkpoint
              {#key models.map(({ digest }) => digest).join(",")}
                <select id="starting" value={starting} onchange={(event) => { resumeChoice = event.currentTarget.value; }}>
                  <option value="latest">Latest learned ({short(models[0].digest)} · round {models[0].round})</option>
                  {#each models as { digest, round } (digest)}
                    <option value={digest}>Round {round} ({short(digest)})</option>
                  {/each}
                </select>
              {/key}
              {@render fieldError("starting")}
            </label>
            {#if revision}
              <p class="muted text-xs mt-1">
                Persists parent <code class="font-mono">{short(revision.digest)}</code>, carries forward its optimizer state
                (tactical step {revision.step}, strategic step {revision.strategicStep}), and inherits {revision.width}×{revision.layers}×{revision.heads}.
              </p>
            {/if}
            {#if coverage.status === "unknown"}
              <p class="muted text-xs mt-1" role="status">
                Held-out seed coverage is unknown because checkpoint ancestry is incomplete. Known ancestor training ranges are still checked.
              </p>
            {/if}
          {/if}
        </fieldset>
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
                <label>Evaluation start seed
                  <input id="eval-start-seed" name="eval_start_seed" type="number" min="0" max={Number.MAX_SAFE_INTEGER} bind:value={evalStartSeed} required
                    aria-invalid={issue?.id === "eval-start-seed" || undefined} aria-describedby={issue?.id === "eval-start-seed" ? "eval-start-seed-error" : undefined} />
                  {@render fieldError("eval-start-seed")}
                </label>
              </div>
            </fieldset>
            <fieldset><legend>Reproducibility</legend>
              <div class="grid gap-3" class:grid-cols-2={launchMode === "fresh"}>
                {#if launchMode === "fresh"}
                  <label>Initialization seed
                    <input id="init-seed" name="init_seed" type="number" min="0" max={Number.MAX_SAFE_INTEGER} bind:value={initSeed} required
                      aria-invalid={issue?.id === "init-seed" || undefined} aria-describedby={issue?.id === "init-seed" ? "init-seed-error" : undefined} />
                    {@render fieldError("init-seed")}
                  </label>
                {/if}
                <label>Training start seed
                  <input id="seed" name="seed" type="number" min="0" max={Number.MAX_SAFE_INTEGER} bind:value={startSeed} required
                    aria-invalid={issue?.id === "seed" || undefined} aria-describedby={issue?.id === "seed" ? "seed-error" : undefined} />
                  {@render fieldError("seed")}
                </label>
              </div>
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
  .character-options label, .mode-options label { cursor: pointer; }
  .mode-options { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: .45rem; }
  .mode-options label.disabled { cursor: not-allowed; opacity: .55; }
  .mode-options span {
    display: grid; place-items: center; padding: .55rem .65rem;
    border: 1px solid var(--border); border-radius: var(--radius); font-size: .84rem; font-weight: 500;
  }
  .mode-options input:checked + span {
    border-color: var(--accent);
    background: var(--accent-wash);
    color: var(--accent);
  }
  .mode-options input:focus-visible + span { outline: 2px solid var(--focus); outline-offset: 2px; }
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
