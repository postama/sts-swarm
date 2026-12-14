<script>
  import { characterBadges } from "./entity_meta.js";
  let { character, size = 22 } = $props();
</script>

<svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor"
  stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" style:color={characterBadges[character]?.color}>
  {#if character === "ironclad"}
    <path d="m12 2 7 6-2 8-5 6-5-6-2-8 7-6Zm-7 6 7 3 7-3m-7 3v9M8 13l1.5.6m5 0L16 13"/>
  {:else if character === "silent"}
    <path d="M12 3c5 0 8 5 9 11l-4-2-5 9-5-9-4 2c1-6 4-11 9-11Zm-5 9 3 1m4 0 3-1"/>
  {:else if character === "defect"}
    <path d="M9 3h6l6 6v6l-6 6H9l-6-6V9l6-6Z"/><circle cx="12" cy="12" r="3.5"/><path d="M12 3v3m0 12v3M3 12h3m12 0h3"/>
  {:else if character === "watcher"}
    <path d="M2 12s4-5.5 10-5.5S22 12 22 12s-4 5.5-10 5.5S2 12 2 12Z"/><path d="m12 8 2.5 4-2.5 4-2.5-4 2.5-4Zm0-6v2m0 16v2"/>
  {:else}
    <path d="m12 2 3.5 5-3.5 3-3.5-3L12 2Zm0 12 3.5 3-3.5 5-3.5-5 3.5-3ZM2 12l5-3.5 3 3.5-3 3.5L2 12Zm12 0 3-3.5 5 3.5-5 3.5-3-3.5Z"/>
  {/if}
</svg>
