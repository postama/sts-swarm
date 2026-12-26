export function runsPerMinute(value) {
  return Number.isFinite(value) ? value * 60 : null;
}

const rateFormat = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });

export function runRateLabel(value) {
  if (value == null) return "—";
  if (value > 0 && value < 0.1) return "<0.1";
  return rateFormat.format(value);
}

export function swarmCapacity(report) {
  const ready = new Set(report.readyPeers);
  ready.delete(report.peerId);
  const compute = new Map(report.compute.filter(({ peerId }) => peerId === report.peerId || ready.has(peerId))
    .map((peer) => [peer.peerId, peer]));
  const devices = [report.peerId, ...ready].map((peerId) => {
    const local = peerId === report.peerId;
    const peer = compute.get(peerId);
    const workers = local ? report.workers : peer?.workers ?? 0;
    const rates = peer?.slotSimsPerSec;
    const rate = workers && rates?.length === workers && rates.every(Number.isFinite)
      ? runsPerMinute(rates.reduce((total, value) => total + value, 0)) : null;
    const updatingTarget = report.updatingPeers?.[peerId] ?? null;
    return {
      peerId, local, workers, rate, runtime: peer?.runtime, leases: report.leasesByPeer[peerId] ?? 0,
      updating: Boolean(updatingTarget), updatingTarget,
    };
  });
  const updatingPeers = Object.entries(report.updatingPeers ?? {}).map(([peerId, targetVersion]) => ({
    peerId, local: peerId === report.peerId, connected: ready.has(peerId), targetVersion,
  }));
  const contributors = devices.filter(({ workers }) => workers > 0);
  const total = contributors.reduce((sum, { workers }) => sum + workers, 0);
  const measured = contributors.filter(({ rate }) => rate != null);
  return {
    devices, updatingPeers, connected: ready.size, contributors: contributors.length, total,
    local: devices[0].workers, remote: total - devices[0].workers,
    aggregate: measured.length ? measured.reduce((sum, { rate }) => sum + rate, 0) : null,
    missingRates: contributors.length - measured.length,
  };
}

export function workStatus(entry, capacity, trainingManifestId) {
  if (entry.lifecycle.status === "paused") return "Paused";
  if (entry.manifest.id === trainingManifestId) return "Updating the model";
  if (entry.trainingError) return "Training error";
  if (entry.results.length >= entry.manifest.chunk_count) return "Waiting for the next phase";
  if (entry.leaseCount) return "Waiting for assigned results";
  return capacity ? "Waiting for assignment" : "Waiting for a contributing browser";
}
