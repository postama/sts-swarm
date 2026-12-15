import { alignReplays } from "./replay_alignment.js";
import { replaySteps } from "./replay_steps.js";
import { roomTitle, stepLabel } from "./replay_trace.js";
import { entityName } from "./entity_meta.js";

const equal = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const items = (values) => Array.isArray(values) && values.every((item) => item?.key)
  ? values.map(({ key }) => key).sort() : null;
const cardRewards = new Set(["normal", "rare", "colorless"]);
const terminal = new Set(["won", "lost"]);

function rewardChoice(action) {
  if (!cardRewards.has(action?.reward) || action.kind !== "reward" || !action.revealed ||
      !["claim", "skip"].includes(action.action) || !items(action.offered)?.length) return null;
  if (action.action === "skip") return { kind: "Skip" };
  const selected = action.selected;
  if (selected?.length === 1 && selected[0].key && items(action.offered).includes(selected[0].key)) {
    return { kind: "Choose", card: selected[0] };
  }
  return null;
}

function measure(a, b, low, high) {
  return b < a ? low : b > a ? high : null;
}

function repeatedFloors(floors) {
  const counts = new Map();
  return floors.map(({ act, floor }) => {
    const key = JSON.stringify([act, floor]);
    const count = (counts.get(key) ?? 0) + 1;
    counts.set(key, count);
    return count;
  });
}

// Opportunities come from the same route and timeline used by playback.
// Each opportunity contributes once, even when its recorded values agree.
export function pairObservations(pair, traces) {
  const playbacks = traces.map(({ floors }) => ({ floors, steps: replaySteps(floors) }));
  const { route, timeline } = alignReplays(...playbacks);
  const visits = playbacks.map(({ floors }) => repeatedFloors(floors));
  const observations = [];

  for (const { floors, indices, start, end, equivalent } of route) {
    const [a, b] = floors;
    if (!a || !b) continue;
    const beats = timeline.slice(start, end + 1);
    const steps = (beat) => beat.steps.map((index, side) => playbacks[side].steps[index]);
    const lastBeat = (kind) => beats.findLastIndex((beat) => steps(beat).some((step) => step?.action?.kind === kind));
    const add = (category, context, opportunity, pattern, values, offset) => observations.push({
      category, context, opportunity, pattern, values, position: start + offset,
      pairId: pair.id, seed: pair.seed, character: pair.character,
      rounds: [pair.baseline.manifest.round, pair.comparison.manifest.round],
      act: a.act, floor: a.floor, visits: indices.map((index, side) => visits[side][index]),
      complete: true,
    });

    const entered = floors.every(({ room, decisions }) => room && decisions?.some(({ kind }) => kind === "enter_room"));
    if (entered) {
      add("Routes", "Room destination", "Recorded destinations", a.room === b.room ? null : "Different destination",
        floors.map((floor) => `${roomTitle(floor)} · ${floor.room}`), Math.max(0, lastBeat("enter_room")));
    }
    if (!equivalent) continue;

    const context = roomTitle(a);
    const encounters = floors.map((floor) => floor.combat);
    if (a.combat?.encounter && encounters.every(({ outcome }) => terminal.has(outcome))) {
      const outcomes = encounters.map(({ outcome }) => outcome);
      const finish = Math.max(0, lastBeat("finish_combat"), lastBeat("end_run"));
      add("Outcomes", context, "Completed encounters", outcomes[0] === outcomes[1] ? null :
        outcomes[0] === "lost" ? "Lost → Won" : "Won → Lost", outcomes, finish);
      if (outcomes.every((outcome) => outcome === "won") && encounters.every(({ turns }) => turns?.length)) {
        const values = encounters.map(({ turns }) => turns.length);
        add("Outcomes", context, "Paired victories", measure(...values, "Fewer recorded turns", "More recorded turns"), values, finish);
      }
    }

    if (a.combat?.encounter) {
      const health = floors.map(({ before, after }) => [before?.hp, after?.hp]);
      if (health.every(([entry]) => Number.isFinite(entry))) {
        const entries = health.map(([entry]) => entry);
        add("Resources", context, "Recorded entry HP", measure(...entries, "Lower entry HP", "Higher entry HP"), entries, 0);
      }
      if (encounters.every(({ outcome }) => terminal.has(outcome)) &&
          health.every((values) => values.every(Number.isFinite))) {
        const exits = health.map(([, exit]) => exit);
        add("Resources", context, "Recorded floor exit HP", measure(...exits, "Lower exit HP", "Higher exit HP"), exits, end - start);
        const changes = health.map(([entry, exit]) => exit - entry);
        add("Resources", context, "Recorded floor HP changes", measure(...changes, "Less HP retained across floor", "More HP retained across floor"),
          health.map(([entry, exit]) => `${entry} → ${exit} HP`), end - start);
      }

      const first = encounters.map(({ turns }) => turns?.[0]);
      const hands = first.map((turn) => items(turn?.hand));
      if (hands.every(Boolean) && first[0].number === first[1].number) {
        const opening = beats.findIndex((beat) => steps(beat).some((step) => step?.turn === 0));
        if (opening >= 0) add("Observations", context, "Opening hand snapshots", equal(...hands) ? null : "Different opening hands",
          first.map(({ hand }) => hand.map(entityName).join(", ")), opening);
      }
    }

    // An aligned beat with a real decision on each side is required. An
    // unmatched step, including one after truncation, is no opportunity.
    beats.forEach((beat, offset) => {
      const actions = steps(beat).map((step) => step?.phase === "room" ? step.action : null);
      if (a.kind === "campfire" && actions.every((action) => ["rest", "smith"].includes(action?.kind))) {
        const [left, right] = actions;
        const pattern = left.kind !== right.kind ? (left.kind === "rest" ? "Rest → Upgrade" : "Upgrade → Rest") :
          left.card?.key && right.card?.key && left.card.key !== right.card.key ? "Different card upgraded" : null;
        add("Decisions", context, "Recorded rest or upgrade decisions", pattern,
          actions.map((action, side) => stepLabel(action, floors[side])), offset);
      }
      const rewards = actions.map(rewardChoice);
      if (!rewards.every(Boolean) || actions[0].reward !== actions[1].reward) return;
      const offers = actions.map((action) => items(action.offered));
      if (!equal(...offers)) {
        add("Observations", "Card rewards", "Aligned revealed reward offers", "Different revealed offers",
          actions.map(({ offered }) => offered.map(entityName).join(", ")), offset);
        return;
      }
      const [left, right] = rewards;
      const pattern = left.kind !== right.kind ? `${left.kind} → ${right.kind}` :
        left.card?.key !== right.card?.key ? "Different card chosen" : null;
      add("Decisions", "Card rewards", "Equivalent revealed card offers", pattern,
        rewards.map(({ kind, card }) => card ? entityName(card) : kind), offset);
    });
  }
  return observations;
}

export function behaviorPatterns() {
  const eligible = new Map();
  const patterns = new Map();
  return {
    add(observations) {
      for (const observation of observations) {
        const { category, context, opportunity, pattern } = observation;
        const group = JSON.stringify([category, context, opportunity]);
        eligible.set(group, (eligible.get(group) ?? 0) + 1);
        if (!pattern) continue;
        const id = JSON.stringify([group, pattern]);
        if (!patterns.has(id)) patterns.set(id, { id, group, category, context, opportunity, pattern, examples: [], pairs: new Set() });
        const match = patterns.get(id);
        match.examples.push(observation);
        match.pairs.add(observation.pairId);
      }
    },
    findings() {
      return [...patterns.values()].map(({ pairs, group, ...finding }) => ({
        ...finding, affected: pairs.size, eligible: eligible.get(group),
      })).sort((a, b) => b.affected - a.affected || b.examples.length - a.examples.length || a.id.localeCompare(b.id));
    },
  };
}
