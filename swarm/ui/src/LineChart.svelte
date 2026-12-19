<script>
  import { onMount } from "svelte";
  import { SvelteSet } from "svelte/reactivity";
  import {
    CategoryScale, Chart, LinearScale, LineController, LineElement, PointElement, Tooltip,
  } from "chart.js";
  import { formatThroughput } from "./metrics.js";
  import { appearance } from "./theme.svelte.js";

  Chart.register(CategoryScale, LinearScale, LineController, LineElement, PointElement, Tooltip);

  let { label, labels = [], series, metric, xTitle, details, linear = false, xFormat, compact = false } = $props();
  let canvas;
  let chart = $state.raw();
  const hidden = new SvelteSet();

  onMount(() => {
    chart = new Chart(canvas, {
      type: "line",
      data: { labels: [], datasets: [] },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        interaction: { mode: "index", intersect: false },
        plugins: {
          tooltip: {
            callbacks: {
              title: ([point]) => {
                if (!linear) return point.label;
                return `${xTitle} · ${xFormat ? xFormat(point.parsed.x) : point.parsed.x}`;
              },
              label: ({ dataset, parsed }) => {
                const value = metric ? (linear ? Number(parsed.y.toFixed(4)) : parsed.y) : formatThroughput(parsed.y);
                return `${dataset.label}: ${value}${metric?.percent ? "%" : ""}`;
              },
              afterLabel: (point) => linear ? [metric.label, ...point.raw.details] : undefined,
              afterBody: ([point]) => linear ? undefined : details?.[point.dataIndex],
            },
          },
        },
        scales: {
          x: {
            ...(linear ? { type: "linear", beginAtZero: true } : {}),
            ticks: { maxTicksLimit: 6, maxRotation: 0 }, grid: { display: false },
          },
          y: { beginAtZero: true },
        },
      },
    });
    return () => chart.destroy();
  });

  $effect(() => {
    if (!chart) return;
    const { x, y } = chart.options.scales;
    const theme = getComputedStyle(document.documentElement);
    const token = (name) => theme.getPropertyValue(name).trim();
    const canvasColor = (color) => color?.replace(/var\((--[\w-]+)\)/g, (_, name) => token(name));
    chart.options.color = token("--muted");
    chart.options.borderColor = token("--border");
    y.grid.color = token("--border");
    for (const scale of [x, y]) {
      scale.ticks.color = token("--muted");
      scale.title.color = token("--muted");
      scale.border.color = token("--border");
    }
    const tooltip = chart.options.plugins.tooltip;
    tooltip.backgroundColor = token("--surface-raised");
    tooltip.titleColor = tooltip.bodyColor = tooltip.footerColor = token("--text");
    tooltip.borderColor = token("--control-border");
    tooltip.borderWidth = 1;
    tooltip.padding = 10;
    tooltip.titleMarginBottom = 6;
    tooltip.bodySpacing = 4;
    // Chart.js caches its canvas options and needs an explicit update on theme changes.
    canvas.dataset.theme = appearance.resolved;
    if (linear) {
      x.ticks.callback = xFormat ?? ((value) => value);
      x.ticks.precision = xFormat ? undefined : 0;
    }
    x.title.text = xTitle;
    x.title.display = Boolean(xTitle);
    chart.options.interaction.mode = linear ? "nearest" : "index";
    if (metric) {
      y.max = metric.percent ? 100 : undefined;
      y.ticks.callback = metric.percent ? (value) => `${value}%` : undefined;
      y.title.display = true;
      y.title.text = metric.label;
    }
    chart.data.labels = labels;
    chart.data.datasets = series.map((entry) => {
      const previous = chart.data.datasets.find((dataset) => dataset.id === entry.id);
      const borderColor = canvasColor(entry.borderColor);
      const backgroundColor = canvasColor(entry.backgroundColor);
      return Object.assign(previous ?? {
        pointHoverRadius: 5, pointHitRadius: 14, borderWidth: 2, spanGaps: Boolean(metric),
      }, entry, {
        borderColor, backgroundColor,
        pointBorderColor: borderColor, pointBackgroundColor: backgroundColor,
        pointRadius: metric ? (entry.data.length === 1 ? 5 : 3) : 0,
        hidden: series.length > 1 && hidden.has(entry.id),
      });
    });
    chart.update("none");
  });
</script>

<div class={compact ? "relative h-44 overflow-hidden" : "relative h-56 overflow-hidden sm:h-76"}>
  <canvas bind:this={canvas} aria-label={label}>{label}</canvas>
</div>

{#if series.length > 1}
  <ul class="chart-legend" aria-label="Chart legend">
    {#each series as entry (entry.id)}
      <li>
        <button type="button" aria-pressed={!hidden.has(entry.id)}
          onclick={() => { if (hidden.has(entry.id)) hidden.delete(entry.id); else hidden.add(entry.id); }}>
          <i aria-hidden="true" style:background={entry.borderColor}></i><span class="break-words">{entry.label}</span>
        </button>
      </li>
    {/each}
  </ul>
{/if}
