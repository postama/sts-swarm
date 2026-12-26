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

export function fetchEngineMetadata() {
  return fetch("/engine-version.json", { cache: "no-store" }).then((response) => {
    if (!response.ok) throw new Error(`Engine version metadata returned HTTP ${response.status}`);
    return response.json();
  });
}

export function createEngineUpdateController({
  currentVersion, autoReload, storage, fetchEngineVersion = fetchEngineMetadata,
  announce, beginDrain, isIdle, isClosed, flushBeforeReload, getWorkers, reload, onChange, onError,
}) {
  let phase = "idle";
  let targetVersion = null;
  let checking;
  let drainStarted = false;
  let finalizing = false;
  let noticed = new Set();
  let recheck = false;
  const unchanged = new Set();

  const attempt = readRecord(storage, attemptKey);
  if (attempt?.from && attempt.from !== currentVersion) clearRecord(storage, attemptKey);

  async function maybeFinishDrain() {
    if (phase !== "draining" || !drainStarted || finalizing || isClosed() || !isIdle()) return;
    finalizing = true;
    try {
      await flushBeforeReload();
      if (isClosed() || !isIdle()) return;
      if (!autoReload) {
        phase = "update_available";
      } else {
        const attempt = readRecord(storage, attemptKey);
        const repeated = attempt?.from === currentVersion && attempt.to === targetVersion;
        if (repeated) {
          phase = "reload_blocked";
        } else {
          try {
            storage.setItem(attemptKey, JSON.stringify({ from: currentVersion, to: targetVersion }));
            storage.setItem(rejoinKey, JSON.stringify({ fromVersion: currentVersion, targetVersion, workers: getWorkers() }));
            phase = "reloading";
          } catch {
            phase = "reload_blocked";
          }
        }
      }
      onChange();
      if (phase === "reloading") await reload();
    } catch (error) {
      onError(error);
    } finally {
      finalizing = false;
    }
  }

  function checkDeployed(noticedVersion) {
    if (isClosed()) return;
    if (noticedVersion) noticed.add(noticedVersion);
    else recheck = true;
    checking ??= Promise.resolve().then(async () => {
      try {
        while (!isClosed() && (noticed.size || recheck)) {
          const batch = noticed;
          noticed = new Set();
          recheck = false;

          let deployed;
          try { deployed = (await fetchEngineVersion())?.engine_version; } catch {}
          if (phase !== "idle" || isClosed()) return;
          if (typeof deployed !== "string" || !/^[a-f0-9]{64}$/.test(deployed)) continue;
          if (deployed === currentVersion) {
            for (const version of batch) unchanged.add(version);
            continue;
          }

          targetVersion = deployed;
          phase = "draining";
          announce(targetVersion);
          const draining = beginDrain();
          onChange();
          await draining;
          drainStarted = true;
          await maybeFinishDrain();
          return;
        }
      } finally {
        noticed.clear();
        recheck = false;
        checking = undefined;
      }
    }).catch(onError);
    return checking;
  }

  return {
    status: () => ({ status: phase, targetVersion }),
    onNotice: ({ engineVersion }) => {
      if (phase !== "idle" || engineVersion === currentVersion || unchanged.has(engineVersion)) return;
      return checkDeployed(engineVersion);
    },
    onReconnect: () => checkDeployed(),
    onEngineMismatch: () => phase === "idle" ? checkDeployed() : undefined,
    maybeFinishDrain,
  };
}
