<script>
  import { entityName, entityTags } from "./entity_meta.js";

  let { battle, playback } = $props();
  const turn = $derived(playback.activeTurn);
</script>

<section class="combat-trace mt-3 grid gap-3 border-t rule pt-3 text-sm" aria-label="Combat trace">
  <div class="flex flex-wrap items-end justify-between gap-2">
    <p><span class="encounter-title">{battle.encounter ?? "Combat"}</span> <span class="muted">· {battle.outcome} · {battle.turns.length} {battle.turns.length === 1 ? "turn" : "turns"}</span></p>
    {#if turn}
      <label class="gap-1 text-xs">Combat turn
        <select id="inspector-turn" class="min-h-11" value={playback.activeTurnIndex}
          onchange={(event) => playback.jumpToTurn(Number(event.currentTarget.value))}>
          {#each battle.turns as entry, index (entry.number)}
            <option value={index}>Turn {entry.number}{entry.die ? ` · Die ${entry.die}` : ""}</option>
          {/each}
        </select>
      </label>
    {/if}
  </div>
  {#if turn}
    <div class="combat-turn grid gap-3">
      <p><strong style:color={entityTags.card.color}>Opening hand</strong> <span class="muted">{turn.hand.map(entityName).join(", ") || "Empty"}</span></p>
      {#if turn.enemies.length}
        <div>
          <h3 class="font-medium" style:color={entityTags.enemy.color}>Enemies at turn start</h3>
          <ul class="muted mt-1 grid gap-1">
            {#each turn.enemies as enemy (enemy.id)}
              <li><strong>{entityName(enemy)}</strong> · {enemy.hp}/{enemy.max_hp} HP · {enemy.block} Block · {enemy.intent}</li>
            {/each}
          </ul>
        </div>
      {/if}
      <ol class="combat-actions list-decimal space-y-0.5 pl-6">
        {#each turn.actions as action, index}
          {@const current = index === playback.activeActionIndex}
          <li class="rounded-md px-2 py-1.5" class:selected-step={current} aria-current={current ? "step" : undefined}>{action.label}</li>
        {/each}
      </ol>
      {#if turn.enemy_before && turn.enemy_after}
        <p class="enemy-resources muted">
          Enemy turn · HP {turn.enemy_before.hp} → {turn.enemy_after.hp} · Block {turn.enemy_before.block} → {turn.enemy_after.block}
        </p>
      {/if}
    </div>
  {/if}
</section>
