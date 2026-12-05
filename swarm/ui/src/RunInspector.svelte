<script>
  import { onMount } from "svelte";
  import CombatTrace from "./CombatTrace.svelte";
  import { seedRange, workloadNames } from "./metrics.js";

  let { session, manifest, chunk, close } = $props();
  const start = $derived(manifest.start_seed + chunk * manifest.chunk_size);
  const end = $derived(start + (manifest.chunk_size - 1));
  let dialog;
  let input = $state();
  let seed = $state();
  let trace = $state.raw();
  let floors = $state.raw([]);
  let latest = $derived(floors.at(-1));
  let request;
  let busy = $state(false);
  let error = $state("");

  const outcomes = { won: "Won", lost: "Lost", capped: "Capped" };
  const acts = ["", "I", "II", "III", "IV"];
  const rooms = {
    neow: "Neow", combat: "Combat", elite: "Elite", boss: "Boss", event: "Event",
    shop: "Shop", campfire: "Campfire", treasure: "Treasure",
  };
  const verification = $derived({
    chunk_digest: "Verified against chunk digest",
    experience_record: manifest.workload === "campaign_self_play"
      ? "Verified against campaign experience" : "Verified against Tactical experience",
    recorded_actions: "Replayed from recorded actions",
  });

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

  async function replay(value, mode = "playback") {
    if (!Number.isSafeInteger(value) || value < start || value > end) return;
    request?.abort();
    const { signal } = request = new AbortController();
    input = value;
    seed = value;
    const previousTrace = mode === "verify" ? trace : undefined;
    trace = undefined;
    floors = [];
    error = "";
    busy = true;
    try {
      const completed = await session.inspect(manifest.id, chunk, value, {
        mode,
        signal,
        onFloor: (floor) => {
          if (!signal.aborted) floors = [...floors, floor];
        },
      });
      if (signal.aborted) return;
      trace = completed;
      floors = completed.floors ?? [];
    } catch (reason) {
      if (!signal.aborted) {
        trace = previousTrace;
        floors = previousTrace?.floors ?? [];
        error = reason.message;
      }
    } finally {
      if (!signal.aborted) busy = false;
    }
  }

  function inventory(items) {
    const counts = new Map();
    for (const { name } of items) counts.set(name, (counts.get(name) ?? 0) + 1);
    return [...counts.entries()];
  }
</script>

<dialog id="run-inspector" bind:this={dialog} aria-labelledby="inspector-title" oncancel={dismiss} class="sm:max-w-3xl">
  <div class="panel-heading">
    <div>
      <h2 id="inspector-title">Run Inspector</h2>
      <p class="muted">{workloadNames[manifest.workload]} · {seedRange(manifest, chunk)}</p>
    </div>
    <button onclick={dismiss}>Close</button>
  </div>
  <form class="mb-4 flex flex-wrap items-end gap-2" onsubmit={(event) => { event.preventDefault(); void replay(input); }}>
    <label class="w-44">Seed
      <input id="inspector-seed" type="number" min={start} max={end} step="1" bind:value={input} required />
    </label>
    <button type="button" aria-label="Previous seed" disabled={seed <= start}
      onclick={() => replay(seed - 1)}>←</button>
    <button type="button" aria-label="Next seed" disabled={seed >= end}
      onclick={() => replay(seed + 1)}>→</button>
    <button type="submit" class="primary" disabled={input == null || (busy && input === seed)}>Replay</button>
  </form>

  {#if busy}
    <p role="status" class="muted p-2">Replaying seed {seed}{latest ? ` · ${latest.floor ? `Act ${acts[latest.act]} Floor ${latest.floor}` : rooms[latest.kind]}` : ""}…</p>
  {/if}
  {#if error}
    <p role="alert" class="error break-words p-2">{error}</p>
  {/if}
  {#if trace}
    {@const summary = trace.summary}
    <div id="inspector-summary" data-outcome={summary.outcome} class="panel padded">
      <div class="panel-heading">
        <h2>Seed {summary.seed}</h2>
        <span class="badge" class:positive={summary.outcome === "won"}>{outcomes[summary.outcome]}</span>
      </div>
      <dl class="grid grid-cols-2 gap-2 sm:grid-cols-4">
        <div><dt>Final HP</dt><dd id="inspector-hp">{summary.hp}/{summary.max_hp}</dd></div>
        <div><dt>Acts reached</dt><dd id="inspector-acts">{summary.acts_reached}</dd></div>
        <div><dt>Floors cleared</dt><dd>{summary.floors_cleared}</dd></div>
        <div><dt>Decisions</dt><dd id="inspector-decisions">{summary.decisions}</dd></div>
      </dl>
      <div class="mt-3 flex flex-wrap items-center gap-3">
        <p id="inspector-verification" class="muted text-sm">{verification[trace.verification]}</p>
        {#if trace.verification === "recorded_actions"}
          <button id="inspector-verify-model" onclick={() => replay(seed, "verify")}>Verify with model</button>
        {/if}
      </div>
      <div class="mt-4 grid gap-2 text-sm sm:grid-cols-2">
        {#each [["Final deck", summary.final_deck], ["Relics", summary.relics]] as [title, items]}
          <details class="rounded-lg border border-slate-600/60 p-2">
            <summary class="cursor-pointer font-medium">{title} · {items.length}</summary>
            <ul class="muted mt-2 space-y-1">
              {#each inventory(items) as [name, count]}
                <li>{name}{count > 1 ? ` ×${count}` : ""}</li>
              {:else}
                <li>None</li>
              {/each}
            </ul>
          </details>
        {/each}
      </div>
    </div>
  {/if}
  {#if floors.length}
    <section id="inspector-timeline" aria-labelledby="inspector-timeline-title">
      <h2 id="inspector-timeline-title" class="mb-3">Floor Timeline</h2>
      <ol>
        {#each floors as floor}
          <li class="inspector-floor panel padded ml-1 border-l-2 border-l-emerald-400/50">
            <div class="flex flex-wrap items-baseline justify-between gap-1">
              <h3 class="font-semibold">{floor.floor ? `Act ${floor.act} · Floor ${floor.floor} · ` : ""}{rooms[floor.kind]}</h3>
              <span class="muted text-sm">HP {floor.before.hp} → {floor.after.hp} · Gold {floor.before.gold} → {floor.after.gold}</span>
            </div>
            <ul class="mt-2 grid gap-1.5 text-sm">
              {#each floor.decisions as decision}
                <li>
                  {decision.label}
                  {#if decision.offered?.length}
                    <span class="muted"> · Offered {decision.offered.map(({ name }) => name).join(", ")}</span>
                  {/if}
                  {#if decision.selected?.length}
                    <span> · Chose {decision.selected.map(({ name }) => name).join(", ")}</span>
                  {/if}
                  {#if decision.cards_added?.length}
                    <span> · Added {decision.cards_added.map(({ name }) => name).join(", ")}</span>
                  {/if}
                  {#if decision.cards_removed?.length}
                    <span> · Removed {decision.cards_removed.map(({ name }) => name).join(", ")}</span>
                  {/if}
                </li>
              {/each}
            </ul>
            {#if floor.combat}<CombatTrace battle={floor.combat} />{/if}
          </li>
        {/each}
      </ol>
    </section>
  {:else if trace?.combat}
    <CombatTrace battle={trace.combat} initiallyOpen />
  {/if}
</dialog>
