<script>
  import ReplayIcon from "./ReplayIcon.svelte";
  import { acts, floorLocation, roomTitle, roomNames } from "./replay_trace.js";

  let { floors, active, outcome, jump } = $props();
  let track = $state();
  const availableActs = $derived([...new Set(floors.map(({ act, floor }) => floor ? act : 0).filter(Boolean))]);

  $effect(() => {
    if (active < 0 || !track) return;
    const node = track.querySelector('[aria-current="step"]');
    node?.scrollIntoView({ block: "nearest", inline: "nearest", container: "nearest" });
  });

  function chooseAct(act) {
    const index = floors.findIndex((floor) => floor.act === act && floor.floor > 0);
    if (index >= 0) jump(index);
  }
</script>

<nav id="inspector-timeline" aria-label="Run route">
  <div class="route-heading">
    <h3>Run route</h3>
    {#if availableActs.length > 1}
      <select id="inspector-act" aria-label="Jump to act" value={floors[active]?.floor ? floors[active].act : ""}
        onchange={(event) => chooseAct(Number(event.currentTarget.value))}>
        <option value="" disabled>Acts</option>
        {#each availableActs as act (act)}<option value={act}>Act {acts[act] ?? act}</option>{/each}
      </select>
    {/if}
  </div>
  <ol bind:this={track} class="route-track">
    {#each floors as entry, index (index)}
      {@const title = roomTitle(entry)}
      {@const end = index === floors.length - 1 && outcome}
      {@const hp = entry.before?.hp != null && entry.after?.hp != null ? entry.after.hp - entry.before.hp : 0}
      {#if entry.floor > 0 && (!floors[index - 1]?.floor || floors[index - 1].act !== entry.act)}
        <li class="act-divider">Act {acts[entry.act] ?? entry.act}</li>
      {/if}
      <li class="inspector-floor" class:past={index < active} class:current={index === active} class:end class:lost={end === "lost"}>
        <button data-room-kind={entry.kind} aria-current={index === active ? "step" : undefined} onclick={() => jump(index)}
          aria-label={`${floorLocation(entry)}, ${title}${entry.cleared ? ", cleared" : ""}${end ? ", run ended here" : ""}`}>
          <span class="route-token" title={roomNames[entry.kind]}><ReplayIcon name={entry.kind} size={19} /></span>
          <span class="route-number">{entry.floor || "—"}</span>
          <span class="route-detail">
            <span class="route-title" data-floor-combat={entry.combat ? "" : undefined}>{title}</span>
            <span class="route-note">
              {#if end}Run ends{/if}
              {#if hp}<span class:hp-lost={hp < 0}>{end ? " · " : ""}{hp > 0 ? "+" : "−"}{Math.abs(hp)} HP</span>
              {:else if !end}{roomNames[entry.kind] === title ? (entry.cleared ? "Cleared" : "") : roomNames[entry.kind]}{/if}
            </span>
          </span>
        </button>
      </li>
    {/each}
  </ol>
</nav>

<style>
  nav { display:flex; flex-direction:column; min-width:0; min-height:0; border-right:1px solid var(--border); background:var(--surface); }
  .route-heading { display:flex; justify-content:space-between; align-items:center; gap:.5rem; padding:1.25rem 1rem .75rem; }
  h3 { font:600 .7rem var(--mono); text-transform:uppercase; letter-spacing:.15em; }
  select { width:auto; padding:.3rem; font-size:.73rem; }
  .route-track { overflow:auto; padding:0 .85rem 1rem; scrollbar-width:thin; overscroll-behavior:contain; }
  .act-divider { padding:.7rem 0 .35rem .35rem; color:var(--muted); font:600 .68rem var(--mono); text-transform:uppercase; letter-spacing:.15em; }
  .inspector-floor { position:relative; }
  .inspector-floor + .inspector-floor::before { content:""; position:absolute; left:1.5rem; height:.63rem; border-left:1px dashed var(--control-border); top:-.34rem; z-index:1; pointer-events:none; }
  .inspector-floor.past + .inspector-floor::before { border-color:var(--accent); }
  button { position:relative; display:grid; grid-template-columns:auto auto minmax(0,1fr); width:100%; gap:.43rem; text-align:left; justify-content:stretch; background:transparent; border:1px solid transparent; padding:.31rem; color:var(--secondary); }
  .route-token { width:2.3rem; height:2.3rem; display:grid; place-items:center; border:1px solid var(--border); border-radius:50%; color:var(--muted); background:var(--surface); }
  button[aria-current] { background:var(--accent-wash); border-color:color-mix(in srgb,var(--accent),transparent 68%); color:var(--text); }
  .past .route-token { border-color:var(--accent); color:var(--accent); }
  .current .route-token { background:var(--accent); border-color:var(--accent); color:var(--on-accent); }
  .end .route-token { box-shadow:0 0 0 2px var(--surface),0 0 0 3px var(--warning); }
  .lost .route-token { box-shadow:0 0 0 2px var(--surface),0 0 0 3px var(--danger); }
  .route-number { font:.69rem var(--mono); color:var(--muted); }
  .route-title,.route-note { display:block; overflow-wrap:anywhere; }
  .route-title { font-size:.8rem; line-height:1.24; }
  .route-note { font:.65rem var(--mono); color:var(--muted); margin-top:.19rem; }
  .hp-lost { color:var(--danger); }
  @media (max-width:880px) {
    nav { flex-direction:row; border-right:0; border-bottom:1px solid var(--border); }
    .route-heading { padding:.35rem .5rem; }
    .route-heading h3 { display:none; }
    .route-heading:not(:has(select)) { display:none; }
    .route-track { display:flex; align-items:center; flex:1; padding:.22rem .55rem; gap:.22rem; }
    .act-divider { white-space:nowrap; padding:.2rem .37rem; font-size:.59rem; }
    .inspector-floor + .inspector-floor::before { left:-.42rem; top:1.08rem; width:.54rem; height:auto; border-left:0; border-top:1px dashed var(--control-border); }
    button { min-width:2.8rem; grid-template-columns:1fr; justify-items:center; padding:.12rem .25rem; gap:.02rem; }
    .route-token { width:1.78rem; height:1.78rem; }
    .route-token :global(svg) { width:.9rem; height:.9rem; }
    .route-detail { display:none; }
  }
</style>
