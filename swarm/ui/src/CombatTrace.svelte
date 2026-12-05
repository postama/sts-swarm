<script>
  let { battle, initiallyOpen = false } = $props();
  let expanded = $state(false);
</script>

<details class="combat-trace mt-3 rounded-lg border border-slate-600/60"
  open={initiallyOpen} ontoggle={(event) => { expanded = event.currentTarget.open; }}>
  <summary class="cursor-pointer px-3 py-2 text-sm font-semibold">
    {battle.encounter ?? "Combat"} · {battle.outcome} · {battle.turns.length} {battle.turns.length === 1 ? "turn" : "turns"}
  </summary>
  {#if expanded}
    <div class="grid gap-2 border-t border-slate-600/60 p-2">
      {#each battle.turns as turn, index (turn.number)}
        <details class="combat-turn rounded-md bg-slate-900/50" open={index === 0}>
          <summary class="cursor-pointer px-3 py-2 text-sm font-medium">
            Turn {turn.number}{turn.die ? ` · Die ${turn.die}` : ""}
          </summary>
          <div class="grid gap-2 px-3 pb-3 text-sm">
            <p><strong>Hand</strong> <span class="muted">{turn.hand.map(({ name }) => name).join(", ") || "Empty"}</span></p>
            {#if turn.enemies.length}
              <ul class="muted grid gap-1">
                {#each turn.enemies as enemy (enemy.id)}
                  <li><strong>{enemy.name}</strong> · {enemy.hp}/{enemy.max_hp} HP · {enemy.block} Block · {enemy.intent}</li>
                {/each}
              </ul>
            {/if}
            <ol class="combat-actions list-decimal space-y-0.5 pl-5">
              {#each turn.actions as action}
                <li>{action.label}</li>
              {/each}
            </ol>
            {#if turn.enemy_before && turn.enemy_after}
              <p class="enemy-resources muted">
                Enemy turn · HP {turn.enemy_before.hp} → {turn.enemy_after.hp} · Block {turn.enemy_before.block} → {turn.enemy_after.block}
              </p>
            {/if}
          </div>
        </details>
      {/each}
    </div>
  {/if}
</details>
