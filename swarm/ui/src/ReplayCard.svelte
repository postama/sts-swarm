<script>
  import catalog from "virtual:replay-catalog";
  import { characterBadges, entityName } from "./entity_meta.js";
  import ReplayIcon from "./ReplayIcon.svelte";

  let { item, type, selected = false, active = false, detail = false } = $props();
  const metadata = $derived(catalog.cards[item.key]);
  const category = $derived(type ?? (catalog.relics.includes(item.key) ? "relic" : catalog.potions.includes(item.key) ? "potion" : "card"));
  const kind = $derived(metadata?.kind ?? category);
  const mark = $derived(["attack", "skill", "power"].includes(kind) ? kind : category);
  const color = $derived(characterBadges[metadata?.character]?.color ?? (category === "relic" ? "var(--warning)" : category === "potion" ? "var(--violet)" : "var(--info)"));
</script>

<article class="replay-card" class:selected class:active style:--card-ink={color} aria-label={selected ? `Selected: ${entityName(item)}` : undefined}>
  <div class="card-spec">
    <span>{kind}</span>
    {#if metadata?.cost != null}<span class="energy" aria-label={`Printed energy cost ${metadata.cost}`} title="Printed energy cost">{metadata.cost}</span>{/if}
  </div>
  <div class="stamp"><ReplayIcon name={mark} size={25} /></div>
  <strong>{entityName(item)}</strong>
  {#if selected}<span class="card-chosen">Selected</span>{/if}
  {#if detail && metadata?.description}<p>{metadata.description}</p>{/if}
</article>

<style>
  .replay-card { position: relative; display:grid; align-content:start; gap:.28rem; min-width:0; min-height:6.3rem; padding:.48rem .55rem; background:var(--surface); border:1px solid var(--border); border-top: 2px solid var(--card-ink); border-radius:.33rem; box-shadow:0 2px 0 color-mix(in srgb,var(--border),transparent 35%); }
  .card-spec { display:flex; justify-content:space-between; align-items:center; min-height:1rem; gap:.3rem; text-transform:capitalize; font: .66rem var(--mono); color:var(--muted); }
  .energy { border:1px solid var(--border); border-radius:50%; min-width:1.12rem; text-align:center; color:var(--text); }
  .stamp { display:grid; place-items:center; min-height:2rem; color:var(--card-ink); background:repeating-linear-gradient(128deg,transparent 0 5px,color-mix(in srgb,var(--card-ink),transparent 94%) 5px 6px),color-mix(in srgb,var(--card-ink),var(--surface) 94%); border-radius:.16rem; }
  strong { font: 600 .90rem/1.12 var(--serif); overflow-wrap:anywhere; }
  p { font-size:.68rem; line-height:1.25; color:var(--secondary); }
  .card-chosen { color:var(--accent); font: .63rem var(--mono); }
  .selected,.active { border-color:var(--accent); box-shadow:0 0 0 2px var(--accent-wash); }
  .active { animation: card-in var(--motion) both; }
  @media (max-width:560px) { strong { font-size:.8rem; } }
  @keyframes card-in { from { transform:translateY(3px); opacity:.72; } }
  @media (prefers-reduced-motion:reduce) { .active { animation:none; } }
</style>
