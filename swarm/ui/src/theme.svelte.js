const key = "spire-appearance";
const system = matchMedia("(prefers-color-scheme: dark)");
const root = document.documentElement;

function readPreference() {
  try {
    const saved = localStorage.getItem(key);
    if (saved === "light" || saved === "dark") return saved;
  } catch {}
  return "system";
}

export const appearance = $state({ preference: readPreference(), resolved: "light" });

function applyTheme() {
  const resolved = appearance.preference === "system"
    ? (system.matches ? "dark" : "light") : appearance.preference;
  root.dataset.theme = resolved;
  document.querySelector('meta[name="theme-color"]').content = getComputedStyle(root)
    .getPropertyValue("--page").trim();
  appearance.resolved = resolved;
}

export function setAppearance(preference) {
  appearance.preference = preference;
  try {
    if (preference === "system") localStorage.removeItem(key);
    else localStorage.setItem(key, preference);
  } catch {}
  applyTheme();
}

system.addEventListener("change", applyTheme);
applyTheme();
