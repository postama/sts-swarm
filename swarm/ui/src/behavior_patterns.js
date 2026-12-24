import { alignReplays } from "./replay_alignment.js";
import { enemyIdentity } from "./replay_differences.js";
import { replaySteps } from "./replay_steps.js";
import { roomTitle, stepLabel } from "./replay_trace.js";
import { entityName } from "./entity_meta.js";

const equal = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const items = (values) => Array.isArray(values) && values.every((item) => item?.key)
  ? values.map(({ key }) => key).sort() : null;
const cardRewards = new Set(["normal", "upgraded_normal", "rare", "colorless"]);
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

function uniqueTarget(action, turn) {
  if (!action.target_id || !Array.isArray(turn?.enemies)) return null;
  const enemy = turn.enemies.find(({ id }) => id === action.target_id);
  const identity = enemyIdentity(enemy);
  if (!identity || turn.enemies.filter((enemy) => enemyIdentity(enemy) === identity).length !== 1) return null;
  return enemy;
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
    const add = (category, context, opportunity, pattern, values, offset) => {
      const position = start + offset;
      const beat = timeline[position];
      observations.push({
        category, context, opportunity, pattern, values, position,
        baselineCursor: beat?.steps[0] ?? beat?.positions[0] ?? 0,
        comparisonCursor: beat?.steps[1] ?? beat?.positions[1] ?? 0,
        pairId: pair.id, seed: pair.seed, character: pair.character,
        rounds: [pair.baseline.manifest.round, pair.comparison.manifest.round],
        act: a.act, floor: a.floor, visits: indices.map((index, side) => visits[side][index]),
        complete: true,
      });
    };

    const entered = floors.every(({ room, decisions }) => room && decisions?.some(({ kind }) => kind === "enter_room"));
    if (entered) {
      add("Routes", "Room destination", "Recorded destinations", a.room === b.room ? null : "Different destination",
        floors.map((floor) => `${roomTitle(floor)} · ${floor.room}`), Math.max(0, lastBeat("enter_room")));
      add("Routes", "Room type", "Recorded destinations", a.kind === b.kind ? null : "Different room type",
        floors.map((floor) => roomTitle(floor)), Math.max(0, lastBeat("enter_room")));
    }
    if (!equivalent) continue;

    const context = roomTitle(a);
    const encounters = floors.map((floor) => floor.combat);
    if (a.combat?.encounter && encounters.every(({ outcome }) => terminal.has(outcome))) {
      const outcomes = encounters.map(({ outcome }) => outcome);
      const finish = Math.max(0, lastBeat("finish_combat"), lastBeat("end_run"));
      add("Outcomes", context, "Completed encounters", outcomes[0] === outcomes[1] ? null :
        outcomes[0] === "lost" ? "Lost → Won" : "Won → Lost", outcomes, finish);
      const runs = [pair.baseline, pair.comparison];
      const endings = outcomes.map((outcome, side) => outcome === "lost" &&
        runs[side].result?.summary.losses === 1 && indices[side] === playbacks[side].floors.length - 1);
      if (endings.some(Boolean) && outcomes.every((outcome, side) => outcome === "won" || endings[side])) {
        add("Outcomes", context, "Encounters ending either run", endings.every(Boolean) ? null :
          endings[0] ? "Run ended → Encounter won" : "Encounter won → Run ended", outcomes, finish);
      }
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
      const compared = steps(beat);
      const actions = compared.map((step) => step?.phase === "room" ? step.action : null);

      if (a.combat?.encounter && compared.every((step) => step?.phase === "enemy")) {
        const health = compared.map(({ turn }, side) => {
          const snapshot = encounters[side].turns[turn];
          return [snapshot.enemy_before?.hp, snapshot.enemy_after?.hp];
        });
        if (health.every((values) => values.every(Number.isFinite))) {
          const changes = health.map(([before, after]) => after - before);
          add("Resources", context, "Paired enemy phases with HP snapshots",
            measure(...changes, "Less HP retained in enemy phase", "More HP retained in enemy phase"),
            health.map(([before, after]) => `${before} → ${after} HP`), offset);
        }
      }

      if (a.combat?.encounter && compared.every((step) => step?.phase === "combat" && step.turn === 0 &&
          step.actionIndex === 0 && step.action?.kind === "play" && step.action.card?.key)) {
        const snapshots = encounters.map(({ turns }) => turns[0]);
        const observed = snapshots.map(({ hand, die, enemies }) => [items(hand), die,
          enemies?.map((enemy) => [enemyIdentity(enemy), enemy.hp, enemy.block])]);
        if (observed.every(([hand, die, enemies]) => hand && Number.isFinite(die) &&
            enemies?.length && enemies.every(([key, hp, block]) => key && Number.isFinite(hp) && Number.isFinite(block))) &&
            equal(...observed)) {
          const plays = compared.map(({ action }) => action);
          const cards = plays.map(({ card }) => card.key);
          add("Decisions", context, "Opening card plays with matching snapshots", equal(...cards) ? null : "Different opening card",
            plays.map(({ card }) => entityName(card)), offset);
          const targets = plays.map((action, side) => uniqueTarget(action, snapshots[side]));
          if (equal(...cards) && targets.every(Boolean)) {
            add("Decisions", context, "Opening plays of the same card with distinct target identities",
              enemyIdentity(targets[0]) === enemyIdentity(targets[1]) ? null : "Different opening target", targets.map(entityName), offset);
          }
        }
      }
      if (a.kind === "campfire" && actions.every((action) => ["rest", "smith"].includes(action?.kind))) {
        const [left, right] = actions;
        const labels = actions.map((action, side) => stepLabel(action, floors[side]));
        const pattern = left.kind === right.kind ? null : (left.kind === "rest" ? "Rest → Upgrade" : "Upgrade → Rest");
        add("Decisions", context, "Recorded rest or upgrade decisions", pattern, labels, offset);
        if (actions.every((action) => action.kind === "smith" && action.card?.key)) {
          add("Decisions", context, "Paired card upgrades", left.card.key === right.card.key ? null : "Different card upgraded", labels, offset);
        }
      }
      const rewards = actions.map(rewardChoice);
      if (!rewards.every(Boolean) || actions[0].reward !== actions[1].reward) return;
      const offers = actions.map((action) => items(action.offered));
      const sameOffer = equal(...offers);
      add("Observations", "Card rewards", "Aligned revealed reward offers", sameOffer ? null : "Different revealed offers",
        actions.map(({ offered }) => offered.map(entityName).join(", ")), offset);
      if (!sameOffer) return;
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
  const opportunities = new Map();
  const patterns = new Map();
  return {
    add(observations) {
      let changed = 0;
      for (const observation of observations) {
        const { category, context, opportunity, pattern, seed } = observation;
        const group = JSON.stringify([category, context, opportunity]);
        if (!opportunities.has(group)) {
          opportunities.set(group, { category, context, opportunity, eligible: 0, changed: 0, seeds: new Set() });
        }
        const entry = opportunities.get(group);
        entry.eligible += 1;
        if (!pattern) continue;
        changed += 1;
        entry.changed += 1;
        entry.seeds.add(seed);
        const id = JSON.stringify([group, pattern]);
        if (!patterns.has(id)) patterns.set(id, { id, group, category, context, opportunity, pattern, examples: [], pairs: new Set() });
        const match = patterns.get(id);
        match.examples.push(observation);
        match.pairs.add(observation.pairId);
      }
      return changed;
    },
    opportunities() {
      return [...opportunities.values()].map(({ seeds, ...entry }) => ({
        ...entry, unchanged: entry.eligible - entry.changed, affectedSeeds: seeds.size,
      })).sort((a, b) =>
        b.changed - a.changed || b.eligible - a.eligible ||
        a.category.localeCompare(b.category) || a.context.localeCompare(b.context) ||
        a.opportunity.localeCompare(b.opportunity));
    },
    findings() {
      return [...patterns.values()].map(({ pairs, group, ...finding }) => ({
        ...finding, affected: pairs.size, eligible: opportunities.get(group).eligible,
      })).sort((a, b) => b.affected - a.affected || b.examples.length - a.examples.length || a.id.localeCompare(b.id));
    },
  };
}
