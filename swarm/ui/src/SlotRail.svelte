<script>
  let { workers, slots = [] } = $props();
</script>

<span class="slot-rail" aria-hidden="true">
  {#each Array.from({ length: workers }) as _, index}
    <i class:running={slots[index]?.status === "Running"}
      class:ready={slots[index]?.status === "Ready"}></i>
  {/each}
</span>

<style>
  .slot-rail { display: flex; gap: 3px; flex-wrap: wrap; min-height: .4rem; }
  i { width: .55rem; height: .35rem; border: 1px solid var(--control-border); border-radius: 2px; }
  .ready { background: var(--chart-3); border-color: transparent; }
  .running { background: var(--chart-1); border-color: transparent; box-shadow: 0 0 6px var(--chart-1); }
</style>
