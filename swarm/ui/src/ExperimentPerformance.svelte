<script>
  import LineChart from "./LineChart.svelte";
  import { chartMetrics, formatElapsed, metricsFor } from "./metrics.js";
  import { performanceReading } from "./experiment_research.js";

  let { series, chartSource, chartAxis, metric, focus, changeSource, changeAxis, changeMetric, changeFocus, showRuns, compareRounds } = $props();
  let featured = $derived(series.find(({ id }) => id === focus) ?? series.at(-1));
  let compare = $derived(featured && compareRounds?.(featured.id));
  let reading = $derived(performanceReading(featured?.data ?? [], metric));
  let name = $derived(metric === "total_floors" ? "Mean floors cleared" : chartMetrics[metric].label);
</script>

<section class="panel performance" aria-labelledby="progress-title">
  <div class="performance-top">
    <div class="min-w-0">
      <h2 id="progress-title">Performance</h2>
      {#if reading}
        <p class="score"><strong>{reading.value}</strong> <span>{name}</span></p>
        {#if reading.previous}
          <p class="observed">
            {#if reading.delta === 0}Unchanged at displayed precision from round {reading.previous.round}
            {:else}{reading.delta > 0 ? "Up" : "Down"} from {reading.previousValue} in round {reading.previous.round}{/if}
          </p>
        {/if}
        <p class="muted text-sm">{chartSource === "eval" ? "Held-out evaluation" : "Training self-play"} · Round {reading.latest.round}{reading.latest.sampleCount == null ? "" : ` · ${reading.latest.sampleCount} ${reading.latest.sampleCount === 1 ? "run" : "runs"}`}</p>
        {#if compare}<button class="text-button accent-text" onclick={compare}>Compare rounds →</button>{/if}
        {#if showRuns}<button class="text-button accent-text chart-run-link" onclick={showRuns}>Runs to investigate ↓</button>{/if}
      {/if}
    </div>
    {#if series.length > 1}
      <label class="featured-picker text-xs">Featured series
        <select value={featured.id} onchange={(event) => changeFocus(event.currentTarget.value)}>
          {#each series as { id, label } (id)}<option value={id}>{label}</option>{/each}
        </select>
      </label>
    {:else if featured && featured.id !== focus}
      <p class="featured-picker text-sm"><span class="muted">Showing</span> {featured.label}</p>
    {/if}
  </div>
  <div class="performance-filters chart-filters">
    <label class="gap-1 text-xs">Source
      <select id="chart-source" value={chartSource} onchange={(event) => changeSource(event.currentTarget.value)}>
        <option value="eval">Held-out eval</option>
        <option value="training">Training</option>
      </select>
    </label>
    <label class="gap-1 text-xs">X-axis
      <select id="chart-axis" value={chartAxis} onchange={(event) => changeAxis(event.currentTarget.value)}>
        <option value="runs">Cumulative runs</option>
        <option value="elapsed">Elapsed time</option>
      </select>
    </label>
    <label class="gap-1 text-xs">Metric
      {#key chartSource}
        <select id="chart-metric" value={metric} onchange={(event) => changeMetric(event.currentTarget.value)}>
          {#each metricsFor(chartSource === "training") as option}
            <option value={option}>{chartMetrics[option].label}</option>
          {/each}
        </select>
      {/key}
    </label>
  </div>
  {#if series.length}
    <LineChart label="Progress Across Runs" {series} metric={chartMetrics[metric]} linear
      xTitle={chartAxis === "elapsed" ? "Elapsed Time" : "Cumulative Runs"}
      xFormat={chartAxis === "elapsed" ? formatElapsed : undefined} />
  {:else}
    <p class="missing muted text-sm">{chartSource === "eval" ? "No held-out evaluation results for these settings." : "No training results for these settings."}</p>
  {/if}
</section>

<style>
  .performance { min-width: 0; padding-block: clamp(1rem, 2vw, 1.55rem) .5rem; }
  .performance-top, .performance-filters, .missing { padding-inline: clamp(.9rem, 2vw, 1.5rem); }
  .performance-top { display: flex; flex-wrap: wrap; justify-content: space-between; gap: .75rem; align-items: start; }
  .score { display: flex; align-items: baseline; flex-wrap: wrap; column-gap: .7rem; margin-block: .4rem .25rem; line-height: 1.1; }
  .score strong { color: var(--accent); font: 400 clamp(2.8rem, 6vw, 4.6rem)/1 var(--serif); letter-spacing: -.055em; }
  .score span { font: 400 clamp(1.12rem, 2vw, 1.55rem)/1.2 var(--serif); }
  .observed { font-size: .875rem; padding-block: .12rem; }
  .featured-picker { max-width: min(100%, 19rem); }
  .performance-filters { margin-block: .9rem .45rem; }
  @media (min-width: 1000px) { .chart-run-link { display: none; } }
  .missing { padding-block: .8rem; }
</style>
