//! Native Rustler NIF bridge exposing coarse-grained `spire_core` simulation,
//! feature packing, MCTS, and campaign self-play to the Elixir `ml/` pipeline.

use std::collections::{BTreeMap, HashMap};
use std::io::Write;
use std::sync::{Arc, OnceLock};

use rustler::{Binary, Env, Error as NifError, NewBinary, NifMap, NifResult};
use serde::Deserialize;

use spire_core::catalog::BoardGameCatalog;
use spire_core::ml_runner::{
    strategic_export_frames, strategic_play_episode, tactical_cases, tactical_collect_episode,
    tactical_evaluate_case, tactical_export_frames, CustomActMap, RunRecipe, StrategicPolicy,
    TacticalEpisodeResult, TacticalEvalPolicy, TacticalSuite,
};
use spire_core::model_observation::StaticObservationCache;
use spire_core::nn::{ModelConfig, Stw2Model};
use spire_core::policy::PolicyMode;
use spire_core::rollout::CharacterSelection;
use spire_core::run_decks::Character;
use spire_core::run_map::{ActRegion, RoomKind};
use spire_core::runner::{RunnerConfig, DEFAULT_COMBAT_LIMIT, DEFAULT_DECISION_LIMIT};
use spire_core::search::{SearchConfig, DEFAULT_EXPLORATION, DEFAULT_SEARCH_DEPTH};
use spire_core::tensor::{
    prepare_batch, strategic_vocab, tactical_vocab, PreparedFrame, ACTION_SCALAR_WIDTH,
    ACTOR_DELTA_WIDTH, ENTITY_FIELD_WIDTH, JOIN_CHANNELS, TOKEN_NUMBER_WIDTH,
};

fn catalog() -> Result<Arc<BoardGameCatalog>, String> {
    static CATALOG: OnceLock<Result<Arc<BoardGameCatalog>, String>> = OnceLock::new();
    match CATALOG.get_or_init(|| {
        let cat =
            BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
                .map_err(|e| e.to_string())?;
        let arc = Arc::new(cat);
        let _ = StaticObservationCache::init_global(&arc)?;
        Ok(arc)
    }) {
        Ok(arc) => Ok(Arc::clone(arc)),
        Err(err) => Err(err.clone()),
    }
}

fn to_nif_err(err: String) -> NifError {
    NifError::Term(Box::new(err))
}

fn run_with_large_stack<T, F>(f: F) -> Result<T, String>
where
    T: Send + 'static,
    F: FnOnce() -> Result<T, String> + Send + 'static,
{
    let handle = std::thread::Builder::new()
        .name("spire_nif_worker".to_owned())
        .stack_size(16 * 1024 * 1024)
        .spawn(f)
        .map_err(|e| format!("failed to spawn spire_nif worker thread: {e}"))?;
    handle
        .join()
        .map_err(|_| "spire_nif worker thread panicked".to_owned())?
}

fn binary_from_bytes<'a>(env: Env<'a>, bytes: &[u8]) -> Binary<'a> {
    let mut bin = NewBinary::new(env, bytes.len());
    bin.as_mut_slice().copy_from_slice(bytes);
    bin.into()
}

fn binary_from_i32s<'a>(env: Env<'a>, values: &[i32]) -> NifResult<Binary<'a>> {
    let mut bin = NewBinary::new(env, values.len() * 4);
    let mut cursor = bin.as_mut_slice();
    for &v in values {
        cursor
            .write_all(&v.to_le_bytes())
            .map_err(|e| to_nif_err(e.to_string()))?;
    }
    Ok(bin.into())
}

fn binary_from_f32s<'a>(env: Env<'a>, values: &[f32]) -> NifResult<Binary<'a>> {
    let mut bin = NewBinary::new(env, values.len() * 4);
    let mut cursor = bin.as_mut_slice();
    for &v in values {
        cursor
            .write_all(&v.to_le_bytes())
            .map_err(|e| to_nif_err(e.to_string()))?;
    }
    Ok(bin.into())
}

fn encode_frame<'a>(env: Env<'a>, frame: &PreparedFrame) -> NifResult<Binary<'a>> {
    let bytes = serde_json::to_vec(frame).map_err(|e| to_nif_err(e.to_string()))?;
    Ok(binary_from_bytes(env, &bytes))
}

fn decode_frame(bin: &Binary) -> Result<PreparedFrame, String> {
    serde_json::from_slice(bin.as_slice()).map_err(|e| format!("invalid prepared frame: {e}"))
}

#[derive(Debug, Deserialize)]
struct ModelCfgJson {
    width: usize,
    heads: usize,
    #[serde(default = "default_layers")]
    layers: usize,
    vocab_size: usize,
}

fn default_layers() -> usize {
    1
}

#[derive(Debug, Deserialize)]
struct SearchCfgJson {
    #[serde(default = "default_simulations")]
    simulations: usize,
    #[serde(default = "default_depth")]
    depth: usize,
    #[serde(default = "default_exploration")]
    exploration: f64,
}

fn default_simulations() -> usize {
    32
}

fn default_depth() -> usize {
    DEFAULT_SEARCH_DEPTH
}

fn default_exploration() -> f64 {
    DEFAULT_EXPLORATION
}

fn parse_model(cfg_json: &str, weights: &Binary) -> Result<Stw2Model, String> {
    let cfg: ModelCfgJson =
        serde_json::from_str(cfg_json).map_err(|e| format!("invalid model config: {e}"))?;
    let raw = weights.as_slice();
    if raw.len() % 4 != 0 {
        return Err("weights binary length must be a multiple of 4 bytes".to_owned());
    }
    let floats: Vec<f32> = raw
        .chunks_exact(4)
        .map(|chunk| f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]))
        .collect();
    Stw2Model::from_weights(
        ModelConfig {
            width: cfg.width,
            heads: cfg.heads,
            layers: cfg.layers,
            vocab_size: cfg.vocab_size,
            adam_step: 0,
        },
        &floats,
    )
}

fn parse_search(cfg_json: &str) -> Result<SearchConfig, String> {
    let cfg: SearchCfgJson =
        serde_json::from_str(cfg_json).map_err(|e| format!("invalid search config: {e}"))?;
    Ok(SearchConfig {
        simulations: cfg.simulations,
        depth: cfg.depth,
        exploration: cfg.exploration,
        ..SearchConfig::default()
    })
}

#[derive(Debug, Deserialize)]
struct RecipeJson {
    #[serde(default)]
    maps: Option<String>,
    #[serde(default)]
    character: Option<String>,
    #[serde(default)]
    ascension: u8,
    #[serde(default)]
    act_four_unlocked: bool,
    #[serde(default)]
    cards: Option<Vec<String>>,
    #[serde(default = "default_copies")]
    copies: usize,
    #[serde(default)]
    acts: Option<HashMap<String, CustomActJson>>,
}

fn default_copies() -> usize {
    1
}

#[derive(Debug, Deserialize)]
struct CustomActJson {
    rooms: Vec<(String, i64, String)>,
    paths: Vec<(String, String)>,
    start: String,
}

fn parse_recipe(recipe_json: &str) -> Result<RunRecipe, String> {
    let rec: RecipeJson =
        serde_json::from_str(recipe_json).map_err(|e| format!("invalid run recipe: {e}"))?;
    if let Some(cards) = rec.cards {
        let character = match rec.character.as_deref() {
            Some(c) => Character::from_str(c)?,
            None => Character::Ironclad,
        };
        let acts = match rec.acts {
            None => None,
            Some(map) => {
                let mut parsed = BTreeMap::new();
                for (region_str, act) in map {
                    let region = ActRegion::from_str(&region_str)?;
                    let mut rooms = Vec::with_capacity(act.rooms.len());
                    for (key, row, kind_str) in act.rooms {
                        rooms.push((key, row, RoomKind::from_str(&kind_str)?));
                    }
                    parsed.insert(
                        region,
                        CustomActMap {
                            rooms,
                            paths: act.paths,
                            start: act.start,
                        },
                    );
                }
                Some(parsed)
            }
        };
        Ok(RunRecipe::Custom {
            character,
            cards,
            copies: rec.copies,
            ascension: rec.ascension,
            act_four_unlocked: rec.act_four_unlocked,
            acts,
            player_hp: None,
        })
    } else {
        let _ = rec.maps;
        let character = match rec.character.as_deref() {
            Some(c) => CharacterSelection::from_str(c)?,
            None => CharacterSelection::Ironclad,
        };
        Ok(RunRecipe::BoardGame {
            character,
            ascension: rec.ascension,
            act_four_unlocked: rec.act_four_unlocked,
        })
    }
}

#[derive(NifMap)]
struct TacticalDecisionTerm<'a> {
    frame: Binary<'a>,
    action_count: usize,
    policy: Vec<f64>,
    selected: usize,
    value: Vec<f64>,
}

#[derive(NifMap)]
struct TacticalOutcomeTerm {
    won: bool,
    hp: i64,
    hp_fraction: f64,
    utility: f64,
}

#[derive(NifMap)]
struct TacticalEpisodeTerm<'a> {
    completed: bool,
    decisions: Vec<TacticalDecisionTerm<'a>>,
    selected: Vec<usize>,
    outcome: TacticalOutcomeTerm,
}

#[derive(NifMap)]
struct TacticalEvalRowTerm {
    suite: String,
    character: Option<String>,
    variant: String,
    seed: i64,
    won: bool,
    hp: i64,
    hp_fraction: f64,
    utility: f64,
    hp_lost: i64,
    damage: i64,
    success: bool,
    truncated: bool,
}

#[derive(NifMap)]
struct TacticalExportFrameTerm<'a> {
    character: String,
    encounter: String,
    seed: i64,
    search_seed: u64,
    initial_combat_json: String,
    combat_json: String,
    deck: Vec<String>,
    actions_json: Vec<String>,
    action_count: usize,
    frame: Binary<'a>,
}

#[derive(NifMap)]
struct StrategicDecisionTerm<'a> {
    frame: Binary<'a>,
    action_count: usize,
    selected: usize,
    behavior: f64,
    floors: usize,
    boss_clears: usize,
    done: bool,
    step_progress: f64,
    step_win: f64,
    value: Vec<f64>,
}

#[derive(NifMap)]
struct CompletedCombatTerm<'a> {
    outcome: TacticalOutcomeTerm,
    deck_size: usize,
    act: String,
    floor: i64,
    decisions: Vec<TacticalDecisionTerm<'a>>,
}

#[derive(NifMap)]
struct DecisionMixTerm {
    card_claims: u64,
    card_skips: u64,
    gold_claims: u64,
    gold_skips: u64,
    rests: u64,
    smiths: u64,
    shop_buys: u64,
    shop_removals: u64,
    elites_entered: u64,
}

#[derive(NifMap)]
struct StrategicEpisodeTerm<'a> {
    status: String,
    steps: usize,
    won: bool,
    floors: usize,
    boss_clears: HashMap<String, bool>,
    strategic: Vec<StrategicDecisionTerm<'a>>,
    combats: Vec<CompletedCombatTerm<'a>>,
    decision_mix: DecisionMixTerm,
    preview_fallbacks: usize,
    handoff_decisions: usize,
}

#[derive(NifMap)]
struct StrategicExportFrameTerm<'a> {
    kind: String,
    act: String,
    run_json: String,
    actions_debug: Vec<String>,
    compact_json: String,
    action_count: usize,
    frame: Binary<'a>,
}

#[rustler::nif]
fn tactical_vocab_nif() -> (usize, Vec<(String, i32)>) {
    let vocab = tactical_vocab();
    let entries = vocab
        .entries()
        .into_iter()
        .map(|(k, v)| (k.to_owned(), v))
        .collect();
    (vocab.vocab_size(), entries)
}

#[rustler::nif]
fn strategic_vocab_nif() -> (usize, Vec<(String, i32)>) {
    let vocab = strategic_vocab();
    let entries = vocab
        .entries()
        .into_iter()
        .map(|(k, v)| (k.to_owned(), v))
        .collect();
    (vocab.vocab_size(), entries)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn pack_batch_nif<'a>(
    env: Env<'a>,
    kind: String,
    frames: Vec<Binary<'a>>,
) -> NifResult<HashMap<String, (Vec<usize>, String, Binary<'a>)>> {
    let vocab = match kind.as_str() {
        "tactical" => tactical_vocab(),
        "strategic" => strategic_vocab(),
        other => return Err(to_nif_err(format!("unknown vocab kind: {other}"))),
    };
    let mut decoded = Vec::with_capacity(frames.len());
    for bin in &frames {
        decoded.push(decode_frame(bin).map_err(to_nif_err)?);
    }
    let batch = prepare_batch(&decoded, vocab).map_err(to_nif_err)?;

    let b = batch.batch;
    let e = batch.entities;
    let a = batch.actions;
    let m = batch.actors.max(1);

    let (actor_entity_idx_vec, actor_mask_vec, actor_deltas_vec, actor_affected_vec) =
        if batch.actors == 0 {
            (
                vec![0i32; b * m],
                vec![0.0f32; b * m],
                vec![0.0f32; b * a * m * ACTOR_DELTA_WIDTH],
                vec![0.0f32; b * a * m],
            )
        } else {
            (
                batch.actor_entity_idx,
                batch.actor_mask,
                batch.actor_deltas,
                batch.actor_affected,
            )
        };

    let (t_len, tokens_vec, token_owners_vec, token_numbers_vec) = if batch.token_owners.is_empty()
    {
        (
            1usize,
            vec![0i32; 3],
            vec![0i32; 1],
            vec![0.0f32; TOKEN_NUMBER_WIDTH],
        )
    } else {
        (
            batch.token_owners.len(),
            batch.tokens,
            batch.token_owners,
            batch.token_numbers,
        )
    };

    let mut action_joins = vec![0.0f32; b * a * e * JOIN_CHANNELS];
    for join in &batch.joins {
        let row = join.row as usize;
        let slot = join.slot as usize;
        let ch = join.channel as usize;
        let idx = (row * e + slot) * JOIN_CHANNELS + ch;
        if idx < action_joins.len() {
            action_joins[idx] += join.weight;
        }
    }

    let mut out = HashMap::with_capacity(14);
    out.insert(
        "tokens".to_owned(),
        (
            vec![t_len, 3],
            "s32".to_owned(),
            binary_from_i32s(env, &tokens_vec)?,
        ),
    );
    out.insert(
        "token_numbers".to_owned(),
        (
            vec![t_len, TOKEN_NUMBER_WIDTH],
            "f32".to_owned(),
            binary_from_f32s(env, &token_numbers_vec)?,
        ),
    );
    out.insert(
        "token_owners".to_owned(),
        (
            vec![t_len, 1],
            "s32".to_owned(),
            binary_from_i32s(env, &token_owners_vec)?,
        ),
    );
    out.insert(
        "entity_owners".to_owned(),
        (
            vec![b, e],
            "s32".to_owned(),
            binary_from_i32s(env, &batch.entity_owners)?,
        ),
    );
    out.insert(
        "entity_fields".to_owned(),
        (
            vec![b, e, ENTITY_FIELD_WIDTH],
            "f32".to_owned(),
            binary_from_f32s(env, &batch.entity_fields)?,
        ),
    );
    out.insert(
        "entity_mask".to_owned(),
        (
            vec![b, e],
            "f32".to_owned(),
            binary_from_f32s(env, &batch.entity_mask)?,
        ),
    );
    out.insert(
        "actor_entity_idx".to_owned(),
        (
            vec![b, m],
            "s32".to_owned(),
            binary_from_i32s(env, &actor_entity_idx_vec)?,
        ),
    );
    out.insert(
        "actor_mask".to_owned(),
        (
            vec![b, m],
            "f32".to_owned(),
            binary_from_f32s(env, &actor_mask_vec)?,
        ),
    );
    out.insert(
        "action_owners".to_owned(),
        (
            vec![b, a],
            "s32".to_owned(),
            binary_from_i32s(env, &batch.action_owners)?,
        ),
    );
    out.insert(
        "action_scalars".to_owned(),
        (
            vec![b, a, ACTION_SCALAR_WIDTH],
            "f32".to_owned(),
            binary_from_f32s(env, &batch.action_scalars)?,
        ),
    );
    out.insert(
        "action_joins".to_owned(),
        (
            vec![b, a, e, JOIN_CHANNELS],
            "f32".to_owned(),
            binary_from_f32s(env, &action_joins)?,
        ),
    );
    out.insert(
        "actor_deltas".to_owned(),
        (
            vec![b, a, m, ACTOR_DELTA_WIDTH],
            "f32".to_owned(),
            binary_from_f32s(env, &actor_deltas_vec)?,
        ),
    );
    out.insert(
        "actor_affected".to_owned(),
        (
            vec![b, a, m],
            "f32".to_owned(),
            binary_from_f32s(env, &actor_affected_vec)?,
        ),
    );
    out.insert(
        "legal_mask".to_owned(),
        (
            vec![b, a],
            "f32".to_owned(),
            binary_from_f32s(env, &batch.legal_mask)?,
        ),
    );

    Ok(out)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn tactical_init_frame_nif<'a>(env: Env<'a>, seed: i64) -> NifResult<(usize, Binary<'a>)> {
    let cat = catalog().map_err(to_nif_err)?;
    let cases = tactical_cases(&cat, TacticalSuite::ActOne, &[seed]).map_err(to_nif_err)?;
    let first = cases
        .first()
        .ok_or_else(|| to_nif_err("no act_one cases generated".to_owned()))?;
    let empty_cache = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty_cache);
    let direct = spire_core::position::previews_with_cache(
        &first.combat,
        cache,
        spire_core::position::FrameOptions::default(),
    )
    .map_err(to_nif_err)?;
    let prepared = spire_core::features::prepare_combat_frame_direct(
        &first.combat,
        &direct.actions,
        &direct.previews,
        cache,
    )
    .map_err(to_nif_err)?;
    let action_count = prepared.actions.len();
    let bin = encode_frame(env, &prepared)?;
    Ok((action_count, bin))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn tactical_collect_seed_nif<'a>(
    env: Env<'a>,
    seed: i64,
    model_cfg_json: String,
    weights: Binary<'a>,
    search_cfg_json: String,
    limit: usize,
) -> NifResult<Vec<TacticalEpisodeTerm<'a>>> {
    let model = parse_model(&model_cfg_json, &weights).map_err(to_nif_err)?;
    let search = parse_search(&search_cfg_json).map_err(to_nif_err)?;
    let raw_episodes = run_with_large_stack(move || {
        let cat = catalog()?;
        let cases = tactical_cases(&cat, TacticalSuite::ActOne, &[seed])?;
        let mut out = Vec::with_capacity(cases.len());
        for test_case in &cases {
            out.push(tactical_collect_episode(
                &cat, test_case, &model, &search, limit, false,
            )?);
        }
        Ok(out)
    })
    .map_err(to_nif_err)?;

    let mut episodes = Vec::with_capacity(raw_episodes.len());
    for ep in raw_episodes {
        match ep {
            TacticalEpisodeResult::Completed { decisions, outcome } => {
                let mut dec_terms = Vec::with_capacity(decisions.len());
                for d in decisions {
                    let action_count = d.frame.actions.len();
                    dec_terms.push(TacticalDecisionTerm {
                        frame: encode_frame(env, &d.frame)?,
                        action_count,
                        policy: d.policy,
                        selected: d.selected,
                        value: d.value.to_vec(),
                    });
                }
                episodes.push(TacticalEpisodeTerm {
                    completed: true,
                    decisions: dec_terms,
                    selected: Vec::new(),
                    outcome: TacticalOutcomeTerm {
                        won: outcome.won,
                        hp: outcome.hp,
                        hp_fraction: outcome.hp_fraction,
                        utility: outcome.utility,
                    },
                });
            }
            TacticalEpisodeResult::Truncated { selected, outcome } => {
                episodes.push(TacticalEpisodeTerm {
                    completed: false,
                    decisions: Vec::new(),
                    selected,
                    outcome: TacticalOutcomeTerm {
                        won: outcome.won,
                        hp: outcome.hp,
                        hp_fraction: outcome.hp_fraction,
                        utility: outcome.utility,
                    },
                });
            }
        }
    }
    Ok(episodes)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn tactical_evaluate_seed_nif<'a>(
    suite: String,
    seed: i64,
    policy_mode: String,
    model_cfg_json: String,
    weights: Binary<'a>,
    search_cfg_json: String,
    limit: usize,
) -> NifResult<Vec<TacticalEvalRowTerm>> {
    let parsed_suite = TacticalSuite::from_str(&suite).map_err(to_nif_err)?;
    let parsed_model = match policy_mode.as_str() {
        "direct_policy" | "mcts" => {
            Some(parse_model(&model_cfg_json, &weights).map_err(to_nif_err)?)
        }
        _ => None,
    };
    let parsed_search = if policy_mode == "mcts" {
        Some(parse_search(&search_cfg_json).map_err(to_nif_err)?)
    } else {
        None
    };

    run_with_large_stack(move || {
        let cat = catalog()?;
        let cases = tactical_cases(&cat, parsed_suite, &[seed])?;
        let policy = match policy_mode.as_str() {
            "random" => TacticalEvalPolicy::Random,
            "greedy" => TacticalEvalPolicy::Greedy,
            "direct_policy" => TacticalEvalPolicy::DirectPolicy(parsed_model.as_ref().unwrap()),
            "mcts" => TacticalEvalPolicy::Mcts {
                model: parsed_model.as_ref().unwrap(),
                search: parsed_search.unwrap(),
            },
            other => return Err(format!("unknown tactical policy: {other}")),
        };

        let mut rows = Vec::with_capacity(cases.len());
        for test_case in &cases {
            let r = tactical_evaluate_case(&cat, test_case, &policy, limit)?;
            rows.push(TacticalEvalRowTerm {
                suite: r.suite.as_str().to_owned(),
                character: r.character.map(|c| c.as_str().to_owned()),
                variant: r.variant,
                seed: r.seed,
                won: r.won,
                hp: r.hp,
                hp_fraction: r.hp_fraction,
                utility: r.utility,
                hp_lost: r.hp_lost,
                damage: r.damage,
                success: r.success,
                truncated: r.truncated,
            });
        }
        Ok(rows)
    })
    .map_err(to_nif_err)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn tactical_export_frames_nif<'a>(env: Env<'a>) -> NifResult<Vec<TacticalExportFrameTerm<'a>>> {
    let cat = catalog().map_err(to_nif_err)?;
    let frames = tactical_export_frames(&cat).map_err(to_nif_err)?;
    let mut out = Vec::with_capacity(frames.len());
    for f in frames {
        let action_count = f.prepared.actions.len();
        out.push(TacticalExportFrameTerm {
            character: f.character.as_str().to_owned(),
            encounter: f.encounter,
            seed: f.seed,
            search_seed: f.search_seed,
            initial_combat_json: f.initial_combat_json,
            combat_json: f.combat_json,
            deck: f.deck,
            actions_json: f.actions_json,
            action_count,
            frame: encode_frame(env, &f.prepared)?,
        });
    }
    Ok(out)
}

#[allow(clippy::too_many_arguments)]
#[rustler::nif(schedule = "DirtyCpu")]
fn strategic_collect_episode_nif<'a>(
    env: Env<'a>,
    recipe_json: String,
    seed: i64,
    strategic_mode: String,
    strategic_cfg_json: String,
    strategic_weights: Binary<'a>,
    tactical_cfg_json: String,
    tactical_weights: Binary<'a>,
    search_cfg_json: String,
    limit: usize,
    combat_limit: usize,
    evaluation: bool,
    collect: bool,
) -> NifResult<StrategicEpisodeTerm<'a>> {
    let recipe = parse_recipe(&recipe_json).map_err(to_nif_err)?;
    let tactical_model = parse_model(&tactical_cfg_json, &tactical_weights).map_err(to_nif_err)?;
    let search = parse_search(&search_cfg_json).map_err(to_nif_err)?;

    let strategic_model = match strategic_mode.as_str() {
        "sample" | "greedy" => {
            Some(parse_model(&strategic_cfg_json, &strategic_weights).map_err(to_nif_err)?)
        }
        _ => None,
    };

    let runner_cfg = RunnerConfig {
        limit: if limit == 0 {
            DEFAULT_DECISION_LIMIT
        } else {
            limit
        },
        combat_limit: if combat_limit == 0 {
            DEFAULT_COMBAT_LIMIT
        } else {
            combat_limit
        },
        evaluation,
        collect,
        search,
        potion_pool: None,
    };

    let res = run_with_large_stack(move || {
        let cat = catalog()?;
        let policy = match strategic_mode.as_str() {
            "random" => StrategicPolicy::Random,
            "heuristic" => StrategicPolicy::Heuristic,
            "sample" => StrategicPolicy::Model {
                model: strategic_model.as_ref().unwrap(),
                mode: PolicyMode::Sample,
            },
            "greedy" => StrategicPolicy::Model {
                model: strategic_model.as_ref().unwrap(),
                mode: PolicyMode::Greedy,
            },
            other => return Err(format!("unknown strategic mode: {other}")),
        };
        strategic_play_episode(cat, &recipe, seed, policy, &tactical_model, &runner_cfg)
    })
    .map_err(to_nif_err)?;

    let mut strategic_terms = Vec::with_capacity(res.strategic.len());
    for row in res.strategic {
        let action_count = row.frame.actions.len();
        strategic_terms.push(StrategicDecisionTerm {
            frame: encode_frame(env, &row.frame)?,
            action_count,
            selected: row.selected,
            behavior: row.behavior,
            floors: row.floors,
            boss_clears: row.boss_clears,
            done: row.done,
            step_progress: row.step_progress,
            step_win: row.step_win,
            value: row.value.to_vec(),
        });
    }

    let mut combat_terms = Vec::with_capacity(res.combats.len());
    for combat in res.combats {
        let mut decs = Vec::with_capacity(combat.decisions.len());
        for d in combat.decisions {
            let action_count = d.frame.actions.len();
            decs.push(TacticalDecisionTerm {
                frame: encode_frame(env, &d.frame)?,
                action_count,
                policy: d.policy,
                selected: d.selected,
                value: d.value.to_vec(),
            });
        }
        combat_terms.push(CompletedCombatTerm {
            outcome: TacticalOutcomeTerm {
                won: combat.outcome.won,
                hp: combat.outcome.hp,
                hp_fraction: combat.outcome.hp_fraction,
                utility: combat.outcome.utility,
            },
            deck_size: combat.deck_size,
            act: combat.act.as_str().to_owned(),
            floor: combat.floor,
            decisions: decs,
        });
    }

    let boss_clears = res
        .boss_clears
        .into_iter()
        .map(|(k, v)| (k.as_str().to_owned(), v))
        .collect();

    Ok(StrategicEpisodeTerm {
        status: res.status.as_str().to_owned(),
        steps: res.steps,
        won: res.won,
        floors: res.floors,
        boss_clears,
        strategic: strategic_terms,
        combats: combat_terms,
        decision_mix: DecisionMixTerm {
            card_claims: res.decision_mix.card_claims,
            card_skips: res.decision_mix.card_skips,
            gold_claims: res.decision_mix.gold_claims,
            gold_skips: res.decision_mix.gold_skips,
            rests: res.decision_mix.rests,
            smiths: res.decision_mix.smiths,
            shop_buys: res.decision_mix.shop_buys,
            shop_removals: res.decision_mix.shop_removals,
            elites_entered: res.decision_mix.elites_entered,
        },
        preview_fallbacks: res.preview_fallbacks,
        handoff_decisions: res.handoff_decisions,
    })
}

#[rustler::nif(schedule = "DirtyCpu")]
fn strategic_export_frames_nif<'a>(
    env: Env<'a>,
    tactical_cfg_json: String,
    tactical_weights: Binary<'a>,
) -> NifResult<Vec<StrategicExportFrameTerm<'a>>> {
    let tactical_model = parse_model(&tactical_cfg_json, &tactical_weights).map_err(to_nif_err)?;
    let frames = run_with_large_stack(move || {
        let cat = catalog()?;
        strategic_export_frames(cat, &tactical_model)
    })
    .map_err(to_nif_err)?;
    let mut out = Vec::with_capacity(frames.len());
    for f in frames {
        let action_count = f.prepared.actions.len();
        out.push(StrategicExportFrameTerm {
            kind: f.kind,
            act: f.act.as_str().to_owned(),
            run_json: f.run_json,
            actions_debug: f.actions_debug,
            compact_json: serde_json::to_string(&f.compact_json)
                .map_err(|e| to_nif_err(e.to_string()))?,
            action_count,
            frame: encode_frame(env, &f.prepared)?,
        });
    }
    Ok(out)
}

rustler::init!("Elixir.SpireML.Native");
