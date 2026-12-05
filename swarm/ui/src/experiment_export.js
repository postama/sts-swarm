import { runStatus, summary, workloadNames } from "./metrics.js";

export function experimentExport(run, peers, simsPerSec) {
  const { manifest, lifecycle, results, parity } = run;
  const chunks = results.toSorted((a, b) => a.chunk_index - b.chunk_index);
  const counts = new Map();
  for (const { peer_id } of chunks) counts.set(peer_id, (counts.get(peer_id) ?? 0) + 1);
  const metrics = summary(chunks);
  return {
    manifest, lifecycle, status: runStatus(run, peers),
    aggregate: {
      ...metrics, chunksCompleted: chunks.length, chunksTotal: manifest.chunk_count, simsPerSec,
    },
    perPeer: [...counts].sort(([a], [b]) => a.localeCompare(b)).map(([peerId, chunks]) => ({ peerId, chunks })),
    parity: {
      ...parity,
      status: parity.mismatches ? "Mismatch" : parity.matchedChunks ? "Matched" : "Not checked",
    },
    chunks,
  };
}

export function experimentMarkdown({ manifest, aggregate, status, perPeer, parity }) {
  const { workload, id, start_seed: start, chunk_size: size, chunk_count: count, model_revision: model } = manifest;
  const end = start + (size * count - 1);
  const winRate = aggregate.win === null ? "—" : `${aggregate.win.toFixed(1)}%`;
  const meanHp = aggregate.meanHp?.toFixed(1) ?? "—";
  const reach = workload === "run" ? [
    `- Act II reach: ${aggregate.act_ii}/${aggregate.count}`,
    `- Act III reach: ${aggregate.act_iii}/${aggregate.count}`,
  ] : [];
  const parityDetails = parity.matchedChunks === null ? "" : ` (${parity.matchedChunks} matched, ${parity.mismatches} rejected)`;
  return [
    `## ${workloadNames[workload]} experiment`, "",
    `- Experiment ID: \`${id}\``,
    `- Seeds: ${start}–${end}`,
    `- Chunks completed: ${aggregate.chunksCompleted}/${aggregate.chunksTotal}`,
    ...(model ? [`- Model revision: \`${model}\``] : []),
    `- Status: ${status}`,
    `- Rollouts: ${aggregate.count}`,
    `- Win rate: ${winRate}`,
    `- Mean terminal HP: ${meanHp}`,
    ...reach,
    `- Aggregate sims/s: ${aggregate.simsPerSec.toFixed(1)}`,
    `- Parity: ${parity.status}${parityDetails}`,
    "", "### Chunks per peer", "",
    ...(perPeer.length ? perPeer.map(({ peerId, chunks }) => `- \`${peerId}\`: ${chunks}`) : ["No results yet."]),
    "",
  ].join("\n");
}
