import { actionIdentity, floorOutcomeDifferences, observationDifferences, resourceDifference, stepDifferences } from "./replay_differences.js";

const zip = (a, b) => Array.from({ length: Math.max(a.length, b.length) }, (_, i) => [a[i], b[i]]);

// Anchor on a longest common subsequence. Use the same canonical orientation
// on both calls so swapping the rounds transposes even ambiguous alignments.
function anchored(a, b, key, gap = zip) {
  const x = a.map(key), y = b.map(key);
  if (JSON.stringify(x) > JSON.stringify(y)) return anchored(b, a, key, gap).map(([b, a]) => [a, b]);
  const lengths = Array.from({ length: a.length + 1 }, () => new Uint16Array(b.length + 1));
  for (let i = a.length - 1; i >= 0; i--) {
    for (let j = b.length - 1; j >= 0; j--) {
      lengths[i][j] = x[i] === y[j] ? 1 + lengths[i + 1][j + 1] : Math.max(lengths[i + 1][j], lengths[i][j + 1]);
    }
  }
  const result = [];
  let i = 0, j = 0, startA = 0, startB = 0;
  while (i < a.length && j < b.length) {
    if (x[i] === y[j]) {
      result.push(...gap(a.slice(startA, i), b.slice(startB, j)), [a[i], b[j]]);
      startA = ++i;
      startB = ++j;
    } else if (lengths[i + 1][j] >= lengths[i][j + 1]) i++;
    else j++;
  }
  return result.concat(gap(a.slice(startA), b.slice(startB)));
}

function orderedGroups(a, b, compare) {
  const result = [];
  let i = 0, j = 0;
  while (i < a.length || j < b.length) {
    const order = j === b.length ? -1 : i === a.length ? 1 : compare(a[i], b[j]);
    result.push([order <= 0 ? a[i++] : undefined, order >= 0 ? b[j++] : undefined]);
  }
  return result;
}

function groups(entries, key) {
  const blocks = [];
  for (const entry of entries) {
    const id = key(entry);
    if (blocks.at(-1)?.id !== id) blocks.push({ id, entries: [] });
    blocks.at(-1).entries.push(entry);
  }
  return blocks;
}

const roomKey = (floor) => JSON.stringify([floor.room, floor.kind, Boolean(floor.combat),
  floor.combat?.encounter, floor.decisions?.find((step) => step.event)?.event]);
const position = ({ floor }) => [floor.act ?? 0, floor.floor ?? 0];
const compareFloors = (a, b) => a[0] - b[0] || a[1] - b[1];
const isCombat = (step) => step.turn != null;
function stepGroups(steps) {
  const firstCombat = steps.findIndex(({ step }) => isCombat(step));
  return groups(steps.map((entry, index) => ({
    ...entry,
    boundary: isCombat(entry.step) ? (entry.turn?.number ?? entry.step.turn) + 1
      : firstCombat !== -1 && firstCombat < index ? Infinity : -Infinity,
  })), ({ boundary }) => boundary);
}

function alignSteps(a, b, equivalent) {
  if (!equivalent) return zip(a, b).map((steps, i) => ({ steps, boundary: i === 0, differences: [] }));
  return orderedGroups(stepGroups(a), stepGroups(b), (a, b) => a.id === b.id ? 0 : a.id < b.id ? -1 : 1)
    .flatMap(([x, y]) => {
      const left = x?.entries ?? [], right = y?.entries ?? [];
      const phases = (entries) => groups(entries, ({ step }) => step.phase);
      // Enemy phases align after player actions even when action counts differ.
      return anchored(phases(left), phases(right), ({ id }) => id, (a, b) =>
        [...a.map((item) => [item, undefined]), ...b.map((item) => [undefined, item])])
        .flatMap(([p, q]) => anchored(p?.entries ?? [], q?.entries ?? [],
          ({ step, turn }) => actionIdentity(step, turn)))
        .map(([a, b], i) => {
          const differences = stepDifferences(a?.step, b?.step, a?.turn, b?.turn);
          if (i === 0) {
            differences.unshift(...observationDifferences(left[0]?.turn, right[0]?.turn));
            if ((!x || !y) && (left[0]?.turn || right[0]?.turn)) differences.unshift("Turn recorded on one side");
          }
          if (a?.step.phase === "enemy" && b?.step.phase === "enemy" &&
              (resourceDifference(a.turn?.enemy_before, b.turn?.enemy_before) ||
               resourceDifference(a.turn?.enemy_after, b.turn?.enemy_after))) differences.push("Enemy-phase resources differ");
          return { steps: [a, b], boundary: i === 0, differences };
        });
    });
}

function records(playback) {
  if (!playback) return [];
  const floors = playback.floors.map((floor, index) => ({ floor, index, steps: [] }));
  playback.steps.forEach((step, index) => {
    const entry = floors[step.floor];
    entry.steps.push({ step, index, turn: entry.floor.combat?.turns?.[step.turn] });
  });
  return floors;
}

export function alignReplays(baseline, comparison) {
  const complete = Boolean(baseline && comparison);
  const [a, b] = [baseline, comparison].map((playback) => groups(records(playback), (entry) => JSON.stringify(position(entry))));
  const timeline = [];
  const route = orderedGroups(a, b, (a, b) => compareFloors(position(a.entries[0]), position(b.entries[0])))
    .flatMap(([a, b]) => anchored(a?.entries ?? [], b?.entries ?? [], ({ floor }) => roomKey(floor)))
    .map(([a, b], index) => {
      const sameRoom = a && b && a.floor.kind === b.floor.kind && a.floor.room === b.floor.room;
      const equivalent = Boolean(sameRoom && (a.floor.room != null || a.floor.kind === "neow" || a.floor.combat?.encounter) &&
        roomKey(a.floor) === roomKey(b.floor));
      const start = timeline.length;
      const beats = alignSteps(a?.steps ?? [], b?.steps ?? [], equivalent);
      if (complete) {
        if (!a || !b) beats[0].differences.unshift("Floor recorded on one side");
        else if (!sameRoom) beats[0].differences.unshift("Route diverges");
        else if (roomKey(a.floor) !== roomKey(b.floor)) beats[0].differences.unshift("Different recorded encounters or events");
        else if (equivalent) {
          if (resourceDifference(a.floor.before, b.floor.before)) beats[0].differences.unshift("Floor entry resources differ");
          beats.at(-1).differences.push(...floorOutcomeDifferences(a.floor, b.floor));
        }
      }
      // Carry the last real step within each floor, never into a different room.
      const positions = [undefined, undefined];
      for (const { steps, boundary, differences } of beats) {
        steps.forEach((step, side) => { if (step) positions[side] = step.index; });
        timeline.push({ routeIndex: index, steps: steps.map((step) => step?.index), positions: [...positions], boundary, differences });
      }
      return { floors: [a, b].map((entry) => entry?.floor), indices: [a?.index, b?.index],
        start, end: timeline.length - 1, equivalent };
    });
  return { route, timeline, differences: timeline.flatMap((beat, index) => beat.differences.length ? [index] : []) };
}
