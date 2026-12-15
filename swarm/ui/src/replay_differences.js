const key = (value) => value?.key ?? null;
const items = (values) => (values ?? []).map(key).filter(Boolean).sort();
const signature = (value) => JSON.stringify(value);
const knownChange = (a, b) => a != null && b != null && a !== b;
export const enemyIdentity = (enemy) => enemy?.key ?? enemy?.name;
const changed = (a, b) => signature(a) !== signature(b);

// Actor IDs are local references. Resolve them against the recorded snapshot
// before comparing targets, including equal-name enemies in distinct slots.
function target(action, turn) {
  if (!action.target_id) return null;
  const actors = turn?.enemies ?? [];
  const enemy = actors.find(({ id }) => id === action.target_id);
  if (!enemy) return action.target ? [action.target] : null;
  const sameName = actors.filter(({ name }) => name === enemy.name);
  return [enemyIdentity(enemy), sameName.length > 1 ? sameName.indexOf(enemy) : null];
}

const choices = (action) => [
  action.kind, action.action, action.reward, action.room, action.event, action.choice,
  key(action.card), key(action.item), items(action.selected),
];

export function actionIdentity(step, turn) {
  const action = step.action;
  return signature(action ? [step.phase, choices(action), target(action, turn)] : [step.phase]);
}

export function stepDifferences(a, b, turnA, turnB) {
  const actionA = a?.action, actionB = b?.action;
  const action = actionA ?? actionB;
  const kind = (a ?? b)?.phase === "room" ? "Room decision" : "Combat action";
  if (!action) return [];
  if (!a || !b) return [kind + " recorded on one side"];
  if (!actionA || !actionB) return [];
  const offerA = items(actionA.offered), offerB = items(actionB.offered);
  const differentOffer = actionA.reward && actionA.reward === actionB.reward &&
    (changed(offerA, offerB) || knownChange(actionA.revealed, actionB.revealed));
  const differences = [];
  if (differentOffer) differences.push("Different recorded offers");
  const compared = choices(actionB);
  const decisionsDiffer = choices(actionA).slice(0, -1)
    .some((value, index) => knownChange(value, compared[index])) ||
    (actionA.selected && actionB.selected && changed(items(actionA.selected), items(actionB.selected)));
  if (decisionsDiffer) {
    differences.push(differentOffer ? "Different reward responses" : kind + " differs");
  }
  const targetA = target(actionA, turnA), targetB = target(actionB, turnB);
  if (targetA && targetB && (targetA[0] !== targetB[0] || knownChange(targetA[1], targetB[1]))) differences.push("Recorded target differs");
  if (["cards_added", "cards_removed"].some((field) => changed(items(actionA[field]), items(actionB[field])))) {
    differences.push("Deck change differs");
  }
  if (knownChange(actionA.price, actionB.price)) differences.push("Recorded price differs");
  return differences;
}

export function observationDifferences(a, b) {
  if (!a || !b) return [];
  const enemies = (turn) => turn.enemies?.map(({ key, name, hp, max_hp, block }) => [key ?? name, hp, max_hp, block]);
  return [
    knownChange(a.die, b.die) && "Different recorded die",
    a.hand && b.hand && changed(items(a.hand), items(b.hand)) && "Different opening hands",
    a.enemies && b.enemies && changed(enemies(a), enemies(b)) && "Different early-turn enemy snapshots",
  ].filter(Boolean);
}

export function resourceDifference(a, b) {
  return ["hp", "gold", "block"].some((field) => knownChange(a?.[field], b?.[field]));
}

export function floorOutcomeDifferences(a, b) {
  return [
    knownChange(a.combat?.outcome, b.combat?.outcome) && "Encounter outcome differs",
    knownChange(a.cleared, b.cleared) && "Floor outcome differs",
    resourceDifference(a.after, b.after) && "Recorded floor exit resources differ",
  ].filter(Boolean);
}
