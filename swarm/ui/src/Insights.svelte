<script>
  const loadPairedEvaluation = () => import("./PairedEvaluation.svelte");
  import catalog from "virtual:replay-catalog";
  import CharacterMark from "./CharacterMark.svelte";
  import ReplayArt from "./ReplayArt.svelte";
  import ReplayCard from "./ReplayCard.svelte";
  import TrainingChart from "./TrainingChart.svelte";
  import { defaultEvaluationPair, evaluationRounds } from "./evaluation_pairs.js";
  import { cardCounts, cardResearch, trainingBehavior, trainingMetrics } from "./training_behavior.js";
  import { untrack } from "svelte";
  import { downloadJson } from "./experiment_export.js";
  import { characterBadges, encounterArt, entityTags } from "./entity_meta.js";
  import { ascensionsFor, groupSeries, shortExperiment } from "./metrics.js";
  import { aggregateTrends, campaignRounds, cardColumns, compareWindows, matchingRounds, mixMetrics, relicColumns,
    runEnderColumns, trendsJson, trendsMarkdown } from "./trends.js";

  const maxAnalyticsRequests = 4;
  let { report, session, analytics, analyticsRequests, showExperiments, showDiagnostics, initialFilters, saveFilters } = $props();
  let ascensionChoice = $state(untrack(() => initialFilters?.ascension));
  let seriesChoice = $state(untrack(() => initialFilters?.series ?? "all"));
  let character = $state(untrack(() => initialFilters?.character ?? "all"));
  let minOffers = $state(1);
  let sortBy = $state("pickRate");
  let direction = $state("desc");
  let relicSort = $state();
  let runEnderSort = $state();
  let search = $state("");
  let query = $derived(search.trim().toLowerCase());
  let notice = $state("");

  let tab = $state("training");
  let metric = $state("floors");
  let rangeStart = $state();
  let rangeEnd = $state();
  let selectedCard = $state();
  let selectedEncounter = $state();
  let comparison = $state.raw();
  let experimentGroups = $derived(groupSeries(report.experiments.filter(({ manifest }) => manifest.ascension === ascension)));
  let evaluations = $derived(experimentGroups.filter(({ id }) => series === "all" || id === series)
    .map(({ id, label, rounds }) => {
      const entries = evaluationRounds(rounds);
      return { id, label, entries, initial: defaultEvaluationPair(entries), enabled: rounds.some(({ run, evaluation }) => (run ?? evaluation)?.manifest.eval_runs > 0) };
    }));
  let rounds = $derived(campaignRounds(report.experiments));
  let ascensions = $derived(ascensionsFor(report.experiments));
  let ascension = $derived(ascensions.includes(ascensionChoice) ? ascensionChoice : ascensions[0] ?? 0);
  let seriesOptions = $derived(new Map(report.experiments.filter(({ manifest }) => manifest.ascension === ascension)
    .map(({ manifest }) => [manifest.series_id, manifest.label])));
  let series = $derived(seriesOptions.has(seriesChoice) ? seriesChoice : "all");
  let filters = $derived({ ascension, series, character, minOffers: Math.max(0, Math.ceil(minOffers ?? 1)), sortBy, direction, relicSort, runEnderSort });
  let digests = $derived([...new Set(matchingRounds(rounds, filters).map(({ training }) => training.analytics_revision))]);
  let failed = $derived(digests.filter((digest) => analytics.get(digest) === "unavailable"));
  let pending = $derived(digests.some((digest) => !analytics.get(digest)?.version && !failed.includes(digest)));
  let view = $derived(aggregateTrends(rounds, analytics, filters));

  const behavior = $derived(tab === "training" ? trainingBehavior(rounds, analytics, filters) : []);
  const seriesRounds = $derived(new Set(behavior.map(({ series }) => series)).size <= 1 ? behavior : []);
  const chronological = $derived(seriesRounds.filter((round, index) => {
    const start = seriesRounds.findIndex(({ id }) => id === rangeStart);
    const end = seriesRounds.findIndex(({ id }) => id === rangeEnd);
    return index >= Math.max(0, start) && (end < start || end < 0 || index <= end);
  }));
  $effect(() => {
    ascension; series;
    rangeStart = undefined;
    rangeEnd = undefined;
  });
  const discoveries = $derived(cardResearch(view.cards, chronological, filters.minOffers));
  const card = $derived(view.cards.find(({ key }) => key === selectedCard));
  const encounter = $derived(view.runEnders.find(({ key }) => key === selectedEncounter));
  const enders = $derived(view.runEnders.toSorted((a, b) => b.deaths - a.deaths).slice(0, 4));
  const metadata = $derived(card ? catalog.cards[card.key] : undefined);
  const countText = (counts, pct) => {
    if (!counts?.[1]) return "—";
    return `${(counts[0] / counts[1] * (pct ? 100 : 1)).toFixed(1)}${pct ? "%" : ""}`;
  };

  function load(digest) {
    const request = {};
    analyticsRequests.add(request);
    analytics.set(digest, request);
    void session.loadAnalytics(digest).then((rollup) => {
      if (rollup?.version !== 1 || !rollup.by_character) throw new Error("Invalid campaign rollup");
      if (analytics.get(digest) === request) analytics.set(digest, rollup);
    }).catch(() => {
      if (analytics.get(digest) === request) analytics.set(digest, "unavailable");
    }).finally(() => analyticsRequests.delete(request));
  }

  $effect(() => {
    if (report.clearingCache || tab !== "training") return;
    const slots = maxAnalyticsRequests - analyticsRequests.size;
    if (slots <= 0) return;
    const queued = digests.filter((digest) => !analytics.has(digest)).slice(0, slots);
    untrack(() => queued.forEach(load));
  });

  $effect(() => {
    filters;
    notice = "";
  });

  function nextSort(previous, key) {
    const direction = key === previous.key ? (previous.direction === "asc" ? "desc" : "asc") : key === "name" ? "asc" : "desc";
    return { key, direction };
  }

  function sortCards(key) {
    const next = nextSort({ key: sortBy, direction }, key);
    sortBy = next.key;
    direction = next.direction;
  }

  function searchRows(rows) {
    return rows.filter(({ name, key }) => name.toLowerCase().includes(query) || key.toLowerCase().includes(query));
  }

  async function copyMarkdown() {
    try {
      await navigator.clipboard.writeText(trendsMarkdown(view));
      notice = "Insights copied.";
    } catch {
      notice = "Could not copy the insights. Check your clipboard permissions.";
    }
  }
</script>

<header class="page-head">
  <div><h1>Insights</h1></div>
  <div class="flex flex-wrap gap-2" hidden={tab !== "training"}>
    <button id="trends-copy" disabled={!view.roundsLoaded} onclick={copyMarkdown}>Copy Markdown</button>
    <button id="trends-export" disabled={!view.roundsLoaded}
      onclick={() => downloadJson(`campaign-trends-a${ascension}.json`, trendsJson(view))}>Export JSON</button>
  </div>
</header>

<nav class="insights-nav" aria-label="Insights sources">
  <button aria-pressed={tab === "training"} onclick={() => { tab = "training"; }}>Training behavior</button>
  <button aria-pressed={tab === "evaluation"} onclick={() => { tab = "evaluation"; }}>Paired evaluation</button>
</nav>

<section class="panel padded" aria-label="Insights filters">
  <div class="grid grid-cols-2 gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,2fr)_minmax(0,1fr)]">
    <label>Ascension
      {#key ascensions.join(",")}
        <select id="trends-ascension" value={ascension} onchange={(event) => {
          ascensionChoice = Number(event.currentTarget.value);
          seriesChoice = "all";
          saveFilters({ ascension: ascensionChoice, series: seriesChoice, character });
        }}>
          {#each ascensions.length ? ascensions : [0] as level}
            <option value={level}>A{level}</option>
          {/each}
        </select>
      {/key}
    </label>
    <label class="col-span-2 row-start-2 sm:col-span-1 sm:row-auto">Series
      <select id="trends-series" value={series} onchange={(event) => {
        ascensionChoice = ascension;
        seriesChoice = event.currentTarget.value;
        saveFilters({ ascension, series: seriesChoice, character });
      }}>
        <option value="all">All series</option>
        {#each seriesOptions as [id, name] (id)}
          <option value={id}>{name ? `${name} · ${shortExperiment(id)}` : shortExperiment(id)}</option>
        {/each}
      </select>
    </label>
    <label>Character
      <select id="trends-character" value={character} onchange={(event) => {
        character = event.currentTarget.value;
        saveFilters({ ascension, series, character });
      }}>
        {#each Object.entries(characterBadges) as [key, { name }]}
          <option value={key}>{name}</option>
        {/each}
      </select>
    </label>
  </div>
  {#if tab === "training"}
  <div class="mt-3 flex flex-wrap items-center gap-3 text-sm muted">
    <p id="trends-status" class:loading={pending} role="status">
      {#if view.roundsTotal}
        {view.roundsLoaded}/{view.roundsTotal} rounds loaded
        {#if pending} · Fetching analytics…{/if}
        {#if failed.length} · Some analytics unavailable{/if}
      {:else}
        No trained rounds match these filters.
      {/if}
    </p>
    {#if failed.length}
      <button onclick={() => failed.forEach((digest) => analytics.delete(digest))}>Retry</button>
    {/if}
    {#if notice}
      <div class="notice-line" role="status">{notice}
        <button class="text-button" onclick={() => { notice = ""; }}>Dismiss</button>
      </div>
    {/if}
  </div>
  {/if}
</section>

{#snippet dataTable(id, title, type, columns, rows, empty, sorting, sort)}
  {#if rows.length}
    <!-- svelte-ignore a11y_no_noninteractive_tabindex (The scrollable table needs keyboard access.) -->
    <div class="table-scroll" role="region" aria-labelledby={id} tabindex="0">
      <table aria-label={title}>
        <thead>
          <tr>
            {#each columns as [key, label]}
              <th scope="col" class:text-right={key !== "name"}
                aria-sort={sorting.key === key ? (sorting.direction === "asc" ? "ascending" : "descending") : undefined}>
                <button class="text-button text-inherit" onclick={() => sort(key)}>
                  {label}{#if sorting.key === key}<span aria-hidden="true">{sorting.direction === "asc" ? "↑" : "↓"}</span>{/if}
                </button>
              </th>
            {/each}
          </tr>
        </thead>
        <tbody>
          {#each rows as entry (entry.key)}
            <tr>
              {#each columns as [key, , format]}
                {#if key === "name"}
                  <th scope="row" title={entry.key}>
                    <span class="dot" aria-hidden="true" style:background={entityTags[type].color}></span>
                    {#if type === "card"}<button class="text-button text-inherit" onclick={() => {
                      selectedCard = entry.key;
                      requestAnimationFrame(() => document.getElementById("card-study")?.scrollIntoView({ block: "nearest" }));
                    }}>{entry.name}</button>{:else}{entry.name}{/if}
                  </th>
                {:else}
                  <td class="text-right">{format(entry[key])}</td>
                {/if}
              {/each}
            </tr>
          {/each}
        </tbody>
      </table>
    </div>
  {:else}
    <p class="empty border-t rule">{empty}</p>
  {/if}
{/snippet}

{#if tab === "evaluation"}
  <section class="panel padded evaluation-intro">
    <h2>Behavior on matched seeds</h2>
    <p class="muted">Held-out evaluations use the same seed and character on both sides and select actions without training exploration.</p>
    {#each evaluations as entry (entry.id)}
      <div class="evaluation-entry">
        <strong>{entry.label || shortExperiment(entry.id)}</strong>
        {#if entry.initial}
          <button onclick={() => { comparison = { ...entry, character: character === "all" ? "" : character }; }}>Compare rounds →</button>
        {:else}
          <span class="muted">{entry.enabled ? "Waiting for two compatible completed evaluations." : "Evaluation is disabled for this series."}</span>
        {/if}
      </div>
    {:else}
      <p class="muted">Create an experiment to compare held-out evaluations.</p>
    {/each}
  </section>
  {#if comparison}
    {#await loadPairedEvaluation() then { default: PairedEvaluation }}
      <PairedEvaluation {session} {showDiagnostics} entries={evaluations.find(({ id }) => id === comparison.id)?.entries ?? comparison.entries}
        initial={comparison.initial} initialCharacter={comparison.character} title={comparison.label} close={() => { comparison = undefined; }} />
    {/await}
  {/if}
{:else if view.roundsLoaded || behavior.some(({ metrics }) => Object.keys(metrics).length)}
  <section class="panel padded research-lead" aria-labelledby="training-overview">
    <h2 id="training-overview">How play is changing</h2>
    <p class="muted">Training self-play · {view.roundsLoaded ? `${view.mix.runs} runs in loaded rollups` : "Waiting for round rollups"}</p>
    {#if seriesRounds.length > 1}
      <div class="round-range">
        <label>From <select id="training-range-start" bind:value={rangeStart} onchange={() => {
          if (rangeEnd && seriesRounds.findIndex(({ id }) => id === rangeEnd) < seriesRounds.findIndex(({ id }) => id === rangeStart)) rangeEnd = undefined;
        }}>
          <option value={undefined}>First training round</option>
          {#each seriesRounds as round (round.id)}<option value={round.id}>{round.label}</option>{/each}
        </select></label>
        <label>Through <select id="training-range-end" bind:value={rangeEnd} onchange={() => {
          if (seriesRounds.findIndex(({ id }) => id === rangeEnd) < seriesRounds.findIndex(({ id }) => id === rangeStart)) rangeStart = undefined;
        }}>
          <option value={undefined}>Latest training round</option>
          {#each seriesRounds as round (round.id)}<option value={round.id}>{round.label}</option>{/each}
        </select></label>
      </div>
      <p class="muted">Round range applies to trends. Detailed records cover all loaded rounds in this series.</p>
    {/if}
    <div class="findings">
      {#each ["floors", "claims", "campfire"] as id}
        {@const windows = compareWindows(chronological, (round) => round.metrics[id])}
        {@const latest = chronological.findLast((round) => round.metrics[id])}
        {@const pooled = behavior.reduce(([value, total], round) => {
          const [sum, samples] = round.metrics[id] ?? [0, 0];
          return [value + sum, total + samples];
        }, [0, 0])}
        <button aria-pressed={metric === id} onclick={() => { metric = id; }}>
          <small>{trainingMetrics[id][0]}</small>
          <strong>{windows.length && windows.every(({ counts }) => counts?.[1])
            ? windows.map(({ counts }) => countText(counts, trainingMetrics[id][2])).join(" → ")
            : countText(chronological.length ? latest?.metrics[id] : pooled, trainingMetrics[id][2])}</strong>
        </button>
      {/each}
    </div>
    {#if chronological.length}
      <label class="metric-select">Measure <select bind:value={metric}>
        {#each Object.entries(trainingMetrics) as [id, [label]]}<option value={id}>{label}</option>{/each}
      </select></label>
      <TrainingChart rounds={chronological} cells={(round) => round.metrics[metric]}
        label={trainingMetrics[metric][0]} denominator={trainingMetrics[metric][1]} percent={trainingMetrics[metric][2]} />
    {:else}
      <p class="muted">Choose a series to follow its training rounds in order.</p>
    {/if}
  </section>
{/if}

{#if tab === "training" && view.roundsLoaded}
  <section class="panel padded" aria-labelledby="card-discovery">
    <h2 id="card-discovery">What the agent is choosing</h2>
    <p class="muted">Card offers include rewards, other card packs, and merchant stock. Discovery requires at least {Math.max(3, filters.minOffers)} offers.</p>
    <div class="card-findings">
      {#each discoveries as { label, card: candidate } (label)}
        <button aria-pressed={selectedCard === candidate.key} onclick={() => { selectedCard = candidate.key; }}>
          <small>{label}</small><strong>{candidate.name}</strong>
          <span>{candidate.picked} selected / {candidate.offered} offered · {candidate.upgraded} upgraded
            {#if label.startsWith("Selection") && candidate.delta != null} · {candidate.delta > 0 ? "+" : ""}{(candidate.delta * 100).toFixed(1)} pp{/if}</span>
        </button>
      {:else}
        <p class="muted">More recorded offers are needed to rank cards.</p>
      {/each}
    </div>
    {#if card}
      <div class="card-study" id="card-study">
        <div class="illustration"><ReplayCard item={{ key: card.key }} type="card" detail /></div>
        <div>
          <div class="card-study-heading">
            <div><h3>{card.name}</h3>
              {#if metadata?.character && characterBadges[metadata.character]}<small><CharacterMark character={metadata.character} size={19} /> {characterBadges[metadata.character].name}</small>
              {:else}<small>Shared or general pool</small>{/if}
            </div>
            <button class="text-button" onclick={() => { selectedCard = undefined; }}>Close details</button>
          </div>
          <p>Selected in {card.picked} of {card.offered} offers · {card.upgraded} upgrades</p>
          {#if chronological.length}<TrainingChart rounds={chronological} cells={(round) => cardCounts(round, card.key)}
            label="Selection rate" percent denominator="Selections / individual recorded offers" />{/if}
          {#if card.picked}<p class="muted">Associated outcomes across picks · {card.avgFloors.toFixed(1)} mean floors · {(card.winRate * 100).toFixed(1)}% wins</p>{/if}
        </div>
      </div>
    {/if}
  </section>

  <section class="panel padded" aria-labelledby="ending-discovery">
    <h2 id="ending-discovery">Where runs end</h2>
    <p class="muted">Recorded encounters and events that ended training runs.
      {#if view.losses != null}Shares use {view.losses} total {view.losses === 1 ? "loss" : "losses"} in the loaded rounds.
      {:else}Loss totals are unavailable for some loaded rounds.{/if}</p>
    <div class="ending-list">
      {#each enders as item (item.key)}
        <button aria-pressed={selectedEncounter === item.key} onclick={() => { selectedEncounter = item.key; }}>
          <span class="ending-art"><ReplayArt subject={encounterArt(item.name)} /></span><strong>{item.name}</strong>
          <span>{item.deaths} {item.deaths === 1 ? "loss" : "losses"}</span>
          <span>{item.lossShare == null ? "—" : (item.lossShare * 100).toFixed(1) + "%"}</span>
          {#if item.lossShare != null}<i aria-hidden="true" style:--share={item.lossShare * 100 + "%"}></i>{/if}
        </button>
      {:else}<p class="muted">No attributed losses in the loaded rounds.</p>{/each}
    </div>
    {#if encounter && chronological.length}
      <h3>{encounter.name}</h3>
      <TrainingChart rounds={chronological} cells={(round) => round.deaths && [round.deaths.get(encounter.key) ?? 0, round.losses]}
        label="Share of training losses" percent denominator="Losses attributed to this encounter or event / all losses" />
    {/if}
  </section>

  <details class="panel padded">
    <summary>Decision and pathing totals</summary>
    <dl class="grid grid-cols-2 gap-x-4 gap-y-4 sm:grid-cols-4">
      {#each mixMetrics as [key, label, format]}
        <div><dt>{label}</dt><dd class="text-xl" data-trend={key}>{format(view.mix[key])}</dd></div>
      {/each}
    </dl>
  </details>

  <h2>Detailed records</h2>
  <section class="panel" aria-labelledby="trends-cards">
    <div class="panel-heading">
      <h2 id="trends-cards">Cards</h2>
      <div class="grid w-full grid-cols-[minmax(0,1fr)_auto] items-end gap-2 sm:w-auto">
        <label>Search cards and relics
          <input id="trends-search" type="search" placeholder="Search by name" bind:value={search} />
        </label>
        <label>Min offers
          <input id="trends-min-offers" class="w-20" type="number" min="0" step="1" bind:value={minOffers} />
        </label>
      </div>
    </div>
    {@render dataTable("trends-cards", "Cards", "card", cardColumns, searchRows(view.cards),
      query ? "No matching cards." : "No cards meet the minimum offer count.", { key: sortBy, direction }, sortCards)}
  </section>

  <section class="panel" aria-labelledby="trends-relics">
    <div class="panel-heading"><h2 id="trends-relics">Relics</h2></div>
    {@render dataTable("trends-relics", "Relics", "relic", relicColumns, searchRows(view.relics),
      query ? "No matching relics." : "No relics acquired in these rounds.",
      relicSort ?? { key: "acquired", direction: "desc" },
      (key) => { relicSort = nextSort(relicSort ?? { key: "acquired", direction: "desc" }, key); })}
  </section>

  <section class="panel" aria-labelledby="trends-run-enders">
    <div class="panel-heading"><h2 id="trends-run-enders">Top Run-Enders</h2></div>
    {@render dataTable("trends-run-enders", "Top Run-Enders", "enemy", runEnderColumns, view.runEnders, "No encounters ended a run in these rounds.",
      runEnderSort ?? { key: "deaths", direction: "desc" },
      (key) => { runEnderSort = nextSort(runEnderSort ?? { key: "deaths", direction: "desc" }, key); })}
  </section>
{:else if tab === "training" && !pending && !view.roundsTotal}
  <div class="panel empty">
    <p>{report.experiments.length ? "Insights appear after a matching Full-Run Self-Play round completes training." : "Create an experiment to start recording training behavior."}</p>
    <button class="mt-3" onclick={showExperiments}>View experiments</button>
  </div>
{:else if tab === "training" && !pending && !view.roundsLoaded && !behavior.some(({ metrics }) => Object.keys(metrics).length)}
  <p class="panel empty">Training analytics are unavailable for the selected rounds.</p>
{/if}

<style>
  h2 { font:400 clamp(1.4rem,4vw,1.85rem)/1.14 var(--serif); }
  h3 { font:400 1.25rem var(--serif); }
  .insights-nav { display:flex; gap:.5rem; border-bottom:1px solid var(--border); margin-bottom:.7rem; }
  .insights-nav button { border:0; border-bottom:2px solid transparent; border-radius:0; }
  .insights-nav button[aria-pressed=true] { border-color:var(--accent); color:var(--accent); }
  .research-lead { background:radial-gradient(ellipse at right top,var(--accent-wash),transparent 65%),var(--surface); }
  .research-lead > p,.evaluation-intro > p,.padded > p { margin-block:.3rem .6rem; font-size:.85rem; }
  .findings,.card-findings { display:grid; grid-template-columns:repeat(auto-fit,minmax(min(100%,10.5rem),1fr)); gap:.45rem; margin-block:.75rem; }
  .findings button,.card-findings button { display:grid; justify-items:start; align-content:start; gap:.25rem; text-align:left; min-width:0; }
  .findings strong { display:block; font:400 clamp(1.25rem,4vw,1.75rem) var(--serif); }
  .findings small,.card-findings small,.card-findings span { display:block; color:var(--muted); font-size:.75rem; }
  button[aria-pressed=true] { background:var(--accent-wash); }
  .card-findings strong { display:block; font:600 1rem var(--serif); overflow-wrap:anywhere; }
  .card-study { display:grid; grid-template-columns:minmax(6.5rem,9rem) minmax(0,1fr); gap:1rem; padding-block:.85rem; border-top:1px solid var(--border); }
  .card-study-heading,.evaluation-entry { display:flex; justify-content:space-between; align-items:center; gap:.6rem; flex-wrap:wrap; }
  .card-study-heading small { display:flex; gap:.3rem; align-items:center; color:var(--muted); }
  .ending-list { max-width:42rem; margin-block:.65rem; }
  .ending-list button { display:grid; grid-template-columns:2.8rem minmax(0,1fr) auto 4rem; align-items:center; gap:.4rem; width:100%; text-align:left; position:relative; border:0; border-top:1px solid var(--border); border-radius:0; }
  .ending-list button i { position:absolute; bottom:0; left:0; height:2px; width:var(--share); background:var(--accent); }
  .ending-art { color:var(--danger); }
  .ending-list button span:last-of-type { text-align:right; }
  .round-range { display:flex; flex-wrap:wrap; gap:.5rem .85rem; margin-top:.65rem; }
  .round-range label { display:flex; align-items:center; gap:.35rem; }
  .metric-select { display:inline-flex; gap:.5rem; align-items:center; max-width:100%; }
  .metric-select select { min-width:0; }
  .evaluation-entry { padding:.65rem 0; border-top:1px solid var(--border); }
  @media(max-width:500px) {
    .findings { grid-template-columns:repeat(3,minmax(0,1fr)); }
    .findings button { padding-inline:.3rem; }
    .findings strong { font-size:1.05rem; }
    .card-study { grid-template-columns:1fr; }
    .illustration { max-width:9rem; }
  }
</style>
