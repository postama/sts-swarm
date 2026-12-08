export function inProgressWork(experiments = []) {
  const series = new Map();
  for (const entry of experiments) {
    const id = entry.manifest.series_id;
    if (!series.has(id)) series.set(id, []);
    series.get(id).push(entry);
  }

  const work = [];
  for (const entries of series.values()) {
    if (entries.some(({ lifecycle }) => lifecycle.status === "canceled")) continue;
    for (const entry of entries) {
      const { manifest, lifecycle, results } = entry;
      if (lifecycle.status === "active" && results.length < manifest.chunk_count) work.push(entry);
    }

    const latest = entries.reduce((latest, entry) => {
      if (entry.manifest.phase !== "train") return latest;
      return !latest || entry.manifest.round > latest.manifest.round ? entry : latest;
    }, undefined);
    if (!latest || latest.lifecycle.status !== "active") continue;
    const { manifest: { round, rounds, chunk_count, eval_runs }, results, training } = latest;
    if (results.length !== chunk_count) continue;
    if (!training ||
        (eval_runs > 0 && !entries.some(({ manifest }) => manifest.phase === "eval" && manifest.round === round)) ||
        (round < rounds && !entries.some(({ manifest }) => manifest.phase === "train" && manifest.round === round + 1))) {
      work.push(latest);
    }
  }
  return work;
}

export function hasInProgressSeries(experiments) {
  return inProgressWork(experiments).length > 0;
}

function hasActiveLocalSlot(slots = []) {
  return slots.some(({ status }) => status === "Running");
}

export function shouldHoldWakeLock(report) {
  if (!report || report.locked || report.clearingCache) return false;
  if (report.canSign && report.trainingActive) return true;
  const contributing = report.workers > 0 || report.initializing;
  if (contributing && hasActiveLocalSlot(report.slots)) return true;
  return Boolean(report.canSign || contributing) && hasInProgressSeries(report.experiments);
}

export const wakeLockLabels = {
  unsupported: "Wake lock unavailable",
  idle: "Wake lock released",
  active: "Wake lock active",
  blocked: "Wake lock blocked",
};

export function createWakeLockController({ navigator, document, onChange }) {
  const wakeLock = navigator?.wakeLock;
  const supported = typeof wakeLock?.request === "function";
  let status = supported ? "idle" : "unsupported";
  let desired = false;
  let destroyed = false;
  let sentinel;
  let pending;
  let changed = false;

  function setStatus(next) {
    if (next === status) return;
    status = next;
    onChange?.(status);
  }

  function wanted() {
    return desired && !destroyed && document.visibilityState === "visible";
  }

  async function update() {
    while (wanted() !== Boolean(sentinel)) {
      if (sentinel) {
        const lock = sentinel;
        try {
          await lock.release();
        } catch {
          // Discard the sentinel if the browser rejects the release.
        }
        // The browser may dispatch release before the promise settles.
        if (sentinel === lock) {
          sentinel = undefined;
          setStatus("idle");
        }
      } else {
        if (status === "blocked") return;
        let lock;
        try {
          lock = await wakeLock.request("screen");
        } catch {
          if (wanted()) setStatus("blocked");
          return;
        }
        if (lock.released) return;
        sentinel = lock;
        lock.addEventListener("release", () => {
          if (sentinel !== lock) return;
          sentinel = undefined;
          setStatus("idle");
        }, { once: true });
        if (wanted()) setStatus("active");
      }
    }
  }

  function reconcile() {
    if (!supported) return;
    changed = true;
    pending ??= Promise.resolve().then(async () => {
      do {
        changed = false;
        await update();
      } while (changed);
      pending = undefined;
    });
    return pending;
  }

  function visibilityChanged() {
    if (status === "blocked" && wanted()) setStatus("idle");
    return reconcile();
  }

  if (supported) document.addEventListener("visibilitychange", visibilityChanged);

  return {
    status: () => status,
    sync(next) {
      if (destroyed) return;
      desired = next;
      if (!desired && status === "blocked") setStatus("idle");
      return reconcile();
    },
    destroy() {
      destroyed = true;
      if (supported) document.removeEventListener("visibilitychange", visibilityChanged);
      return reconcile();
    },
  };
}
