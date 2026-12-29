const attemptKey = "spire-engine-update-attempt";
const rejoinKey = "spire-engine-update-rejoin";

function readRecord(storage, key) {
  try { return JSON.parse(storage?.getItem(key)); } catch { return null; }
}
function clearRecord(storage, key) {
  try { storage?.removeItem(key); } catch {}
}

export function consumeRejoinWorkers(storage, currentVersion) {
  const saved = readRecord(storage, rejoinKey);
  if (!saved?.fromVersion || saved.fromVersion === currentVersion) return null;
  clearRecord(storage, rejoinKey);
  return Number.isInteger(saved.workers) && saved.workers >= 0 ? saved.workers : null;
}

export function clearStaleAttempt(storage, currentVersion) {
  const attempt = readRecord(storage, attemptKey);
  if (attempt?.from && attempt.from !== currentVersion) clearRecord(storage, attemptKey);
}

export function readReloadAttempt(storage) {
  return readRecord(storage, attemptKey);
}

export function persistReloadAttempt(storage, currentVersion, targetVersion, workers) {
  try {
    storage.setItem(attemptKey, JSON.stringify({ from: currentVersion, to: targetVersion }));
    storage.setItem(rejoinKey, JSON.stringify({ fromVersion: currentVersion, targetVersion, workers }));
    return true;
  } catch { return false; }
}

export function fetchEngineMetadata() {
  return fetch("/engine-version.json", { cache: "no-store" }).then((response) => {
    if (!response.ok) throw new Error(`Engine version metadata returned HTTP ${response.status}`);
    return response.json();
  });
}

export async function reloadAfterServiceWorkerCheck(canReload = () => true) {
  let timeout;
  try {
    await Promise.race([
      Promise.resolve().then(async () => (await navigator.serviceWorker?.getRegistration())?.update()),
      new Promise((resolve) => { timeout = setTimeout(resolve, 400); }),
    ]);
  } catch {} finally { clearTimeout(timeout); }
  if (canReload()) location.reload();
}
