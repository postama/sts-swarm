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
  if (saved?.targetVersion !== currentVersion) return null;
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
  const noticed = new Set();
  const unchanged = new Set();

  if (readRecord(storage, attemptKey)?.to === currentVersion) clearRecord(storage, attemptKey);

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
    checking ??= Promise.resolve().then(async () => {
      let deployed;
      try { deployed = (await fetchEngineVersion())?.engine_version; } catch { return; }
      if (phase !== "idle" || isClosed() || typeof deployed !== "string" || !/^[a-f0-9]{64}$/.test(deployed)) return;
      if (deployed === currentVersion) {
        for (const version of noticed) unchanged.add(version);
        return;
      }
      targetVersion = deployed;
      phase = "draining";
      announce(targetVersion);
      const draining = beginDrain();
      onChange();
      await draining;
      drainStarted = true;
      await maybeFinishDrain();
    }).catch(onError).finally(() => {
      noticed.clear();
      checking = undefined;
    });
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
