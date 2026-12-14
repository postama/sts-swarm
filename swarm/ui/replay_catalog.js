// Project presentation metadata directly from the authoritative simulator catalog.
const tags = ["gain_block", "apply_weak", "apply_vulnerable"];

function literal(quantity) {
  const [kind, value] = quantity?.expression?.$tuple ?? [];
  return kind === "literal" && Number.isFinite(value) ? value : undefined;
}

function effectText(rule) {
  if (!rule) return;
  if (rule.$struct === "Spire.Program" && rule.op === "sequence") {
    const descriptions = rule.arguments.map(effectText);
    if (descriptions.length && descriptions.every(Boolean)) return descriptions.join(". ");
  }
  if (rule.$struct === "Spire.Program" && rule.op === "hits") {
    const [, targets, damage, repetitions, type] = rule.arguments;
    const amount = literal(damage?.[0]);
    const count = literal(repetitions);
    if (targets?.length === 1 && targets[0]?.$tuple?.[1] === "target" &&
        damage?.length === 1 && type === "ordinary" && amount != null && count != null) {
      return `Deal ${amount} damage${count === 1 ? "" : ` ×${count}`}`;
    }
  }
  if (rule.$struct === "Spire.Effect" && tags.includes(rule.op)) {
    const amount = literal(rule.amount);
    const target = rule.target?.$tuple?.[1];
    if (amount == null) return;
    if (rule.op === "gain_block" && target === "self") return `Gain ${amount} Block`;
    if (target === "target" && rule.op === "apply_weak") return `Apply ${amount} Weak`;
    if (target === "target" && rule.op === "apply_vulnerable") return `Apply ${amount} Vulnerable`;
  }
}

const eventEffects = {
  transform_cards: ["Transform", "card"], remove_cards: ["Remove", "card"], upgrade_cards: ["Upgrade", "card"],
  lose_gold: ["Pay", "gold"], gain_gold: ["Gain", "gold"], lose_hp: ["Lose", "HP"], heal: ["Heal", "HP"],
};

function eventText(event) {
  const descriptions = [];
  for (const option of event.options) {
    if (option.die_faces?.length || option.die_success != null ||
        event.options.some((other) => other !== option && other.key === option.key)) continue;
    const effects = option.effects.flatMap((rule) => {
      const definition = eventEffects[rule.op];
      const amount = literal(rule.amount);
      if (!definition || !(amount > 0) || rule.die_success != null || rule.card_tag || rule.card_rarity || rule.character) return [];
      const [verb, unit] = definition;
      return [`${verb} ${amount} ${unit}${unit === "card" && amount !== 1 ? "s" : ""}`];
    });
    if (effects.length) descriptions.push([option.key, effects.join(" · ")]);
  }
  return Object.fromEntries(descriptions);
}

export function replayCatalog({ cards, relics, potions, events }) {
  return {
    cards: Object.fromEntries(Object.entries(cards).map(([key, card]) => [key, {
      kind: card.kind,
      character: card.character,
      cost: card.playable === false ? undefined
        : card.printed_cost?.$struct === "Spire.CardCost" ? "X" : literal(card.printed_cost),
      description: card.playable !== false && !card.intrinsic?.length ? effectText(card.body) : undefined,
    }])),
    relics: Object.keys(relics),
    potions: Object.keys(potions),
    events: Object.fromEntries(Object.entries(events).map(([key, event]) => [key, eventText(event)])),
  };
}
