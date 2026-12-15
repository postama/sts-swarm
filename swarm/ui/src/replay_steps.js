export const replaySteps = (floors) => floors.flatMap(floorSteps);

function floorSteps(entry, floor) {
  const decisions = (entry.decisions ?? []).map((action, actionIndex) => ({ floor, action, actionIndex, phase: "room" }));
  const turns = (entry.combat?.turns ?? []).flatMap((snapshot, turn) => {
    const actions = (snapshot.actions ?? []).map((action, actionIndex) => ({ floor, turn, action, actionIndex, phase: "combat" }));
    if (!actions.length) actions.push({ floor, turn, phase: "combat" });
    if (snapshot.enemy_before != null && snapshot.enemy_after != null) actions.push({ floor, turn, phase: "enemy" });
    return actions;
  });

  if (turns.length) {
    // These decisions precede combat. Rewards and room completion follow it.
    const start = decisions.findIndex(({ action }) => action.kind === "begin_combat");
    const before = start >= 0 ? start + 1 : decisions.findIndex(({ action }) => action.kind !== "enter_room");
    const split = before < 0 ? decisions.length : before;
    return [...decisions.slice(0, split), ...turns, ...decisions.slice(split)];
  }
  return decisions.length ? decisions : [{ floor, phase: "room" }];
}
