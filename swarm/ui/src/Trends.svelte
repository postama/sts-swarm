<script>
  import { untrack } from "svelte";
  import { downloadJson } from "./experiment_export.js";
  import { ascensionsFor, characterNames, shortExperiment } from "./metrics.js";
  import { aggregateTrends, campaignRounds, cardColumns, matchingRounds, mixMetrics, relicColumns,
    runEnderColumns, trendsJson, trendsMarkdown } from "./trends.js";

  const maxAnalyticsRequests = 4;
  let { report, session, analytics, analyticsRequests } = $props();
  let ascensionChoice = $state();
  let seriesChoice = $state("all");
  let character = $state("all");
  let minOffers = $state(1);
  let sortBy = $state("pickRate");
  let direction = $state("desc");
  let notice = $state("");

  let rounds = $derived(campaignRounds(report.experiments));
  let ascensions = $derived(ascensionsFor(rounds, "campaign_self_play"));
  let ascension = $derived(ascensions.includes(ascensionChoice) ? ascensionChoice : ascensions[0] ?? 0);
  let seriesOptions = $derived(new Map(rounds.filter(({ manifest }) => manifest.ascension === ascension)
    .map(({ manifest }) => [manifest.series_id, manifest.label])));
  let series = $derived(seriesOptions.has(seriesChoice) ? seriesChoice : "all");
  let filters = $derived({ ascension, series, character, minOffers: Math.max(0, Math.ceil(minOffers ?? 1)), sortBy, direction });
  let digests = $derived([...new Set(matchingRounds(rounds, filters).map(({ training }) => training.analytics_revision))]);
  let failed = $derived(digests.filter((digest) => analytics.get(digest) === "unavailable"));
  let pending = $derived(digests.some((digest) => !analytics.get(digest)?.version && !failed.includes(digest)));
  let view = $derived(aggregateTrends(rounds, analytics, filters));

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
    if (report.clearingCache) return;
    const slots = maxAnalyticsRequests - analyticsRequests.size;
    if (slots <= 0) return;
    const queued = digests.filter((digest) => !analytics.has(digest)).slice(0, slots);
    untrack(() => queued.forEach(load));
  });

  $effect(() => {
    filters;
    notice = "";
  });

  function sort(key) {
    direction = key === sortBy ? (direction === "asc" ? "desc" : "asc") : key === "name" ? "asc" : "desc";
    sortBy = key;
  }

  async function copyMarkdown() {
    try {
      await navigator.clipboard.writeText(trendsMarkdown(view));
      notice = "Trends copied.";
    } catch {
      notice = "Could not copy the trends. Check your clipboard permissions.";
    }
  }
</script>

<header class="page-head">
  <div><h1>Trends</h1><p class="muted">Full-Run Self-Play training rounds</p></div>
  <div class="flex flex-wrap gap-2">
    <button id="trends-copy" disabled={!view.roundsLoaded} onclick={copyMarkdown}>Copy Markdown</button>
    <button id="trends-export" disabled={!view.roundsLoaded}
      onclick={() => downloadJson(`campaign-trends-a${ascension}.json`, trendsJson(view))}>Export JSON</button>
  </div>
</header>

<section class="panel padded" aria-label="Trends filters">
  <div class="grid grid-cols-2 gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,2fr)_minmax(0,1fr)]">
    <label>Ascension
      {#key ascensions.join(",")}
        <select id="trends-ascension" value={ascension} onchange={(event) => {
          ascensionChoice = Number(event.currentTarget.value);
          seriesChoice = "all";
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
      }}>
        <option value="all">All series</option>
        {#each seriesOptions as [id, name] (id)}
          <option value={id}>{name ? `${name} · ${shortExperiment(id)}` : shortExperiment(id)}</option>
        {/each}
      </select>
    </label>
    <label>Character
      <select id="trends-character" bind:value={character}>
        {#each Object.entries(characterNames) as [key, name]}
          <option value={key}>{name}</option>
        {/each}
      </select>
    </label>
  </div>
  <div class="mt-3 flex flex-wrap items-center gap-3 text-sm muted">
    <p id="trends-status" role="status">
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
    {#if notice}<p role="status">{notice}</p>{/if}
  </div>
</section>

{#snippet dataTable(id, title, columns, rows, empty, sortable = false)}
  {#if rows.length}
    <!-- svelte-ignore a11y_no_noninteractive_tabindex (The scrollable table needs keyboard access.) -->
    <div class="overflow-x-auto" role="region" aria-labelledby={id} tabindex="0">
      <table aria-label={title}>
        <thead>
          <tr>
            {#each columns as [key, label]}
              <th scope="col" class:text-right={key !== "name"}
                aria-sort={sortable && sortBy === key ? (direction === "asc" ? "ascending" : "descending") : undefined}>
                {#if sortable}
                  <button class="min-h-8 border-0 bg-transparent px-0 py-0 text-inherit" onclick={() => sort(key)}>
                    {label}{#if sortBy === key}<span aria-hidden="true">{direction === "asc" ? "↑" : "↓"}</span>{/if}
                  </button>
                {:else}
                  {label}
                {/if}
              </th>
            {/each}
          </tr>
        </thead>
        <tbody>
          {#each rows as entry (entry.key)}
            <tr>
              {#each columns as [key, , format]}
                {#if key === "name"}
                  <th scope="row" class="text-slate-100" title={entry.key}>{entry.name}</th>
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
    <p class="empty border-t border-slate-700">{empty}</p>
  {/if}
{/snippet}

{#if view.roundsLoaded}
  <section class="panel padded" aria-labelledby="trends-mix">
    <div class="panel-heading"><h2 id="trends-mix">Decision &amp; Pathing Mix</h2></div>
    <dl class="grid grid-cols-2 gap-x-4 gap-y-4 sm:grid-cols-4">
      {#each mixMetrics as [key, label, format]}
        <div><dt>{label}</dt><dd class="text-xl" data-trend={key}>{format(view.mix[key])}</dd></div>
      {/each}
    </dl>
  </section>

  <section class="panel" aria-labelledby="trends-cards">
    <div class="panel-heading">
      <h2 id="trends-cards">Cards</h2>
      <label class="flex items-center gap-2">Min offers
        <input id="trends-min-offers" class="w-20" type="number" min="0" step="1" bind:value={minOffers} />
      </label>
    </div>
    {@render dataTable("trends-cards", "Cards", cardColumns, view.cards, "No cards meet the minimum offer count.", true)}
  </section>

  <section class="panel" aria-labelledby="trends-relics">
    <div class="panel-heading"><h2 id="trends-relics">Relics</h2></div>
    {@render dataTable("trends-relics", "Relics", relicColumns, view.relics, "No relics acquired in these rounds.")}
  </section>

  <section class="panel" aria-labelledby="trends-run-enders">
    <div class="panel-heading"><h2 id="trends-run-enders">Top Run-Enders</h2></div>
    {@render dataTable("trends-run-enders", "Top Run-Enders", runEnderColumns, view.runEnders, "No encounters ended a run in these rounds.")}
  </section>
{/if}
