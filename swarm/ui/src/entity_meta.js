import { campaignCharacters } from "../../web/protocol.mjs";

export const characterBadges = {
  all: { name: "All (4 characters)", color: "#a3afc4" },
  ironclad: { name: "Ironclad", color: "#fda4af" },
  silent: { name: "Silent", color: "#86efac" },
  defect: { name: "Defect", color: "#7dd3fc" },
  watcher: { name: "Watcher", color: "#d8b4fe" },
};

export function campaignCharacter(character, seed) {
  return character === "all" ? campaignCharacters[seed % campaignCharacters.length] : character;
}

export const entityTags = {
  card: { label: "Card", color: "#7dd3fc" },
  relic: { label: "Relic", color: "#fcd34d" },
  enemy: { label: "Enemy", color: "#fda4af" },
};

export function formatCatalogKey(key) {
  return key.replace(/^BoardGame:/, "").replace(/^BG/, "").replace(/_[RGBPW](?=\+?$)/, "")
    .replace(/([A-Z])([A-Z][a-z])/g, "$1 $2").replace(/([a-z0-9])([A-Z])/g, "$1 $2");
}

export function entityName({ key, name }) {
  return name ?? formatCatalogKey(key);
}
