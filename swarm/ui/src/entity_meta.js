import { campaignCharacters } from "../../web/protocol.mjs";

export const characterBadges = {
  all: { name: "All (4 characters)", color: "var(--muted)" },
  ironclad: { name: "Ironclad", color: "var(--danger)" },
  silent: { name: "Silent", color: "var(--accent)" },
  defect: { name: "Defect", color: "var(--info)" },
  watcher: { name: "Watcher", color: "var(--violet)" },
};

export function campaignCharacter(character, seed) {
  return character === "all" ? campaignCharacters[seed % campaignCharacters.length] : character;
}

export const entityTags = {
  card: { label: "Card", color: "var(--info)" },
  relic: { label: "Relic", color: "var(--warning)" },
  enemy: { label: "Enemy", color: "var(--danger)" },
};

export function formatCatalogKey(key) {
  return key.replace(/^BoardGame:/, "").replace(/^BG/, "").replace(/_[RGBPW](?=\+?$)/, "")
    .replace(/([A-Z])([A-Z][a-z])/g, "$1 $2").replace(/([a-z0-9])([A-Z])/g, "$1 $2");
}

export function entityName({ key, name }) {
  return name ?? formatCatalogKey(key);
}

export function encounterArt(name) {
  if (/slime|louse/i.test(name)) return "slime";
  if (/cultist|byrd|chosen/i.test(name)) return "cultist";
  if (/worm|beast|jaw|fang|wolf|snake|mushroom/i.test(name)) return "beast";
  return "enemy";
}
