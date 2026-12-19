import { entityName, formatCatalogKey } from "./entity_meta.js";

export const acts = ["", "I", "II", "III", "IV"];
export const roomNames = {
  neow: "Neow", combat: "Combat", elite: "Elite", boss: "Boss", event: "Event",
  shop: "Merchant", campfire: "Campfire", treasure: "Treasure", unknown: "Unknown room",
};
export const outcomes = { won: "Victory", lost: "Defeat", capped: "Run capped" };

export function readableKey(key) {
  const words = formatCatalogKey(key).replaceAll("_", " ");
  return words.charAt(0).toUpperCase() + words.slice(1);
}

export function floorLocation(floor) {
  if (!floor?.floor) return floor ? "Run opening" : "";
  return `Act ${acts[floor.act] ?? floor.act} · Floor ${floor.floor}`;
}

export function roomTitle(floor) {
  const event = floor.decisions?.find((decision) => decision.event)?.event;
  return floor.combat?.encounter ?? (event ? readableKey(event) : (roomNames[floor.kind] ?? readableKey(floor.kind)));
}

export function enemyNames(battle) {
  const actors = new Map();
  for (const turn of battle?.turns ?? []) {
    for (const enemy of turn.enemies ?? []) actors.set(enemy.id, entityName(enemy));
    // An enemy can enter and be targeted between opening snapshots.
    for (const { target_id, target } of turn.actions ?? []) {
      if (target_id && target && !actors.has(target_id)) actors.set(target_id, target);
    }
  }
  const counts = new Map();
  for (const name of actors.values()) counts.set(name, (counts.get(name) ?? 0) + 1);
  const ordinal = new Map();
  return new Map([...actors].map(([id, name]) => {
    const index = (ordinal.get(name) ?? 0) + 1;
    ordinal.set(name, index);
    return [id, counts.get(name) > 1 ? `${name} ${index}` : name];
  }));
}

const actionNames = {
  end_turn: "End turn", reaction: "Resolve reaction", choose_option: "Select an effect",
  choose_enemy: "Choose target", choose_cards: "Choose cards", choose_scry_discards: "Choose Scry discards",
  choose_shiv_overflow: "Choose Shivs to discard", choose_player: "Choose player",
  die_control: "Resolve die control", lock_die: "Lock in die", use_potion: "Use potion",
  discard_potion: "Discard potion", claim_potion_offer: "Take offered potion", skip_potion_offer: "Skip offered potion",
  face_row: "Choose facing", use_shiv: "Use Shiv", use_miracle: "Use Miracle",
  discard_for_reward: "Discard potion for reward", rest: "Rest at the campfire", recall: "Recall the Ruby Key",
  claim_sapphire: "Take the Sapphire Key", close_shop: "Leave the merchant", return_shop_stock: "Return shop stock",
  finish_room: "Leave room", end_run: "End run", begin_combat: "Begin encounter", finish_combat: "Encounter complete",
  jump_room: "Change route",
};
const rewardNames = { normal: "card", rare: "rare card", colorless: "colorless card", boss: "boss", boss_relic: "boss relic" };
const rewardVerbs = { reveal: "Reveal", skip: "Skip", claim: "Claim" };

export function rewardType(key = "") {
  return rewardNames[key] ?? readableKey(key).toLowerCase();
}

export function stepLabel(action, floor) {
  if (!action) return "Room entered";
  const card = action.card && entityName(action.card);
  switch (action.kind) {
    case "play": return card ?? "Play card";
    case "automatic_play": return card ? `Auto-play ${card}` : "Automatic card play";
    case "enter_room": return `Enter ${roomTitle(floor)}`;
    case "event": return action.choice ? readableKey(action.choice) : "Choose event option";
    case "neow": return action.choice ? readableKey(action.choice) : "Choose Neow’s blessing";
    case "reward": return `${rewardVerbs[action.action] ?? "Resolve"} ${rewardType(action.reward)} reward`;
    case "smith": return card ? `Upgrade ${card}` : "Upgrade a card";
    case "remove": return card ? `Remove ${card}` : "Remove a card";
    case "buy": return action.item ? `Buy ${entityName(action.item)}` : "Buy an item";
    case "discard": return action.label ?? "Discard card";
    default: return actionNames[action.kind] ?? readableKey(action.kind ?? "Recorded decision");
  }
}

export function targetName(action, names) {
  return names?.get(action?.target_id) ?? action?.target;
}

export function offeredSelections(offered = [], selected = []) {
  const key = (item) => item.key ?? item.name;
  const counts = (items) => {
    const result = new Map();
    for (const item of items) result.set(key(item), (result.get(key(item)) ?? 0) + 1);
    return result;
  };
  const offeredCount = counts(offered);
  const selectedCount = counts(selected);
  const exactMatch = (item) => offeredCount.get(key(item)) === selectedCount.get(key(item));
  return {
    offers: offered.map((item) => ({ item, selected: exactMatch(item) })),
    separateSelections: selected.filter((item) => !exactMatch(item)),
  };
}

export function floorResources(floor) {
  if (!floor?.before && !floor?.after) return [];
  return [
    { label: "Health", icon: "heart", before: floor.before?.hp, after: floor.after?.hp },
    { label: "Gold", icon: "gold", before: floor.before?.gold, after: floor.after?.gold },
  ].filter(({ before, after }) => before != null || after != null);
}

export const replayUnavailable = (message) =>
  /outside the retained replay window|no verified result|could not fetch|no peers|no peer (has|offered)|waiting for peer blob|no peer started|peer recording transfer timed out|not found/i.test(message);

export function replayError(message = "") {
  if (/outside the retained replay window/i.test(message)) {
    return { title: "Replay record unavailable", detail: "The run summary is saved. This browser’s retention policy no longer offers the required recording or model." };
  }
  if (/no verified result/i.test(message)) {
    return { title: "Replay record unavailable", detail: "This browser has no verified result for this run yet." };
  }
  if (/quota/i.test(message)) {
    return { title: "Browser storage is full", detail: "The recording could not be saved. Review browser storage before retrying." };
  }
  if (/integrity verification failed|SHA-256 mismatch/i.test(message)) {
    return { title: "Recording verification failed", detail: "The recording did not match the verified run result. Try retrieving it again." };
  }
  if (/no peers are connected/i.test(message)) {
    return { title: "No connected peers", detail: "This browser needs a connected peer with the recording." };
  }
  if (/no peer started/i.test(message)) {
    return { title: "No recording transfer started", detail: "No connected peer sent the requested recording before the deadline." };
  }
  if (/peer recording transfer timed out/i.test(message)) {
    return { title: "Recording transfer timed out", detail: "The recording did not finish arriving before the transfer deadline. You can retry." };
  }
  if (/gameplay reconstruction failed/i.test(message)) {
    return { title: "Gameplay reconstruction failed", detail: "The recording was retrieved but its gameplay could not be reconstructed." };
  }
  if (replayUnavailable(message)) {
    return { title: "Replay record unavailable", detail: "This browser could not retrieve the required recording or model. Retry when a peer with the record is connected." };
  }
  return { title: "Replay could not be opened", detail: message.split("\n")[0].replace(/^Error: /, "") };
}
