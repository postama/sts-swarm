<script>
  let { name, size = 20 } = $props();
  const paths = {
    mark: "M3 19h18M6 19l6-16 6 16M8 14l4-2 4 2M3 10v3m-1-1.5h2m16-1.5v3m-1-1.5h2M12 3V1",
    experiments: "M6 3.5h9l3 3v14H6z M14.5 3.5v4H18 M9 11h6m-6 4h6",
    insights: "M4 4v16h16 M7.5 15.5l4-4 3 2 5-6 M16 7.5h3.5V11",
    swarm: "M6.6 8.7 10 11m4 0 3.4-2.3M12 14v3m-5-10a2 2 0 1 1-4 0 2 2 0 0 1 4 0Zm14 0a2 2 0 1 1-4 0 2 2 0 0 1 4 0Zm-7 5a2 2 0 1 1-4 0 2 2 0 0 1 4 0Zm0 7a2 2 0 1 1-4 0 2 2 0 0 1 4 0Z",
    settings: "M4 7h16M4 17h16M9 4v6m6 4v6",
  };
</script>

<svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none"
  stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">
  <path d={paths[name]} />
</svg>
