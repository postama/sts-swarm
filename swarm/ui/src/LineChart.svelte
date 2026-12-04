<script>
  import { onMount } from "svelte";
  import {
    CategoryScale, Chart, Legend, LinearScale, LineController, LineElement, PointElement, Tooltip,
  } from "chart.js";

  Chart.register(CategoryScale, Legend, LinearScale, LineController, LineElement, PointElement, Tooltip);

  let { label, labels, series, progress = false } = $props();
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
              label: ({ dataset, parsed }) =>
                `${dataset.label}: ${parsed.y.toFixed(1)}${dataset.yAxisID === "win" ? "%" : ""}`,
            },
          },
        },
        scales: {
          x: { ticks: { color: tickColor, maxTicksLimit: 6, maxRotation: 0 }, grid: { display: false } },
          ...(progress ? {
            win: {
              position: "left", min: 0, max: 100, grid,
              ticks: { color: tickColor, callback: (value) => `${value}%` },
              title: { display: true, text: "Win rate", color: tickColor },
            },
            hp: {
              position: "right", beginAtZero: true, grid: { display: false }, ticks: { color: tickColor },
              title: { display: true, text: "Mean terminal HP", color: tickColor },
            },
          } : { y: { beginAtZero: true, grid, ticks: { color: tickColor } } }),
        },
      },
    });
    return () => chart.destroy();
  });

  $effect(() => {
    if (!chart) return;
    chart.data.labels = labels;
    chart.data.datasets = series.map((entry) => {
      const previous = chart.data.datasets.find((dataset) => dataset.id === entry.id);
      return Object.assign(previous ?? {
        pointRadius: progress ? 2 : 0, pointHoverRadius: 5, borderWidth: 2, spanGaps: progress,
      }, entry);
    });
    chart.update("none");
  });
</script>

<div class="relative h-64 sm:h-76">
  <canvas bind:this={canvas} aria-label={label}>{label}</canvas>
</div>
