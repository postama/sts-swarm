<script>
  import LineChart from "./LineChart.svelte";
  import { metricPoints } from "./training_behavior.js";
  import { compareWindows } from "./trends.js";

  let { rounds, cells, label, denominator, percent = false } = $props();
  const points = $derived(metricPoints(rounds, cells));
  const windows = $derived(compareWindows(rounds, cells));
  const delta = $derived(windows.length === 2 && windows.every(({ value }) => value != null)
    ? (windows[1].value - windows[0].value) * (percent ? 100 : 1) : null);
  const format = (value) => value == null ? "—" : (value * (percent ? 100 : 1)).toFixed(1) + (percent ? "%" : "");
  const fmtCounts = (counts) => counts ? `${counts[0]} / ${counts[1]}` : "Unavailable";
</script>

<div class="reading">
  {#each windows as window, i}
    <div>
      <span class="muted">{i === 0 ? "Early" : "Late"} · {window.rounds.join(", ")}</span>
      <strong>{format(window.value)}</strong>
      <small>{fmtCounts(window.counts)}{#if window.loaded !== window.rounds.length} · {window.loaded}/{window.rounds.length} rounds available{/if}</small>
    </div>
  {/each}
  {#if points.length === 1}
    <div><span class="muted">{points[0].label}</span><strong>{format(points[0].value)}</strong><small>{fmtCounts(points[0].counts)}</small></div>
  {/if}
  {#if delta != null}<div><span class="muted">Change</span><strong>{delta > 0 ? "+" : ""}{delta.toFixed(1)}{percent ? " pp" : ""}</strong></div>{/if}
</div>
<p class="muted definition">{denominator}</p>
{#if points.length > 1 && points.some(({ value }) => value != null)}
  <LineChart {label} metric={{ label, percent }} labels={points.map(({ label }) => label)}
    details={points.map(({ counts }) => [fmtCounts(counts)])} series={[{
      id: label, label, borderColor: "var(--accent)", backgroundColor: "var(--accent)", spanGaps: false,
      data: points.map(({ value }) => value == null ? null : Number((value * (percent ? 100 : 1)).toFixed(2))),
    }]} />
{/if}

<style>
  .reading { display:flex; flex-wrap:wrap; gap:.5rem clamp(.9rem,4vw,2rem); margin:.6rem 0 .15rem; }
  .reading > div { min-width:0; }
  span,small { display:block; font-size:.75rem; overflow-wrap:anywhere; }
  strong { display:block; font:400 clamp(1.25rem,4vw,1.85rem) var(--serif); }
  .definition { font-size:.75rem; margin:.3rem 0 .5rem; }
</style>
