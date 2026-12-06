<script>
  import { onMount, tick } from "svelte";
  import CombatTrace from "./CombatTrace.svelte";
  import { campaignCharacter, characterBadges, entityName, entityTags } from "./entity_meta.js";
  import { seedRange, workloadNames } from "./metrics.js";
  import { RunPlayback } from "./run_playback.svelte.js";

  let { session, manifest, chunk, close } = $props();
  const playback = new RunPlayback();
  const start = $derived(manifest.start_seed + chunk * manifest.chunk_size);
  const end = $derived(start + (manifest.chunk_size - 1));
  const campaign = $derived(manifest.workload === "campaign_self_play");
  let dialog;
  let workspace;
  let input = $state();
  let seed = $state();
  let trace = $state.raw();
  let inventorySummary = $state.raw();
  let deckOpen = $state(false);
  let actFilter = $state(0);
  let request;
  let recordedTrace;
  let pending = $state("");
  let error = $state("");

  const outcomes = { won: "Won", lost: "Lost", capped: "Capped" };
  const acts = ["", "I", "II", "III", "IV"];
  const rooms = {
    neow: "Neow", combat: "Combat", elite: "Elite", boss: "Boss", event: "Event",
    shop: "Shop", campfire: "Campfire", treasure: "Treasure",
  };
  const verification = $derived({
    experience_record: campaign ? "Verified against campaign experience" : "Verified against Tactical experience",
    recorded_actions: "Replayed from recorded actions",
  });
  const character = $derived(characterBadges[campaign ? campaignCharacter(manifest.character, seed) : "ironclad"]);
  const floor = $derived(playback.activeFloor);
  const latest = $derived(playback.floors.at(-1));
  const availableActs = $derived([...new Set(playback.floors.map(({ act }) => act).filter(Boolean))]);
  const visibleFloors = $derived(playback.floors.map((entry, index) => ({ entry, index }))
    .filter(({ entry }) => !actFilter || entry.act === actFilter));
  const scrubberIndex = $derived(visibleFloors.findIndex(({ index }) => index === playback.activeFloorIndex));
  const deck = $derived(inventory(inventorySummary?.final_deck ?? []));

  onMount(() => {
    dialog.showModal();
    void replay(start);
    return () => request?.abort();
  });

  function dismiss(event) {
    event.preventDefault();
    request?.abort();
    dialog.close();
    close();
  }

  function traceFloors(completed) {
    return completed.floors ?? [{ kind: "combat", combat: completed.combat }];
  }

  async function replay(value, mode = "playback") {
    if (!Number.isSafeInteger(value) || value < start || value > end) return;
    request?.abort();
    const { signal } = request = new AbortController();
    const previousTrace = mode === "verify" ? trace : undefined;
    input = value;
    seed = value;
    trace = undefined;
    inventorySummary = previousTrace?.summary;
    deckOpen = false;
    actFilter = 0;
    playback.reset();
    workspace.scrollTop = 0;
    error = "";
    pending = mode;
    try {
      // Recorded actions and their verified trace are immutable for this inspector's chunk.
      // Keep one seed so replaying it can reset the cursor without rerunning the worker.
      const cached = mode === "playback" && recordedTrace?.summary.seed === value ? recordedTrace : undefined;
      const completed = cached
        ? await tick().then(() => cached)
        : await session.inspect(manifest.id, chunk, value, {
          mode,
          signal,
          onFloor: (entry) => {
            if (!signal.aborted) playback.appendFloor(entry);
          },
        });
      if (signal.aborted) return;
      if (mode === "playback") recordedTrace = completed;
      playback.complete(traceFloors(completed));
      inventorySummary = completed.summary;
      trace = completed;
    } catch (reason) {
      if (!signal.aborted) {
        playback.reset();
        if (previousTrace) playback.complete(traceFloors(previousTrace));
        actFilter = 0;
        trace = previousTrace;
        error = reason.message;
      }
    } finally {
      if (!signal.aborted) pending = "";
    }
  }

  function floorTitle(entry) {
    return entry.floor ? `Act ${acts[entry.act]} · Floor ${entry.floor} · ${rooms[entry.kind]}` : rooms[entry.kind];
  }

  function filterAct(act) {
    actFilter = act;
    if (act && floor?.act !== act) playback.jumpToFloor(visibleFloors[0]?.index);
  }

  function step(direction) {
    if (direction > 0) playback.stepForward();
    else playback.stepBack();
    if (actFilter) actFilter = playback.activeFloor.act;
  }

  function inventory(items) {
    const counts = new Map();
    for (const item of items) {
      const name = entityName(item);
      counts.set(name, (counts.get(name) ?? 0) + 1);
    }
    return [...counts.entries()];
  }
</script>

<dialog id="run-inspector" bind:this={dialog} aria-labelledby="inspector-title" oncancel={dismiss}
  class="h-dvh max-h-none max-w-none overflow-hidden rounded-none border-0 p-0 open:flex open:flex-col sm:h-[92dvh] sm:max-w-6xl sm:rounded-2xl sm:border">
  <header class="sticky top-0 z-10 shrink-0 border-b border-slate-700 bg-[#151d2a] pt-[env(safe-area-inset-top)]">
    <div class="flex items-center justify-between gap-3 px-4 py-2 sm:px-6 sm:py-3">
      <div>
        <h2 id="inspector-title" class="text-lg sm:text-xl">Run Inspector</h2>
        <p class="muted text-xs">{workloadNames[manifest.workload]} · {seedRange(manifest, chunk)}</p>
      </div>
      <button onclick={dismiss}>Close</button>
    </div>

    <div class="grid gap-2 px-4 pb-3 sm:grid-cols-2 sm:gap-4 sm:px-6">
      <form class="flex flex-wrap items-end gap-2 min-[350px]:flex-nowrap" onsubmit={(event) => { event.preventDefault(); void replay(input); }}>
        <label class="flex-1 min-w-28 gap-1 text-xs">Seed
          <input id="inspector-seed" class="min-h-11" type="number" min={start} max={end} step="1" bind:value={input} required />
        </label>
        <button type="button" aria-label="Previous seed" disabled={seed <= start}
          onclick={() => replay(seed - 1)}>←</button>
        <button type="button" aria-label="Next seed" disabled={seed >= end}
          onclick={() => replay(seed + 1)}>→</button>
        <button type="submit" class="primary" disabled={input == null || (pending && input === seed)}>Replay</button>
      </form>
      {#if campaign}
        <div class="flex items-end gap-3">
          <label class="shrink-0 gap-1 text-xs">Act
            <select id="inspector-act" class="min-h-11" value={actFilter} disabled={!availableActs.length}
              onchange={(event) => filterAct(Number(event.currentTarget.value))}>
              <option value={0}>All acts</option>
              {#each availableActs as act (act)}
                <option value={act}>Act {acts[act]}</option>
              {/each}
            </select>
          </label>
          <label class="flex-1 gap-1 text-xs">
            <span>Floor scrubber{visibleFloors.length ? ` · ${scrubberIndex + 1} / ${visibleFloors.length}` : ""}</span>
            <input id="inspector-scrubber" class="h-11 cursor-pointer border-0 bg-transparent p-0 accent-emerald-300"
              type="range" min="0" max={Math.max(0, visibleFloors.length - 1)} value={Math.max(0, scrubberIndex)}
              aria-valuetext={floor && floorTitle(floor)} disabled={visibleFloors.length < 2}
              oninput={(event) => playback.jumpToFloor(visibleFloors[event.currentTarget.valueAsNumber].index)} />
          </label>
        </div>
      {/if}
    </div>

    <section aria-label="Run HUD" class="relative border-t border-slate-700 bg-slate-950/35 px-4 py-2 sm:px-6">
      <div class="flex items-center justify-between gap-2 sm:justify-start sm:gap-8">
        <dl class="flex flex-1 flex-wrap gap-x-4 gap-y-2 sm:flex-none sm:gap-x-7">
          <div><dt>{campaign ? "HP" : "Final HP"}</dt><dd class="mt-0 text-sm" id="inspector-current-hp">{floor?.before?.hp ?? inventorySummary?.hp ?? "—"}{inventorySummary ? `/${inventorySummary.max_hp}` : ""}</dd></div>
          <div><dt>Gold</dt><dd class="mt-0 text-sm" id="inspector-gold">{floor?.before?.gold ?? "—"}</dd></div>
          <div><dt>Act / Floor</dt><dd class="mt-0 text-sm" id="inspector-location">{floor?.act ? `${acts[floor.act]} / ${floor.floor}` : "—"}</dd></div>
        </dl>
        {#if character}
          <span class="badge hidden sm:inline-flex" style:color={character.color}>{character.name}</span>
        {/if}
        <details class="shrink-0" bind:open={deckOpen}>
          <summary class="cursor-pointer rounded-lg border border-slate-600 px-2 py-2 text-sm font-medium sm:px-3">
            Deck{inventorySummary ? ` · ${inventorySummary.final_deck.length}` : ""}
          </summary>
          <div class="absolute inset-x-4 top-full z-10 max-h-52 overflow-auto rounded-xl border border-slate-600 bg-slate-900 p-3 shadow-xl sm:inset-x-auto sm:w-72">
            {#if inventorySummary}
              <h3 class="text-sm font-semibold" style:color={entityTags.card.color}>Final deck</h3>
              <ul class="mt-2 grid gap-1 text-sm">
                {#each deck as [name, count] (name)}
                  <li class="flex justify-between gap-2"><span>{name}</span>{#if count > 1}<span class="muted">×{count}</span>{/if}</li>
                {:else}
                  <li class="muted">Empty</li>
                {/each}
              </ul>
            {:else}
              <p class="muted text-sm">Available after replay.</p>
            {/if}
          </div>
        </details>
      </div>
      <div class="mt-2 flex items-center gap-2 text-xs">
        <span class="shrink-0 font-medium" style:color={entityTags.relic.color}>Final relics</span>
        {#if inventorySummary?.relics.length}
          <!-- svelte-ignore a11y_no_noninteractive_tabindex (The relic strip can overflow horizontally.) -->
          <ul class="flex min-w-0 gap-1.5 overflow-x-auto rounded pr-1" aria-label="Final relics" tabindex="0">
            {#each inventorySummary.relics as relic}
              <li class="badge shrink-0" title={relic.key}>{entityName(relic)}</li>
            {/each}
          </ul>
        {:else}
          <span class="muted">{inventorySummary ? "None" : "—"}</span>
        {/if}
      </div>
    </section>
  </header>

  <div bind:this={workspace} class="min-h-0 flex-1 overflow-y-auto overscroll-contain bg-[#101621] p-4 pb-[max(1rem,env(safe-area-inset-bottom))] sm:p-6">
    {#if pending}
      <p role="status" class="muted mb-3 text-sm">
        {pending === "verify" ? "Auditing seed" : "Replaying seed"} {seed}{latest ? ` · ${floorTitle(latest)}` : ""}…
      </p>
    {/if}
    {#if error}
      <p role="alert" class="error mb-3 break-words text-sm">{error}</p>
    {/if}
    {#if trace}
      {@const summary = trace.summary}
      <section id="inspector-summary" data-outcome={summary.outcome} class="panel padded mb-4 grid gap-3">
        <div class="flex flex-wrap items-center gap-2">
          <h2>Seed {summary.seed}</h2>
          {#if character}<span class="badge sm:hidden" style:color={character.color}>{character.name}</span>{/if}
          <span class="badge" class:positive={summary.outcome === "won"}>{outcomes[summary.outcome]}</span>
        </div>
        <dl class="flex flex-wrap gap-x-5 gap-y-2">
          <div><dt>Final HP</dt><dd id="inspector-hp">{summary.hp}/{summary.max_hp}</dd></div>
          {#if campaign}
            <div><dt>Acts reached</dt><dd id="inspector-acts">{summary.acts_reached}</dd></div>
            <div><dt>Floors cleared</dt><dd>{summary.floors_cleared}</dd></div>
          {/if}
          <div><dt>Decisions</dt><dd id="inspector-decisions">{summary.decisions}</dd></div>
        </dl>
        <div class="flex flex-wrap items-center justify-between gap-2">
          <p id="inspector-verification" class="muted text-sm">{verification[trace.verification]}</p>
          {#if trace.verification === "recorded_actions"}
            <button id="inspector-verify-model" onclick={() => replay(seed, "verify")}>Verify with model</button>
          {/if}
        </div>
      </section>
    {/if}

    {#if floor}
      <div class="grid items-start gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
        <section class="panel padded min-w-0 lg:col-start-2 lg:row-start-1" aria-labelledby="inspector-floor-title">
          <div class="flex flex-wrap items-center justify-between gap-2">
            <h2 id="inspector-floor-title">{floorTitle(floor)}</h2>
            <div class="flex gap-2" aria-label="Playback controls">
              <button id="inspector-step-back" aria-label="Previous step" disabled={!playback.canStepBack} onclick={() => step(-1)}>←</button>
              <button id="inspector-step-forward" aria-label="Next step" disabled={!playback.canStepForward} onclick={() => step(1)}>→</button>
            </div>
          </div>
          {#if floor.before}
            <p class="muted mt-1 text-xs">HP {floor.before.hp} → {floor.after.hp} · Gold {floor.before.gold} → {floor.after.gold}</p>
          {/if}
          {#if floor.combat}
            <CombatTrace battle={floor.combat} {playback} />
          {/if}
          {#if floor.decisions?.length}
            <h3 class="mt-4 text-sm font-medium">Room decisions</h3>
            <ol class="mt-2 grid gap-1.5 text-sm">
              {#each floor.decisions as decision, index}
                {@const current = !floor.combat && index === playback.activeActionIndex}
                <li class="rounded-md px-2 py-1.5" class:bg-emerald-950={current} aria-current={current ? "step" : undefined}>
                  {decision.label}
                  {#each [["Offered", decision.offered], ["Chose", decision.selected], ["Added", decision.cards_added], ["Removed", decision.cards_removed]] as [label, items]}
                    {#if items?.length}
                      <span class="muted"> · {label} {items.map(entityName).join(", ")}</span>
                    {/if}
                  {/each}
                </li>
              {/each}
            </ol>
          {/if}
        </section>
        {#if campaign}
          <section id="inspector-timeline" class="panel padded min-w-0 lg:col-start-1 lg:row-start-1" aria-labelledby="inspector-timeline-title">
            <h2 id="inspector-timeline-title" class="mb-2">Floor Timeline</h2>
            <ol class="grid gap-1.5">
              {#each visibleFloors as { entry, index } (index)}
                <li class="inspector-floor">
                  <button type="button" class="w-full justify-start text-left aria-[current=step]:border-emerald-400/60"
                    aria-current={index === playback.activeFloorIndex ? "step" : undefined}
                    onclick={() => playback.jumpToFloor(index)}>
                    <span class="min-w-0">
                      <span class="block">{floorTitle(entry)}</span>
                      {#if entry.combat}
                        <span class="muted block text-xs font-normal" data-floor-combat>
                          {entry.combat.encounter} · {entry.combat.turns.length} {entry.combat.turns.length === 1 ? "turn" : "turns"}
                        </span>
                      {/if}
                    </span>
                  </button>
                </li>
              {/each}
            </ol>
          </section>
        {/if}
      </div>
    {/if}
  </div>
</dialog>
