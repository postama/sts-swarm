// The swarm protocol carries at most 64 slots in hello and presence messages.
const protocolMaxSlots = 64;

export function workerSlots({ hardwareConcurrency, deviceMemory, userAgent = "", maxTouchPoints = 0 }, override) {
  const cores = hardwareConcurrency || 4;
  const max = Math.min(protocolMaxSlots, Math.max(8, cores));
  const requested = /^[0-9]+$/.test(override ?? "") ? Number(override) : 0;
  if (requested >= 1 && requested <= max) return { count: requested, max };

  const mobile = /Android|iPad|iPhone|iPod|Mobile/i.test(userAgent) ||
    (/Macintosh/i.test(userAgent) && maxTouchPoints > 1);
  const available = Math.max(1, cores - 1);
  if (deviceMemory <= 2) return { count: 1, max };
  if (deviceMemory <= 4 || mobile) return { count: Math.min(2, available), max };
  return { count: Math.min(available, max), max };
}
