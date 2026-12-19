<script>
  import { onDestroy } from "svelte";
  import RetrievalProgress from "./RetrievalProgress.svelte";
  import CharacterMark from "./CharacterMark.svelte";
  import { behaviorPatterns } from "./behavior_patterns.js";
  import { characterBadges } from "./entity_meta.js";
  import { analyzeReplayPairs, inReplayWindow } from "./paired_analysis.js";
  import { floorLocation } from "./replay_trace.js";

  let { session, pairs, rounds, openEvidence, inspecting } = $props();
  const categories = ["Outcomes", "Decisions", "Resources", "Routes", "Observations"];
  const aggregate = behaviorPatterns();
  let controller;
  let running = $state(false);
  let started = $state(false);
  let stopped = $state(false);
  let progress = $state.raw();
  let elapsed = $state(0);
  let statuses = $state.raw(new Map());
  let findings = $state.raw([]);
  let active = $state();
  let showSingles = $state(false);
  let available = $derived(pairs.filter((pair) => inReplayWindow(session, pair)).length);
  let counts = $derived.by(() => {
    const values = { analyzed: 0, outside: 0, unavailable: 0, failed: 0 };
    for (const status of statuses.values()) values[status]++;
    return values;
  });
  let visible = $derived(findings.filter(({ affected }) => showSingles || affected > 1));

  function cancel() {
    if (!controller) return;
    controller.abort();
    controller = undefined;
    stopped = true;
    running = false;
  }

  onDestroy(cancel);
  $effect(() => { if (inspecting) cancel(); });

  async function analyze() {
    if (running || inspecting) return;
    const work = pairs.filter(({ id }) => statuses.get(id) !== "analyzed");
    const current = new AbortController();
    const start = performance.now();
    controller = current;
    started = true;
    stopped = false;
    running = true;
    statuses = new Map([...statuses].filter(([, status]) => status === "analyzed"));
    await analyzeReplayPairs(session, work, {
      signal: current.signal,
      progress(status) { if (!current.signal.aborted) progress = status; },
      record(pair, status, observations) {
        progress = undefined;
        statuses = new Map(statuses).set(pair.id, status);
        if (observations) {
          aggregate.add(observations);
          findings = aggregate.findings();
        }
        elapsed = performance.now() - start;
      },
    });
    if (controller === current) {
      controller = undefined;
      running = false;
      elapsed = performance.now() - start;
    }
  }

  function inspect(examples, index) {
    cancel();
    openEvidence(examples, index);
  }
</script>

<section class="patterns" aria-labelledby="behavior-patterns">
  <div class="heading">
    <div>
      <p class="source">Recorded gameplay</p>
      <h3 id="behavior-patterns">Behavioral differences</h3>
    </div>
    {#if running}
      <button onclick={cancel}>Cancel analysis</button>
    {:else if started && counts.analyzed === pairs.length}
      <span class="muted">Analysis complete</span>
    {:else}
      <button class="primary" disabled={inspecting || !available}
        onclick={analyze}>{started ? "Analyze remaining pairs" : "Analyze replay differences"}</button>
    {/if}
  </div>
  <p class="muted">Round {rounds[0].manifest.round} → Round {rounds[1].manifest.round} · {pairs.length} paired seeds · {available} pairs in the replay window</p>
  <p class="muted scope">Recorded-action playback runs locally, one pair at a time. It compares aligned rooms, outcomes, resources and recorded choices.</p>

  {#if started}
    <div class="coverage" role="status">
      <progress class="research-progress" aria-label="Replay pairs processed" value={statuses.size} max={pairs.length || 1}></progress>
      <strong>{statuses.size} of {pairs.length} pairs processed</strong>
      <span>{counts.analyzed} analyzed · {counts.outside} outside replay window · {counts.unavailable} could not be retrieved · {counts.failed} failed</span>
      {#if counts.analyzed !== pairs.length}
        <small>{stopped ? "Analysis canceled. " : ""}Findings reflect partial coverage.</small>
      {/if}
      {#if running}<RetrievalProgress status={progress} compact />{/if}
      {#if !running && elapsed > 0}<small>Last pass {(elapsed / 1000).toFixed(2)} s</small>{/if}
    </div>
  {:else if !available}
    <p class="muted scope">Detailed evidence requires both recordings to be eligible and retrievable.</p>
  {/if}

  {#if findings.some(({ affected }) => affected === 1)}
    <label class="singles"><input type="checkbox" bind:checked={showSingles} /> Include changes on one seed</label>
  {/if}

  {#each categories.filter((category) => visible.some((entry) => entry.category === category)) as category}
    <div class="category">
      <h4>{category}</h4>
      {#each visible.filter((entry) => entry.category === category) as finding (finding.id)}
        <div class="finding">
          <button class="finding-row" data-pattern={finding.pattern} aria-expanded={active === finding.id}
            onclick={() => { active = active === finding.id ? undefined : finding.id; }}>
            <span><strong>{finding.pattern}</strong><small>{finding.context}</small></span>
            <span><strong>{finding.examples.length} of {finding.eligible}</strong><small>{finding.affected} paired {finding.affected === 1 ? "seed" : "seeds"}</small></span>
            <span aria-hidden="true">{active === finding.id ? "−" : "+"}</span>
          </button>
          {#if active === finding.id}
            <div class="evidence">
              <p class="muted">{finding.examples.length} matching occurrences among {finding.eligible} eligible opportunities · {finding.opportunity}</p>
              {#each finding.examples as example, index}
                <button class="example" data-evidence-position={example.position} onclick={() => inspect(finding.examples, index)}>
                  <CharacterMark character={example.character} size={22} />
                  <span><strong>{characterBadges[example.character].name} · Seed {example.seed}</strong>
                    <small>{floorLocation(example)}{#if example.visits.some((visit) => visit > 1)} · Visit {example.visits.join(" → ")}{/if}</small>
                  </span>
                  <span class="values">{example.values.join(" → ")}</span><span aria-hidden="true">→</span>
                </button>
              {/each}
            </div>
          {/if}
        </div>
      {/each}
    </div>
  {/each}
  {#if started && !running && counts.analyzed && !visible.length}
    <p class="scope muted">{findings.length ? "Changes appeared on individual seeds. No changes recurred across seeds." : "No differences found among the supported recorded opportunities."}</p>
  {/if}
</section>

<style>
  .patterns { border-block-end:1px solid var(--border); margin-block:1.1rem; padding-block:.3rem 1.1rem; }
  .heading { display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:.65rem; margin-bottom:.3rem; }
  h3 { font:400 clamp(1.35rem,4vw,1.85rem)/1.12 var(--serif); }
  .source,h4 { font:600 .68rem var(--mono); letter-spacing:.08em; text-transform:uppercase; color:var(--muted); }
  p,.values,.coverage,.singles { font-size:.82rem; }
  .scope { margin-top:.4rem; }
  .coverage { display:flex; flex-wrap:wrap; align-items:center; gap:.35rem .8rem; margin:.65rem 0; padding:.65rem; background:var(--accent-wash); }
  progress { inline-size:min(100%,8rem); margin:0; }
  .singles input { inline-size:auto; }
  .singles { display:flex; align-items:center; gap:.4rem; margin-top:.75rem; }
  .category { margin-top:.8rem; }
  h4 { margin-bottom:.25rem; }
  .finding { border-top:1px solid var(--border); }
  .finding-row,.example { display:grid; align-items:center; gap:.55rem; width:100%; text-align:left; border:0; border-radius:0; }
  .finding-row { grid-template-columns:minmax(0,1fr) minmax(6rem,auto) auto; }
  .finding-row[aria-expanded=true],.example:hover { background:var(--accent-wash); }
  .example { grid-template-columns:auto minmax(0,1fr) minmax(0,1.2fr) auto; min-height:44px; }
  .example + .example { border-top:1px solid var(--border); }
  .example small,.finding-row small { display:block; color:var(--muted); }
  .values { overflow-wrap:anywhere; }
  .evidence { background:var(--surface-raised); padding:.45rem; }
  .evidence p { margin:.25rem .4rem; }
  @media (max-width:500px) {
    .example { grid-template-columns:auto minmax(0,1fr) auto; }
    .values { grid-row:2; grid-column:2; }
    .example > span:last-child { grid-row:1 / 3; grid-column:3; }
  }
</style>
