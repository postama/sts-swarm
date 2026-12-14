<script>
  import catalog from "virtual:replay-catalog";
  import ReplayArt from "./ReplayArt.svelte";
  import ReplayCard from "./ReplayCard.svelte";
  import ReplayIcon from "./ReplayIcon.svelte";
  import { entityName } from "./entity_meta.js";
  import { offeredSelections, outcomes, rewardType, roomNames, stepLabel } from "./replay_trace.js";

  let { floor, action } = $props();
  const offerings = $derived(offeredSelections(action?.offered, action?.selected));
  const reward = $derived(action?.kind === "reward" ? rewardType(action.reward) : "");
  const art = $derived(reward ? (reward.includes("relic") ? "relic" : "treasure")
    : floor.combat ? "enemy" : floor.kind);
  const optionText = $derived(action?.kind === "event" && catalog.events[action.event]?.[action.choice]);
  const title = $derived(action?.kind === "finish_combat" && floor.combat
    ? outcomes[floor.combat.outcome] ?? stepLabel(action, floor) : stepLabel(action, floor));
</script>

<section class="decision-scene" data-action-kind={action?.kind} aria-label="Recorded room decision">
  <div class="decision-art"><ReplayArt subject={art} /></div>
  <div class="decision-body">
    <div class="decision-kicker">
      <ReplayIcon name={reward ? "treasure" : floor.kind} size={17} />
      {reward ? `${reward} reward` : (roomNames[floor.kind] ?? "Room decision")}
    </div>
    <h3 class:damage={action?.kind === "finish_combat" && floor.combat?.outcome === "lost"}>{title}</h3>
    {#if optionText}
      <p class="option-text">{optionText}</p>
    {/if}
    {#if action?.price != null}
      <p class="price"><ReplayIcon name="gold" size={16} /> {action.price} gold</p>
    {:else if action?.kind === "reward" && action.action === "skip"}
      <p class="muted">{action.revealed === false ? "Skipped without revealing the offer" : "The offer was passed over"}</p>
    {/if}
    {#if offerings.offers.length}
      <h4>{reward.includes("card") ? "Offered cards" : "Offered items"}</h4>
      <ul class="decision-cards">
        {#each offerings.offers as { item, selected }}
          <li><ReplayCard {item} {selected} detail /></li>
        {/each}
      </ul>
    {/if}
    {#if offerings.separateSelections.length}
      <h4>Selected</h4>
      <ul class="decision-cards">
        {#each offerings.separateSelections as item}<li><ReplayCard {item} selected detail /></li>{/each}
      </ul>
    {:else if !offerings.offers.length && (action?.item || action?.card)}
      <div class="single-card"><ReplayCard item={action.item ?? action.card} selected detail /></div>
    {/if}
    {#if action?.cards_added?.length || action?.cards_removed?.length}
      <dl class="deck-changes">
        {#if action.cards_added?.length}
          <div><dt>Added to deck</dt><dd>{action.cards_added.map(entityName).join(", ")}</dd></div>
        {/if}
        {#if action.cards_removed?.length}
          <div><dt>Removed from deck</dt><dd>{action.cards_removed.map(entityName).join(", ")}</dd></div>
        {/if}
      </dl>
    {/if}
  </div>
</section>

<style>
  .decision-scene { display:grid; grid-template-columns:minmax(8rem,.75fr) minmax(0,1fr); align-items:center; gap:clamp(1rem,4vw,3.5rem); min-height:min(46vh,27rem); border-block:1px solid var(--border); padding:clamp(.6rem,3vw,2.5rem); background:radial-gradient(ellipse at 20% 50%,var(--warning-wash),transparent 68%),var(--surface-raised); }
  .decision-art { color:var(--warning); max-width:25rem; align-self:center; }
  .decision-art :global(svg) { width:100%; max-height:19rem; }
  .decision-body { min-width:0; }
  .decision-kicker,h4 { display:flex; align-items:center; gap:.4rem; color:var(--muted); text-transform:uppercase; letter-spacing:.1em; font:600 .7rem var(--mono); }
  .decision-kicker :global(svg),.price { color:var(--warning); }
  h3 { margin:.35rem 0 .5rem; font:400 clamp(1.65rem,4.4vw,3.7rem)/1.03 var(--serif); letter-spacing:-.035em; }
  .damage { color:var(--danger); }
  .decision-body > p { font-size:.84rem; }
  .option-text { color:var(--secondary); }
  .price { display:flex; gap:.3rem; align-items:center; }
  h4 { margin:.7rem 0 .38rem; }
  .decision-cards { display:grid; grid-template-columns:repeat(auto-fit,minmax(min(100%,6.3rem),8.6rem)); gap:.45rem; padding:.12rem; }
  .single-card { width:min(8.6rem,100%); margin-top:.55rem; }
  .deck-changes { display:flex; flex-wrap:wrap; gap:.42rem 1.25rem; margin-top:.65rem; }
  dd { margin:0; font-size:.84rem; }
  @media(max-width:640px) {
    .decision-scene { grid-template-columns:minmax(0,1fr); gap:.05rem; padding:.45rem .72rem .75rem; align-content:start; min-height:0; }
    .decision-art { width:8rem; justify-self:center; }
    .decision-art :global(svg) { height:clamp(4rem,14vh,7rem); }
    .decision-cards { grid-template-columns:repeat(auto-fit,minmax(min(100%,5rem),1fr)); }
  }
</style>
