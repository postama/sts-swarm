<script>
  import { onMount } from "svelte";
  import {
    CategoryScale, Chart, Legend, LinearScale, LineController, LineElement, PointElement, Tooltip,
  } from "chart.js";
  import { formatThroughput } from "./metrics.js";

  Chart.register(CategoryScale, Legend, LinearScale, LineController, LineElement, PointElement, Tooltip);

  let { label, labels = [], series, metric, xTitle, details, linear = false, xFormat } = $props();
  let canvas;
  let chart = $state.raw();

  const tickColor = "#a3afc4";
  const grid = { color: "#243147" };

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
          legend: { position: "bottom", labels: { color: tickColor, usePointStyle: true, boxWidth: 8 } },
          tooltip: {
            callbacks: {
              title: ([point]) => linear ? point.dataset.label : point.label,
              label: ({ dataset, parsed }) => {
                const value = metric ? (linear ? Number(parsed.y.toFixed(4)) : parsed.y) : formatThroughput(parsed.y);
                return `${linear ? metric.label : dataset.label}: ${value}${metric?.percent ? "%" : ""}`;
              },
              afterBody: ([point]) => linear ? point.raw.details : details?.[point.dataIndex],
            },
          },
        },
        scales: {
          x: {
            ...(linear ? { type: "linear", beginAtZero: true } : {}),
            ticks: { color: tickColor, maxTicksLimit: 6, maxRotation: 0 }, grid: { display: false },
            title: { color: tickColor },
          },
          y: { beginAtZero: true, grid, ticks: { color: tickColor } },
        },
      },
    });
    return () => chart.destroy();
  });

  $effect(() => {
    if (!chart) return;
    const x = chart.options.scales.x;
    if (linear) {
      x.ticks.callback = xFormat ?? ((value) => value);
      x.ticks.precision = xFormat ? undefined : 0;
    }
    x.title.text = xTitle;
    x.title.display = Boolean(xTitle);
    chart.options.interaction.mode = linear ? "nearest" : "index";
    chart.options.plugins.legend.display = linear || !xTitle;
    if (metric) {
      const y = chart.options.scales.y;
      y.max = metric.percent ? 100 : undefined;
      y.ticks.callback = metric.percent ? (value) => `${value}%` : undefined;
      y.title = { display: true, text: metric.label, color: tickColor };
    }
    chart.data.labels = labels;
    chart.data.datasets = series.map((entry) => {
      const previous = chart.data.datasets.find((dataset) => dataset.id === entry.id);
      return Object.assign(previous ?? {
        pointRadius: metric ? 3 : 0, pointHoverRadius: 5, borderWidth: 2, spanGaps: Boolean(metric),
      }, entry);
    });
    chart.update("none");
  });
</script>

<div class="relative h-64 sm:h-76">
  <canvas bind:this={canvas} aria-label={label}>{label}</canvas>
</div>
