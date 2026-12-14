<script>
  let { subject, variant = 0 } = $props();
</script>

<svg class="replay-art" aria-hidden="true" viewBox="0 0 180 140" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" stroke-linecap="round">
  <ellipse cx="90" cy="121" rx="65" ry="9" fill="currentColor" fill-opacity=".08" stroke-dasharray="2 5" stroke-opacity=".45"/>
  {#if subject === "ironclad"}
    <path fill="currentColor" fill-opacity=".13" d="M38 111 48 78 71 65l1-26 19-19 21 16 3 27 23 14 8 34-28 9H60Z"/>
    <path fill="currentColor" fill-opacity=".28" d="m70 45 20-23 22 15 4 22-16 19-25-11zM47 78l27-12 16 18-24 17-25-1Zm58-4 11-10 20 13 8 22-26 2Z"/>
    <path d="m72 45 23 6 17-14M95 51l5 27m-19-22 7 1m14-2 7-4M67 100l8 19m38-19-1 19m30-11 15-61 6-10-1 14-14 58m-10-5 15 4"/>
  {:else if subject === "silent"}
    <path fill="currentColor" fill-opacity=".14" d="M35 114c24-26 20-51 39-76l16-17 23 14c16 21 17 49 34 81l-42 7-26-9-16 8Z"/>
    <path fill="currentColor" fill-opacity=".27" d="M64 66 90 35l22 20 9 22-23 9-20-7Z"/>
    <path d="m76 61 9 2m13 1 11-7M89 73l8 6m-39 29 15-23m49 3 9 25m-73-5-21 11-8-2 14-8m98-4 18-7-9 14"/>
  {:else if subject === "defect"}
    <path fill="currentColor" fill-opacity=".16" d="m64 31 42-6 24 20 1 28-13 16 14 18-8 14H59l-12-16 16-19-15-19V48Z"/>
    <path fill="currentColor" fill-opacity=".28" d="m70 47 36-6 14 14-2 18-15 12-34-4-11-15 1-10Z"/>
    <circle cx="92" cy="63" r="12"/><circle cx="92" cy="63" r="5"/>
    <path d="m86 25-3-13m-8-2 14-2m-26 80 27 11 28-10M90 99v19m-43-13-16-9-9-19m105 19 19-7 9-20"/>
    <circle cx="26" cy="62" r="10" stroke-dasharray="3 3"/><path d="m28 54-5 8h5l-3 8m129-23-6 9 8 2 5-10Z"/>
  {:else if subject === "watcher"}
    <path fill="currentColor" fill-opacity=".16" d="M40 119 48 88l28-18-6-22 13-22 24 1 16 25-10 18 20 22 7 25-26 5-35-5Z"/>
    <path fill="currentColor" fill-opacity=".3" d="m70 48 13-22 25 1 15 25-20-3-30 8Z"/>
    <path d="m75 57 28-10 17 6m-41 13 12 13 13-6m-37 8 23 17 22-24m-22 24-16 21m16-21 23 24m39-3-9-84m-6-10 4-12 7 6 4 11-9 5Z"/>
    <circle cx="95" cy="38" r="4"/>
  {:else if subject === "slime"}
    <path fill="currentColor" fill-opacity=".21" d="M24 108c1-12 22-12 29-32 8-26 19-37 40-37 28 0 35 20 39 38 6 14 23 21 23 32 0 10-17 11-31 9-22 5-36 3-49-1-26 6-53 2-51-9Z"/>
    <path d="M64 79c4-13 7-20 17-24m24-3 9 6m-40 37 13 2 7-3 10 5m-25-16h1m26 1h1m-54 22 10-3m54 7 13 1" stroke-width="2.6"/>
    <path d="m45 69-5-9m-7 17-7-3m116 3 7-8"/>
  {:else if subject === "beast"}
    <path fill="currentColor" fill-opacity=".18" d="m25 109 11-24 60-22 9-27 18 8 25-7-6 23 10 21-18 16-12-9-7 25-18 4 3-23-26 9-15 17H43l12-23-23 17Z"/>
    <path fill="currentColor" fill-opacity=".28" d="m98 68 9-29 16 10 21-7-6 21 10 17-14 12-12-8-13 7-13-8Z"/>
    <path d="m113 66 9-3m14 14 8 2m-16 10-6-7-4 6m-82-3-15-9-6-16m54 15-4-10m16 6v-8"/>
  {:else if subject === "cultist"}
    <path fill="currentColor" fill-opacity=".19" d="m33 118 19-40 19-10-6-26 22-23 26 11 11 21-15 21 18 9 19 37-35 3-19-11-23 10Z"/>
    <path fill="currentColor" fill-opacity=".3" d="m69 43 23-13 21 7 23 18-25 5-17 17-14-9Z"/>
    <path d="m83 49 10-2m8 3 17 4m-45 22 20 16 17-19m-46 7 4 11-17 3 3 10-14 5m78-27 1 10 15 8m-73-67 6 7m22-27 2 8"/>
  {:else if subject === "enemy"}
    <path fill="currentColor" fill-opacity=".17" d="m33 112 16-32 20-15-4-25 26-20 25 17-1 28 19 14 13 34-30 7-28-7-26 7Z"/>
    <path fill="currentColor" fill-opacity=".31" d="m66 40 24-10 24 10-3 22-20 17-21-15Z"/>
    <path d="m74 51 12 3m11 0 11-5m-20 15h7m-40 19 17 15 18-10 18 10 25-16m-49-64 5-9m8 9 6-7M34 90l-13-37m-5 3 10-4m120 40 12-32"/>
  {:else if subject === "campfire"}
    <path fill="currentColor" fill-opacity=".15" d="m42 103 88-7 12 9-9 11-93-2-7-6Zm7-8 78 18 6 8-9 4-80-16-8-8Z"/>
    <path fill="currentColor" fill-opacity=".24" d="M64 88c-12-16 0-35 7-39-2 12 4 16 7 16 1-22 15-29 13-49 21 17 24 32 23 42 6-2 9-8 9-13 16 19 9 38-4 47-15 10-43 12-55-4Z"/>
    <path d="M85 99c-14-9-6-20-2-26 1 6 3 9 7 10 2-10 7-15 10-19 8 13 15 26 3 35M67 35l-4-8m57 4 6-7m-73 37-8-4"/>
  {:else if subject === "shop"}
    <path fill="currentColor" fill-opacity=".15" d="m36 48 17-27h74l17 27v19l-11 7v45H47V74l-11-7Z"/>
    <path fill="currentColor" fill-opacity=".23" d="M36 48h108v19l-12 8-13-8-15 9-14-9-15 9-14-9-14 8-11-8Z"/>
    <path d="m70 21-9 27v19m49-46 9 27v19m-29-46v46m-43 26h86m-70 0V80h14v13m24 0 5-15 9 4 4 11m-43 26v-15h30v15"/>
  {:else if subject === "treasure" || subject === "relic"}
    <path fill="currentColor" fill-opacity=".19" d="M36 63 56 43h70l18 20v48H36Z"/>
    <path fill="currentColor" fill-opacity=".23" d="M36 63h108v14H36Zm44 8h20v18H80Z"/>
    <path d="M53 67v44m74-44v44M90 78v5m0-60v10m-24-3-5-6m55 6 6-6m29 62 9-3m-138 3-7-4"/>
  {:else}
    <path fill="currentColor" fill-opacity=".15" d="M48 110 64 57 90 19l26 38 16 53-42 10Z"/>
    <path fill="currentColor" fill-opacity=".24" d="m90 31 24 41-24 27-24-27 24-41Z"/>
    <path d="M74 69c8-15 24-15 32 0-8 14-24 14-32 0Zm20 0a4 4 0 1 1-8 0 4 4 0 0 1 8 0ZM90 42v5m0 44v5m-50-15-7 10m106-10 7 10"/>
  {/if}
  {#if variant % 2}
    <path d="M33 43h8m-4-4v8m104-18h8m-4-4v8" stroke-opacity=".6"/>
  {/if}
</svg>
