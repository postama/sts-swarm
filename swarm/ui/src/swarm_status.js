export function swarmStatus(report, { online, contributor }) {
  const linked = report.joined || report.connected > 0;
  if (report.locked) return { label: "Swarm locked", tone: "danger" };
  if (report.error) return { label: "Swarm error", tone: "danger" };
  switch (report.engineUpdate?.status) {
    case "draining": return { label: "Updating · draining", tone: "warning" };
    case "reloading": return { label: "Updating · reloading", tone: "warning" };
    case "reload_blocked":
    case "update_available": return { label: "Update available", tone: "warning" };
  }
  if (report.engineMismatch) return { label: "Engine mismatch", tone: "danger" };
  if ((!online && report.connected === 0) || (!linked && (!report.connecting || report.experiments.length))) {
    return { label: report.experiments.length ? "Offline · cached" : "Offline", tone: "muted" };
  }
  if (!linked) return { label: "Connecting", tone: "warning" };
  if (!contributor && !report.canSign) return { label: "Read-only", tone: "warning" };
  if (report.trainingActive || report.slots?.some(({ status }) => status === "Running")) {
    return { label: "Computing", tone: "positive" };
  }
  if (report.activeLeases) return { label: "Work assigned", tone: "positive" };
  if (report.initializing) return { label: "Starting compute", tone: "warning" };
  return report.activeWorkers
    ? { label: "Compute ready", tone: "positive" }
    : { label: "Connected · no compute", tone: "muted" };
}

export function deviceAndSlotCounts({ connected, activeWorkers }) {
  return `${connected} other ${connected === 1 ? "peer" : "peers"} · ${activeWorkers} ${activeWorkers === 1 ? "slot" : "slots"}`;
}
