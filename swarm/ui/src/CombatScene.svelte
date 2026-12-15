<script>
  import CharacterMark from "./CharacterMark.svelte";
  import { characterBadges, entityName } from "./entity_meta.js";
  import ReplayArt from "./ReplayArt.svelte";
  import ReplayCard from "./ReplayCard.svelte";
  import ReplayIcon from "./ReplayIcon.svelte";
  import { enemyNames, stepLabel, targetName } from "./replay_trace.js";

  let { floor, character, turn, action, phase, move, turnSelectId = "inspector-turn" } = $props();
  const battle = $derived(floor.combat);
  const names = $derived(enemyNames(battle));
  const target = $derived(targetName(action, names));
  const health = $derived(phase === "enemy" ? turn.enemy_after?.hp : floor.before?.hp);
  const block = $derived(phase === "enemy" ? turn.enemy_after?.block : undefined);
  const identity = $derived(characterBadges[character]);

  function silhouette(name) {
    if (/slime|louse/i.test(name)) return "slime";
    if (/cultist|byrd|chosen/i.test(name)) return "cultist";
    if (/worm|beast|jaw|fang|wolf|snake|mushroom/i.test(name)) return "beast";
    return "enemy";
  }

  function intentIcon(intent) {
    if (/attack/i.test(intent)) return "attack";
    if (/block/i.test(intent)) return "block";
    return "event";
  }
</script>

<div class="combat-content">
  <div class="combat-meta">
    <span class="timing">Early-turn enemy snapshot</span>
    <div class="turn-tools">
      {#if turn.die != null}<span class="die"><ReplayIcon name="die" size={17} /> Die {turn.die}</span>{/if}
      <select id={turnSelectId} aria-label="Jump to combat turn" value={battle.turns.indexOf(turn)}
        onchange={(event) => move("jumpToTurn", Number(event.currentTarget.value))}>
        {#each battle.turns as entry, index (index)}<option value={index}>Turn {entry.number}</option>{/each}
      </select>
    </div>
  </div>

  <div class="arena" aria-label="Combatants">
    <svg class="arena-land" aria-hidden="true" viewBox="0 0 900 180" preserveAspectRatio="none">
      <path d="M0 124 79 86l40 13 74-65 65 83 50-24 44 17 73-64 105 70 57-43 65 34 93-78 60 61 95-29v124H0Z" fill="currentColor" opacity=".065"/>
      <path d="M0 153 110 110l78 45 98-31 82 31 88-14 85 10 122-22 93 19 144-32M0 165l160-11 118 12 196-8 141 8 285-11M0 174h900" fill="none" stroke="currentColor" opacity=".16"/>
    </svg>
    <section class="fighter" style:--fighter={identity?.color ?? "var(--accent)"}>
      <div class="fighter-art"><ReplayArt subject={character} /></div>
      <h3><CharacterMark {character} size={17} />{identity?.name ?? "Player"}</h3>
      <div class="unit-stats">
        {#if health != null}<span title={phase === "enemy" ? "After enemy turn" : "Health at floor entry"}><ReplayIcon name="heart" size={15} /> {health} HP</span>{/if}
        {#if block != null}<span><ReplayIcon name="block" size={15} /> {block} Block</span>{/if}
      </div>
      <p class="unit-timing">{phase === "enemy" ? "After enemy turn" : "HP at floor entry"}</p>
    </section>

    <div class="enemy-group" style:--enemies={Math.max(1, turn.enemies?.length ?? 0)}>
      {#each turn.enemies ?? [] as enemy, index (enemy.id)}
        {@const selected = action?.target_id != null && enemy.id === action.target_id}
        {@const name = names.get(enemy.id) ?? entityName(enemy)}
        <section class="enemy" class:targeted={selected} data-enemy-id={enemy.id} data-targeted={selected ? "" : undefined} aria-label={selected ? `${name}, targeted` : name}>
          <div class="fighter-art">
            <ReplayArt subject={silhouette(name)} variant={index} />
            {#if selected}<span class="target-icon" title="Recorded target"><ReplayIcon name="target" size={24} /></span>{/if}
          </div>
          <h3>{name}</h3>
          <div class="unit-stats">
            {#if enemy.hp != null}<span><ReplayIcon name="heart" size={15} /> {enemy.hp}{enemy.max_hp ? `/${enemy.max_hp}` : ""} HP</span>{/if}
            {#if enemy.block > 0}<span><ReplayIcon name="block" size={15} /> {enemy.block} Block</span>{/if}
          </div>
          {#if enemy.hp != null && enemy.max_hp > 0}
            <meter aria-label={`${name} snapshot health`} min="0" max={enemy.max_hp} value={enemy.hp}></meter>
          {/if}
          {#if enemy.intent}
            <p class="intent"><ReplayIcon name={intentIcon(enemy.intent)} size={15} /><span>{enemy.intent}</span></p>
          {/if}
        </section>
      {:else}
        <p class="unit-timing empty">No enemies recorded in this snapshot</p>
      {/each}
    </div>
  </div>

  <div class="combat-beat">
    <div class="action-line" data-action-kind={action?.kind ?? phase}>
      {#key action ?? phase}
        <div class="action-display">
          <div class="action-medallion"><ReplayIcon name={phase === "enemy" ? "combat" : action?.card ? "card" : action?.kind === "end_turn" ? "nextTurn" : "die"} size={24} /></div>
          <div>
            <p class="timing">{phase === "enemy" ? "Recorded consequences" : action?.kind === "play" ? "Card played" : "Combat action"}</p>
            <h3>{phase === "enemy" ? "Enemy turn" : action ? stepLabel(action, floor) : "Turn opening"}{#if target}
              <ReplayIcon name="arrow" size={18} /><span class="target-name">{target}</span>
            {/if}</h3>
            {#if phase === "enemy"}
              <div class="enemy-resources">
                <span class:damage={turn.enemy_after.hp < turn.enemy_before.hp}><ReplayIcon name="heart" size={15} /> HP {turn.enemy_before.hp} → {turn.enemy_after.hp}</span>
                <span><ReplayIcon name="block" size={15} /> Block {turn.enemy_before.block} → {turn.enemy_after.block}</span>
              </div>
            {:else if action?.target_id && !turn.enemies?.some(({ id }) => id === action.target_id)}
              <p class="unit-timing">Target absent from the early-turn snapshot</p>
            {/if}
          </div>
        </div>
      {/key}
    </div>
    <div class="hand-wrap">
      <div class="hand-heading">
        <h3 class="timing">Opening hand</h3>
        <span class="unit-timing">{turn.hand?.length ?? 0} cards at turn start</span>
      </div>
      {#if turn.hand?.length}
        <ul class="hand">
          {#each turn.hand as card}
            <li><ReplayCard item={card} /></li>
          {/each}
        </ul>
      {:else}
        <p class="unit-timing">{turn.hand ? "No cards at turn start" : "Opening hand unavailable"}</p>
      {/if}
    </div>
    {#if action?.card}
      <details class="played-card">
        <summary>Played card details</summary>
        <ReplayCard item={action.card} detail active />
      </details>
    {/if}
  </div>
</div>

<style>
  .combat-content { --ink-enemy:var(--danger); }
  .combat-meta { display:flex; align-items:center; justify-content:space-between; gap:.5rem; margin-bottom:.4rem; }
  .turn-tools,.die { display:flex; align-items:center; gap:.5rem; }
  .die { font:.73rem var(--mono); color:var(--warning); white-space:nowrap; }
  select { width:auto; min-height:2rem; padding:.2rem .35rem; font-size:.75rem; }
  .timing { color:var(--muted); font:600 .67rem var(--mono); text-transform:uppercase; letter-spacing:.10em; }
  .arena { position:relative; display:grid; grid-template-columns:minmax(0,1fr) minmax(0,2.15fr); align-items:start; min-height:clamp(10rem, 26vh, 17rem); border-block:1px solid var(--border); background:radial-gradient(ellipse at 20% 24%,var(--accent-wash),transparent 57%),radial-gradient(ellipse at 84% 13%,var(--warning-wash),transparent 58%),var(--surface-raised); isolation:isolate; }
  .arena-land { z-index:-1; color:var(--muted); width:100%; height:69%; position:absolute; bottom:0; pointer-events:none; }
  .fighter,.enemy { position:relative; min-width:0; padding:.3rem .35rem .6rem; display:grid; justify-items:center; align-content:start; gap:.34rem; text-align:center; }
  .fighter { padding-inline:.18rem; }
  .enemy-group { display:grid; grid-template-columns:repeat(min(4,var(--enemies)),minmax(0,1fr)); align-items:start; min-width:0; }
  .fighter-art { position:relative; color:var(--fighter,var(--ink-enemy)); width:min(100%,11rem); }
  .fighter-art :global(svg.replay-art) { display:block; width:100%; height:clamp(5rem,16vh,10rem); margin:auto; }
  .enemy h3,.fighter h3 { display:flex; gap:.32rem; align-items:center; justify-content:center; font:600 clamp(.83rem,2vw,1.17rem)/1.1 var(--serif); }
  .unit-stats,.enemy-resources { display:flex; flex-wrap:wrap; justify-content:center; gap:.2rem .64rem; font:.71rem var(--mono); color:var(--secondary); }
  .unit-stats span,.enemy-resources span { display:inline-flex; align-items:center; gap:.2rem; }
  .unit-stats span:first-child :global(svg) { color:var(--danger); }
  .unit-timing { font-size:.73rem; color:var(--muted); line-height:1.15; }
  .empty { align-self:center; text-align:center; padding:1rem; }
  .intent { display:flex; align-items:flex-start; justify-content:center; gap:.25rem; font-size:.75rem; color:var(--secondary); line-height:1.2; }
  .intent :global(svg) { flex:none; color:var(--warning); }
  meter { appearance:none; width:min(100%,7.5rem); height:.31rem; padding:0; border:none; }
  meter::-webkit-meter-bar { background:var(--border); border:0; }
  meter::-webkit-meter-optimum-value { background:var(--ink-enemy); }
  meter::-moz-meter-bar { background:var(--ink-enemy); }
  .targeted .fighter-art { background:radial-gradient(ellipse,color-mix(in srgb,var(--danger),transparent 79%),transparent 67%); }
  .targeted h3,.target-name,.damage { color:var(--danger); }
  .target-icon { position:absolute; top:8%; right:1%; color:var(--danger); border-radius:50%; background:var(--surface); padding:.22rem; border:1px solid var(--danger); }
  .combat-beat { margin-top:.75rem; }
  .action-line { min-height:3.8rem; background:var(--surface); border-block:1px solid var(--border); }
  .action-display { display:flex; gap:.65rem; align-items:center; padding:.5rem .6rem; animation:beat-in var(--motion) both; }
  .action-medallion { flex:none; display:grid; place-items:center; width:2.25rem; height:2.25rem; color:var(--accent); background:var(--accent-wash); border-radius:50%; }
  .action-line h3 { display:flex; align-items:center; flex-wrap:wrap; gap:.15rem .5rem; font:600 clamp(1.06rem,2.1vw,1.48rem)/1.18 var(--serif); }
  .enemy-resources { justify-content:flex-start; margin-top:.34rem; }
  .hand-wrap { padding-top:.65rem; min-width:0; }
  .hand-heading { display:flex; justify-content:space-between; align-items:center; margin-bottom:.36rem; }
  .hand { display:grid; grid-auto-flow:column; grid-auto-columns:clamp(5.6rem,12vw,8.6rem); gap:.4rem; overflow-x:auto; padding:.12rem .15rem .28rem; scrollbar-width:thin; }
  .played-card { margin-top:.3rem; font-size:.74rem; color:var(--muted); max-width:13rem; }
  summary { cursor:pointer; }
  @keyframes beat-in { from { opacity:.55; transform:translateX(3px); } }
  @media(max-width:560px) {
    .arena { grid-template-columns:minmax(0,1fr) minmax(0,2.65fr); min-height:8rem; }
    .enemy-group { grid-template-columns:repeat(min(3,var(--enemies)),minmax(0,1fr)); }
    .fighter,.enemy { gap:.24rem; }
    .fighter-art :global(svg.replay-art) { height:clamp(3.5rem,12vh,6.6rem); }
    .intent,.unit-timing { font-size:.64rem; }
    .unit-stats { font-size:.62rem; }
    .target-icon :global(svg) { width:.9rem; height:.9rem; }
  }
  @media(prefers-reduced-motion:reduce) { .action-display { animation:none; } }
</style>
