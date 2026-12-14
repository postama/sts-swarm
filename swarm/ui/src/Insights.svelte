<script>
  import { untrack } from "svelte";
  import { downloadJson } from "./experiment_export.js";
  import { characterBadges, entityTags } from "./entity_meta.js";
  import { ascensionsFor, shortExperiment } from "./metrics.js";
  import { aggregateTrends, campaignRounds, cardColumns, matchingRounds, mixMetrics, relicColumns,
    runEnderColumns, trendsJson, trendsMarkdown } from "./trends.js";

  const maxAnalyticsRequests = 4;
  let { report, session, analytics, analyticsRequests, showExperiments, initialFilters } = $props();
  let ascensionChoice = $state(untrack(() => initialFilters?.ascension));
  let seriesChoice = $state(untrack(() => initialFilters?.series ?? "all"));
  let character = $state("all");
  let minOffers = $state(1);
  let sortBy = $state("pickRate");
  let direction = $state("desc");
  let relicSort = $state();
  let runEnderSort = $state();
  let search = $state("");
  let query = $derived(search.trim().toLowerCase());
  let notice = $state("");

  let rounds = $derived(campaignRounds(report.experiments));
  let ascensions = $derived(ascensionsFor(rounds));
  let ascension = $derived(ascensions.includes(ascensionChoice) ? ascensionChoice : ascensions[0] ?? 0);
  let seriesOptions = $derived(new Map(rounds.filter(({ manifest }) => manifest.ascension === ascension)
    .map(({ manifest }) => [manifest.series_id, manifest.label])));
  let series = $derived(seriesOptions.has(seriesChoice) ? seriesChoice : "all");
  let filters = $derived({ ascension, series, character, minOffers: Math.max(0, Math.ceil(minOffers ?? 1)), sortBy, direction, relicSort, runEnderSort });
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
  <div><h1>Insights</h1><p class="muted">Full-Run Self-Play training rounds</p></div>
  <div class="flex flex-wrap gap-2">
    <button id="trends-copy" disabled={!view.roundsLoaded} onclick={copyMarkdown}>Copy Markdown</button>
    <button id="trends-export" disabled={!view.roundsLoaded}
      onclick={() => downloadJson(`campaign-trends-a${ascension}.json`, trendsJson(view))}>Export JSON</button>
  </div>
</header>

<section class="panel padded" aria-label="Insights filters">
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
        {#each Object.entries(characterBadges) as [key, { name }]}
          <option value={key}>{name}</option>
        {/each}
      </select>
    </label>
  </div>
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
                    <span class="dot" aria-hidden="true" style:background={entityTags[type].color}></span>{entry.name}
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
{:else if !pending && !view.roundsTotal}
  <div class="panel empty">
    <p>Insights appear after a Full-Run Self-Play round completes training.</p>
    <button class="mt-3" onclick={showExperiments}>View experiments</button>
  </div>
{/if}
