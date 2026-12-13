//! Tactical and Strategic ML training/evaluation/export runners over `spire_core`,
//! backing the native Elixir `spire_nif` bridge (`ml/`).

use std::collections::BTreeMap;
use std::sync::Arc;

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::ast::{HitTargets, Program, Quantity, Rule, StructTag, Target};
use crate::baseline;
use crate::belief::KnownDeck;
use crate::campaign_self_play::default_potion_pool;
use crate::catalog::{
    BoardGameCatalog, Card, Catalog, EnemyDefinition, EnemyMove, EnemyPattern, Relic,
};
use crate::codec;
use crate::combat::CombatOptions;
use crate::enemies::{EncounterOps, EnemyPoolOps};
use crate::experience;
use crate::features::{
    prepare_combat_fast_frame, prepare_combat_frame_direct, prepare_position_frame,
};
use crate::model_observation::{
    engine_combat_action_with_cache, CombatActionRef, StaticObservationCache,
};
use crate::nn::{FastInferenceContext, Stw2Model};
use crate::policy::{self, PolicyMode, PolicySelection};
use crate::position::{self, ActionPreview, FrameOptions, PositionFrame, PositionOutcome};
use crate::rng::Rng;
use crate::rollout::{campaign_case, CharacterSelection, CharacterStarter};
use crate::run::{BoardGameOptions, Run, RunAction, RunPhase};
use crate::run_decks::Character;
use crate::run_encounter_deck::RunEncounterDeck;
use crate::run_features::prepare_run_frame;
use crate::run_items::{RunItemAction, RunItems, RunItemsOptions};
use crate::run_map::{ActRegion, RoomKind, RunMap, RunMapRoom};
use crate::run_rewards::{RewardAction, RewardClaim, RewardKind};
use crate::runner::{
    run_campaign_loop, CampaignDriver, CampaignRunResult, RunnerConfig, StrategicFrame,
    TacticalDecisionRecord,
};
use crate::search::{self, SearchConfig, SearchGuideOutput};
use crate::state::{State, Zones};
use crate::tensor::{strategic_vocab, tactical_vocab, PreparedFrame};
use crate::types::{Actor, ActorRole, Combat, CombatPhase, Die, OrbBoard};

const PLAYER_ID: &str = "player";

const LETHAL_DRAW_STARTER: [&str; 10] = [
    "BGStrike_R",
    "BGStrike_R",
    "BGStrike_R",
    "BGStrike_R",
    "BGStrike_R",
    "BGDefend_R",
    "BGDefend_R",
    "BGDefend_R",
    "BGDefend_R",
    "BGBash",
];

const DRAFT_PICKS: [(Character, [&str; 3]); 4] = [
    (
        Character::Ironclad,
        ["BGIron Wave", "BGUppercut+", "BGShrug It Off"],
    ),
    (
        Character::Silent,
        ["BGBladeDance", "BGDeadlyPoison", "BGAcrobatics"],
    ),
    (
        Character::Defect,
        ["BGColdSnap", "BGBallLightning", "BGCoolheaded"],
    ),
    (
        Character::Watcher,
        ["BGThirdEye", "BGProtect", "BGEmptyFist"],
    ),
];

const EXPORT_STRATEGIC_CARDS: [&str; 10] = [
    "BGInflame+",
    "BGDemon Form+",
    "BGTwin Strike+",
    "BGTwin Strike+",
    "BGUppercut+",
    "BGUppercut+",
    "BGWhirlwind+",
    "BGImpervious+",
    "BGShrug It Off+",
    "BGShrug It Off+",
];

const EXPORT_STRATEGIC_KINDS: [&str; 6] = ["neow", "path", "reward", "campfire", "shop", "event"];

/// Tactical benchmark suite selector matching `SpireML.Tactical.Benchmark`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TacticalSuite {
    Lethal,
    Tradeoff,
    ActOne,
}

impl TacticalSuite {
    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "lethal" => Ok(Self::Lethal),
            "tradeoff" => Ok(Self::Tradeoff),
            "act_one" => Ok(Self::ActOne),
            other => Err(format!("unknown tactical suite: {other}")),
        }
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Lethal => "lethal",
            Self::Tradeoff => "tradeoff",
            Self::ActOne => "act_one",
        }
    }
}

/// Constructed tactical benchmark or training combat case.
#[derive(Debug, Clone)]
pub struct TacticalCase {
    pub suite: TacticalSuite,
    pub character: Option<Character>,
    pub variant: String,
    pub seed: i64,
    pub combat: Combat,
    pub rng: Rng,
    pub deck: Vec<String>,
    pub max_loss: i64,
    pub min_damage: i64,
}

/// Result of collecting one standalone tactical self-play combat episode.
#[derive(Debug, Clone)]
pub enum TacticalEpisodeResult {
    Completed {
        decisions: Vec<TacticalDecisionRecord<PreparedFrame>>,
        outcome: PositionOutcome,
    },
    Truncated {
        selected: Vec<usize>,
        outcome: PositionOutcome,
    },
}

/// Policy used for tactical benchmark evaluation.
pub enum TacticalEvalPolicy<'a> {
    Random,
    Greedy,
    DirectPolicy(&'a Stw2Model),
    Mcts {
        model: &'a Stw2Model,
        search: SearchConfig,
    },
}

/// Single-case tactical evaluation outcome matching `SpireML.Tactical.Benchmark.play/3`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TacticalEvalRow {
    pub suite: TacticalSuite,
    pub character: Option<Character>,
    pub variant: String,
    pub seed: i64,
    pub won: bool,
    pub hp: i64,
    pub hp_fraction: f64,
    pub utility: f64,
    pub hp_lost: i64,
    pub damage: i64,
    pub success: bool,
    pub truncated: bool,
}

/// One of the 4-character tactical parity export frames (`SpireML.Export`).
#[derive(Debug, Clone)]
pub struct TacticalExportFrame {
    pub character: Character,
    pub encounter: String,
    pub seed: i64,
    pub search_seed: u64,
    pub initial_combat_json: String,
    pub combat_json: String,
    pub deck: Vec<String>,
    pub actions_json: Vec<String>,
    pub prepared: PreparedFrame,
}

/// One of the 6 strategic parity export frames (`mix spire.export_strategic`).
#[derive(Debug, Clone)]
pub struct StrategicExportFrame {
    pub kind: String,
    pub act: ActRegion,
    pub run_json: String,
    pub actions_debug: Vec<String>,
    pub compact_json: Value,
    pub prepared: PreparedFrame,
}

/// Strategic policy selector for `strategic_play_episode`.
pub enum StrategicPolicy<'a> {
    Random,
    Heuristic,
    Model {
        model: &'a Stw2Model,
        mode: PolicyMode,
    },
}

/// Custom room specification for `RunRecipe::Custom`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CustomActMap {
    pub rooms: Vec<(String, i64, RoomKind)>,
    pub paths: Vec<(String, String)>,
    pub start: String,
}

/// Run construction recipe supporting both standard 4-character campaigns and
/// custom `SpireML.Scenario` run recipes (`mode: "run"`).
#[derive(Debug, Clone)]
pub enum RunRecipe {
    BoardGame {
        character: CharacterSelection,
        ascension: u8,
        act_four_unlocked: bool,
    },
    Custom {
        character: Character,
        cards: Vec<String>,
        copies: usize,
        ascension: u8,
        act_four_unlocked: bool,
        acts: Option<BTreeMap<ActRegion, CustomActMap>>,
        player_hp: Option<(i64, i64)>,
    },
}

/// Builds all cases for `suite` across `seeds`, matching `SpireML.Tactical.Benchmark.cases/2`.
pub fn tactical_cases(
    catalog: &BoardGameCatalog,
    suite: TacticalSuite,
    seeds: &[i64],
) -> Result<Vec<TacticalCase>, String> {
    match suite {
        TacticalSuite::Lethal | TacticalSuite::Tradeoff => {
            let mut out = Vec::with_capacity(seeds.len() * 2);
            for &seed in seeds {
                for variant in [0usize, 1usize] {
                    out.push(build_tactical_puzzle(catalog, suite, variant, seed)?);
                }
            }
            Ok(out)
        }
        TacticalSuite::ActOne => {
            let (pools, _) = RunEncounterDeck::deal(catalog, ActRegion::Exordium, 0, Rng::new(0))?;
            let mut first = pools.first;
            first.sort();
            let mut elites = pools.elite;
            elites.sort();

            let mut out = Vec::new();
            for (character, picks) in DRAFT_PICKS {
                let starter = CharacterStarter::for_character(character);
                let mut drafted_cards = starter.cards[1..].to_vec();
                drafted_cards.extend(picks.iter().map(|s| (*s).to_owned()));

                for (encounters, cards) in [(&first, &starter.cards), (&elites, &drafted_cards)] {
                    for encounter in encounters {
                        for &seed in seeds {
                            let (combat, rng) = build_combat_scenario(
                                catalog,
                                character,
                                cards,
                                &starter.relics,
                                starter.max_hp,
                                encounter,
                                seed,
                            )?;
                            let deck = sorted_deck_copies(&combat);
                            out.push(TacticalCase {
                                suite: TacticalSuite::ActOne,
                                character: Some(character),
                                variant: encounter.clone(),
                                seed,
                                combat,
                                rng,
                                deck,
                                max_loss: 0,
                                min_damage: 0,
                            });
                        }
                    }
                }
            }
            Ok(out)
        }
    }
}

/// Builds a standalone combat scenario matching `SpireML.Scenario.build/2` (`start: "setup"`).
pub fn build_combat_scenario(
    catalog: &BoardGameCatalog,
    character: Character,
    card_keys: &[String],
    relic_keys: &[String],
    max_hp: i64,
    encounter_key: &str,
    seed: i64,
) -> Result<(Combat, Rng), String> {
    if max_hp < 1 {
        return Err("combat max_hp must be a positive integer".to_owned());
    }
    let mut seed_rng = Rng::new(seed);
    let scenario_seed = seed_rng.next53() as i64;
    let engine_seed = seed_rng.next53() as i64;
    let policy_seed = seed_rng.next53() as i64;

    let mut scenario_rng = Rng::new(scenario_seed);
    for _ in 0..9 {
        let _ = scenario_rng.random();
    }

    let lineup = RunEncounterDeck::fetch_encounter(catalog, encounter_key, 0)?;
    let mut enemy_pools = BTreeMap::new();
    let mut members: Vec<(EnemyDefinition, usize)> = Vec::with_capacity(lineup.slots.len());
    for slot in &lineup.slots {
        let (monster_key, row, pool_key) = &slot.items;
        let resolved_key = match pool_key {
            None => monster_key.clone(),
            Some(pk) => {
                let pool = catalog
                    .enemy_pools
                    .get(pk)
                    .ok_or_else(|| format!("unknown enemy pool: {pk}"))?;
                let (drawn, next_rng) =
                    EnemyPoolOps::draw(pk, &pool.variants, &mut enemy_pools, scenario_rng)?;
                scenario_rng = next_rng;
                drawn
            }
        };
        let def = catalog
            .monster(&resolved_key)
            .ok_or_else(|| format!("unknown monster definition: {resolved_key}"))?
            .clone();
        let row_idx = usize::try_from(*row).map_err(|_| "invalid enemy row".to_owned())?;
        members.push((def, row_idx));
    }

    let boss_indices: Vec<usize> = lineup
        .bosses
        .iter()
        .map(|&idx| usize::try_from(idx).map_err(|_| "invalid boss index".to_owned()))
        .collect::<Result<Vec<_>, _>>()?;

    let (card_catalog, mut deck) = build_physical_deck(catalog, card_keys, 1)?;
    scenario_rng.shuffle(&mut deck);

    let mut relics: Vec<Relic> = Vec::with_capacity(relic_keys.len());
    for key in relic_keys {
        let relic = catalog
            .relic(key)
            .ok_or_else(|| format!("unknown relic: {key}"))?
            .clone();
        relics.push(relic);
    }

    let mut player = Actor::new(ActorRole::Player, max_hp, max_hp)?;
    if character == Character::Defect {
        player.orb_board = Some(OrbBoard::Defect);
        player.orb_slots = OrbBoard::Defect.initial_slots();
    }

    let mut actors = BTreeMap::new();
    actors.insert(PLAYER_ID.to_owned(), player);
    let mut state = State::new(actors, engine_seed)?;
    let mut zones = Zones::new();
    zones.draw = deck;
    state.put_zones(PLAYER_ID, zones)?;

    let prepared = EncounterOps::prepare(
        state,
        PLAYER_ID,
        &members,
        &boss_indices,
        Some(lineup.reward.clone()),
        0,
    )?;

    let combat = Combat::new(
        prepared.state,
        card_catalog,
        prepared.player,
        prepared.enemy_order,
        prepared.enemy_rules,
        CombatOptions {
            relics,
            encounter_reward: prepared.encounter_reward,
            ..CombatOptions::default()
        },
    )?;

    let (started, _trace) = combat.start()?;
    Ok((started, Rng::new(policy_seed)))
}

fn build_tactical_puzzle(
    catalog: &BoardGameCatalog,
    suite: TacticalSuite,
    variant: usize,
    seed: i64,
) -> Result<TacticalCase, String> {
    let (attacks, enemy_hp, energy, base_threat, min_damage): (&[&str], i64, i64, i64, i64) =
        match (suite, variant) {
            (TacticalSuite::Lethal, 0) => (&["BGStrike_R", "BGStrike_R", "BGStrike_R"], 3, 3, 0, 0),
            (TacticalSuite::Lethal, 1) => (&["BGBash", "BGStrike_R"], 3, 3, 0, 0),
            (TacticalSuite::Tradeoff, 0) => (&["BGStrike_R+", "BGStrike_R"], 7, 2, 1, 2),
            (TacticalSuite::Tradeoff, 1) => (&["BGStrike_R+", "BGStrike_R"], 7, 2, 0, 3),
            _ => return Err(format!("invalid tactical puzzle variant: {variant}")),
        };

    let mut rng = Rng::new(seed);
    let engine_seed = rng.next53() as i64;

    let mut hand_keys: Vec<String> = attacks.iter().map(|s| (*s).to_owned()).collect();
    hand_keys.push("BGDefend_R+".to_owned());
    let hand_len = hand_keys.len();

    let mut all_keys = hand_keys;
    all_keys.extend(LETHAL_DRAW_STARTER.iter().map(|s| (*s).to_owned()));

    let mut definitions: BTreeMap<String, Card> = BTreeMap::new();
    let mut copies: BTreeMap<String, String> = BTreeMap::new();
    let mut copy_ids: Vec<String> = Vec::with_capacity(all_keys.len());
    for (idx, key) in all_keys.iter().enumerate() {
        let card = catalog
            .card(key)
            .ok_or_else(|| format!("unknown card: {key}"))?;
        definitions
            .entry(card.key.clone())
            .or_insert_with(|| card.clone());
        let id = format!("copy/{idx}");
        copies.insert(id.clone(), card.key.clone());
        copy_ids.push(id);
    }

    let mut draw = copy_ids.split_off(hand_len);
    let mut hand = copy_ids;
    rng.shuffle(&mut hand);
    rng.shuffle(&mut draw);

    let card_catalog = Catalog::new(definitions.into_values().collect(), copies)?;

    let (player_hp, threat) = if suite == TacticalSuite::Lethal {
        (2 + (seed % 4), 2 + (seed % 5))
    } else {
        (8, base_threat)
    };

    let mut player = Actor::new(ActorRole::Player, player_hp, 12)?;
    player.energy = energy;
    let enemy = Actor::new(ActorRole::Enemy, enemy_hp, enemy_hp)?;

    let mut actors = BTreeMap::new();
    actors.insert(PLAYER_ID.to_owned(), player);
    actors.insert("enemy".to_owned(), enemy);

    let mut state = State::new(actors, engine_seed)?;
    let mut zones = Zones::new();
    zones.hand = hand;
    zones.draw = draw;
    state.put_zones(PLAYER_ID, zones)?;
    state.die = Die {
        face: Some(1),
        initial: Some(1),
        locked: true,
        pending: None,
    };

    let body = if threat == 0 {
        Rule::empty_sequence()
    } else {
        Rule::Program(Program::Hits {
            source: Target::Id("enemy".to_owned()),
            targets: HitTargets::Targets(vec![Target::Id(PLAYER_ID.to_owned())]),
            amounts: vec![Quantity::literal("damage", threat)],
            count: Quantity::literal("count", 1),
            kind: "ordinary".to_owned(),
        })
    };

    let pattern = EnemyPattern {
        struct_tag: StructTag::default(),
        script: vec![EnemyMove {
            struct_tag: StructTag::default(),
            body: Box::new(body),
            next_index: None,
            facing: None,
            sleep_until: None,
            faces: Vec::new(),
            intent: Box::new(Rule::empty_sequence()),
            branches: Vec::new(),
            acts_last: false,
        }],
        die_moves: Vec::new(),
        loop_start: Some(0),
        setup: Box::new(Rule::empty_sequence()),
    };

    let mut enemy_rules = BTreeMap::new();
    enemy_rules.insert("enemy".to_owned(), pattern);

    let combat = Combat::new(
        state,
        card_catalog,
        PLAYER_ID.to_owned(),
        vec!["enemy".to_owned()],
        enemy_rules,
        CombatOptions {
            phase: Some(CombatPhase::Play),
            turn: Some(1),
            ..CombatOptions::default()
        },
    )?;

    let deck = sorted_deck_copies(&combat);
    Ok(TacticalCase {
        suite,
        character: None,
        variant: variant.to_string(),
        seed,
        combat,
        rng,
        deck,
        max_loss: 0,
        min_damage,
    })
}

/// Collects a standalone tactical self-play combat episode matching `SpireML.Tactical.Trajectory.collect/4`.
pub fn tactical_collect_episode(
    catalog: &BoardGameCatalog,
    test_case: &TacticalCase,
    model: &Stw2Model,
    search: &SearchConfig,
    limit: usize,
    evaluation: bool,
) -> Result<TacticalEpisodeResult, String> {
    let _ = StaticObservationCache::init_global(catalog)?;
    let empty_cache = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty_cache);

    let known = KnownDeck::new(test_case.deck.iter().cloned().collect());
    let mut combat = test_case.combat.clone();
    let mut rng = test_case.rng;
    let mut left = limit;
    let mut search_cfg = *search;
    search_cfg.dirichlet_noise = !evaluation;

    let mut pending: Vec<(PreparedFrame, Vec<f64>, usize)> = Vec::new();

    loop {
        if position::is_terminal(&combat) {
            let outcome = position::outcome(&combat)?;
            let value = [if outcome.won { 1.0 } else { 0.0 }, outcome.hp_fraction];
            let decisions = pending
                .into_iter()
                .map(|(frame, policy, selected)| TacticalDecisionRecord {
                    frame,
                    policy,
                    selected,
                    value,
                })
                .collect();
            return Ok(TacticalEpisodeResult::Completed { decisions, outcome });
        }

        if left == 0 {
            let outcome = position::outcome(&combat)?;
            let selected = pending.into_iter().map(|(_, _, sel)| sel).collect();
            return Ok(TacticalEpisodeResult::Truncated { selected, outcome });
        }

        let direct = position::previews_with_cache(&combat, cache, FrameOptions::default())?;
        if direct.actions.is_empty() {
            let outcome = position::outcome(&combat)?;
            let selected = pending.into_iter().map(|(_, _, sel)| sel).collect();
            return Ok(TacticalEpisodeResult::Truncated { selected, outcome });
        }

        let (selected, policy_vec) = if direct.actions.len() == 1 {
            (0usize, vec![1.0])
        } else {
            let mut ctx = FastInferenceContext::new();
            let mut guide = |c: &Combat,
                             actions: &[CombatActionRef],
                             previews: &[ActionPreview]|
             -> Result<SearchGuideOutput, String> {
                let prepared = prepare_combat_fast_frame(c, actions, previews, cache)?;
                let pred = model.predict_fast_frame(&prepared, &mut ctx)?;
                Ok(SearchGuideOutput::from(pred))
            };
            let result = search::run_search_direct(
                &combat,
                &known,
                Some(&direct),
                &mut rng,
                &mut guide,
                &search_cfg,
                cache,
            )?;
            let chosen_ref = if evaluation {
                result.action
            } else {
                let draw = rng.random();
                let idx = policy::sampling_index(&result.policy, draw).unwrap_or(0);
                direct.actions[idx].clone()
            };
            let sel = direct
                .actions
                .iter()
                .position(|a| a == &chosen_ref)
                .ok_or_else(|| "selected tactical action not found in root actions".to_owned())?;
            (sel, result.policy)
        };

        let prepared =
            prepare_combat_frame_direct(&combat, &direct.actions, &direct.previews, cache)?;
        pending.push((prepared, policy_vec, selected));

        let engine_action =
            engine_combat_action_with_cache(&combat, &direct.actions[selected], cache)?;
        combat = combat.step(&engine_action)?.0;
        left -= 1;
    }
}

/// Evaluates one `TacticalCase` under `policy` matching `SpireML.Tactical.Benchmark.play/3`.
pub fn tactical_evaluate_case(
    catalog: &BoardGameCatalog,
    test_case: &TacticalCase,
    policy_mode: &TacticalEvalPolicy<'_>,
    limit: usize,
) -> Result<TacticalEvalRow, String> {
    let _ = StaticObservationCache::init_global(catalog)?;
    let empty_cache = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty_cache);

    let known = KnownDeck::new(test_case.deck.iter().cloned().collect());
    let initial = &test_case.combat;
    let start_turn = initial.turn;
    let mut combat = initial.clone();
    let mut rng = test_case.rng;
    let mut left = limit;
    let mut ctx = FastInferenceContext::new();

    let truncated = loop {
        if position::is_terminal(&combat)
            || (test_case.suite != TacticalSuite::ActOne && combat.turn > start_turn)
        {
            break false;
        }
        if left == 0 {
            break true;
        }

        let action_refs = position::action_references_with_cache(&combat, cache)?;
        if action_refs.is_empty() {
            break true;
        }

        let chosen = if action_refs.len() == 1 {
            action_refs[0].clone()
        } else {
            match policy_mode {
                TacticalEvalPolicy::Random => {
                    let idx = policy::choose_random(action_refs.len(), &mut rng)?.index;
                    action_refs[idx].clone()
                }
                TacticalEvalPolicy::Greedy => {
                    let direct =
                        position::previews_with_cache(&combat, cache, FrameOptions::default())?;
                    baseline::greedy_action_direct(
                        &combat.player,
                        &direct.actions,
                        &direct.previews,
                    )?
                }
                TacticalEvalPolicy::DirectPolicy(model) => {
                    let direct =
                        position::previews_with_cache(&combat, cache, FrameOptions::default())?;
                    let prepared = prepare_combat_fast_frame(
                        &combat,
                        &direct.actions,
                        &direct.previews,
                        cache,
                    )?;
                    let pred = model.predict_fast_frame(&prepared, &mut ctx)?;
                    let scores: Vec<f64> = pred.policy.into_iter().map(f64::from).collect();
                    let best = scores
                        .iter()
                        .copied()
                        .fold(f64::NEG_INFINITY, f64::max);
                    let mut ties: Vec<usize> = scores
                        .iter()
                        .enumerate()
                        .filter_map(|(i, &s)| if s == best { Some(i) } else { None })
                        .collect();
                    let pick = if ties.len() == 1 {
                        ties[0]
                    } else {
                        rng.shuffle(&mut ties);
                        ties[0]
                    };
                    direct.actions[pick].clone()
                }
                TacticalEvalPolicy::Mcts { model, search } => {
                    let result = search::run_search_with_model(
                        &combat, &known, None, &mut rng, model, search, cache,
                    )?;
                    result.action
                }
            }
        };

        let engine_action = engine_combat_action_with_cache(&combat, &chosen, cache)?;
        combat = combat.step(&engine_action)?.0;
        left -= 1;
    };

    let init_outcome = position::outcome(initial)?;
    let final_outcome = position::outcome(&combat)?;
    let hp_lost = init_outcome.hp - final_outcome.hp;
    let damage = total_enemy_hp(initial)? - total_enemy_hp(&combat)?;

    let success = !truncated
        && match test_case.suite {
            TacticalSuite::Tradeoff => {
                hp_lost <= test_case.max_loss && damage >= test_case.min_damage
            }
            _ => final_outcome.won,
        };

    Ok(TacticalEvalRow {
        suite: test_case.suite,
        character: test_case.character,
        variant: test_case.variant.clone(),
        seed: test_case.seed,
        won: final_outcome.won,
        hp: final_outcome.hp,
        hp_fraction: final_outcome.hp_fraction,
        utility: final_outcome.utility,
        hp_lost,
        damage,
        success,
        truncated,
    })
}

/// Generates the 4-character tactical parity export frames matching `SpireML.Export.fixtures/5`.
pub fn tactical_export_frames(
    catalog: &BoardGameCatalog,
) -> Result<Vec<TacticalExportFrame>, String> {
    let _ = StaticObservationCache::init_global(catalog)?;
    let empty_cache = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty_cache);

    let all_cases = tactical_cases(catalog, TacticalSuite::ActOne, &[101])?;
    let order = [
        Character::Ironclad,
        Character::Silent,
        Character::Defect,
        Character::Watcher,
    ];

    let mut out = Vec::with_capacity(4);
    for (idx, character) in order.into_iter().enumerate() {
        let test_case = all_cases
            .iter()
            .filter(|c| c.character == Some(character))
            .nth(idx)
            .ok_or_else(|| format!("missing act_one case {idx} for {}", character.as_str()))?;

        let mut combat = test_case.combat.clone();
        while combat.phase != CombatPhase::Play {
            let actions = position::action_references_with_cache(&combat, cache)?;
            let first = actions
                .first()
                .ok_or_else(|| "no actions available advancing to play phase".to_owned())?;
            let engine_act = engine_combat_action_with_cache(&combat, first, cache)?;
            combat = combat.step(&engine_act)?.0;
        }

        let direct = position::previews_with_cache(&combat, cache, FrameOptions::default())?;
        let prepared =
            prepare_combat_frame_direct(&combat, &direct.actions, &direct.previews, cache)?;

        let mut actions_json = Vec::with_capacity(direct.actions.len());
        for action_ref in &direct.actions {
            let engine_act = engine_combat_action_with_cache(&combat, action_ref, cache)?;
            actions_json.push(codec::encode_combat_action(&engine_act)?);
        }

        out.push(TacticalExportFrame {
            character,
            encounter: test_case.variant.clone(),
            seed: test_case.seed,
            search_seed: test_case.rng.state(),
            initial_combat_json: codec::encode_combat(&test_case.combat)?,
            combat_json: codec::encode_combat(&combat)?,
            deck: test_case.deck.clone(),
            actions_json,
            prepared,
        });
    }

    Ok(out)
}

/// Runs a strategic campaign episode with configurable strategic policy (`Random`, `Heuristic`, or `Model`)
/// and tactical `Stw2Model`, returning `PreparedFrame` records directly for `Nx` training.
pub fn strategic_play_episode(
    catalog: Arc<BoardGameCatalog>,
    recipe: &RunRecipe,
    seed: i64,
    strategic_policy: StrategicPolicy<'_>,
    tactical_model: &Stw2Model,
    config: &RunnerConfig,
) -> Result<CampaignRunResult<PreparedFrame, PreparedFrame>, String> {
    let _ = StaticObservationCache::init_global(&catalog)?;
    let (run, policy_rng) = build_run_from_recipe(catalog.clone(), recipe, seed)?;

    let mut runner_config = config.clone();
    if runner_config.potion_pool.is_none() {
        runner_config.potion_pool = Some(default_potion_pool(&catalog)?);
    }

    let mut driver = FlexibleCampaignDriver::new(strategic_policy, tactical_model);
    run_campaign_loop(run, policy_rng, &mut driver, &runner_config)
}

/// Captures the 6 strategic parity frames (`neow, path, reward, campfire, shop, event`)
/// matching `Mix.Tasks.Spire.ExportStrategic.frames/1`.
pub fn strategic_export_frames(
    catalog: Arc<BoardGameCatalog>,
    tactical_model: &Stw2Model,
) -> Result<Vec<StrategicExportFrame>, String> {
    let _ = StaticObservationCache::init_global(&catalog)?;
    let recipe = RunRecipe::Custom {
        character: Character::Ironclad,
        cards: EXPORT_STRATEGIC_CARDS
            .iter()
            .map(|s| (*s).to_owned())
            .collect(),
        copies: 1,
        ascension: 0,
        act_four_unlocked: false,
        acts: None,
        player_hp: Some((999, 999)),
    };
    let (run, policy_rng) = build_run_from_recipe(catalog.clone(), &recipe, 102)?;

    let runner_config = RunnerConfig {
        limit: 2_000,
        combat_limit: crate::runner::DEFAULT_COMBAT_LIMIT,
        evaluation: false,
        collect: false,
        search: SearchConfig {
            simulations: 4,
            depth: 6,
            ..SearchConfig::default()
        },
        potion_pool: Some(default_potion_pool(&catalog)?),
    };

    let mut driver = ExportCaptureDriver {
        inner: FlexibleCampaignDriver::new(StrategicPolicy::Heuristic, tactical_model),
        captured: BTreeMap::new(),
    };
    let _ = run_campaign_loop(run, policy_rng, &mut driver, &runner_config)?;

    let mut out = Vec::with_capacity(EXPORT_STRATEGIC_KINDS.len());
    for &kind in &EXPORT_STRATEGIC_KINDS {
        let frame = driver
            .captured
            .remove(kind)
            .ok_or_else(|| format!("strategic export did not encounter frame kind: {kind}"))?;
        out.push(frame);
    }
    Ok(out)
}

fn build_run_from_recipe(
    catalog: Arc<BoardGameCatalog>,
    recipe: &RunRecipe,
    seed: i64,
) -> Result<(Run, Rng), String> {
    match recipe {
        RunRecipe::BoardGame {
            character,
            ascension,
            act_four_unlocked,
        } => {
            if !act_four_unlocked {
                let case = campaign_case(catalog, seed, *character, *ascension)?;
                Ok((case.run, case.policy_rng))
            } else {
                let mut seed_rng = Rng::new(seed);
                let scenario_seed = seed_rng.next53() as i64;
                let engine_seed = seed_rng.next53() as i64;
                let policy_seed = seed_rng.next53() as i64;

                let resolved_character = character.resolve(seed)?;
                let starter = CharacterStarter::for_character(resolved_character);
                let (card_catalog, deck) = build_physical_deck(&catalog, &starter.cards, 1)?;
                let mut actors = BTreeMap::new();
                actors.insert(
                    PLAYER_ID.to_owned(),
                    Actor::new(ActorRole::Player, starter.max_hp, starter.max_hp)?,
                );
                let player_state = State::new(actors, engine_seed)?;
                let items = RunItems::new(
                    player_state,
                    PLAYER_ID,
                    card_catalog,
                    deck,
                    RunItemsOptions::default(),
                )?;
                let maps = Run::generate_maps(&catalog, scenario_seed)?;
                let run = Run::board_game(
                    catalog,
                    items,
                    maps,
                    resolved_character,
                    BoardGameOptions {
                        seed: engine_seed,
                        ascension: *ascension,
                        act_four_unlocked: true,
                        ..BoardGameOptions::default()
                    },
                )?;
                Ok((run, Rng::new(policy_seed)))
            }
        }
        RunRecipe::Custom {
            character,
            cards,
            copies,
            ascension,
            act_four_unlocked,
            acts,
            player_hp,
        } => {
            let mut seed_rng = Rng::new(seed);
            let run_seed = seed_rng.next53() as i64;
            let policy_seed = seed_rng.next53() as i64;
            let map_seed = seed_rng.next53() as i64;

            let (card_catalog, deck) = build_physical_deck(&catalog, cards, *copies)?;
            let (hp, max_hp) = player_hp.unwrap_or((12, 12));
            let mut actors = BTreeMap::new();
            actors.insert(PLAYER_ID.to_owned(), Actor::new(ActorRole::Player, hp, max_hp)?);
            let state = State::new(actors, run_seed)?;
            let items = RunItems::new(
                state,
                PLAYER_ID,
                card_catalog,
                deck,
                RunItemsOptions::default(),
            )?;

            let maps = match acts {
                None => Run::generate_maps(&catalog, map_seed)?,
                Some(custom_acts) => {
                    let mut map_out = BTreeMap::new();
                    for region in [ActRegion::Exordium, ActRegion::City, ActRegion::Beyond] {
                        let spec = custom_acts.get(&region).ok_or_else(|| {
                            format!("missing custom act map for {}", region.as_str())
                        })?;
                        let rooms: Vec<RunMapRoom> = spec
                            .rooms
                            .iter()
                            .map(|(key, row, kind)| RunMapRoom {
                                key: key.clone(),
                                row: *row,
                                kind: *kind,
                                token: false,
                                token_back: None,
                                burning: false,
                            })
                            .collect();
                        let run_map = RunMap::new(rooms, spec.paths.clone(), spec.start.clone())?;
                        map_out.insert(region, run_map);
                    }
                    map_out
                }
            };

            let run = Run::board_game(
                catalog,
                items,
                maps,
                *character,
                BoardGameOptions {
                    seed: run_seed,
                    ascension: *ascension,
                    act_four_unlocked: *act_four_unlocked,
                    ..BoardGameOptions::default()
                },
            )?;
            Ok((run, Rng::new(policy_seed)))
        }
    }
}

struct FlexibleCampaignDriver<'a> {
    strategic_policy: StrategicPolicy<'a>,
    tactical_model: &'a Stw2Model,
    tactical_ctx: FastInferenceContext,
}

impl<'a> FlexibleCampaignDriver<'a> {
    fn new(strategic_policy: StrategicPolicy<'a>, tactical_model: &'a Stw2Model) -> Self {
        Self {
            strategic_policy,
            tactical_model,
            tactical_ctx: FastInferenceContext::new(),
        }
    }
}

impl CampaignDriver for FlexibleCampaignDriver<'_> {
    type StrategicRecord = PreparedFrame;
    type TacticalRecord = PreparedFrame;

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        _mode: PolicyMode,
        rng: &mut Rng,
        collect: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
        match &self.strategic_policy {
            StrategicPolicy::Random => {
                let selection = policy::choose_random(frame.actions.len(), rng)?;
                let rec = if collect {
                    Some(prepare_run_frame(
                        &frame.observation,
                        &frame.actions,
                        &frame.previews,
                    )?)
                } else {
                    None
                };
                Ok((selection, rec))
            }
            StrategicPolicy::Heuristic => {
                let selection = policy::choose_strategic_heuristic(
                    &frame.observation,
                    &frame.engine_actions,
                    &frame.previews,
                    rng,
                )?;
                let rec = if collect {
                    Some(prepare_run_frame(
                        &frame.observation,
                        &frame.actions,
                        &frame.previews,
                    )?)
                } else {
                    None
                };
                Ok((selection, rec))
            }
            StrategicPolicy::Model { model, mode } => {
                let prepared =
                    prepare_run_frame(&frame.observation, &frame.actions, &frame.previews)?;
                let pred = model.try_predict_frame(&prepared, strategic_vocab())?;
                let policy_f64: Vec<f64> = pred.policy.into_iter().map(f64::from).collect();
                let selection = policy::select_index(*mode, &policy_f64, rng)?;
                Ok((selection, if collect { Some(prepared) } else { None }))
            }
        }
    }

    fn predict_tactical(&mut self, frame: &PositionFrame) -> Result<SearchGuideOutput, String> {
        let prepared = prepare_position_frame(frame)?;
        let pred = self
            .tactical_model
            .try_predict_frame(&prepared, tactical_vocab())?;
        Ok(SearchGuideOutput::from(pred))
    }

    fn record_tactical(&mut self, frame: &PositionFrame) -> Result<Self::TacticalRecord, String> {
        prepare_position_frame(frame)
    }

    fn predict_tactical_direct(
        &mut self,
        combat: &Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        let prepared = prepare_combat_fast_frame(combat, actions, previews, cache)?;
        let pred = self
            .tactical_model
            .predict_fast_frame(&prepared, &mut self.tactical_ctx)?;
        Ok(SearchGuideOutput::from(pred))
    }

    fn record_tactical_direct(
        &mut self,
        combat: &Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String> {
        prepare_combat_frame_direct(combat, actions, previews, cache)
    }
}

struct ExportCaptureDriver<'a> {
    inner: FlexibleCampaignDriver<'a>,
    captured: BTreeMap<&'static str, StrategicExportFrame>,
}

impl CampaignDriver for ExportCaptureDriver<'_> {
    type StrategicRecord = PreparedFrame;
    type TacticalRecord = PreparedFrame;

    fn on_strategic_frame(&mut self, run: &Run, frame: &StrategicFrame) -> Result<(), String> {
        if let Some(kind) = classify_export_frame(run, frame) {
            if !self.captured.contains_key(kind) {
                let prepared =
                    prepare_run_frame(&frame.observation, &frame.actions, &frame.previews)?;
                let compact_json = experience::encode_frame(&prepared);
                let run_json = codec::encode_run(run)?;
                let actions_debug = frame
                    .engine_actions
                    .iter()
                    .map(|a| format!("{a:?}"))
                    .collect();
                self.captured.insert(
                    kind,
                    StrategicExportFrame {
                        kind: kind.to_owned(),
                        act: run.region,
                        run_json,
                        actions_debug,
                        compact_json,
                        prepared,
                    },
                );
            }
        }
        Ok(())
    }

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        mode: PolicyMode,
        rng: &mut Rng,
        collect: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
        self.inner.choose_strategic(frame, mode, rng, collect)
    }

    fn predict_tactical(&mut self, frame: &PositionFrame) -> Result<SearchGuideOutput, String> {
        self.inner.predict_tactical(frame)
    }

    fn record_tactical(&mut self, frame: &PositionFrame) -> Result<Self::TacticalRecord, String> {
        self.inner.record_tactical(frame)
    }

    fn predict_tactical_direct(
        &mut self,
        combat: &Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        self.inner
            .predict_tactical_direct(combat, actions, previews, cache)
    }

    fn record_tactical_direct(
        &mut self,
        combat: &Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String> {
        self.inner
            .record_tactical_direct(combat, actions, previews, cache)
    }
}

fn classify_export_frame(run: &Run, frame: &StrategicFrame) -> Option<&'static str> {
    if run.phase == RunPhase::OpeningStart {
        return Some("neow");
    }
    if run.region == ActRegion::Beyond
        && run.phase == RunPhase::Travel
        && matches!(frame.engine_actions.first(), Some(RunAction::EnterRoom(_)))
    {
        return Some("path");
    }
    let room_kind = frame.observation.get("room").and_then(Value::as_str);
    if run.phase == RunPhase::Room && room_kind == Some("campfire") {
        return Some("campfire");
    }
    if run.region == ActRegion::City && room_kind == Some("shop") && run.shop.is_some() {
        return Some("shop");
    }
    if run.phase == RunPhase::Event
        && matches!(frame.engine_actions.first(), Some(RunAction::Event(_)))
    {
        return Some("event");
    }
    if frame.engine_actions.iter().any(|a| {
        matches!(
            a,
            RunAction::Reward(RewardAction::ClaimReward(
                RewardKind::Normal,
                RewardClaim::Item(RunItemAction::ClaimRunReward(_))
            ))
        )
    }) {
        return Some("reward");
    }
    None
}

fn build_physical_deck(
    catalog: &BoardGameCatalog,
    keys: &[String],
    copies: usize,
) -> Result<(Catalog, Vec<String>), String> {
    let mut definitions: BTreeMap<String, Card> = BTreeMap::new();
    for key in keys {
        if !definitions.contains_key(key) {
            let card = catalog
                .card(key)
                .ok_or_else(|| format!("unknown card: {key}"))?;
            definitions.insert(card.key.clone(), card.clone());
            if let Some(upgrade) = &card.upgrade {
                definitions
                    .entry(upgrade.key.clone())
                    .or_insert_with(|| (**upgrade).clone());
            }
        }
    }

    let mut copy_map = BTreeMap::new();
    let mut deck = Vec::with_capacity(keys.len() * copies);
    for (index, key) in keys.iter().enumerate() {
        for copy in 1..=copies {
            let id = format!("card/{index}/{copy}");
            copy_map.insert(id.clone(), key.clone());
            deck.push(id);
        }
    }

    let card_catalog = Catalog::new(definitions.into_values().collect(), copy_map)?;
    Ok((card_catalog, deck))
}

fn sorted_deck_copies(combat: &Combat) -> Vec<String> {
    let mut ids: Vec<String> = combat.catalog.copies.keys().cloned().collect();
    ids.sort();
    ids
}

fn total_enemy_hp(combat: &Combat) -> Result<i64, String> {
    let mut total = 0i64;
    for id in &combat.enemy_order {
        total += combat.state.actor(id)?.hp;
    }
    Ok(total)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::nn::{expected_weight_count, ModelConfig};

    fn load_catalog() -> Arc<BoardGameCatalog> {
        Arc::new(
            BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
                .unwrap(),
        )
    }

    fn zero_model(vocab_size: usize) -> Stw2Model {
        let cfg = ModelConfig {
            width: 8,
            heads: 2,
            layers: 1,
            vocab_size,
            adam_step: 0,
        };
        let count = expected_weight_count(cfg.width, cfg.layers, cfg.vocab_size);
        Stw2Model::from_weights(cfg, &vec![0.0f32; count]).unwrap()
    }

    #[test]
    fn builds_and_evaluates_tactical_suites_and_collects_episode() {
        let catalog = load_catalog();
        let lethal = tactical_cases(&catalog, TacticalSuite::Lethal, &[1]).unwrap();
        assert_eq!(lethal.len(), 2);
        let tradeoff = tactical_cases(&catalog, TacticalSuite::Tradeoff, &[1]).unwrap();
        assert_eq!(tradeoff.len(), 2);
        let act_one = tactical_cases(&catalog, TacticalSuite::ActOne, &[101]).unwrap();
        // 4 characters * (4 first + 3 elite) = 28 cases per seed
        assert_eq!(act_one.len(), 28);

        let greedy_row =
            tactical_evaluate_case(&catalog, &lethal[0], &TacticalEvalPolicy::Greedy, 30).unwrap();
        assert!(greedy_row.won);
        assert!(greedy_row.success);

        let model = zero_model(tactical_vocab().vocab_size());
        let search = SearchConfig {
            simulations: 4,
            depth: 6,
            ..SearchConfig::default()
        };
        let ep =
            tactical_collect_episode(&catalog, &lethal[0], &model, &search, 30, false).unwrap();
        match ep {
            TacticalEpisodeResult::Completed { decisions, .. } => assert!(!decisions.is_empty()),
            TacticalEpisodeResult::Truncated { .. } => panic!("lethal puzzle should complete"),
        }
    }

    #[test]
    fn generates_four_character_tactical_export_frames() {
        let catalog = load_catalog();
        let frames = tactical_export_frames(&catalog).unwrap();
        assert_eq!(frames.len(), 4);
        assert_eq!(frames[0].character, Character::Ironclad);
        assert_eq!(frames[1].character, Character::Silent);
        assert_eq!(frames[2].character, Character::Defect);
        assert_eq!(frames[3].character, Character::Watcher);
        for frame in &frames {
            assert!(!frame.actions_json.is_empty());
            assert_eq!(frame.actions_json.len(), frame.prepared.actions.len());
        }
    }

    #[test]
    fn runs_strategic_episode_with_random_and_heuristic_policies() {
        let catalog = load_catalog();
        let tactical = zero_model(tactical_vocab().vocab_size());
        let recipe = RunRecipe::BoardGame {
            character: CharacterSelection::Ironclad,
            ascension: 0,
            act_four_unlocked: false,
        };
        let cfg = RunnerConfig {
            limit: 40,
            combat_limit: 40,
            evaluation: false,
            collect: true,
            search: SearchConfig {
                simulations: 2,
                depth: 4,
                ..SearchConfig::default()
            },
            potion_pool: None,
        };
        let res = strategic_play_episode(
            catalog.clone(),
            &recipe,
            101,
            StrategicPolicy::Random,
            &tactical,
            &cfg,
        )
        .unwrap();
        assert!(res.steps > 0);
        assert!(
            !res.strategic.is_empty()
                || res.capped_strategic.as_ref().is_some_and(|s| !s.is_empty())
        );

        let res_h = strategic_play_episode(
            catalog,
            &recipe,
            101,
            StrategicPolicy::Heuristic,
            &tactical,
            &cfg,
        )
        .unwrap();
        assert!(res_h.steps > 0);
    }

    #[test]
    fn captures_all_six_strategic_export_frames() {
        let catalog = load_catalog();
        let tactical = zero_model(tactical_vocab().vocab_size());
        let frames = strategic_export_frames(catalog, &tactical).unwrap();
        let kinds: Vec<&str> = frames.iter().map(|f| f.kind.as_str()).collect();
        assert_eq!(kinds, vec!["neow", "path", "reward", "campfire", "shop", "event"]);
    }
}
