const windowSeconds = 60;

export function rollingThroughput(slots, clock = () => performance.now()) {
  const completions = Array.from({ length: slots }, () => []);

  return {
    complete(slot, count) {
      completions[slot].push({ at: clock(), count });
    },
    rates() {
      const cutoff = clock() - windowSeconds * 1000;
      return completions.map((entries) => {
        let expired = 0;
        while (expired < entries.length && entries[expired].at <= cutoff) expired++;
        if (expired) entries.splice(0, expired);
        const runs = entries.reduce((sum, { count }) => sum + count, 0);
        // Presence messages use integer thousandths of a completed campaign run per second.
        return Math.round(runs * 1000 / windowSeconds);
      });
    },
  };
}
