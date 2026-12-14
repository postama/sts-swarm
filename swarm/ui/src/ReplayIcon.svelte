<script>
  let { name, size = 20 } = $props();
  const paths = {
    neow: "M2 12s4-6 10-6 10 6 10 6-4 6-10 6-10-6-10-6Zm13 0a3 3 0 1 1-6 0 3 3 0 0 1 6 0ZM12 2v2m0 16v2",
    combat: "m4 3 4 1 12 13-3 3L4 8 4 3Zm16 0-4 1-3 4m-5 5-4 4 3 3 4-4M3 20l3-3m12 0 3 3M2 16l6 6m8 0 6-6",
    elite: "m12 2 9 5v7l-4 5h-2v3H9v-3H7l-4-5V7l9-5ZM7 11l3 2m7-2-3 2m-2 2v2",
    boss: "M3 6l4 5 5-7 5 7 4-5-2 12H5L3 6Zm2 15h14M12 12v3",
    event: "M12 2 22 12 12 22 2 12 12 2ZM9 9a3 3 0 0 1 6 0c0 2-3 2-3 4m0 3h.01",
    shop: "M3 8h18l-2-5H5L3 8Zm0 0v3a3 3 0 0 0 6 0 3 3 0 0 0 6 0 3 3 0 0 0 6 0V8M5 14v7h14v-7m-9 7v-6h4v6",
    campfire: "M4 22l16-4M4 18l16 4m-8-7c-4 0-6-2-6-5 0-2 1-4 3-5 0 3 2 4 2 4 3-3 2-6 2-7 4 2 6 5 6 8 0 3-3 5-7 5Z",
    treasure: "M3 10h18v10H3zM3 10V8l3-4h12l3 4v2m-11 0v5h4v-5m-8 5H3m18 0h-3",
    relic: "m12 2 8 5v10l-8 5-8-5V7l8-5Zm0 4 4 6-4 6-4-6 4-6Z",
    potion: "M9 3h6m-5 0v6l-5 6a4 4 0 0 0 3 6h8a4 4 0 0 0 3-6l-5-6V3M7 15h10m-5 2h.01",
    heart: "M12 20s-9-5.2-9-11a4.8 4.8 0 0 1 9-2 4.8 4.8 0 0 1 9 2c0 5.8-9 11-9 11Z",
    block: "m12 2 8 4v7c0 4-8 9-8 9s-8-5-8-9V6l8-4Zm0 5v9m-4-6h8",
    gold: "M12 3a9 9 0 1 1 0 18 9 9 0 0 1 0-18Zm0 4 4 5-4 5-4-5 4-5Z",
    die: "M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2Zm2 4h.1m10 0h.1M7 17h.1m10 0h.1M12 12h.1",
    attack: "m19 3 2-1-1 4L8 18l-2-2L19 3ZM4 14l6 6m-4-3-3 3",
    skill: "m12 2 8 4v7c0 4-8 9-8 9s-8-5-8-9V6l8-4Zm-4 10 3 3 5-6",
    power: "m13 2-9 12h7l-1 8 10-12h-7l1-8Z",
    card: "M6 3h12v18H6zM9 12l3-4 3 4-3 4-3-4Z",
    target: "M12 2v5m0 10v5M2 12h5m10 0h5m-3 0a7 7 0 1 1-14 0 7 7 0 0 1 14 0Z",
    play: "m8 4 12 8-12 8V4Z", pause: "M8 5v14m8-14v14",
    previous: "m16 5-10 7 10 7V5Z", next: "m8 5 10 7-10 7V5Z",
    previousTurn: "M5 5v14m14-14-10 7 10 7V5Z", nextTurn: "M19 5v14M5 5l10 7-10 7V5Z",
    restart: "M5 10a8 8 0 1 1 1 7M5 4v6h6",
    close: "m6 6 12 12M18 6 6 18",
    back: "m10 6-6 6 6 6m-6-6h16",
    arrow: "M3 12h17m-6-6 6 6-6 6",
  };
</script>
<svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none"
  stroke="currentColor" stroke-width="1.55" stroke-linecap="round" stroke-linejoin="round">
  <path d={paths[name] ?? paths.event} />
</svg>
