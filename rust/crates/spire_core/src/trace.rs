//! Run Inspector play-by-play trace playback with embedded localized names,
//! matching `SpireSwarm.Trace` (`swarm/lib/spire_swarm/trace.ex`).

use std::cmp::Ordering;
use std::collections::{BTreeSet, HashMap, HashSet, VecDeque};
use std::sync::{Arc, OnceLock};

use serde_json::{json, Value};

use crate::ast::{Program, Quantity, QuantityExpr, Rule};
use crate::catalog::{BoardGameCatalog, Catalog};
use crate::enemies::{m2b_host, EnemyIntentOps, EnemyMoveOps, EnemyPatternOps, EnemyPoolOps};
use crate::merchant::{ShopAction, ShopItem};
use crate::model_observation::{
    combat_obs_key, engine_combat_action_with_cache, engine_run_action, run_action_pairs,
    CombatActionRef, CombatObsKey, EventPaymentRef, RewardActionRef, RunActionRef,
    RunItemActionRef, StaticObservationCache, TriggerMemo,
};
use crate::position;
use crate::resolver::TraceEvent;
use crate::rollout::{campaign_case, CharacterSelection};
use crate::run::{ActiveEncounterKind, Run, RunAction, RunPhase};
use crate::run_encounter_deck::RunEncounterDeck;
use crate::run_event::{EventAction, EventPayment};
use crate::run_items::{
    EncounterRewardKind, RunItemAction, RunItemDeckKind, RunItemPending, RunItems, RunOfferItem,
};
use crate::run_map::ActRegion;
use crate::run_rewards::{RevealedReward, RewardAction, RewardClaim, RewardKind};
use crate::runner::{
    RolloutDiagnostics, RunStatus, StrategicDecisionCounts, TacticalDecisionCounts,
};
use crate::state::State;
use crate::types::{Actor, ChooseEnemyTarget, Combat, CombatAction, CombatPhase, RuntimeRule};

const DECISION_LIMIT: usize = 2_000;
const COMBAT_LIMIT: usize = 150;

// ---------------------------------------------------------------------------
// Embedded Localization JSON (works identically in native Rust and wasm32)
// ---------------------------------------------------------------------------

const CARD_STRINGS_JSON: &str = include_str!(concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../../assets/board_game_mod/resources/localization/eng/DefaultMod-Card-Strings.json"
));
const RELIC_STRINGS_JSON: &str = include_str!(concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../../assets/board_game_mod/resources/localization/eng/DefaultMod-Relic-Strings.json"
));
const POTION_STRINGS_JSON: &str = include_str!(concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../../assets/board_game_mod/resources/localization/eng/DefaultMod-Potion-Strings.json"
));
const BESTIARY_MONSTERS_JSON: &str = include_str!(concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../../assets/board_game_mod/resources/localization/eng/Bestiary-Monsters.json"
));

fn localization_names() -> &'static HashMap<String, String> {
    static NAMES: OnceLock<HashMap<String, String>> = OnceLock::new();
    NAMES.get_or_init(|| {
        let mut map = HashMap::new();
        for raw in [CARD_STRINGS_JSON, RELIC_STRINGS_JSON, POTION_STRINGS_JSON] {
            if let Ok(Value::Object(entries)) = serde_json::from_str::<Value>(raw) {
                for (key, value) in entries {
                    if let Some(name) = value.get("NAME").and_then(Value::as_str) {
                        map.insert(key, name.to_owned());
                    }
                }
            }
        }
        if let Ok(Value::Object(root)) = serde_json::from_str::<Value>(BESTIARY_MONSTERS_JSON) {
            if let Some(Value::Array(monsters)) = root.get("monsters") {
                for entry in monsters {
                    if let (Some(key), Some(name)) = (
                        entry.get("id").and_then(Value::as_str),
                        entry.get("name").and_then(Value::as_str),
                    ) {
                        map.insert(key.to_owned(), name.to_owned());
                    }
                }
            }
        }
        map
    })
}

/// Resolves a board-game card, relic, or potion key to its localized display name,
/// preserving `+` upgrade suffixes (`SpireSwarm.Trace.name/1`).
pub fn localized_name(key: &str) -> String {
    let names = localization_names();
    let base = key.trim_end_matches('+');
    let stripped = base
        .strip_prefix("BoardGame:")
        .unwrap_or(base)
        .strip_prefix("BG")
        .unwrap_or_else(|| base.strip_prefix("BoardGame:").unwrap_or(base));

    let board_base = format!("BoardGame:{base}");
    let board_stripped = format!("BoardGame:{stripped}");
    let resolved = names
        .get(base)
        .or_else(|| names.get(&board_base))
        .or_else(|| names.get(&board_stripped))
        .cloned()
        .unwrap_or_else(|| format_label(base));

    if base == key {
        resolved
    } else {
        format!("{resolved}+")
    }
}

/// Resolves an enemy definition key to its localized display name (`SpireSwarm.Trace.enemy_name/1`).
pub fn localized_enemy_name(key: &str) -> String {
    let names = localization_names();
    let canonical = key.split('_').next().unwrap_or(key).trim_end_matches('!');
    names
        .get(key)
        .or_else(|| names.get(canonical))
        .cloned()
        .unwrap_or_else(|| localized_name(canonical))
}

/// Formats an identifier or enum tag into a human-readable title-case label (`SpireSwarm.Trace.label/1`).
pub fn format_label(value: &str) -> String {
    let s = value.strip_prefix("BoardGame:").unwrap_or(value);
    let s = s.strip_prefix("BG").unwrap_or(s);
    let s = strip_color_suffix(s);
    let spaced = split_camel_case(&s).replace('_', " ");
    spaced
        .split_whitespace()
        .map(capitalize_word)
        .collect::<Vec<_>>()
        .join(" ")
}

fn strip_color_suffix(s: &str) -> String {
    let bytes = s.as_bytes();
    if bytes.len() >= 3
        && bytes[bytes.len() - 1] == b'+'
        && bytes[bytes.len() - 3] == b'_'
        && matches!(bytes[bytes.len() - 2], b'R' | b'G' | b'B' | b'P' | b'W')
    {
        let mut out = String::with_capacity(s.len() - 2);
        out.push_str(&s[..bytes.len() - 3]);
        out.push('+');
        return out;
    }
    if bytes.len() >= 2
        && bytes[bytes.len() - 2] == b'_'
        && matches!(bytes[bytes.len() - 1], b'R' | b'G' | b'B' | b'P' | b'W')
    {
        return s[..bytes.len() - 2].to_owned();
    }
    s.to_owned()
}

fn split_camel_case(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 4);
    let mut prev: Option<char> = None;
    for ch in s.chars() {
        if let Some(p) = prev {
            if p.is_ascii_lowercase() && ch.is_ascii_uppercase() {
                out.push(' ');
            }
        }
        out.push(ch);
        prev = Some(ch);
    }
    out
}

fn capitalize_word(word: &str) -> String {
    let mut chars = word.chars();
    match chars.next() {
        None => String::new(),
        Some(first) => {
            let mut out = String::with_capacity(word.len());
            for c in first.to_uppercase() {
                out.push(c);
            }
            for c in chars {
                for lc in c.to_lowercase() {
                    out.push(lc);
                }
            }
            out
        }
    }
}

fn act_number(region: ActRegion) -> i64 {
    match region {
        ActRegion::Exordium => 1,
        ActRegion::City => 2,
        ActRegion::Beyond => 3,
        ActRegion::Ending => 4,
    }
}

// ---------------------------------------------------------------------------
// Public Campaign Playback API
// ---------------------------------------------------------------------------

/// Replays recorded strategic and combat action indices for a seeded campaign and returns
/// the Run Inspector play-by-play trace JSON matching `SpireSwarm.Trace.campaign_playback/6`.
///
/// When `recorded_summary` is `Some(expected)`, verifies exact equality against the
/// replayed `CampaignSelfPlay.summary/1` statistics before returning the trace.
pub fn campaign_playback(
    catalog: Arc<BoardGameCatalog>,
    seed: i64,
    character: CharacterSelection,
    ascension: u8,
    strategic_indices: &[usize],
    combat_index_lists: &[Vec<usize>],
    recorded_summary: Option<&Value>,
) -> Result<Value, String> {
    campaign_playback_with_diagnostics(
        catalog,
        seed,
        character,
        ascension,
        strategic_indices,
        combat_index_lists,
        recorded_summary,
        None,
    )
}

/// Same as `campaign_playback`, additionally verifying exact stopping reason, last
/// run/combat phase, and replay-observable decision/repeat counts when
/// `recorded_diagnostics` is `Some`.
#[allow(clippy::too_many_arguments)]
pub fn campaign_playback_with_diagnostics(
    catalog: Arc<BoardGameCatalog>,
    seed: i64,
    character: CharacterSelection,
    ascension: u8,
    strategic_indices: &[usize],
    combat_index_lists: &[Vec<usize>],
    recorded_summary: Option<&Value>,
    recorded_diagnostics: Option<&Value>,
) -> Result<Value, String> {
    let cache = StaticObservationCache::get_or_init_global(&catalog)?;
    let case = campaign_case(catalog, seed, character, ascension)?;
    let expected_diagnostics: Option<RolloutDiagnostics> = match recorded_diagnostics {
        Some(val) => Some(
            serde_json::from_value(val.clone())
                .map_err(|_| "Invalid recorded rollout diagnostics.".to_owned())?,
        ),
        None => None,
    };
    let decision_limit = match (expected_diagnostics, recorded_summary) {
        (Some(diag), Some(summary)) if diag.status == RunStatus::DecisionLimit => {
            let raw_d = summary
                .get("decisions")
                .and_then(Value::as_u64)
                .ok_or_else(|| {
                    "Recorded truncated summary missing integer decisions count.".to_owned()
                })?;
            usize::try_from(raw_d)
                .map_err(|_| "Recorded decisions count exceeds platform limit.".to_owned())?
        }
        (Some(_), _) => DECISION_LIMIT,
        (None, Some(summary)) => {
            let truncated = summary.get("truncated").and_then(Value::as_u64);
            match truncated {
                Some(1) => {
                    let raw_d = summary
                        .get("decisions")
                        .and_then(Value::as_u64)
                        .ok_or_else(|| {
                            "Recorded truncated summary missing integer decisions count.".to_owned()
                        })?;
                    usize::try_from(raw_d).map_err(|_| {
                        "Recorded decisions count exceeds platform limit.".to_owned()
                    })?
                }
                Some(0) | None => DECISION_LIMIT,
                Some(_) => {
                    return Err("Invalid truncated flag in recorded summary.".to_owned());
                }
            }
        }
        (None, None) => DECISION_LIMIT,
    };
    let result = replay_actions(
        case.run,
        strategic_indices,
        combat_index_lists,
        decision_limit,
        COMBAT_LIMIT,
        cache,
    )?;

    let stats = campaign_summary(&result)?;
    if let Some(expected) = recorded_summary {
        if !matches_summary(&stats, expected) {
            return Err("Playback did not match the recorded campaign summary.".to_owned());
        }
    }
    if let Some(expected) = expected_diagnostics {
        if !expected.matches_replay(&result.diagnostics) {
            return Err("Playback did not match the recorded rollout diagnostics.".to_owned());
        }
    }

    finish_campaign(seed, result, &stats, "recorded_actions")
}

/// Same as `campaign_playback`, returning `{"error": reason}` JSON on failure to match
/// the Elixir/JS worker contract in `swarm/web/replay.mjs`.
pub fn campaign_playback_json(
    catalog: Arc<BoardGameCatalog>,
    seed: i64,
    character: CharacterSelection,
    ascension: u8,
    strategic_indices: &[usize],
    combat_index_lists: &[Vec<usize>],
    recorded_summary: Option<&Value>,
) -> Value {
    campaign_playback_with_diagnostics_json(
        catalog,
        seed,
        character,
        ascension,
        strategic_indices,
        combat_index_lists,
        recorded_summary,
        None,
    )
}

/// Same as `campaign_playback_with_diagnostics`, returning `{"error": reason}` on failure.
#[allow(clippy::too_many_arguments)]
pub fn campaign_playback_with_diagnostics_json(
    catalog: Arc<BoardGameCatalog>,
    seed: i64,
    character: CharacterSelection,
    ascension: u8,
    strategic_indices: &[usize],
    combat_index_lists: &[Vec<usize>],
    recorded_summary: Option<&Value>,
    recorded_diagnostics: Option<&Value>,
) -> Value {
    match campaign_playback_with_diagnostics(
        catalog,
        seed,
        character,
        ascension,
        strategic_indices,
        combat_index_lists,
        recorded_summary,
        recorded_diagnostics,
    ) {
        Ok(value) => value,
        Err(reason) => json!({ "error": reason }),
    }
}

// ---------------------------------------------------------------------------
// Trace Observer State Machine (`SpireSwarm.Trace`)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
struct HpBlock {
    hp: i64,
    block: i64,
}

impl HpBlock {
    fn from_actor(actor: &Actor) -> Self {
        Self {
            hp: actor.hp,
            block: actor.block,
        }
    }

    fn to_value(&self) -> Value {
        json!({
            "hp": self.hp,
            "block": self.block,
        })
    }
}

#[derive(Debug, Clone)]
struct TurnRecord {
    number: usize,
    die: Option<i64>,
    hand: Vec<Value>,
    enemies: Vec<Value>,
    actions: Vec<Value>,
    ending: bool,
    enemy_before: Option<HpBlock>,
    enemy_after: Option<HpBlock>,
}

impl TurnRecord {
    fn to_value(&self) -> Value {
        json!({
            "number": self.number,
            "die": self.die,
            "hand": self.hand,
            "enemies": self.enemies,
            "actions": self.actions,
            "enemy_before": self.enemy_before.as_ref().map(HpBlock::to_value),
            "enemy_after": self.enemy_after.as_ref().map(HpBlock::to_value),
        })
    }
}

#[derive(Debug, Clone)]
struct BattleRecord {
    encounter: Option<String>,
    slots: HashMap<String, String>,
    turns: Vec<TurnRecord>,
}

#[derive(Debug, Clone)]
struct FloorRecord {
    act: i64,
    floor: i64,
    room: Option<String>,
    kind: String,
    before: Value,
    after: Value,
    cleared: bool,
    decisions: Vec<Value>,
    combat: Option<Value>,
}

impl FloorRecord {
    fn to_value(&self) -> Value {
        json!({
            "act": self.act,
            "floor": self.floor,
            "room": self.room,
            "kind": self.kind,
            "before": self.before,
            "after": self.after,
            "cleared": self.cleared,
            "decisions": self.decisions,
            "combat": self.combat,
        })
    }
}

/// Stateful campaign trace collector matching `SpireSwarm.Trace` (`start`, `record`, `drain_campaign`, `finish`).
#[derive(Debug, Clone)]
pub struct CampaignTrace {
    floors: Vec<FloorRecord>,
    battle: Option<BattleRecord>,
}

enum CombatStepAction<'a> {
    Combat(&'a CombatAction),
    CombatItem(&'a RunItemAction),
    Run(&'a RunAction),
}

impl CampaignTrace {
    /// Initializes a trace at Neow (`SpireSwarm.Trace.start/4`).
    pub fn start(run: &Run) -> Result<Self, String> {
        Ok(Self {
            floors: vec![new_floor(run, "neow", run)?],
            battle: None,
        })
    }

    /// Drains settled floors, keeping only the current active floor (`SpireSwarm.Trace.drain_campaign/1`).
    pub fn drain_settled_floors(&mut self) -> Vec<Value> {
        if self.floors.len() <= 1 {
            return Vec::new();
        }
        let current = self.floors.pop().expect("len > 1");
        let drained: Vec<Value> = self.floors.drain(..).map(|f| f.to_value()).collect();
        self.floors.push(current);
        drained
    }

    /// Records one `Run.step` transition (`SpireSwarm.Trace.record/4`).
    pub fn record(&mut self, before: &Run, action: &RunAction, next: &Run) -> Result<(), String> {
        match action {
            RunAction::Combat(combat_action) => {
                let before_combat = before
                    .combat
                    .as_ref()
                    .ok_or_else(|| "trace combat action missing before.combat".to_owned())?;
                let next_combat = next
                    .combat
                    .as_ref()
                    .ok_or_else(|| "trace combat action missing next.combat".to_owned())?;
                let (_, effects) = before_combat.clone().step(combat_action)?;
                return self.record_combat(
                    before_combat,
                    CombatStepAction::Combat(combat_action),
                    next_combat,
                    &effects,
                );
            }
            RunAction::CombatItem(item_action) => {
                let before_combat = before
                    .combat
                    .as_ref()
                    .ok_or_else(|| "trace combat_item action missing before.combat".to_owned())?;
                let next_combat = next
                    .combat
                    .as_ref()
                    .ok_or_else(|| "trace combat_item action missing next.combat".to_owned())?;
                let (_, _, effects) = before
                    .items
                    .clone()
                    .step_combat_item(before_combat.clone(), item_action)?;
                return self.record_combat(
                    before_combat,
                    CombatStepAction::CombatItem(item_action),
                    next_combat,
                    &effects,
                );
            }
            _ => {}
        }

        if let (Some(before_combat), Some(next_combat)) = (&before.combat, &next.combat) {
            return self.record_combat(
                before_combat,
                CombatStepAction::Run(action),
                next_combat,
                &[],
            );
        }

        if next.position.is_some()
            && (next.region, &next.position) != (before.region, &before.position)
        {
            let pos = next.position.as_deref().expect("checked is_some");
            let room = next
                .maps
                .get(&next.region)
                .and_then(|m| m.rooms.get(pos))
                .ok_or_else(|| format!("missing room {pos} in region {}", next.region.as_str()))?;
            self.floors
                .push(new_floor(next, room.kind.as_str(), before)?);
        }

        match (&before.combat, &next.combat) {
            (None, Some(_)) => {
                // At Ascension 13, the second Beyond boss starts in the same room after the
                // first boss finishes. Push a new floor entry so the second fight does not
                // overwrite the first boss's trace.
                if self.floors.last().is_some_and(|f| f.combat.is_some()) {
                    let kind = self
                        .floors
                        .last()
                        .map(|f| f.kind.as_str())
                        .unwrap_or("boss");
                    self.floors.push(new_floor(next, kind, before)?);
                }
                self.battle = Some(prepare_battle(before, next)?);
            }
            (Some(before_combat), None) => {
                if let Some(battle) = self.battle.take() {
                    let finished = finish_battle(&battle, before_combat);
                    if let Some(floor) = self.floors.last_mut() {
                        floor.combat = Some(finished);
                    }
                }
            }
            _ => {}
        }

        let decision = run_decision(before, action, next)?;
        let next_resources = if matches!(action, RunAction::AdvanceRegion) {
            None
        } else {
            Some(resources(next)?)
        };
        let cleared_now = matches!(
            next.phase,
            RunPhase::Travel | RunPhase::BossDefeated | RunPhase::Won
        );

        if let Some(floor) = self.floors.last_mut() {
            if let Some(res) = next_resources {
                floor.after = res;
            }
            floor.cleared = floor.cleared || cleared_now;
            floor.decisions.push(decision);
        }

        Ok(())
    }

    fn record_combat(
        &mut self,
        before: &Combat,
        action: CombatStepAction<'_>,
        next: &Combat,
        effects: &[TraceEvent],
    ) -> Result<(), String> {
        let battle = self
            .battle
            .as_mut()
            .ok_or_else(|| "trace recorded combat step without active battle".to_owned())?;
        let names = enemy_keys(battle, before);

        let same_turn = battle.turns.last().is_some_and(|t| t.number == before.turn);
        if !same_turn {
            battle.turns.push(turn_snapshot(before, &names)?);
        }

        let updated_enemies =
            if !before.state.die.locked && next.state.die.locked && next.turn == before.turn {
                let next_names = enemy_keys(battle, next);
                Some((next.state.die.face, enemies(next, &next_names)?))
            } else {
                None
            };

        let turn = battle.turns.last_mut().expect("pushed above");
        if let Some((face, enemy_list)) = updated_enemies {
            turn.die = face;
            turn.enemies = enemy_list;
        }

        let is_end_turn = matches!(action, CombatStepAction::Combat(CombatAction::EndTurn));
        turn.ending = turn.ending || is_end_turn;

        turn.actions
            .push(combat_step_action_json(before, &action, &names)?);
        for auto in automatic_plays(before, next, &action, effects)? {
            turn.actions.push(auto);
        }

        if turn.ending {
            update_enemy_resources(turn, before, next, effects)?;
        }

        Ok(())
    }

    fn finish(
        mut self,
        run: &Run,
        seed: i64,
        status: ReplayStatus,
        decisions: usize,
        act: i64,
    ) -> Result<Value, String> {
        if let Some(battle) = self.battle.take() {
            if let Some(combat) = &run.combat {
                let finished = finish_battle(&battle, combat);
                let after = resources(run)?;
                if let Some(floor) = self.floors.last_mut() {
                    floor.combat = Some(finished);
                    floor.after = after;
                }
            }
        }

        let cleared = self
            .floors
            .iter()
            .filter(|f| f.floor > 0 && f.cleared)
            .count();
        let actor = run_player(run)?;
        let deck = cards_for_catalog(&run.items.catalog, &run.items.state, &run.items.deck)?;
        let relics: Vec<Value> = run.items.order.iter().map(|k| entity(k)).collect();

        let outcome = match status {
            ReplayStatus::Won => "won",
            ReplayStatus::Lost => "lost",
            ReplayStatus::Truncated => "capped",
        };

        let floors_json: Vec<Value> = self.floors.iter().map(FloorRecord::to_value).collect();

        Ok(json!({
            "summary": {
                "workload": "campaign_self_play",
                "seed": seed,
                "outcome": outcome,
                "hp": actor.hp,
                "max_hp": actor.max_hp,
                "decisions": decisions,
                "floors_cleared": cleared,
                "acts_reached": act,
                "final_deck": deck,
                "relics": relics,
            },
            "floors": floors_json,
        }))
    }
}

// ---------------------------------------------------------------------------
// Replay Driver (`SpireML.Strategic.Runner.replay_actions/5`)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ReplayStatus {
    Won,
    Lost,
    Truncated,
}

#[derive(Debug, Clone)]
struct CombatReplayOutcome {
    won: bool,
    hp: i64,
    deck_size: usize,
}

struct ReplayResult {
    status: ReplayStatus,
    won: bool,
    final_run: Run,
    capture: CampaignTrace,
    steps: usize,
    floors: usize,
    combats: Vec<CombatReplayOutcome>,
    card_claims: usize,
    card_skips: usize,
    diagnostics: RolloutDiagnostics,
}

struct ReplayQueue {
    strategic: VecDeque<usize>,
    combats: VecDeque<VecDeque<usize>>,
    active: VecDeque<usize>,
}

impl ReplayQueue {
    fn new(strategic: &[usize], combats: &[Vec<usize>]) -> Self {
        Self {
            strategic: strategic.iter().copied().collect(),
            combats: combats
                .iter()
                .map(|list| list.iter().copied().collect())
                .collect(),
            active: VecDeque::new(),
        }
    }

    fn is_empty(&self) -> bool {
        self.strategic.is_empty() && self.combats.is_empty() && self.active.is_empty()
    }
}

fn replay_actions(
    mut run: Run,
    strategic_indices: &[usize],
    combat_index_lists: &[Vec<usize>],
    limit: usize,
    combat_limit: usize,
    cache: &StaticObservationCache,
) -> Result<ReplayResult, String> {
    let mut capture = CampaignTrace::start(&run)?;
    let mut replay = ReplayQueue::new(strategic_indices, combat_index_lists);

    let mut steps: usize = 0;
    let mut left: usize = limit;
    let mut combat_steps: usize = 0;
    let mut starting_deck_size: usize = 0;
    let mut combats: Vec<CombatReplayOutcome> = Vec::new();
    let mut cleared: BTreeSet<(ActRegion, i64)> = BTreeSet::new();
    let mut bosses: BTreeSet<ActRegion> = BTreeSet::new();
    let mut card_claims: usize = 0;
    let mut card_skips: usize = 0;
    let mut seen_combat_states: HashSet<CombatObsKey> = HashSet::new();
    let mut trigger_memo: TriggerMemo = TriggerMemo::new();
    let mut active_combat_choices: u64 = 0;
    let mut active_combat_forced: u64 = 0;
    let mut completed_combat_choices: u64 = 0;
    let mut completed_combat_forced: u64 = 0;
    let mut handoff_decisions: u64 = 0;
    let mut repeated_states: u64 = 0;
    let mut strategic_policy: u64 = 0;
    let mut strategic_forced: u64 = 0;
    let mut combat_finishes: u64 = 0;

    let run_status = loop {
        match run.phase {
            RunPhase::Won => break RunStatus::Won,
            RunPhase::Lost => break RunStatus::Lost,
            _ => {}
        }
        if left == 0 {
            break RunStatus::DecisionLimit;
        }

        let action = if run.phase == RunPhase::Combat {
            let actions = run.legal_actions()?;
            if actions.contains(&RunAction::FinishCombat) {
                if !replay.active.is_empty() {
                    return Err("Unused recorded actions at the end of combat.".to_owned());
                }
                let combat = run
                    .combat
                    .as_ref()
                    .ok_or_else(|| "finish_combat missing active combat".to_owned())?;
                let outcome = position::outcome(combat)?;
                combats.push(CombatReplayOutcome {
                    won: outcome.won,
                    hp: outcome.hp,
                    deck_size: starting_deck_size,
                });
                completed_combat_choices += active_combat_choices;
                completed_combat_forced += active_combat_forced;
                active_combat_choices = 0;
                active_combat_forced = 0;
                seen_combat_states.clear();
                trigger_memo.clear();
                combat_finishes += 1;
                RunAction::FinishCombat
            } else if actions.is_empty() {
                break RunStatus::NoCombatActions;
            } else if combat_steps >= combat_limit {
                break RunStatus::CombatLimit;
            } else if actions.iter().all(|a| matches!(a, RunAction::Combat(_))) {
                let combat = run
                    .combat
                    .as_ref()
                    .ok_or_else(|| "tactical step missing active combat".to_owned())?;
                let (obs_key, _) = combat_obs_key(combat, cache, &mut trigger_memo)?;
                if !seen_combat_states.insert(obs_key) {
                    repeated_states += 1;
                }
                let refs = position::action_references_with_cache(combat, cache)?;
                let reference = take_recorded_action(&refs, &mut replay.active)?;
                if refs.len() == 1 {
                    active_combat_forced += 1;
                } else {
                    active_combat_choices += 1;
                }
                let engine_action = engine_combat_action_with_cache(combat, &reference, cache)?;
                combat_steps += 1;
                RunAction::Combat(engine_action)
            } else {
                let action = bridge_action(&actions);
                handoff_decisions += 1;
                combat_steps += 1;
                action
            }
        } else {
            let mut legal = run.legal_actions()?;
            legal.sort_by(|a, b| run_action_elixir_term(a).cmp(&run_action_elixir_term(b)));
            let filtered = decision_actions_run(&legal);
            if filtered.is_empty() {
                break RunStatus::NoRunActions;
            } else if filtered.len() == 1 {
                strategic_forced += 1;
                filtered[0].clone()
            } else {
                let refs = public_run_action_refs(&run)?;
                let reference = if refs.len() == 1 {
                    strategic_forced += 1;
                    refs[0].clone()
                } else {
                    strategic_policy += 1;
                    take_recorded_action(&refs, &mut replay.strategic)?
                };
                engine_run_action(&run, &reference)?
            }
        };

        let next = step_with_die_control(&run, &action, &mut capture)?;
        steps += 1;

        if next.region == run.region && next.bosses_defeated > run.bosses_defeated {
            bosses.insert(run.region);
        }
        if matches!(next.phase, RunPhase::Travel | RunPhase::BossDefeated) {
            cleared.insert((next.region, next.floor));
        } else if next.phase != RunPhase::Lost
            && next.region == run.region
            && next.floor > run.floor
            && run.floor > 0
        {
            cleared.insert((run.region, run.floor));
        }

        match card_decision_kind(&action, run.items.pending.as_ref()) {
            Some(CardDecision::Claim) => card_claims += 1,
            Some(CardDecision::Skip) => card_skips += 1,
            None => {}
        }

        if next.phase == RunPhase::Combat && run.phase != RunPhase::Combat {
            if !replay.active.is_empty() {
                return Err("Missing recorded action list for combat.".to_owned());
            }
            let next_combat = replay
                .combats
                .pop_front()
                .ok_or_else(|| "Missing recorded action list for combat.".to_owned())?;
            replay.active = next_combat;
            starting_deck_size = next.items.deck.len();
            combat_steps = 0;
            seen_combat_states.clear();
            trigger_memo.clear();
            active_combat_choices = 0;
            active_combat_forced = 0;
        }

        run = next;
        left -= 1;
    };

    if !replay.is_empty() {
        return Err("Unused recorded actions at the end of the campaign.".to_owned());
    }

    let won = run_status == RunStatus::Won
        && [ActRegion::Exordium, ActRegion::City, ActRegion::Beyond]
            .iter()
            .all(|act| bosses.contains(act));

    let status = if won {
        ReplayStatus::Won
    } else if run_status == RunStatus::Lost {
        ReplayStatus::Lost
    } else {
        ReplayStatus::Truncated
    };

    let diagnostics = RolloutDiagnostics {
        status: run_status,
        run_phase: run.phase,
        combat_phase: run.combat.as_ref().map(|c| c.phase),
        tactical: TacticalDecisionCounts {
            search: completed_combat_choices + active_combat_choices,
            forced: completed_combat_forced + active_combat_forced,
            belief_fallback: 0,
            handoff: handoff_decisions,
            trained_search: 0,
            trained_forced: 0,
            trained_belief_fallback: 0,
            unfinished_search: active_combat_choices,
            unfinished_forced: active_combat_forced,
            unfinished_belief_fallback: 0,
            repeated_states,
        },
        strategic: StrategicDecisionCounts {
            policy: strategic_policy,
            trained: 0,
            forced: strategic_forced,
            combat_finishes,
        },
    };

    Ok(ReplayResult {
        status,
        won,
        final_run: run,
        capture,
        steps,
        floors: cleared.len(),
        combats,
        card_claims,
        card_skips,
        diagnostics,
    })
}

fn take_recorded_action<T: Clone>(actions: &[T], queue: &mut VecDeque<usize>) -> Result<T, String> {
    let selected = queue
        .pop_front()
        .ok_or_else(|| "Missing or invalid recorded action index.".to_owned())?;
    actions
        .get(selected)
        .cloned()
        .ok_or_else(|| "Recorded action index is outside the legal actions.".to_owned())
}

fn step_with_die_control(
    run: &Run,
    action: &RunAction,
    capture: &mut CampaignTrace,
) -> Result<Run, String> {
    if let RunAction::Item(RunItemAction::Shared(CombatAction::DieControl { id: source, .. })) =
        action
    {
        let next = transition(run, action, capture)?;
        let is_reroll = run
            .items
            .state
            .die_controls
            .get(source)
            .is_some_and(|c| c.mode == "reroll");
        if is_reroll {
            Ok(next)
        } else {
            transition(
                &next,
                &RunAction::Item(RunItemAction::LockEventDie),
                capture,
            )
        }
    } else if let RunAction::Combat(combat_action) = action {
        let next = transition(run, action, capture)?;
        if run
            .combat
            .as_ref()
            .is_some_and(|combat| position::commits_die_lock(combat, combat_action))
        {
            transition(&next, &RunAction::Combat(CombatAction::LockDie), capture)
        } else {
            Ok(next)
        }
    } else {
        transition(run, action, capture)
    }
}

fn transition(run: &Run, action: &RunAction, capture: &mut CampaignTrace) -> Result<Run, String> {
    let next = run.clone().step(action)?;
    capture.record(run, action, &next)?;
    Ok(next)
}

fn public_run_action_refs(run: &Run) -> Result<Vec<RunActionRef>, String> {
    let pairs = run_action_pairs(run)?;
    let mut refs: Vec<RunActionRef> = pairs.into_iter().map(|(r, _)| r).collect();
    refs.sort_by(|a, b| run_action_ref_elixir_term(a).cmp(&run_action_ref_elixir_term(b)));
    refs.dedup();
    Ok(decision_actions_ref(&refs))
}

fn decision_actions_run(actions: &[RunAction]) -> Vec<RunAction> {
    if let Some(auto) = actions.iter().find(|a| is_free_gold_run(a)) {
        return vec![auto.clone()];
    }
    if let Some(auto) = actions.iter().find(|a| is_reward_reveal_run(a)) {
        return vec![auto.clone()];
    }
    if actions.contains(&RunAction::AdvanceRegion) {
        return actions
            .iter()
            .filter(|a| !matches!(a, RunAction::EndRun))
            .cloned()
            .collect();
    }
    actions.to_vec()
}

fn is_free_gold_run(action: &RunAction) -> bool {
    matches!(
        action,
        RunAction::Reward(RewardAction::ClaimGoldReward)
            | RunAction::Item(RunItemAction::ClaimGold)
    )
}

fn is_reward_reveal_run(action: &RunAction) -> bool {
    matches!(
        action,
        RunAction::Reward(RewardAction::RevealReward(_))
            | RunAction::Item(RunItemAction::RevealEncounterReward(_))
    )
}

fn decision_actions_ref(actions: &[RunActionRef]) -> Vec<RunActionRef> {
    if let Some(auto) = actions.iter().find(|a| is_free_gold_ref(a)) {
        return vec![auto.clone()];
    }
    if let Some(auto) = actions.iter().find(|a| is_reward_reveal_ref(a)) {
        return vec![auto.clone()];
    }
    if actions.contains(&RunActionRef::AdvanceRegion) {
        return actions
            .iter()
            .filter(|a| !matches!(a, RunActionRef::EndRun))
            .cloned()
            .collect();
    }
    actions.to_vec()
}

fn is_free_gold_ref(action: &RunActionRef) -> bool {
    matches!(
        action,
        RunActionRef::Reward(RewardActionRef::ClaimGoldReward)
            | RunActionRef::Item(RunItemActionRef::Item(RunItemAction::ClaimGold))
    )
}

fn is_reward_reveal_ref(action: &RunActionRef) -> bool {
    matches!(
        action,
        RunActionRef::Reward(RewardActionRef::RevealReward(_))
            | RunActionRef::Item(RunItemActionRef::Item(
                RunItemAction::RevealEncounterReward(_)
            ))
    )
}

fn bridge_action(actions: &[RunAction]) -> RunAction {
    let mut sorted = actions.to_vec();
    sorted.sort_by(|a, b| run_action_elixir_term(a).cmp(&run_action_elixir_term(b)));
    sorted
        .into_iter()
        .min_by_key(|action| match action {
            RunAction::OpenCombatItem | RunAction::ResumeCombatItem => 0_u8,
            RunAction::CombatItem(
                RunItemAction::ClaimRunReward(_)
                | RunItemAction::BuyItem
                | RunItemAction::ClaimGold
                | RunItemAction::Shared(CombatAction::ClaimPotionOffer(_)),
            ) => 1,
            RunAction::CombatItem(RunItemAction::Shared(
                CombatAction::SkipPotionOffer(_)
                | CombatAction::DiscardPotion(_)
                | CombatAction::UsePotion(_),
            )) => 3,
            _ => 2,
        })
        .expect("bridge_action called with non-empty actions")
}

#[derive(Debug, Clone, Copy)]
enum CardDecision {
    Claim,
    Skip,
}

fn card_decision_kind(
    action: &RunAction,
    pending: Option<&RunItemPending>,
) -> Option<CardDecision> {
    match action {
        RunAction::Reward(RewardAction::ClaimReward(
            RewardKind::Normal | RewardKind::UpgradedNormal | RewardKind::Rare,
            RewardClaim::Item(RunItemAction::ClaimRunReward(_)),
        )) => Some(CardDecision::Claim),
        RunAction::Reward(RewardAction::SkipReward(
            RewardKind::Normal | RewardKind::UpgradedNormal | RewardKind::Rare,
        )) => Some(CardDecision::Skip),
        RunAction::Item(RunItemAction::ClaimRunReward(_))
        | RunAction::CombatItem(RunItemAction::ClaimRunReward(_))
            if matches!(
                pending,
                Some(RunItemPending::Pack {
                    kind: RunItemDeckKind::Normal
                        | RunItemDeckKind::Rare
                        | RunItemDeckKind::Colorless,
                    ..
                })
            ) =>
        {
            Some(CardDecision::Claim)
        }
        RunAction::Item(RunItemAction::SkipRunReward)
        | RunAction::CombatItem(RunItemAction::SkipRunReward)
            if matches!(
                pending,
                Some(RunItemPending::Pack {
                    kind: RunItemDeckKind::Normal
                        | RunItemDeckKind::Rare
                        | RunItemDeckKind::Colorless,
                    ..
                })
            ) =>
        {
            Some(CardDecision::Skip)
        }
        RunAction::Item(RunItemAction::SkipEncounterReward(EncounterRewardKind::Normal))
        | RunAction::CombatItem(RunItemAction::SkipEncounterReward(EncounterRewardKind::Normal)) => {
            Some(CardDecision::Skip)
        }
        _ => None,
    }
}

fn campaign_summary(result: &ReplayResult) -> Result<Value, String> {
    let run = &result.final_run;
    let act = act_number(run.region);
    let hp = run_player(run)?.hp;

    let mut combats_count: usize = 0;
    let mut combat_wins: usize = 0;
    let mut combat_hp: i64 = 0;
    let mut combat_deck_size: usize = 0;
    for c in &result.combats {
        combats_count += 1;
        if c.won {
            combat_wins += 1;
        }
        combat_hp += c.hp;
        combat_deck_size += c.deck_size;
    }

    let wins = i64::from(result.won);
    let losses = i64::from(result.status == ReplayStatus::Lost);
    let truncated = i64::from(result.status == ReplayStatus::Truncated);

    Ok(json!({
        "count": 1,
        "wins": wins,
        "losses": losses,
        "truncated": truncated,
        "hp": hp,
        "decisions": result.steps,
        "total_floors": result.floors,
        "act_ii": i64::from(act >= 2),
        "act_iii": i64::from(act >= 3),
        "card_claims": result.card_claims,
        "card_skips": result.card_skips,
        "combats": combats_count,
        "combat_wins": combat_wins,
        "combat_hp": combat_hp,
        "combat_deck_size": combat_deck_size,
    }))
}

fn matches_summary(actual: &Value, expected: &Value) -> bool {
    actual == expected
}

fn finish_campaign(
    seed: i64,
    result: ReplayResult,
    stats: &Value,
    verification: &str,
) -> Result<Value, String> {
    let status = if stats["wins"].as_i64() == Some(1) {
        ReplayStatus::Won
    } else if stats["losses"].as_i64() == Some(1) {
        ReplayStatus::Lost
    } else {
        ReplayStatus::Truncated
    };
    let act = act_number(result.final_run.region);
    let decisions = stats["decisions"].as_u64().unwrap_or(result.steps as u64) as usize;
    let diagnostics_val = result.diagnostics.to_json_value();

    let mut out = result
        .capture
        .finish(&result.final_run, seed, status, decisions, act)?;
    if let Some(summary) = out.get_mut("summary").and_then(Value::as_object_mut) {
        summary.insert("floors_cleared".to_owned(), stats["total_floors"].clone());
    }
    if let Some(obj) = out.as_object_mut() {
        obj.insert("diagnostics".to_owned(), diagnostics_val);
        obj.insert(
            "verification".to_owned(),
            Value::String(verification.to_owned()),
        );
    }
    Ok(out)
}

// ---------------------------------------------------------------------------
// Trace Projection Helpers
// ---------------------------------------------------------------------------

fn new_floor(run: &Run, kind: &str, before: &Run) -> Result<FloorRecord, String> {
    Ok(FloorRecord {
        act: act_number(run.region),
        floor: run.floor,
        room: run.position.clone(),
        kind: kind.to_owned(),
        before: resources(before)?,
        after: resources(run)?,
        cleared: false,
        decisions: Vec::new(),
        combat: None,
    })
}

fn prepare_battle(before: &Run, next: &Run) -> Result<BattleRecord, String> {
    let (enc_kind, enc_key) = next
        .active_encounter
        .as_ref()
        .ok_or_else(|| "entered combat without active_encounter".to_owned())?;
    let catalog = before
        .catalog
        .as_deref()
        .ok_or_else(|| "run catalog required to prepare battle trace".to_owned())?;

    let mut rng = before.rng;
    if *enc_kind == ActiveEncounterKind::Event {
        let _ = rng.random();
    }

    let lineup = RunEncounterDeck::fetch_encounter(catalog, enc_key, i64::from(before.ascension))?;
    let mut pools = before.enemy_pools.clone();
    let mut slots = HashMap::with_capacity(lineup.slots.len());

    for (index, slot) in lineup.slots.iter().enumerate() {
        let (monster_key, _row, pool_key) = &slot.items;
        let resolved_key = match pool_key {
            None => monster_key.clone(),
            Some(pk) => {
                let pool = catalog
                    .enemy_pools
                    .get(pk)
                    .ok_or_else(|| format!("unknown enemy pool: {pk}"))?;
                let (drawn, next_rng) = EnemyPoolOps::draw(pk, &pool.variants, &mut pools, rng)?;
                rng = next_rng;
                drawn
            }
        };
        slots.insert(format!("@enemy/{index}"), resolved_key);
    }

    Ok(BattleRecord {
        encounter: Some(enc_key.clone()),
        slots,
        turns: Vec::new(),
    })
}

fn finish_battle(battle: &BattleRecord, combat: &Combat) -> Value {
    let outcome = match combat.phase {
        CombatPhase::Won => "won",
        CombatPhase::Lost => "lost",
        _ => "capped",
    };
    let turns: Vec<Value> = battle.turns.iter().map(TurnRecord::to_value).collect();
    json!({
        "encounter": battle.encounter.as_deref().map(format_label),
        "outcome": outcome,
        "turns": turns,
    })
}

fn turn_snapshot(combat: &Combat, names: &HashMap<String, String>) -> Result<TurnRecord, String> {
    let zones = combat.state.zones(&combat.player)?;
    Ok(TurnRecord {
        number: combat.turn,
        die: combat.state.die.face,
        hand: cards_for_catalog(&combat.catalog, &combat.state, &zones.hand)?,
        enemies: enemies(combat, names)?,
        actions: Vec::new(),
        ending: false,
        enemy_before: None,
        enemy_after: None,
    })
}

fn update_enemy_resources(
    turn: &mut TurnRecord,
    before: &Combat,
    next: &Combat,
    effects: &[TraceEvent],
) -> Result<(), String> {
    let owner = before.player.as_str();
    let mut hp = HpBlock::from_actor(before.state.actor(owner)?);

    for event in effects {
        if event.op == "turn_reset" && event.owner.as_deref() == Some(owner) {
            if let Some(actor) = &event.before_actor {
                if turn.enemy_before.is_some() {
                    turn.enemy_after = Some(HpBlock::from_actor(actor));
                }
            }
            break;
        }
        if event.op == "lose_block"
            && event.target.as_deref().is_some_and(|t| t != owner)
            && turn.enemy_before.is_none()
        {
            turn.enemy_before = Some(hp.clone());
            continue;
        }
        if event.target.as_deref() == Some(owner) {
            if let Some(actor) = &event.after_actor {
                hp = HpBlock::from_actor(actor);
            }
        }
    }

    if turn.enemy_before.is_some() && matches!(next.phase, CombatPhase::Won | CombatPhase::Lost) {
        turn.enemy_after = Some(HpBlock::from_actor(next.state.actor(&next.player)?));
    }

    Ok(())
}

fn enemy_keys(battle: &BattleRecord, combat: &Combat) -> HashMap<String, String> {
    let mut keys = HashMap::with_capacity(combat.enemy_order.len());
    for id in &combat.enemy_order {
        let key = match combat.state.summons.get(id) {
            Some(summon) => summon.definition.key.clone(),
            None => battle.slots.get(id).cloned().unwrap_or_else(|| id.clone()),
        };
        keys.insert(id.clone(), key);
    }
    keys
}

fn enemies(combat: &Combat, keys: &HashMap<String, String>) -> Result<Vec<Value>, String> {
    let mut out = Vec::new();
    for id in &combat.enemy_order {
        let actor = combat.state.actor(id)?;
        if actor.hp > 0 {
            let key = keys.get(id).map(String::as_str).unwrap_or(id.as_str());
            out.push(json!({
                "id": id,
                "name": localized_enemy_name(key),
                "hp": actor.hp,
                "max_hp": actor.max_hp,
                "block": actor.block,
                "intent": enemy_intent(combat, id)?,
            }));
        }
    }
    Ok(out)
}

fn enemy_intent(combat: &Combat, id: &str) -> Result<String, String> {
    let track = combat
        .enemy_tracks
        .get(id)
        .ok_or_else(|| format!("missing enemy track for {id}"))?;
    if track.selection.is_none() {
        return Ok("Pending die".to_owned());
    }
    let pattern = combat
        .enemy_rules
        .get(id)
        .ok_or_else(|| format!("missing enemy rules for {id}"))?;
    let mv = EnemyPatternOps::move_for(pattern, track)?;
    let bindings = EnemyIntentOps::bindings(id, &combat.player);
    let host = m2b_host();
    if let Some(idle) = EnemyMoveOps::idle_status(mv, &combat.state, &bindings, &host)? {
        return Ok(format_label(idle));
    }
    let ops = intent_ops(&mv.body);
    if ops.is_empty() {
        return Ok("Idle".to_owned());
    }
    let mut seen = BTreeSet::new();
    let mut unique = Vec::new();
    for op in ops {
        if seen.insert(op.clone()) {
            unique.push(op);
        }
    }
    Ok(unique.join(", "))
}

fn intent_ops(rule: &Rule) -> Vec<String> {
    match rule {
        Rule::Program(Program::Sequence(rules)) => rules.iter().flat_map(intent_ops).collect(),
        Rule::Program(Program::Hits {
            amounts,
            count:
                Quantity {
                    expression: QuantityExpr::Literal(count),
                    ..
                },
            ..
        }) => vec![format!("Attack ×{}", (amounts.len() as i64) * count)],
        Rule::Program(Program::Hits { .. }) => vec!["Attack".to_owned()],
        Rule::Program(Program::Conditional { .. }) => vec![format_label("conditional")],
        Rule::Program(Program::EachEnemy { .. }) => vec![format_label("each_enemy")],
        Rule::Program(Program::Repeat { .. }) => vec![format_label("repeat")],
        Rule::Program(Program::Snapshot { .. }) => vec![format_label("snapshot")],
        Rule::Program(Program::TransferAll { .. }) => vec![format_label("transfer_all")],
        Rule::Program(Program::ReactionCheckpoint) => vec![format_label("reaction_checkpoint")],
        Rule::Effect(v) => vec![format_label(&v.op)],
        Rule::CardAttachment(v) => vec![format_label(&v.op)],
        Rule::CardEconomy(v) => vec![format_label(&v.op)],
        Rule::Orbs(v) => vec![format_label(&v.op)],
        Rule::PowerChange(v) => vec![format_label(&v.op)],
        Rule::RunItemEffect(v) => vec![format_label(&v.op)],
        Rule::SelectedHits(v) => vec![format_label(&v.op)],
        Rule::Shivs(v) => vec![format_label(&v.op)],
        Rule::VirtualAttack(v) => vec![format_label(&v.op)],
        Rule::Autoplay(_) => vec![format_label("Autoplay")],
        Rule::CardCostGrant(_) => vec![format_label("CardCostGrant")],
        Rule::CardMove(_) => vec![format_label("CardMove")],
        Rule::CardRetention(_) => vec![format_label("CardRetention")],
        Rule::CardSupply(_) => vec![format_label("CardSupply")],
        Rule::ChooseCards(_) => vec![format_label("ChooseCards")],
        Rule::ChooseEnemy(_) => vec![format_label("ChooseEnemy")],
        Rule::ChooseOption(_) => vec![format_label("ChooseOption")],
        Rule::ChoosePlayer(_) => vec![format_label("ChoosePlayer")],
        Rule::DefeatBonus(_) => vec![format_label("DefeatBonus")],
        Rule::Deferred(_) => vec![format_label("Deferred")],
        Rule::DieAbilityCopy(_) => vec![format_label("DieAbilityCopy")],
        Rule::DrawAndPlay(_) => vec![format_label("DrawAndPlay")],
        Rule::DrawBranch(_) => vec![format_label("DrawBranch")],
        Rule::DrawControl(_) => vec![format_label("DrawControl")],
        Rule::EnemyEscape(_) => vec![format_label("EnemyEscape")],
        Rule::HistoryCopy(_) => vec![format_label("HistoryCopy")],
        Rule::HpLossGuard(_) => vec![format_label("HpLossGuard")],
        Rule::PotionReward(_) => vec![format_label("PotionReward")],
        Rule::RunItemHandoff(_) => vec![format_label("RunItemHandoff")],
        Rule::Scry(_) => vec![format_label("Scry")],
        Rule::Shuffle(_) => vec![format_label("Shuffle")],
        Rule::StanceChange(_) => vec![format_label("StanceChange")],
        Rule::Summon(_) => vec![format_label("Summon")],
        Rule::TimedPower(_) => vec![format_label("TimedPower")],
        Rule::Runtime(inner) => match inner.as_ref() {
            RuntimeRule::Ast(r) => intent_ops(r),
            RuntimeRule::CardCopy(v) => vec![format_label(&v.op)],
            RuntimeRule::Poison(_) => vec![format_label("Poison")],
            RuntimeRule::CardHistory(_) => vec![format_label("CardHistory")],
            RuntimeRule::CardReplay(_) => vec![format_label("CardReplay")],
            RuntimeRule::FinishScry(_) => vec![format_label("FinishScry")],
            RuntimeRule::FinishCard(_) => vec![format_label("FinishCard")],
        },
    }
}

fn combat_step_action_json(
    combat: &Combat,
    action: &CombatStepAction<'_>,
    names: &HashMap<String, String>,
) -> Result<Value, String> {
    match action {
        CombatStepAction::Combat(ca) => combat_action_json(combat, ca, names),
        CombatStepAction::CombatItem(ia) => match ia {
            RunItemAction::Shared(ca) => combat_action_json(combat, ca, names),
            other => Ok(decision_from_run_item_action(other)),
        },
        CombatStepAction::Run(ra) => Ok(decision_from_run_action(ra)),
    }
}

fn combat_action_json(
    combat: &Combat,
    action: &CombatAction,
    names: &HashMap<String, String>,
) -> Result<Value, String> {
    match action {
        CombatAction::Play(play) => {
            let card_val = card_for_catalog(&combat.catalog, &combat.state, &play.copy)?;
            let card_name = card_val["name"].as_str().unwrap_or("");
            let target_name = play.target.as_deref().map(|t| {
                let key = names.get(t).map(String::as_str).unwrap_or(t);
                localized_enemy_name(key)
            });
            let mut text = format!("Play {card_name}");
            if let Some(t) = &target_name {
                text.push_str(" → ");
                text.push_str(t);
            }
            if let Some(x) = play.x_energy {
                text.push_str(&format!(" (X = {x})"));
            }
            Ok(json!({
                "kind": "play",
                "card": card_val,
                "target": target_name,
                "target_id": play.target,
                "label": text,
            }))
        }
        CombatAction::Discard(copy) => {
            let card_val = card_for_catalog(&combat.catalog, &combat.state, copy)?;
            let card_name = card_val["name"].as_str().unwrap_or("");
            Ok(json!({
                "kind": "discard",
                "label": format!("Discard {card_name}"),
            }))
        }
        CombatAction::EndTurn => Ok(json!({
            "kind": "end_turn",
            "label": "End Turn",
        })),
        other => Ok(decision_from_combat_action(other)),
    }
}

fn automatic_plays(
    before: &Combat,
    next: &Combat,
    action: &CombatStepAction<'_>,
    effects: &[TraceEvent],
) -> Result<Vec<Value>, String> {
    let mut played: Vec<&str> = effects
        .iter()
        .filter(|e| e.op == "card_started")
        .filter_map(|e| e.card.as_deref())
        .collect();

    if let CombatStepAction::Combat(CombatAction::Play(play))
    | CombatStepAction::CombatItem(RunItemAction::Shared(CombatAction::Play(play))) = action
    {
        if played.first().copied() == Some(play.copy.as_str()) {
            played.remove(0);
        }
    }

    let mut out = Vec::with_capacity(played.len());
    for copy in played {
        let definition = if known_card(before, copy) {
            card_for_catalog(&before.catalog, &before.state, copy)?
        } else if known_card(next, copy) {
            card_for_catalog(&next.catalog, &next.state, copy)?
        } else {
            entity(copy)
        };
        let card_name = definition["name"].as_str().unwrap_or("");
        out.push(json!({
            "kind": "automatic_play",
            "card": definition,
            "label": format!("Auto-play {card_name}"),
        }));
    }
    Ok(out)
}

fn known_card(combat: &Combat, copy: &str) -> bool {
    combat.catalog.copies.contains_key(copy) || combat.state.card_instances.contains_key(copy)
}

fn run_decision(before: &Run, action: &RunAction, next: &Run) -> Result<Value, String> {
    let mut description = match action {
        RunAction::EnterRoom(room) => json!({
            "kind": "enter_room",
            "room": room,
            "label": format!("Choose room {room}"),
        }),
        RunAction::IgnorePath(relic, room) => json!({
            "kind": "enter_room",
            "room": room,
            "label": format!("Use {} to choose room {room}", format_label(relic)),
        }),
        RunAction::Neow(choice) => json!({
            "kind": "neow",
            "choice": choice,
            "label": format!("Neow: {}", format_label(choice)),
        }),
        RunAction::Event(EventAction { key, payment }) => {
            event_choice(before, key, payment.as_ref())?
        }
        RunAction::Smith(copy) => {
            let c = card_for_catalog(&before.items.catalog, &before.items.state, copy)?;
            let cname = c["name"].as_str().unwrap_or("");
            json!({
                "kind": "smith",
                "card": c,
                "label": format!("Smith {cname}"),
            })
        }
        RunAction::Reward(RewardAction::RevealReward(kind)) => reward_json(
            "reveal",
            kind.as_str(),
            next.rewards.revealed.get(kind),
            &next.items,
            None,
        )?,
        RunAction::Reward(RewardAction::SkipReward(kind)) => reward_json(
            "skip",
            kind.as_str(),
            before.rewards.revealed.get(kind),
            &before.items,
            None,
        )?,
        RunAction::Reward(RewardAction::ClaimGoldReward) => reward_json(
            "claim",
            "gold",
            before.rewards.revealed.get(&RewardKind::Gold),
            &before.items,
            None,
        )?,
        RunAction::Reward(RewardAction::ClaimReward(
            kind,
            RewardClaim::Item(RunItemAction::ClaimRunReward(index)),
        )) => reward_json(
            "claim",
            kind.as_str(),
            before.rewards.revealed.get(kind),
            &before.items,
            Some(*index),
        )?,
        RunAction::Reward(RewardAction::ClaimReward(
            kind,
            RewardClaim::Item(RunItemAction::ChooseRunCards(copies)),
        )) => {
            let mut val = reward_json(
                "claim",
                kind.as_str(),
                before.rewards.revealed.get(kind),
                &before.items,
                None,
            )?;
            let selected = cards_for_catalog(&before.items.catalog, &before.items.state, copies)?;
            if let Some(obj) = val.as_object_mut() {
                obj.insert("selected".to_owned(), Value::Array(selected));
            }
            val
        }
        RunAction::Reward(RewardAction::ClaimReward(kind, _)) => reward_json(
            "claim",
            kind.as_str(),
            before.rewards.revealed.get(kind),
            &before.items,
            None,
        )?,
        RunAction::Item(RunItemAction::ClaimRunReward(index)) => {
            let offer = before
                .items
                .pending
                .as_ref()
                .ok_or_else(|| "claim_run_reward missing before.items.pending".to_owned())?;
            let kind = pending_kind_str(offer)?;
            reward_from_pending("claim", kind, Some(offer), &before.items, Some(*index))?
        }
        RunAction::Item(RunItemAction::SkipRunReward) => {
            let offer = before
                .items
                .pending
                .as_ref()
                .ok_or_else(|| "skip_run_reward missing before.items.pending".to_owned())?;
            let kind = pending_kind_str(offer)?;
            reward_from_pending("skip", kind, Some(offer), &before.items, None)?
        }
        RunAction::Item(RunItemAction::ChooseRunCards(copies)) => json!({
            "kind": "choose_cards",
            "selected": cards_for_catalog(&before.items.catalog, &before.items.state, copies)?,
            "label": "Choose cards",
        }),
        RunAction::Shop(ShopAction::BuyShopItem(index)) => {
            let shop = before
                .shop
                .as_ref()
                .ok_or_else(|| "buy_shop_item missing before.shop".to_owned())?;
            let offer = shop
                .stock
                .get(*index)
                .ok_or_else(|| format!("buy_shop_item index {index} out of bounds"))?;
            let item_key = match &offer.item {
                ShopItem::Card(c) => &c.key,
                ShopItem::Relic(r) => &r.key,
                ShopItem::Potion(p) => &p.key,
            };
            let merchandise = entity(item_key);
            let mname = merchandise["name"].as_str().unwrap_or("");
            json!({
                "kind": "buy",
                "item": merchandise,
                "price": offer.price,
                "label": format!("Buy {mname} for {} gold", offer.price),
            })
        }
        RunAction::Shop(ShopAction::ShopRemove(copy)) => {
            let removed = card_for_catalog(&before.items.catalog, &before.items.state, copy)?;
            let rname = removed["name"].as_str().unwrap_or("");
            json!({
                "kind": "remove",
                "card": removed,
                "label": format!("Remove {rname}"),
            })
        }
        RunAction::Shop(choice) => decision_from_shop_action(choice),
        RunAction::Item(choice) => decision_from_run_item_action(choice),
        RunAction::CombatItem(choice) => decision_from_run_item_action(choice),
        RunAction::AdvanceRegion => json!({
            "kind": "advance_region",
            "label": format!("Advance to Act {}", act_number(next.region)),
        }),
        other => decision_from_run_action(other),
    };

    if before.items.deck != next.items.deck
        || before.items.state.card_instances != next.items.state.card_instances
    {
        let old = cards_for_catalog(
            &before.items.catalog,
            &before.items.state,
            &before.items.deck,
        )?;
        let new = cards_for_catalog(&next.items.catalog, &next.items.state, &next.items.deck)?;
        let added = multiset_diff(&new, &old);
        let removed = multiset_diff(&old, &new);
        if let Some(obj) = description.as_object_mut() {
            if !added.is_empty() {
                obj.insert("cards_added".to_owned(), Value::Array(added));
            }
            if !removed.is_empty() {
                obj.insert("cards_removed".to_owned(), Value::Array(removed));
            }
        }
    }

    Ok(description)
}

fn event_choice(run: &Run, choice: &str, payment: Option<&EventPayment>) -> Result<Value, String> {
    let event = &run
        .event
        .as_ref()
        .ok_or_else(|| "event decision missing run.event".to_owned())?
        .definition
        .key;
    let mut text = format!("{}: {}", format_label(event), format_label(choice));
    if let Some(pay) = payment {
        text.push_str(&format!(" ({})", inspect_event_payment(pay)));
    }
    Ok(json!({
        "kind": "event",
        "event": event,
        "choice": choice,
        "label": text,
    }))
}

fn pending_kind_str(pending: &RunItemPending) -> Result<&'static str, String> {
    match pending {
        RunItemPending::Pack { kind, .. } => Ok(kind.as_str()),
        RunItemPending::Gold { .. } => Ok("gold"),
        other => Err(format!("pending offer has no reward kind: {other:?}")),
    }
}

fn reward_json(
    action: &str,
    kind: &str,
    offer: Option<&RevealedReward>,
    items: &RunItems,
    index: Option<usize>,
) -> Result<Value, String> {
    let offered = match offer {
        None => Vec::new(),
        Some(RevealedReward::Potion(p)) => vec![entity(&p.key)],
        Some(RevealedReward::Offer(pending)) => offer_items_pending(pending, items)?,
    };
    Ok(build_reward_json(
        action,
        kind,
        offer.is_some(),
        offered,
        index,
    ))
}

fn reward_from_pending(
    action: &str,
    kind: &str,
    offer: Option<&RunItemPending>,
    items: &RunItems,
    index: Option<usize>,
) -> Result<Value, String> {
    let offered = match offer {
        None => Vec::new(),
        Some(pending) => offer_items_pending(pending, items)?,
    };
    Ok(build_reward_json(
        action,
        kind,
        offer.is_some(),
        offered,
        index,
    ))
}

fn build_reward_json(
    action: &str,
    kind: &str,
    revealed: bool,
    offered: Vec<Value>,
    index: Option<usize>,
) -> Value {
    let selected: Vec<Value> = match index {
        Some(i) => offered.get(i).cloned().into_iter().collect(),
        None => Vec::new(),
    };
    let mut text = format!("{} {} reward", format_label(action), format_label(kind));
    if action == "skip" && !revealed {
        text.push_str(" without revealing it");
    }
    json!({
        "kind": "reward",
        "action": action,
        "reward": kind,
        "revealed": revealed,
        "offered": offered,
        "selected": selected,
        "label": text,
    })
}

fn offer_items_pending(pending: &RunItemPending, items: &RunItems) -> Result<Vec<Value>, String> {
    match pending {
        RunItemPending::Pack {
            cards, upgraded, ..
        } => {
            let mut out = Vec::with_capacity(cards.len());
            for item in cards {
                match item {
                    RunOfferItem::Card(card) => {
                        let preview = RunItems::preview_card(card, Some(items), *upgraded);
                        out.push(entity(&preview.key));
                    }
                    RunOfferItem::Relic(relic) => out.push(entity(&relic.key)),
                }
            }
            Ok(out)
        }
        RunItemPending::Cards { candidates, .. } => {
            cards_for_catalog(&items.catalog, &items.state, candidates)
        }
        _ => Ok(Vec::new()),
    }
}

fn multiset_diff(a: &[Value], b: &[Value]) -> Vec<Value> {
    let mut remaining = a.to_vec();
    for item in b {
        if let Some(pos) = remaining.iter().position(|x| x == item) {
            remaining.remove(pos);
        }
    }
    remaining
}

fn resources(run: &Run) -> Result<Value, String> {
    let actor = run_player(run)?;
    Ok(json!({
        "hp": actor.hp,
        "gold": actor.gold,
    }))
}

fn run_player(run: &Run) -> Result<&Actor, String> {
    if let Some(combat) = &run.combat {
        combat.state.actor(&combat.player)
    } else {
        run.items.state.actor(&run.items.owner)
    }
}

fn cards_for_catalog(
    catalog: &Catalog,
    state: &State,
    copies: &[String],
) -> Result<Vec<Value>, String> {
    copies
        .iter()
        .map(|copy| card_for_catalog(catalog, state, copy))
        .collect()
}

fn card_for_catalog(catalog: &Catalog, state: &State, copy: &str) -> Result<Value, String> {
    let card = catalog.card_in_state(state, copy)?;
    Ok(entity(&card.key))
}

fn entity(key: &str) -> Value {
    json!({
        "key": key,
        "name": localized_name(key),
    })
}

// ---------------------------------------------------------------------------
// Generic `decision/1` Fallback Formatting
// ---------------------------------------------------------------------------

fn decision_atom(kind: &str) -> Value {
    json!({
        "kind": kind,
        "label": format_label(kind),
    })
}

fn decision_tuple(kind: &str, args: &[String]) -> Value {
    let mut parts = Vec::with_capacity(1 + args.len());
    parts.push(format_label(kind));
    parts.extend(args.iter().cloned());
    json!({
        "kind": kind,
        "label": parts.join(" · "),
    })
}

fn decision_from_shop_action(action: &ShopAction) -> Value {
    match action {
        ShopAction::CloseShop => decision_atom("close_shop"),
        ShopAction::ReturnShopStock => decision_atom("return_shop_stock"),
        ShopAction::ReturnShopItem(i) => decision_tuple("return_shop_item", &[i.to_string()]),
        ShopAction::BuyShopItem(i) => decision_tuple("buy_shop_item", &[i.to_string()]),
        ShopAction::DiscardShopPotion(i) => decision_tuple("discard_shop_potion", &[i.to_string()]),
        ShopAction::ShopRemove(copy) => decision_tuple("shop_remove", &[format_label(copy)]),
    }
}

fn decision_from_run_item_action(action: &RunItemAction) -> Value {
    match action {
        RunItemAction::ClaimGold => decision_atom("claim_gold"),
        RunItemAction::SkipEncounterGold => decision_atom("skip_encounter_gold"),
        RunItemAction::SkipRunReward => decision_atom("skip_run_reward"),
        RunItemAction::BuyItem => decision_atom("buy_item"),
        RunItemAction::SkipItemPurchase => decision_atom("skip_item_purchase"),
        RunItemAction::LockEventDie => decision_atom("lock_event_die"),
        RunItemAction::JumpRoom(r) => decision_tuple("jump_room", &[format_label(r)]),
        RunItemAction::ClaimRunReward(i) => decision_tuple("claim_run_reward", &[i.to_string()]),
        RunItemAction::ChooseRunCards(copies) => {
            decision_tuple("choose_run_cards", &[inspect_string_list(copies)])
        }
        RunItemAction::SelectItemDeck(d) => {
            decision_tuple("select_item_deck", &[format_label(d.as_str())])
        }
        RunItemAction::RevealEncounterReward(k) => {
            decision_tuple("reveal_encounter_reward", &[format_label(k.as_str())])
        }
        RunItemAction::SkipEncounterReward(k) => {
            decision_tuple("skip_encounter_reward", &[format_label(k.as_str())])
        }
        RunItemAction::Shared(ca) => decision_from_combat_action(ca),
    }
}

fn decision_from_combat_action(action: &CombatAction) -> Value {
    match action {
        CombatAction::EndTurn => decision_atom("end_turn"),
        CombatAction::LockDie => decision_atom("lock_die"),
        CombatAction::UseMiracle => decision_atom("use_miracle"),
        CombatAction::FaceRow(r) => decision_tuple("face_row", &[r.to_string()]),
        CombatAction::Reaction(id) => decision_tuple("reaction", &[id.to_string()]),
        CombatAction::ChooseOption(i) => decision_tuple("choose_option", &[i.to_string()]),
        CombatAction::UsePotion(i) => decision_tuple("use_potion", &[i.to_string()]),
        CombatAction::DiscardPotion(i) => decision_tuple("discard_potion", &[i.to_string()]),
        CombatAction::ClaimPotionOffer(i) => decision_tuple("claim_potion_offer", &[i.to_string()]),
        CombatAction::SkipPotionOffer(i) => decision_tuple("skip_potion_offer", &[i.to_string()]),
        CombatAction::UseShiv(t) => decision_tuple("use_shiv", &[format_label(t)]),
        CombatAction::UseRelic(k) => decision_tuple("use_relic", &[format_label(k)]),
        CombatAction::ActivatePower(k) => decision_tuple("activate_power", &[format_label(k)]),
        CombatAction::ChoosePlayer(p) => decision_tuple("choose_player", &[format_label(p)]),
        CombatAction::Discard(c) => decision_tuple("discard", &[format_label(c)]),
        CombatAction::ChooseEnemy(ChooseEnemyTarget::Single(e)) => {
            decision_tuple("choose_enemy", &[format_label(e)])
        }
        CombatAction::ChooseEnemy(ChooseEnemyTarget::Optional(list)) => {
            decision_tuple("choose_enemy", &[inspect_string_list(list)])
        }
        CombatAction::ChooseCards(copies) => {
            decision_tuple("choose_cards", &[inspect_string_list(copies)])
        }
        CombatAction::ChooseScryDiscards(copies) => {
            decision_tuple("choose_scry_discards", &[inspect_string_list(copies)])
        }
        CombatAction::ChooseShivOverflow(copies) => {
            decision_tuple("choose_shiv_overflow", &[inspect_string_list(copies)])
        }
        CombatAction::DieControl {
            id: source,
            choice: value,
        } => {
            let val_str = match value {
                None => "nil".to_owned(),
                Some(v) => v.to_string(),
            };
            decision_tuple("die_control", &[format_label(source), val_str])
        }
        CombatAction::Play(play) => decision_tuple("play", &[format!("{play:?}")]),
    }
}

fn decision_from_run_action(action: &RunAction) -> Value {
    match action {
        RunAction::Recall => decision_atom("recall"),
        RunAction::ClaimSapphire => decision_atom("claim_sapphire"),
        RunAction::FinishRoom => decision_atom("finish_room"),
        RunAction::EndRun => decision_atom("end_run"),
        RunAction::AdvanceRegion => decision_atom("advance_region"),
        RunAction::Rest => decision_atom("rest"),
        RunAction::BeginCombat => decision_atom("begin_combat"),
        RunAction::OpenCombatItem => decision_atom("open_combat_item"),
        RunAction::ResumeCombatItem => decision_atom("resume_combat_item"),
        RunAction::FinishCombat => decision_atom("finish_combat"),
        RunAction::ActivateRelic(k) => decision_tuple("activate_relic", &[format_label(k)]),
        RunAction::Neow(k) => decision_tuple("neow", &[format_label(k)]),
        RunAction::EnterRoom(r) => decision_tuple("enter_room", &[format_label(r)]),
        RunAction::IgnorePath(relic, room) => {
            decision_tuple("ignore_path", &[format_label(relic), format_label(room)])
        }
        RunAction::Smith(c) => decision_tuple("smith", &[format_label(c)]),
        RunAction::Event(EventAction { key, payment: None }) => {
            decision_tuple("event", &[format_label(key)])
        }
        RunAction::Event(EventAction {
            key,
            payment: Some(pay),
        }) => decision_tuple("event", &[format_label(key), inspect_event_payment(pay)]),
        RunAction::Reward(RewardAction::DiscardForReward(i)) => {
            decision_tuple("discard_for_reward", &[i.to_string()])
        }
        RunAction::Reward(RewardAction::ClaimBonusPotion(i)) => {
            decision_tuple("claim_bonus_potion", &[i.to_string()])
        }
        RunAction::Reward(RewardAction::SkipBonusPotion(i)) => {
            decision_tuple("skip_bonus_potion", &[i.to_string()])
        }
        RunAction::Reward(RewardAction::RevealReward(k)) => {
            decision_tuple("reveal_reward", &[format_label(k.as_str())])
        }
        RunAction::Reward(RewardAction::SkipReward(k)) => {
            decision_tuple("skip_reward", &[format_label(k.as_str())])
        }
        RunAction::Reward(RewardAction::ClaimGoldReward) => {
            decision_tuple("claim_reward", &[format_label("gold")])
        }
        RunAction::Reward(RewardAction::ClaimReward(k, _)) => {
            decision_tuple("claim_reward", &[format_label(k.as_str())])
        }
        RunAction::Shop(s) => decision_from_shop_action(s),
        RunAction::Item(i) | RunAction::CombatItem(i) => decision_from_run_item_action(i),
        RunAction::Combat(c) => decision_from_combat_action(c),
    }
}

fn inspect_elixir_string(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    let mut count = 0usize;
    let mut truncated = false;
    for ch in s.chars() {
        if count >= 60 {
            truncated = true;
            break;
        }
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c => out.push(c),
        }
        count += 1;
    }
    out.push('"');
    if truncated {
        out.push_str(" <> ...");
    }
    out
}

fn inspect_string_list(items: &[String]) -> String {
    let mut parts = Vec::new();
    for (i, item) in items.iter().enumerate() {
        if i >= 8 {
            parts.push("...".to_owned());
            break;
        }
        parts.push(inspect_elixir_string(item));
    }
    format!("[{}]", parts.join(", "))
}

fn inspect_event_payment(payment: &EventPayment) -> String {
    match payment {
        EventPayment::Relic(key) => format!("{{:relic, {}}}", inspect_elixir_string(key)),
        EventPayment::Potion(idx) => format!("{{:potion, {idx}}}"),
        EventPayment::Card(copy) => format!("{{:card, {}}}", inspect_elixir_string(copy)),
    }
}

// ---------------------------------------------------------------------------
// Exact Erlang/Elixir Term Ordering for `RunAction` and `RunActionRef`
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Eq)]
enum ElixirTerm {
    Int(i64),
    Atom(String),
    Tuple(Vec<ElixirTerm>),
    List(Vec<ElixirTerm>),
    Str(String),
}

impl ElixirTerm {
    fn rank(&self) -> u8 {
        match self {
            Self::Int(_) => 0,
            Self::Atom(_) => 1,
            Self::Tuple(_) => 2,
            Self::List(_) => 3,
            Self::Str(_) => 4,
        }
    }

    fn atom(s: &str) -> Self {
        Self::Atom(s.to_owned())
    }

    fn str(s: &str) -> Self {
        Self::Str(s.to_owned())
    }

    fn int(v: usize) -> Self {
        Self::Int(v as i64)
    }

    fn tuple(items: Vec<ElixirTerm>) -> Self {
        Self::Tuple(items)
    }

    fn str_list(items: &[String]) -> Self {
        Self::List(items.iter().map(|s| Self::str(s)).collect())
    }
}

impl Ord for ElixirTerm {
    fn cmp(&self, other: &Self) -> Ordering {
        self.rank()
            .cmp(&other.rank())
            .then_with(|| match (self, other) {
                (Self::Int(a), Self::Int(b)) => a.cmp(b),
                (Self::Atom(a), Self::Atom(b)) => a.cmp(b),
                (Self::Tuple(a), Self::Tuple(b)) => a.len().cmp(&b.len()).then_with(|| a.cmp(b)),
                (Self::List(a), Self::List(b)) => a.cmp(b),
                (Self::Str(a), Self::Str(b)) => a.cmp(b),
                _ => Ordering::Equal,
            })
    }
}

impl PartialOrd for ElixirTerm {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

fn shop_action_elixir_term(action: &ShopAction) -> ElixirTerm {
    match action {
        ShopAction::CloseShop => ElixirTerm::atom("close_shop"),
        ShopAction::ReturnShopStock => ElixirTerm::atom("return_shop_stock"),
        ShopAction::ReturnShopItem(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("return_shop_item"),
            ElixirTerm::int(*i),
        ]),
        ShopAction::BuyShopItem(i) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("buy_shop_item"), ElixirTerm::int(*i)])
        }
        ShopAction::DiscardShopPotion(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("discard_shop_potion"),
            ElixirTerm::int(*i),
        ]),
        ShopAction::ShopRemove(c) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("shop_remove"), ElixirTerm::str(c)])
        }
    }
}

fn combat_action_elixir_term(action: &CombatAction) -> ElixirTerm {
    match action {
        CombatAction::EndTurn => ElixirTerm::atom("end_turn"),
        CombatAction::LockDie => ElixirTerm::atom("lock_die"),
        CombatAction::UseMiracle => ElixirTerm::atom("use_miracle"),
        CombatAction::FaceRow(r) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("face_row"), ElixirTerm::int(*r)])
        }
        CombatAction::Reaction(id) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("reaction"),
            ElixirTerm::Int(*id as i64),
        ]),
        CombatAction::ChooseOption(i) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("choose_option"), ElixirTerm::int(*i)])
        }
        CombatAction::UsePotion(i) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("use_potion"), ElixirTerm::int(*i)])
        }
        CombatAction::DiscardPotion(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("discard_potion"),
            ElixirTerm::int(*i),
        ]),
        CombatAction::ClaimPotionOffer(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("claim_potion_offer"),
            ElixirTerm::int(*i),
        ]),
        CombatAction::SkipPotionOffer(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("skip_potion_offer"),
            ElixirTerm::int(*i),
        ]),
        CombatAction::UseShiv(t) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("use_shiv"), ElixirTerm::str(t)])
        }
        CombatAction::UseRelic(k) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("use_relic"), ElixirTerm::str(k)])
        }
        CombatAction::ActivatePower(k) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("activate_power"), ElixirTerm::str(k)])
        }
        CombatAction::ChoosePlayer(p) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("choose_player"), ElixirTerm::str(p)])
        }
        CombatAction::Discard(c) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("discard"), ElixirTerm::str(c)])
        }
        CombatAction::ChooseEnemy(ChooseEnemyTarget::Single(e)) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("choose_enemy"), ElixirTerm::str(e)])
        }
        CombatAction::ChooseEnemy(ChooseEnemyTarget::Optional(list)) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_enemy"),
            ElixirTerm::str_list(list),
        ]),
        CombatAction::ChooseCards(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_cards"),
            ElixirTerm::str_list(c),
        ]),
        CombatAction::ChooseScryDiscards(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_scry_discards"),
            ElixirTerm::str_list(c),
        ]),
        CombatAction::ChooseShivOverflow(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_shiv_overflow"),
            ElixirTerm::str_list(c),
        ]),
        CombatAction::DieControl {
            id: source,
            choice: value,
        } => ElixirTerm::tuple(vec![
            ElixirTerm::atom("die_control"),
            ElixirTerm::str(source),
            match value {
                Some(v) => ElixirTerm::Int(*v),
                None => ElixirTerm::atom("nil"),
            },
        ]),
        CombatAction::Play(p) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("play"), ElixirTerm::str(&p.copy)])
        }
    }
}

fn run_item_action_elixir_term(action: &RunItemAction) -> ElixirTerm {
    match action {
        RunItemAction::ClaimGold => ElixirTerm::atom("claim_gold"),
        RunItemAction::SkipEncounterGold => ElixirTerm::atom("skip_encounter_gold"),
        RunItemAction::SkipRunReward => ElixirTerm::atom("skip_run_reward"),
        RunItemAction::BuyItem => ElixirTerm::atom("buy_item"),
        RunItemAction::SkipItemPurchase => ElixirTerm::atom("skip_item_purchase"),
        RunItemAction::LockEventDie => ElixirTerm::atom("lock_event_die"),
        RunItemAction::JumpRoom(r) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("jump_room"), ElixirTerm::str(r)])
        }
        RunItemAction::ClaimRunReward(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("claim_run_reward"),
            ElixirTerm::int(*i),
        ]),
        RunItemAction::ChooseRunCards(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_run_cards"),
            ElixirTerm::str_list(c),
        ]),
        RunItemAction::SelectItemDeck(d) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("select_item_deck"),
            ElixirTerm::atom(d.as_str()),
        ]),
        RunItemAction::RevealEncounterReward(k) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("reveal_encounter_reward"),
            ElixirTerm::atom(k.as_str()),
        ]),
        RunItemAction::SkipEncounterReward(k) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("skip_encounter_reward"),
            ElixirTerm::atom(k.as_str()),
        ]),
        RunItemAction::Shared(ca) => combat_action_elixir_term(ca),
    }
}

fn run_action_elixir_term(action: &RunAction) -> ElixirTerm {
    match action {
        RunAction::Recall => ElixirTerm::atom("recall"),
        RunAction::ClaimSapphire => ElixirTerm::atom("claim_sapphire"),
        RunAction::FinishRoom => ElixirTerm::atom("finish_room"),
        RunAction::EndRun => ElixirTerm::atom("end_run"),
        RunAction::AdvanceRegion => ElixirTerm::atom("advance_region"),
        RunAction::Rest => ElixirTerm::atom("rest"),
        RunAction::BeginCombat => ElixirTerm::atom("begin_combat"),
        RunAction::OpenCombatItem => ElixirTerm::atom("open_combat_item"),
        RunAction::ResumeCombatItem => ElixirTerm::atom("resume_combat_item"),
        RunAction::FinishCombat => ElixirTerm::atom("finish_combat"),
        RunAction::ActivateRelic(k) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("activate_relic"), ElixirTerm::str(k)])
        }
        RunAction::Neow(k) => ElixirTerm::tuple(vec![ElixirTerm::atom("neow"), ElixirTerm::str(k)]),
        RunAction::Event(EventAction { key, payment: None }) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("event"), ElixirTerm::str(key)])
        }
        RunAction::Event(EventAction {
            key,
            payment: Some(p),
        }) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("event"),
            ElixirTerm::str(key),
            match p {
                EventPayment::Relic(k) => {
                    ElixirTerm::tuple(vec![ElixirTerm::atom("relic"), ElixirTerm::str(k)])
                }
                EventPayment::Potion(i) => {
                    ElixirTerm::tuple(vec![ElixirTerm::atom("potion"), ElixirTerm::int(*i)])
                }
                EventPayment::Card(c) => {
                    ElixirTerm::tuple(vec![ElixirTerm::atom("card"), ElixirTerm::str(c)])
                }
            },
        ]),
        RunAction::Shop(s) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("shop"), shop_action_elixir_term(s)])
        }
        RunAction::Item(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("item"),
            run_item_action_elixir_term(i),
        ]),
        RunAction::Reward(r) => match r {
            RewardAction::RevealReward(k) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("reveal_reward"),
                ElixirTerm::atom(k.as_str()),
            ]),
            RewardAction::SkipReward(k) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("skip_reward"),
                ElixirTerm::atom(k.as_str()),
            ]),
            RewardAction::ClaimGoldReward => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom("gold"),
            ]),
            RewardAction::ClaimReward(k, RewardClaim::Take) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                ElixirTerm::atom("take"),
            ]),
            RewardAction::ClaimReward(k, RewardClaim::Item(ia)) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                run_item_action_elixir_term(ia),
            ]),
            RewardAction::DiscardForReward(i) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("discard_for_reward"),
                ElixirTerm::int(*i),
            ]),
            RewardAction::ClaimBonusPotion(i) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_bonus_potion"),
                ElixirTerm::int(*i),
            ]),
            RewardAction::SkipBonusPotion(i) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("skip_bonus_potion"),
                ElixirTerm::int(*i),
            ]),
        },
        RunAction::EnterRoom(r) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("enter_room"), ElixirTerm::str(r)])
        }
        RunAction::IgnorePath(relic, room) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("ignore_path"),
            ElixirTerm::str(relic),
            ElixirTerm::str(room),
        ]),
        RunAction::Smith(c) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("smith"), ElixirTerm::str(c)])
        }
        RunAction::Combat(ca) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("combat"),
            combat_action_elixir_term(ca),
        ]),
        RunAction::CombatItem(ia) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("combat_item"),
            run_item_action_elixir_term(ia),
        ]),
    }
}

fn run_item_action_ref_elixir_term(action: &RunItemActionRef) -> ElixirTerm {
    match action {
        RunItemActionRef::DieControl { slot, value } => ElixirTerm::tuple(vec![
            ElixirTerm::atom("die_control"),
            ElixirTerm::int(*slot),
            match value {
                Some(v) => ElixirTerm::Int(*v),
                None => ElixirTerm::atom("nil"),
            },
        ]),
        RunItemActionRef::ChooseRunCards(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_run_cards"),
            ElixirTerm::str_list(c),
        ]),
        RunItemActionRef::Item(ia) => run_item_action_elixir_term(ia),
    }
}

fn combat_action_ref_elixir_term(action: &CombatActionRef) -> ElixirTerm {
    match action {
        CombatActionRef::EndTurn => ElixirTerm::atom("end_turn"),
        CombatActionRef::LockDie => ElixirTerm::atom("lock_die"),
        CombatActionRef::UseMiracle => ElixirTerm::atom("use_miracle"),
        CombatActionRef::ActivatePower(s) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("activate_power"),
            ElixirTerm::int(*s),
        ]),
        CombatActionRef::ChooseOption(i) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("choose_option"), ElixirTerm::int(*i)])
        }
        CombatActionRef::ClaimPotionOffer(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("claim_potion_offer"),
            ElixirTerm::int(*i),
        ]),
        CombatActionRef::DiscardPotion(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("discard_potion"),
            ElixirTerm::int(*i),
        ]),
        CombatActionRef::FaceRow(r) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("face_row"), ElixirTerm::int(*r)])
        }
        CombatActionRef::Reaction(i) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("reaction"), ElixirTerm::int(*i)])
        }
        CombatActionRef::SkipPotionOffer(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("skip_potion_offer"),
            ElixirTerm::int(*i),
        ]),
        CombatActionRef::UsePotion(i) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("use_potion"), ElixirTerm::int(*i)])
        }
        CombatActionRef::UseRelic(s) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("use_relic"), ElixirTerm::int(*s)])
        }
        CombatActionRef::ChooseCards(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_cards"),
            ElixirTerm::str_list(c),
        ]),
        CombatActionRef::ChooseScryDiscards(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_scry_discards"),
            ElixirTerm::str_list(c),
        ]),
        CombatActionRef::ChooseShivOverflow(c) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_shiv_overflow"),
            ElixirTerm::str_list(c),
        ]),
        CombatActionRef::ChooseEnemy(ChooseEnemyTarget::Single(e)) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("choose_enemy"), ElixirTerm::str(e)])
        }
        CombatActionRef::ChooseEnemy(ChooseEnemyTarget::Optional(list)) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("choose_enemy"),
            ElixirTerm::str_list(list),
        ]),
        CombatActionRef::ChoosePlayer(p) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("choose_player"), ElixirTerm::str(p)])
        }
        CombatActionRef::Discard(c) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("discard"), ElixirTerm::str(c)])
        }
        CombatActionRef::UseShiv(t) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("use_shiv"), ElixirTerm::str(t)])
        }
        CombatActionRef::DieControl { slot, value } => ElixirTerm::tuple(vec![
            ElixirTerm::atom("die_control"),
            ElixirTerm::int(*slot),
            match value {
                Some(v) => ElixirTerm::Int(*v),
                None => ElixirTerm::atom("nil"),
            },
        ]),
        CombatActionRef::Play(p) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("play"), ElixirTerm::str(&p.copy)])
        }
    }
}

fn run_action_ref_elixir_term(action: &RunActionRef) -> ElixirTerm {
    match action {
        RunActionRef::Recall => ElixirTerm::atom("recall"),
        RunActionRef::ClaimSapphire => ElixirTerm::atom("claim_sapphire"),
        RunActionRef::FinishRoom => ElixirTerm::atom("finish_room"),
        RunActionRef::EndRun => ElixirTerm::atom("end_run"),
        RunActionRef::AdvanceRegion => ElixirTerm::atom("advance_region"),
        RunActionRef::Rest => ElixirTerm::atom("rest"),
        RunActionRef::BeginCombat => ElixirTerm::atom("begin_combat"),
        RunActionRef::OpenCombatItem => ElixirTerm::atom("open_combat_item"),
        RunActionRef::ResumeCombatItem => ElixirTerm::atom("resume_combat_item"),
        RunActionRef::FinishCombat => ElixirTerm::atom("finish_combat"),
        RunActionRef::ActivateRelic(slot) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("activate_relic"),
            ElixirTerm::int(*slot),
        ]),
        RunActionRef::Neow(slot) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("neow"), ElixirTerm::int(*slot)])
        }
        RunActionRef::Event {
            slot,
            payment: None,
        } => ElixirTerm::tuple(vec![ElixirTerm::atom("event"), ElixirTerm::int(*slot)]),
        RunActionRef::Event {
            slot,
            payment: Some(p),
        } => ElixirTerm::tuple(vec![
            ElixirTerm::atom("event"),
            ElixirTerm::int(*slot),
            match p {
                EventPaymentRef::Relic(rslot) => {
                    ElixirTerm::tuple(vec![ElixirTerm::atom("relic"), ElixirTerm::int(*rslot)])
                }
                EventPaymentRef::Potion(idx) => {
                    ElixirTerm::tuple(vec![ElixirTerm::atom("potion"), ElixirTerm::int(*idx)])
                }
                EventPaymentRef::Card(copy) => {
                    ElixirTerm::tuple(vec![ElixirTerm::atom("card"), ElixirTerm::str(copy)])
                }
            },
        ]),
        RunActionRef::Shop(s) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("shop"), shop_action_elixir_term(s)])
        }
        RunActionRef::Item(i) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("item"),
            run_item_action_ref_elixir_term(i),
        ]),
        RunActionRef::Reward(r) => match r {
            RewardActionRef::RevealReward(k) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("reveal_reward"),
                ElixirTerm::atom(k.as_str()),
            ]),
            RewardActionRef::SkipReward(k) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("skip_reward"),
                ElixirTerm::atom(k.as_str()),
            ]),
            RewardActionRef::ClaimGoldReward => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom("gold"),
            ]),
            RewardActionRef::ClaimRewardTake(k) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                ElixirTerm::atom("take"),
            ]),
            RewardActionRef::ClaimRewardItem(k, ia) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                run_item_action_ref_elixir_term(ia),
            ]),
            RewardActionRef::DiscardForReward(i) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("discard_for_reward"),
                ElixirTerm::int(*i),
            ]),
            RewardActionRef::ClaimBonusPotion(i) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("claim_bonus_potion"),
                ElixirTerm::int(*i),
            ]),
            RewardActionRef::SkipBonusPotion(i) => ElixirTerm::tuple(vec![
                ElixirTerm::atom("skip_bonus_potion"),
                ElixirTerm::int(*i),
            ]),
        },
        RunActionRef::EnterRoom(r) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("enter_room"), ElixirTerm::str(r)])
        }
        RunActionRef::IgnorePath(slot, room) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("ignore_path"),
            ElixirTerm::int(*slot),
            ElixirTerm::str(room),
        ]),
        RunActionRef::Smith(c) => {
            ElixirTerm::tuple(vec![ElixirTerm::atom("smith"), ElixirTerm::str(c)])
        }
        RunActionRef::Combat(ca) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("combat"),
            combat_action_ref_elixir_term(ca),
        ]),
        RunActionRef::CombatItemCombat(ca) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("combat_item"),
            combat_action_ref_elixir_term(ca),
        ]),
        RunActionRef::CombatItemRun(ia) => ElixirTerm::tuple(vec![
            ElixirTerm::atom("combat_item"),
            run_item_action_ref_elixir_term(ia),
        ]),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::campaign_self_play::{play_campaign, CampaignConfig};
    use crate::nn::{expected_weight_count, CampaignModel, ModelConfig, Stw2Model};
    use crate::tensor::{strategic_vocab, tactical_vocab};

    #[test]
    fn playback_honors_capped_max_decisions_from_recorded_summary() {
        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        let cat = Arc::new(BoardGameCatalog::from_json(&raw).expect("parse catalog"));

        let s_vocab = strategic_vocab().vocab_size();
        let t_vocab = tactical_vocab().vocab_size();
        let strategic = Stw2Model::from_weights(
            ModelConfig {
                width: 16,
                heads: 2,
                layers: 1,
                vocab_size: s_vocab,
                adam_step: 0,
            },
            &vec![0.0; expected_weight_count(16, 1, s_vocab)],
        )
        .unwrap();
        let tactical = Stw2Model::from_weights(
            ModelConfig {
                width: 16,
                heads: 2,
                layers: 1,
                vocab_size: t_vocab,
                adam_step: 0,
            },
            &vec![0.0; expected_weight_count(16, 1, t_vocab)],
        )
        .unwrap();
        let model = CampaignModel {
            strategic,
            tactical,
        };

        let cfg = CampaignConfig {
            character: CharacterSelection::Ironclad,
            ascension: 0,
            simulations: 1,
            max_decisions: Some(1),
            ..CampaignConfig::new(101)
        };
        let output = play_campaign(Arc::clone(&cat), &model, &cfg).expect("capped campaign");
        assert_eq!(output.summary.decisions, 1);
        assert_eq!(output.summary.truncated, 1);

        let raw_json: Value = serde_json::from_str(&output.raw_episode_json).unwrap();
        let strategic_indices: Vec<usize> = serde_json::from_value(raw_json[2].clone()).unwrap();
        let combat_lists: Vec<Vec<usize>> = raw_json[3]
            .as_array()
            .unwrap()
            .iter()
            .map(|c| serde_json::from_value(c["selected"].clone()).unwrap())
            .collect();
        let summary_val = output.summary.to_json_value();

        let trace = campaign_playback(
            cat,
            101,
            CharacterSelection::Ironclad,
            0,
            &strategic_indices,
            &combat_lists,
            Some(&summary_val),
        )
        .expect("capped playback should succeed");
        assert_eq!(trace["summary"]["decisions"], 1);
        assert_eq!(trace["summary"]["outcome"], "capped");
    }

    #[test]
    fn trace_replay_commits_non_reroll_combat_die_control_matching_runner() {
        use crate::campaign_self_play::default_potion_pool;
        use crate::policy::{PolicyMode, PolicySelection};
        use crate::position::ActionPreview;
        use crate::rng::Rng;
        use crate::run::{BoardGameOptions, Run};
        use crate::run_decks::Character;
        use crate::runner::{run_campaign_loop, CampaignDriver, RunnerConfig, StrategicFrame};
        use crate::search::{SearchConfig, SearchGuideOutput};

        struct PreferDieControlDriver {
            saw_die_modify: bool,
        }

        impl CampaignDriver for PreferDieControlDriver {
            type StrategicRecord = ();
            type TacticalRecord = ();

            fn choose_strategic(
                &mut self,
                frame: &StrategicFrame,
                _mode: PolicyMode,
                _rng: &mut Rng,
                collect: bool,
            ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
                let idx = frame
                    .engine_actions
                    .iter()
                    .position(|a| matches!(a, RunAction::EnterRoom(_)))
                    .unwrap_or(0);
                Ok((
                    PolicySelection {
                        index: idx,
                        probability: 1.0,
                    },
                    collect.then_some(()),
                ))
            }

            fn predict_tactical(
                &mut self,
                frame: &crate::position::PositionFrame,
            ) -> Result<SearchGuideOutput, String> {
                let n = frame.actions.len().max(1);
                Ok(SearchGuideOutput {
                    policy: vec![1.0 / (n as f64); frame.actions.len()],
                    value: [0.5, 0.5],
                })
            }

            fn record_tactical(
                &mut self,
                _frame: &crate::position::PositionFrame,
            ) -> Result<Self::TacticalRecord, String> {
                Ok(())
            }

            fn predict_tactical_direct(
                &mut self,
                combat: &Combat,
                actions: &[CombatActionRef],
                _previews: &[ActionPreview],
                _cache: &StaticObservationCache,
            ) -> Result<SearchGuideOutput, String> {
                if combat.phase == CombatPhase::DieModify {
                    self.saw_die_modify = true;
                    let mut policy = vec![1e-4; actions.len()];
                    if let Some(idx) = actions
                        .iter()
                        .position(|a| matches!(a, CombatActionRef::DieControl { .. }))
                    {
                        policy[idx] = 0.99;
                    }
                    let sum: f64 = policy.iter().sum();
                    for p in &mut policy {
                        *p /= sum;
                    }
                    return Ok(SearchGuideOutput {
                        policy,
                        value: [0.5, 0.5],
                    });
                }
                let n = actions.len().max(1);
                Ok(SearchGuideOutput {
                    policy: vec![1.0 / (n as f64); actions.len()],
                    value: [0.5, 0.5],
                })
            }

            fn record_tactical_direct(
                &mut self,
                _combat: &Combat,
                _actions: &[CombatActionRef],
                _previews: &[ActionPreview],
                _cache: &StaticObservationCache,
            ) -> Result<Self::TacticalRecord, String> {
                Ok(())
            }
        }

        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        let cat = Arc::new(BoardGameCatalog::from_json(&raw).expect("parse catalog"));
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();

        let mut run = Run::board_game_seeded(
            Arc::clone(&cat),
            Character::Ironclad,
            BoardGameOptions {
                seed: 101,
                ascension: 0,
                ..Default::default()
            },
        )
        .unwrap();
        for _ in 0..10 {
            if run.items.settled() {
                break;
            }
            let legal = run.legal_actions().unwrap();
            run = run.step(&legal[0]).unwrap();
        }
        run.items
            .equip(cat.relics["BGTheAbacus"].clone(), None)
            .unwrap();

        let initial_run = run.clone();
        let mut driver = PreferDieControlDriver {
            saw_die_modify: false,
        };
        let cfg = RunnerConfig {
            limit: 40,
            combat_limit: COMBAT_LIMIT,
            evaluation: true,
            collect: true,
            search: SearchConfig {
                simulations: 4,
                depth: 12,
                ..SearchConfig::default()
            },
            potion_pool: Some(default_potion_pool(&cat).unwrap()),
        };

        let result = run_campaign_loop(run, Rng::new(7), &mut driver, &cfg).unwrap();
        assert!(driver.saw_die_modify);

        let strategic_indices: Vec<usize> = match &result.capped_strategic {
            Some(indices) => indices.clone(),
            None => result.strategic.iter().map(|d| d.selected).collect(),
        };
        let mut combat_lists: Vec<Vec<usize>> = result
            .combats
            .iter()
            .map(|c| c.decisions.iter().map(|d| d.selected).collect())
            .collect();
        if let Some(pending) = &result.pending_combat {
            combat_lists.push(pending.clone());
        }

        let replayed = replay_actions(
            initial_run,
            &strategic_indices,
            &combat_lists,
            cfg.limit,
            cfg.combat_limit,
            cache,
        )
        .expect("trace replay should match runner with committed combat die controls");
        assert_eq!(replayed.steps, result.steps);
        assert_eq!(replayed.final_run.phase, result.final_run.phase);
        assert_eq!(replayed.final_run.floor, result.final_run.floor);
        assert_eq!(
            replayed.final_run.combat.as_ref().map(|c| c.phase),
            result.final_run.combat.as_ref().map(|c| c.phase)
        );
        assert_eq!(
            replayed.final_run.combat.as_ref().map(|c| &c.state.die),
            result.final_run.combat.as_ref().map(|c| &c.state.die)
        );
    }
}
