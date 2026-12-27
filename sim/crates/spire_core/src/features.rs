//! Tactical feature extraction (v3) into `PreparedFrame`, matching
//! `SpireTactical.Features` (`ml/portable/spire_tactical/features.ex`).

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::sync::{Arc, OnceLock};

use serde_json::{json, Map, Value};

use crate::consequence::{ActorConsequence, TargetConsequence};
use crate::enemies::{m2b_host, EnemyIntentOps, EnemyMoveOps, EnemyPatternOps};
use crate::model_observation::{
    activation_source, canonical_json, direct_action_source, source_kind_for, CachedCard,
    CachedEnemyPattern, CachedPotion, CachedPower, CombatActionRef, StaticObservationCache,
};
use crate::position::{ActionPreview, PositionFrame};
use crate::powers::ActivePowerOps;
use crate::subsystems::OrbsOps;
use crate::tensor::{
    tactical_vocab, ActionJoin, EncodedToken, FastPreparedAction, FastPreparedEntity,
    FastPreparedFrame, PreparedAction, PreparedEntity, PreparedFrame, TokenSpec, Vocab,
    ACTION_SCALAR_WIDTH, ACTOR_DELTA_WIDTH, ENTITY_FIELD_WIDTH, TOKEN_NUMBER_WIDTH,
};
use crate::types::{
    Actor, ActorRole, ChoiceCandidate, ChooseEnemyTarget, Combat, EnemySelectionKind, EnemyTrait,
    OrbBoard, OrbType, Stance, Status,
};

pub const FEATURES_VERSION: u32 = 3;
const ORDERED_PATH_WIDTH: usize = 16;

const ROLES: [&str; 6] = ["context", "player", "enemy", "card", "relic", "power"];
const ZONES: [&str; 10] = [
    "hand",
    "known_top",
    "known_draw",
    "discard",
    "exhaust",
    "supply",
    "playing",
    "scry",
    "attached",
    "powers",
];
const RESOURCES: [&str; 8] = [
    "hp",
    "max_hp",
    "block",
    "energy",
    "strength",
    "weak",
    "vulnerable",
    "miracles",
];

const DROPPED_MAP_KEYS: [&str; 6] = [
    "op",
    "rarity",
    "character",
    "upgrade",
    "printed_cost",
    "on_master_deck_remove",
];

const SCOPE_ANCESTORS: [&str; 5] = ["then", "else", "condition", "yes", "no"];

/// Scales a numeric value by the unit's `@scales` divisor from `SpireTactical.Features`.
pub fn scale_value(unit: &str, amount: f64) -> f32 {
    let denom = match unit {
        "hp" | "max_hp" | "block" => 20.0,
        "damage" | "strength" | "count" | "turns" | "poison_delta" => 8.0,
        "energy" | "die_step" => 6.0,
        "weak" | "vulnerable" => 4.0,
        "miracles" => 5.0,
        "gold" => 70.0,
        _ => 8.0,
    };
    (amount / denom) as f32
}

#[inline]
pub fn flag(cond: bool) -> f32 {
    if cond {
        1.0
    } else {
        0.0
    }
}

/// Erlang/Elixir term ordering representation for entity keys and canonical terms:
/// `number < atom < tuple (arity, then elements) < list < string (bitstring)`.
#[derive(Debug, Clone)]
pub(crate) enum ElixirTerm {
    Int(i64),
    Float(f64),
    Atom(String),
    Tuple(Vec<ElixirTerm>),
    List(Vec<ElixirTerm>),
    Str(String),
    Shared(Arc<ElixirTerm>),
}

impl ElixirTerm {
    #[inline]
    fn deref_term(&self) -> &Self {
        match self {
            Self::Shared(inner) => inner.deref_term(),
            other => other,
        }
    }
}

#[inline]
fn normalize_f64(f: f64) -> f64 {
    if f == 0.0 {
        0.0
    } else {
        f
    }
}

impl PartialEq for ElixirTerm {
    fn eq(&self, other: &Self) -> bool {
        match (self.deref_term(), other.deref_term()) {
            (Self::Int(a), Self::Int(b)) => a == b,
            (Self::Float(a), Self::Float(b)) => {
                normalize_f64(*a).to_bits() == normalize_f64(*b).to_bits()
            }
            (Self::Atom(a), Self::Atom(b)) => a == b,
            (Self::Tuple(a), Self::Tuple(b)) => a == b,
            (Self::List(a), Self::List(b)) => a == b,
            (Self::Str(a), Self::Str(b)) => a == b,
            _ => false,
        }
    }
}

impl Eq for ElixirTerm {}

impl ElixirTerm {
    fn type_rank(&self) -> u8 {
        match self.deref_term() {
            Self::Int(_) | Self::Float(_) => 0,
            Self::Atom(_) => 1,
            Self::Tuple(_) => 2,
            Self::List(_) => 3,
            Self::Str(_) => 4,
            Self::Shared(_) => unreachable!(),
        }
    }

    pub(crate) fn atom(s: &str) -> Self {
        Self::Atom(s.to_owned())
    }

    pub(crate) fn opt_int(v: Option<usize>) -> Self {
        match v {
            Some(n) => Self::Int(n as i64),
            None => Self::Atom("nil".to_owned()),
        }
    }

    pub(crate) fn tuple2(a: Self, b: Self) -> Self {
        Self::Tuple(vec![a, b])
    }

    pub(crate) fn tuple3(a: Self, b: Self, c: Self) -> Self {
        Self::Tuple(vec![a, b, c])
    }

    pub(crate) fn tuple4(a: Self, b: Self, c: Self, d: Self) -> Self {
        Self::Tuple(vec![a, b, c, d])
    }
}

impl Ord for ElixirTerm {
    fn cmp(&self, other: &Self) -> Ordering {
        let a = self.deref_term();
        let b = other.deref_term();
        let ra = a.type_rank();
        let rb = b.type_rank();
        if ra != rb {
            return ra.cmp(&rb);
        }
        match (a, b) {
            (Self::Int(a), Self::Int(b)) => a.cmp(b),
            (Self::Int(a), Self::Float(b)) => (*a as f64)
                .total_cmp(&normalize_f64(*b))
                .then(Ordering::Less),
            (Self::Float(a), Self::Int(b)) => normalize_f64(*a)
                .total_cmp(&(*b as f64))
                .then(Ordering::Greater),
            (Self::Float(a), Self::Float(b)) => normalize_f64(*a).total_cmp(&normalize_f64(*b)),
            (Self::Atom(a), Self::Atom(b)) => a.cmp(b),
            (Self::Tuple(a), Self::Tuple(b)) => a.len().cmp(&b.len()).then_with(|| a.cmp(b)),
            (Self::List(a), Self::List(b)) => a.cmp(b),
            (Self::Str(a), Self::Str(b)) => a.cmp(b),
            _ => Ordering::Equal,
        }
    }
}

impl PartialOrd for ElixirTerm {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl std::hash::Hash for ElixirTerm {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        let t = self.deref_term();
        t.type_rank().hash(state);
        match t {
            Self::Int(n) => {
                0u8.hash(state);
                n.hash(state);
            }
            Self::Float(f) => {
                1u8.hash(state);
                normalize_f64(*f).to_bits().hash(state);
            }
            Self::Atom(s) | Self::Str(s) => s.hash(state),
            Self::Tuple(v) | Self::List(v) => v.hash(state),
            Self::Shared(_) => unreachable!(),
        }
    }
}

/// Converts a normalized observation JSON `Value` into an `ElixirTerm` matching
/// `SpireTactical.Features.canonical/1`.
pub(crate) fn canonical_term(value: &Value) -> ElixirTerm {
    match value {
        Value::Null => ElixirTerm::atom("nil"),
        Value::Bool(true) => ElixirTerm::atom("true"),
        Value::Bool(false) => ElixirTerm::atom("false"),
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                ElixirTerm::Int(i)
            } else {
                ElixirTerm::Float(n.as_f64().unwrap_or(0.0))
            }
        }
        Value::String(s) => ElixirTerm::Atom(s.clone()),
        Value::Array(items) => ElixirTerm::List(items.iter().map(canonical_term).collect()),
        Value::Object(map) => {
            if map.get("ordering").and_then(Value::as_str) == Some("unordered") {
                if let Some(Value::Array(items)) = map.get("items") {
                    // %{ordering: :unordered, items: %MapSet{}}
                    let mut set_items: Vec<ElixirTerm> = items.iter().map(canonical_term).collect();
                    set_items.sort();
                    let pairs = vec![
                        ElixirTerm::tuple2(
                            ElixirTerm::atom("items"),
                            ElixirTerm::tuple2(
                                ElixirTerm::atom("set"),
                                ElixirTerm::List(set_items),
                            ),
                        ),
                        ElixirTerm::tuple2(
                            ElixirTerm::atom("ordering"),
                            ElixirTerm::atom("unordered"),
                        ),
                    ];
                    return ElixirTerm::tuple2(ElixirTerm::atom("map"), ElixirTerm::List(pairs));
                }
                if let Some(Value::Array(mult)) = map.get("multiplicities") {
                    // %{ordering: :unordered, multiplicities: %{item => count}}
                    let mut mult_pairs: Vec<ElixirTerm> = mult
                        .iter()
                        .filter_map(|entry| {
                            let obj = entry.as_object()?;
                            let k = canonical_term(obj.get("key")?);
                            let c = canonical_term(obj.get("count")?);
                            Some(ElixirTerm::tuple2(k, c))
                        })
                        .collect();
                    mult_pairs.sort();
                    let pairs = vec![
                        ElixirTerm::tuple2(
                            ElixirTerm::atom("multiplicities"),
                            ElixirTerm::tuple2(
                                ElixirTerm::atom("map"),
                                ElixirTerm::List(mult_pairs),
                            ),
                        ),
                        ElixirTerm::tuple2(
                            ElixirTerm::atom("ordering"),
                            ElixirTerm::atom("unordered"),
                        ),
                    ];
                    return ElixirTerm::tuple2(ElixirTerm::atom("map"), ElixirTerm::List(pairs));
                }
            }
            let mut pairs: Vec<ElixirTerm> = map
                .iter()
                .map(|(k, v)| ElixirTerm::tuple2(ElixirTerm::Atom(k.clone()), canonical_term(v)))
                .collect();
            pairs.sort();
            ElixirTerm::tuple2(ElixirTerm::atom("map"), ElixirTerm::List(pairs))
        }
    }
}

/// Unmaterialized entity specification before sorting and board slot assignment.
#[derive(Debug, Clone)]
pub(crate) struct EntitySpec {
    pub role: &'static str,
    pub zone: Option<&'static str>,
    pub position: Option<usize>,
    pub count: usize,
    pub actor_resources: Option<ActorResourceSnapshot>,
    pub mechanics: Value,
    pub actor_roles: HashMap<String, String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct ActorResourceSnapshot {
    pub hp: i64,
    pub max_hp: i64,
    pub block: i64,
    pub energy: i64,
    pub strength: i64,
    pub weak: i64,
    pub vulnerable: i64,
    pub miracles: i64,
}

impl ActorResourceSnapshot {
    pub(crate) fn from_value(actor: &Value) -> Self {
        let get = |k: &str| actor.get(k).and_then(Value::as_i64).unwrap_or(0);
        Self {
            hp: get("hp"),
            max_hp: get("max_hp"),
            block: get("block"),
            energy: get("energy"),
            strength: get("strength"),
            weak: get("weak"),
            vulnerable: get("vulnerable"),
            miracles: get("miracles"),
        }
    }

    fn get(&self, name: &str) -> i64 {
        match name {
            "hp" => self.hp,
            "max_hp" => self.max_hp,
            "block" => self.block,
            "energy" => self.energy,
            "strength" => self.strength,
            "weak" => self.weak,
            "vulnerable" => self.vulnerable,
            "miracles" => self.miracles,
            _ => 0,
        }
    }
}

pub(crate) fn make_entity(
    role: &'static str,
    zone: Option<&'static str>,
    position: Option<usize>,
    count: usize,
    actor: Option<&Value>,
    mechanics: Value,
    actor_roles: &HashMap<String, String>,
) -> EntitySpec {
    EntitySpec {
        role,
        zone,
        position,
        count,
        actor_resources: actor.map(ActorResourceSnapshot::from_value),
        mechanics,
        actor_roles: actor_roles.clone(),
    }
}

pub(crate) fn make_run_entity(
    role: &'static str,
    mechanics: Value,
    index: Option<usize>,
) -> EntitySpec {
    EntitySpec {
        role,
        zone: None,
        position: index,
        count: 1,
        actor_resources: None,
        mechanics,
        actor_roles: HashMap::new(),
    }
}

pub(crate) fn ordered_entities(
    items: &[Value],
    key: &'static str,
    role: &'static str,
) -> Vec<(ElixirTerm, EntitySpec)> {
    items
        .iter()
        .enumerate()
        .map(|(index, item)| {
            let mut m = Map::new();
            m.insert(key.to_owned(), item.clone());
            (
                ElixirTerm::tuple2(ElixirTerm::atom(key), ElixirTerm::Int(index as i64)),
                make_run_entity(role, Value::Object(m), Some(index)),
            )
        })
        .collect()
}

/// Collapses identical entity specifications into a single counted entity with sorted key list.
pub(crate) fn collapse_entities(
    entries: Vec<(ElixirTerm, EntitySpec)>,
) -> Vec<(ElixirTerm, EntitySpec)> {
    let mut grouped: HashMap<
        (String, String, Option<usize>, String),
        (EntitySpec, Vec<ElixirTerm>),
    > = HashMap::new();
    for (key, spec) in entries {
        let group_key = (
            spec.role.to_owned(),
            spec.zone.unwrap_or("nil").to_owned(),
            spec.position,
            canonical_json(&spec.mechanics),
        );
        grouped
            .entry(group_key)
            .and_modify(|(_, keys)| keys.push(key.clone()))
            .or_insert_with(|| (spec, vec![key]));
    }
    grouped
        .into_values()
        .map(|(mut spec, mut keys)| {
            keys.sort();
            spec.count = keys.len();
            (ElixirTerm::List(keys), spec)
        })
        .collect()
}

/// Sorts entities in exact Elixir `board/2` order and assigns slots (`0` = context, `1..` = sorted).
pub(crate) fn build_board(
    context: EntitySpec,
    mut entries: Vec<(ElixirTerm, EntitySpec)>,
) -> (Vec<PreparedEntity>, HashMap<ElixirTerm, i32>) {
    entries.sort_by(|(ka, sa), (kb, sb)| {
        sa.role
            .cmp(sb.role)
            .then_with(|| sa.zone.unwrap_or("nil").cmp(sb.zone.unwrap_or("nil")))
            .then_with(|| ElixirTerm::opt_int(sa.position).cmp(&ElixirTerm::opt_int(sb.position)))
            .then_with(|| ka.cmp(kb))
    });

    let mut entities = Vec::with_capacity(entries.len() + 1);
    entities.push(materialize_entity(&context));

    let mut slots = HashMap::with_capacity(entries.len());
    for (idx, (key, spec)) in entries.into_iter().enumerate() {
        let slot = (idx + 1) as i32;
        match key {
            ElixirTerm::List(keys) => {
                for k in keys {
                    slots.insert(k, slot);
                }
            }
            single => {
                slots.insert(single, slot);
            }
        }
        entities.push(materialize_entity(&spec));
    }

    (entities, slots)
}

pub fn build_entity_fields(
    role: &str,
    zone: Option<&str>,
    position: Option<usize>,
    count: usize,
    actor: Option<&Value>,
) -> [f32; ENTITY_FIELD_WIDTH] {
    let snap = actor.map(ActorResourceSnapshot::from_value);
    build_entity_fields_inner(role, zone, position, count, snap.as_ref())
}

fn build_entity_fields_inner(
    role: &str,
    zone: Option<&str>,
    position: Option<usize>,
    count: usize,
    actor: Option<&ActorResourceSnapshot>,
) -> [f32; ENTITY_FIELD_WIDTH] {
    let mut fields = [0.0f32; ENTITY_FIELD_WIDTH];
    let mut i = 0;
    for r in ROLES {
        fields[i] = flag(r == role);
        i += 1;
    }
    for z in ZONES {
        fields[i] = flag(zone == Some(z));
        i += 1;
    }
    for res in RESOURCES {
        let v = actor.map_or(0, |a| a.get(res));
        fields[i] = scale_value(res, v as f64);
        i += 1;
    }
    fields[i] = match actor {
        Some(a) if a.max_hp > 0 => (a.hp as f64 / a.max_hp as f64) as f32,
        _ => 0.0,
    };
    fields[i + 1] = scale_value("count", count as f64);
    fields[i + 2] = flag(position.is_some());
    fields[i + 3] = scale_value("count", position.unwrap_or(0) as f64);
    fields
}

fn materialize_entity(spec: &EntitySpec) -> PreparedEntity {
    let fields = build_entity_fields_inner(
        spec.role,
        spec.zone,
        spec.position,
        spec.count,
        spec.actor_resources.as_ref(),
    );
    let tokens = entity_tokens(&spec.mechanics, &spec.actor_roles);
    PreparedEntity { fields, tokens }
}

fn entity_tokens(mechanics: &Value, roles: &HashMap<String, String>) -> Vec<TokenSpec> {
    let mut out = vec![make_token("entity", "node/record", &[], 0, 0.0)];
    if let Some(map) = mechanics.as_object() {
        let mut keys: Vec<&String> = map.keys().collect();
        keys.sort();
        let path = [PathSegment::Field("entity")];
        for key in keys {
            let child = &map[key];
            walk_into(child, key, &path, 1, roles, false, &mut out);
        }
    }
    out
}

#[derive(Clone, Copy)]
enum PathSegment<'a> {
    Field(&'a str),
    Pos(usize),
}

/// Walks a normalized mechanics JSON value into `TokenSpec`s matching `SpireTactical.Features.walk/5`.
pub fn walk_value(
    value: &Value,
    field: &str,
    depth: usize,
    roles: &HashMap<String, String>,
) -> Vec<TokenSpec> {
    let mut out = Vec::new();
    walk_into(value, field, &[], depth, roles, false, &mut out);
    out
}

/// Determines whether a bare JSON string under `field` (within an object that may have `"op"`)
/// represents an Elixir binary string (actor ID / card copy ID) rather than an Elixir atom.
fn is_binary_string_field(
    field: &str,
    value: &str,
    parent_has_op: bool,
    path: &[PathSegment<'_>],
) -> bool {
    match field {
        "owner" | "actor" | "anchor" | "chosen_enemy" | "chosen_player" | "card" | "copy"
        | "chosen_card" | "id" | "key" => true,
        "target" => parent_has_op,
        "source" => !matches!(value, "nonphysical" | "shared_physical_supply"),
        "item" | "member" => {
            path.iter().rev().find_map(|seg| match seg {
                PathSegment::Field(f) => Some(*f),
                PathSegment::Pos(_) => None,
            }) == Some("targets")
        }
        _ => false,
    }
}

/// Pre-walked static mechanics tokens (both symbolic `TokenSpec`s and pre-encoded
/// tactical vocab `EncodedToken`s) cached once per immutable catalog entity.
#[derive(Debug, Clone)]
pub struct PrewalkedTokens {
    pub specs: Arc<[TokenSpec]>,
    pub tactical: Arc<[EncodedToken]>,
    /// Any `is_binary_string_field` string values encountered during pre-walking.
    /// If none of these keys exist in `actor_roles`, `specs` and `tactical` are
    /// guaranteed identical to walking with `actor_roles`.
    pub binary_strings: Arc<[String]>,
}

impl PrewalkedTokens {
    #[inline]
    pub fn can_reuse(&self, roles: &HashMap<String, String>) -> bool {
        self.binary_strings.is_empty() || !self.binary_strings.iter().any(|s| roles.contains_key(s))
    }

    pub fn from_specs(specs: Vec<TokenSpec>, mut binary_strings: Vec<String>) -> Self {
        binary_strings.sort();
        binary_strings.dedup();
        let vocab = tactical_vocab();
        let tactical: Vec<EncodedToken> = vocab.encode_tokens(&specs);
        Self {
            specs: Arc::from(specs),
            tactical: Arc::from(tactical),
            binary_strings: Arc::from(binary_strings),
        }
    }
}

/// Pre-walked enemy move tokens split around the dynamic `"idle_status"` key so
/// any `Option<&str>` (`None`, `Some("stunned")`, `Some("sleeping")`) can be spliced
/// in exact alphabetical key order without cloning or walking the move `Value`.
#[derive(Debug, Clone)]
pub struct PrewalkedEnemyMove {
    pub before_idle: PrewalkedTokens,
    pub after_idle: PrewalkedTokens,
}

impl PrewalkedEnemyMove {
    #[inline]
    pub fn can_reuse(&self, roles: &HashMap<String, String>) -> bool {
        self.before_idle.can_reuse(roles) && self.after_idle.can_reuse(roles)
    }

    pub fn idle_status_token(status: &str) -> TokenSpec {
        let path = [PathSegment::Field("entity"), PathSegment::Field("intent")];
        make_token("idle_status", &prefixed("enum/", status), &path, 2, 0.0)
    }

    pub fn idle_status_encoded(status: &str) -> EncodedToken {
        tactical_vocab().encode_token(&Self::idle_status_token(status))
    }
}

/// Pre-walks a static normalized mechanics `Value` at `(field, ancestor_fields, depth)`
/// with empty `actor_roles`, recording any binary-string candidates for soundness checks.
pub(crate) fn prewalk_value(
    value: &Value,
    field: &str,
    ancestor_fields: &[&str],
    depth: usize,
) -> PrewalkedTokens {
    let empty_roles = HashMap::new();
    let path: Vec<PathSegment<'_>> = ancestor_fields
        .iter()
        .map(|f| PathSegment::Field(f))
        .collect();
    let mut specs = Vec::new();
    let mut binary_strings = Vec::new();
    walk_into_inner(
        value,
        field,
        &path,
        depth,
        &empty_roles,
        false,
        &mut specs,
        Some(&mut binary_strings),
    );
    PrewalkedTokens::from_specs(specs, binary_strings)
}

/// Pre-walks a static normalized `EnemyMove` `Value` under `field = "intent"`,
/// `path = [Field("entity")]`, `depth = 1`, split around `"idle_status"`.
pub(crate) fn prewalk_enemy_move(value: &Value) -> PrewalkedEnemyMove {
    let empty_roles = HashMap::new();
    let path = [PathSegment::Field("entity")];
    let child_path = [PathSegment::Field("entity"), PathSegment::Field("intent")];

    let mut before_specs = Vec::new();
    let mut before_bin = Vec::new();
    let mut after_specs = Vec::new();
    let mut after_bin = Vec::new();

    if let Some(map) = value.as_object() {
        let has_op = map.get("op").and_then(Value::as_str).is_some();
        let op = map.get("op").and_then(Value::as_str).unwrap_or("record");
        before_specs.push(make_token("intent", &prefixed("node/", op), &path, 1, 0.0));

        let mut keys: Vec<&String> = map
            .keys()
            .filter(|k| !DROPPED_MAP_KEYS.contains(&k.as_str()))
            .filter(|k| !k.chars().all(|c| c.is_ascii_digit()))
            .filter(|k| k.as_str() != "idle_status")
            .collect();
        keys.sort();

        for key in keys {
            if key.as_str() < "idle_status" {
                walk_into_inner(
                    &map[key],
                    key,
                    &child_path,
                    2,
                    &empty_roles,
                    has_op,
                    &mut before_specs,
                    Some(&mut before_bin),
                );
            } else {
                walk_into_inner(
                    &map[key],
                    key,
                    &child_path,
                    2,
                    &empty_roles,
                    has_op,
                    &mut after_specs,
                    Some(&mut after_bin),
                );
            }
        }
    }

    PrewalkedEnemyMove {
        before_idle: PrewalkedTokens::from_specs(before_specs, before_bin),
        after_idle: PrewalkedTokens::from_specs(after_specs, after_bin),
    }
}

/// Pre-walked static `combat_rules` tokens for the context entity (slot 0).
pub(crate) fn prewalk_combat_rules() -> &'static PrewalkedTokens {
    static RULES: OnceLock<PrewalkedTokens> = OnceLock::new();
    RULES.get_or_init(|| {
        let val = crate::model_observation::combat_rules_value();
        prewalk_value(&val, "rules", &["entity"], 1)
    })
}

/// Pre-walked static `orb_effects` tokens for each orb type.
pub(crate) fn prewalk_orb_effects(orb: OrbType) -> &'static PrewalkedTokens {
    static DARK: OnceLock<PrewalkedTokens> = OnceLock::new();
    static FROST: OnceLock<PrewalkedTokens> = OnceLock::new();
    static LIGHTNING: OnceLock<PrewalkedTokens> = OnceLock::new();
    let slot = match orb {
        OrbType::Dark => &DARK,
        OrbType::Frost => &FROST,
        OrbType::Lightning => &LIGHTNING,
    };
    slot.get_or_init(|| {
        let val = crate::model_observation::orb_effect_value(orb);
        prewalk_value(&val, "orb_effects", &["entity"], 1)
    })
}

fn walk_into<'a>(
    value: &'a Value,
    field: &'a str,
    path: &[PathSegment<'a>],
    depth: usize,
    roles: &HashMap<String, String>,
    parent_has_op: bool,
    out: &mut Vec<TokenSpec>,
) {
    walk_into_inner(value, field, path, depth, roles, parent_has_op, out, None);
}

#[allow(clippy::too_many_arguments)]
fn walk_into_inner<'a>(
    value: &'a Value,
    field: &'a str,
    path: &[PathSegment<'a>],
    depth: usize,
    roles: &HashMap<String, String>,
    parent_has_op: bool,
    out: &mut Vec<TokenSpec>,
    mut record_binary: Option<&mut Vec<String>>,
) {
    match value {
        Value::Null => {}
        Value::Bool(b) => {
            let tag = if *b { "enum/true" } else { "enum/false" };
            out.push(make_token(field, tag, path, depth, 0.0));
        }
        Value::Number(n) => {
            let amount = n.as_f64().unwrap_or(0.0);
            out.push(make_token(
                field,
                "atom/number",
                path,
                depth,
                scale_value(field, amount),
            ));
        }
        Value::String(s) => {
            if is_binary_string_field(field, s, parent_has_op, path) {
                if let Some(rec) = record_binary.as_deref_mut() {
                    rec.push(s.clone());
                }
                if let Some(role) = roles.get(s) {
                    out.push(make_token(
                        field,
                        &prefixed("actor_ref/", role),
                        path,
                        depth,
                        0.0,
                    ));
                }
            } else {
                out.push(make_token(field, &prefixed("enum/", s), path, depth, 0.0));
            }
        }
        Value::Array(items) => {
            walk_ordered_inner(items, field, path, depth, roles, out, record_binary);
        }
        Value::Object(map) => {
            // 1. Literal quantity: %{op: :literal, unit: unit, value: value}
            if map.get("op").and_then(Value::as_str) == Some("literal") {
                if let (Some(unit), Some(val)) = (
                    map.get("unit").and_then(Value::as_str),
                    map.get("value").and_then(Value::as_f64),
                ) {
                    out.push(make_token(
                        field,
                        &prefixed("quantity/", unit),
                        path,
                        depth,
                        scale_value(unit, val),
                    ));
                    return;
                }
            }

            // 2. Probability: %{favorable: num, total: den}
            if let (Some(num), Some(den)) = (
                map.get("favorable").and_then(Value::as_f64),
                map.get("total").and_then(Value::as_f64),
            ) {
                let prob = if den != 0.0 { (num / den) as f32 } else { 0.0 };
                out.push(make_token(field, "atom/probability", path, depth, prob));
                return;
            }

            // 3. Ordered wrapper: %{ordering: :ordered, items: [...]}
            if map.get("ordering").and_then(Value::as_str) == Some("ordered") {
                if let Some(Value::Array(items)) = map.get("items") {
                    walk_ordered_inner(items, field, path, depth, roles, out, record_binary);
                    return;
                }
            }

            // 4. Unordered bag: %{ordering: :unordered, multiplicities: [{key, count}, ...]}
            if map.get("ordering").and_then(Value::as_str) == Some("unordered") {
                if let Some(Value::Array(entries)) = map.get("multiplicities") {
                    out.push(make_token(field, "atom/bag", path, depth, 0.0));
                    let mut walked_entries: Vec<Vec<TokenSpec>> = Vec::with_capacity(entries.len());
                    for entry in entries {
                        if let Some(obj) = entry.as_object() {
                            if let (Some(item), Some(count)) =
                                (obj.get("key"), obj.get("count").and_then(Value::as_f64))
                            {
                                let mult = scale_value("count", count);
                                let mut tokens = Vec::new();
                                walk_into_inner(
                                    item,
                                    "member",
                                    path,
                                    depth + 1,
                                    roles,
                                    false,
                                    &mut tokens,
                                    record_binary.as_deref_mut(),
                                );
                                for t in &mut tokens {
                                    t.numbers[4] *= mult;
                                }
                                walked_entries.push(tokens);
                            }
                        }
                    }
                    walked_entries.sort_by(|a, b| cmp_token_slice_elixir(a, b));
                    for entry in walked_entries {
                        out.extend(entry);
                    }
                    return;
                }

                // 5. Unordered set: %{ordering: :unordered, items: [...]}
                if let Some(Value::Array(items)) = map.get("items") {
                    out.push(make_token(field, "atom/set", path, depth, 0.0));
                    let member_path = path.to_vec();
                    let in_targets = field == "targets";
                    let mut walked_members: Vec<Vec<TokenSpec>> = Vec::with_capacity(items.len());
                    for item in items {
                        let mut tokens = Vec::new();
                        if in_targets {
                            if let Some(s) = item.as_str() {
                                if let Some(rec) = record_binary.as_deref_mut() {
                                    rec.push(s.to_owned());
                                }
                                if let Some(role) = roles.get(s) {
                                    tokens.push(make_token(
                                        "member",
                                        &prefixed("actor_ref/", role),
                                        &member_path,
                                        depth + 1,
                                        0.0,
                                    ));
                                }
                            } else {
                                walk_into_inner(
                                    item,
                                    "member",
                                    &member_path,
                                    depth + 1,
                                    roles,
                                    false,
                                    &mut tokens,
                                    record_binary.as_deref_mut(),
                                );
                            }
                        } else {
                            walk_into_inner(
                                item,
                                "member",
                                &member_path,
                                depth + 1,
                                roles,
                                false,
                                &mut tokens,
                                record_binary.as_deref_mut(),
                            );
                        }
                        walked_members.push(tokens);
                    }
                    walked_members.sort_by(|a, b| cmp_token_slice_elixir(a, b));
                    for m in walked_members {
                        out.extend(m);
                    }
                    return;
                }
            }

            // 6. Explicit $tuple wrapper (if any)
            if map.len() == 1 {
                if let Some(Value::Array(items)) = map.get("$tuple") {
                    walk_ordered_inner(items, field, path, depth, roles, out, record_binary);
                    return;
                }
            }

            // 7. Generic map / AST node
            let has_op = map.get("op").and_then(Value::as_str).is_some();
            let op = map.get("op").and_then(Value::as_str).unwrap_or("record");
            out.push(make_token(field, &prefixed("node/", op), path, depth, 0.0));

            let mut child_path = Vec::with_capacity(path.len() + 1);
            child_path.extend_from_slice(path);
            child_path.push(PathSegment::Field(field));

            let mut keys: Vec<&String> = map
                .keys()
                .filter(|k| !DROPPED_MAP_KEYS.contains(&k.as_str()))
                .filter(|k| !k.chars().all(|c| c.is_ascii_digit()))
                .collect();
            keys.sort();

            for key in keys {
                walk_into_inner(
                    &map[key],
                    key,
                    &child_path,
                    depth + 1,
                    roles,
                    has_op,
                    out,
                    record_binary.as_deref_mut(),
                );
            }
        }
    }
}

fn walk_ordered_inner<'a>(
    items: &'a [Value],
    field: &'a str,
    path: &[PathSegment<'a>],
    depth: usize,
    roles: &HashMap<String, String>,
    out: &mut Vec<TokenSpec>,
    mut record_binary: Option<&mut Vec<String>>,
) {
    out.push(make_token(
        field,
        "atom/sequence",
        path,
        depth,
        scale_value("count", items.len() as f64),
    ));
    let mut child_path = Vec::with_capacity(path.len() + 1);
    child_path.extend_from_slice(path);
    let in_targets = field == "targets";
    for (idx, item) in items.iter().enumerate() {
        child_path.push(PathSegment::Pos(idx + 1));
        if in_targets {
            if let Some(s) = item.as_str() {
                if let Some(rec) = record_binary.as_deref_mut() {
                    rec.push(s.to_owned());
                }
                if let Some(role) = roles.get(s) {
                    out.push(make_token(
                        "item",
                        &prefixed("actor_ref/", role),
                        &child_path,
                        depth + 1,
                        0.0,
                    ));
                }
            } else {
                walk_into_inner(
                    item,
                    "item",
                    &child_path,
                    depth + 1,
                    roles,
                    false,
                    out,
                    record_binary.as_deref_mut(),
                );
            }
        } else {
            walk_into_inner(
                item,
                "item",
                &child_path,
                depth + 1,
                roles,
                false,
                out,
                record_binary.as_deref_mut(),
            );
        }
        child_path.pop();
    }
}

fn make_token(
    field: &str,
    tag: &str,
    path: &[PathSegment<'_>],
    depth: usize,
    amount: f32,
) -> TokenSpec {
    let mut positions = [0.0f32; ORDERED_PATH_WIDTH];
    let mut pos_count = 0usize;
    let mut last_ancestor: Option<&str> = None;
    let mut scoped_ancestor: Option<&str> = None;

    for seg in path {
        match *seg {
            PathSegment::Pos(p) => {
                if pos_count < ORDERED_PATH_WIDTH {
                    positions[pos_count] = scale_value("count", p as f64);
                }
                pos_count += 1;
            }
            PathSegment::Field(f) => {
                last_ancestor = Some(f);
                if SCOPE_ANCESTORS.contains(&f) {
                    scoped_ancestor = Some(f);
                }
            }
        }
    }

    let scope = scoped_ancestor.or(last_ancestor).unwrap_or("nil");

    let mut numbers = [0.0f32; TOKEN_NUMBER_WIDTH];
    numbers[0] = amount;
    numbers[1] = (depth as f64 / 16.0) as f32;
    numbers[2] = (pos_count as f64 / ORDERED_PATH_WIDTH as f64) as f32;
    numbers[3] = flag(amount != 0.0);
    numbers[4] = 1.0;
    let copy_len = pos_count.min(ORDERED_PATH_WIDTH);
    numbers[5..5 + copy_len].copy_from_slice(&positions[..copy_len]);

    TokenSpec {
        field: prefixed("field/", field),
        tag: tag.to_owned(),
        scope: prefixed("scope/", scope),
        numbers,
    }
}

#[inline]
fn prefixed(prefix: &str, value: &str) -> String {
    let mut s = String::with_capacity(prefix.len() + value.len());
    s.push_str(prefix);
    s.push_str(value);
    s
}

/// Compares two `TokenSpec`s in exact Erlang/Elixir term order for `{{:field, f}, tag, {:scope, s}, numbers}`:
/// bare atom tags (`"atom/..."`) sort BEFORE tuple tags (`"actor_ref/..."`, `"enum/..."`, `"node/..."`, `"quantity/..."`).
fn cmp_token_elixir(a: &TokenSpec, b: &TokenSpec) -> Ordering {
    a.field
        .cmp(&b.field)
        .then_with(|| {
            let a_atom = a.tag.starts_with("atom/");
            let b_atom = b.tag.starts_with("atom/");
            b_atom.cmp(&a_atom).then_with(|| a.tag.cmp(&b.tag))
        })
        .then_with(|| a.scope.cmp(&b.scope))
        .then_with(|| {
            for (x, y) in a.numbers.iter().zip(b.numbers.iter()) {
                let ord = x.total_cmp(y);
                if ord != Ordering::Equal {
                    return ord;
                }
            }
            Ordering::Equal
        })
}

fn cmp_token_slice_elixir(a: &[TokenSpec], b: &[TokenSpec]) -> Ordering {
    for (ta, tb) in a.iter().zip(b.iter()) {
        let ord = cmp_token_elixir(ta, tb);
        if ord != Ordering::Equal {
            return ord;
        }
    }
    a.len().cmp(&b.len())
}

/// Shared action builder matching `SpireTactical.Features.action/9`.
#[allow(clippy::too_many_arguments)]
pub(crate) fn build_action(
    status: &str,
    mechanics: &Value,
    roles: &HashMap<String, String>,
    number: Option<i64>,
    channels: [&[ElixirTerm]; 3],
    extra_scalars: [f32; 16],
    actor_ids: &[String],
    alive_before: &HashMap<String, bool>,
    actors_consequence: &BTreeMap<String, ActorConsequence>,
    targets_consequence: Option<&BTreeMap<String, TargetConsequence>>,
    slots: &HashMap<ElixirTerm, i32>,
) -> PreparedAction {
    let mut channel_counts = [0usize; 3];
    let mut joins = Vec::new();

    for (ch_idx, keys) in channels.iter().enumerate() {
        let mut freq: BTreeMap<i32, usize> = BTreeMap::new();
        let mut count = 0usize;
        for key in *keys {
            if let Some(&slot) = slots.get(key) {
                *freq.entry(slot).or_insert(0) += 1;
                count += 1;
            }
        }
        channel_counts[ch_idx] = count;
        if count > 0 {
            for (slot, n) in freq {
                joins.push(ActionJoin {
                    slot,
                    channel: ch_idx as i32,
                    weight: (n as f64 / count as f64) as f32,
                });
            }
        }
    }

    let mut scalars = [0.0f32; ACTION_SCALAR_WIDTH];
    scalars[0] = flag(status == "resolved");
    scalars[1] = flag(status == "requires_choice" || status == "requires_run_choice");
    scalars[2] = flag(status == "requires_chance");
    scalars[3] = flag(status == "requires_reaction");
    scalars[4] = (channel_counts[0] as f64 / 8.0) as f32;
    scalars[5] = (channel_counts[1] as f64 / 8.0) as f32;
    scalars[6] = (channel_counts[2] as f64 / 32.0) as f32;
    scalars[7] = flag(number.is_some());
    scalars[8..24].copy_from_slice(&extra_scalars);

    let mut deltas = Vec::with_capacity(actor_ids.len());
    let mut affected = Vec::with_capacity(actor_ids.len());
    for id in actor_ids {
        let alive_b = alive_before.get(id).copied().unwrap_or(false);
        let (d, aff) = build_actor_delta(
            actors_consequence.get(id),
            targets_consequence.and_then(|t| t.get(id)),
            alive_b,
        );
        deltas.push(d);
        affected.push(aff);
    }

    let tokens = walk_value(mechanics, "action", 0, roles);

    PreparedAction {
        tokens,
        scalars,
        joins,
        deltas,
        affected,
    }
}

fn build_actor_delta(
    change: Option<&ActorConsequence>,
    target: Option<&TargetConsequence>,
    alive_before: bool,
) -> ([f32; ACTOR_DELTA_WIDTH], f32) {
    let delta = change.and_then(|c| c.delta.as_ref());
    let alive = change.map_or(alive_before, |c| c.alive);
    let poison = change.map_or(0, |c| c.poison_delta);
    let defeated = (alive_before && !alive) || target.is_some_and(|t| t.defeated);

    let (hp, max_hp, block, energy, gold, strength, weak, vulnerable, miracles) = match delta {
        Some(d) => (
            d.hp,
            d.max_hp,
            d.block,
            d.energy,
            d.gold,
            d.strength,
            d.weak,
            d.vulnerable,
            d.miracles,
        ),
        None => (0, 0, 0, 0, 0, 0, 0, 0, 0),
    };

    let mut values = [0.0f32; ACTOR_DELTA_WIDTH];
    values[0] = scale_value("hp", hp as f64);
    values[1] = scale_value("max_hp", max_hp as f64);
    values[2] = scale_value("block", block as f64);
    values[3] = scale_value("energy", energy as f64);
    values[4] = scale_value("gold", gold as f64);
    values[5] = scale_value("strength", strength as f64);
    values[6] = scale_value("weak", weak as f64);
    values[7] = scale_value("vulnerable", vulnerable as f64);
    values[8] = scale_value("miracles", miracles as f64);
    values[9] = scale_value("poison_delta", poison as f64);
    values[10] = flag(alive);
    values[11] = flag(defeated);

    if let Some(t) = target {
        values[12] = scale_value("damage", t.effective_damage as f64);
        values[13] = scale_value("count", t.hit_count as f64);
        values[14] = scale_value("block", t.block_consumed as f64);
        values[15] = scale_value("hp", t.damage_hp_lost as f64);
        values[16] = scale_value("hp", t.direct_hp_lost as f64);
        values[17] = scale_value("hp", t.hp_healed as f64);
        values[18] = scale_value("block", t.block_gained as f64);
        values[19] = scale_value("block", t.block_discarded_from_grants as f64);
        values[20] = scale_value("weak", t.weak_consumed as f64);
        values[21] = scale_value("vulnerable", t.vulnerable_consumed as f64);
    }

    let any_delta = hp != 0
        || max_hp != 0
        || block != 0
        || energy != 0
        || gold != 0
        || strength != 0
        || weak != 0
        || vulnerable != 0
        || miracles != 0;
    let affected = target.is_some() || poison != 0 || alive != alive_before || any_delta;

    (values, flag(affected))
}

/// Convenience wrapper preparing a `PreparedFrame` directly from a `PositionFrame`.
pub fn prepare_position_frame(frame: &PositionFrame) -> Result<PreparedFrame, String> {
    prepare_tactical_frame(&frame.observation, &frame.actions, &frame.previews)
}

/// Ports `SpireTactical.Features.prepare_tactical_frame/3`.
pub fn prepare_tactical_frame(
    observation: &Value,
    references: &[CombatActionRef],
    previews: &[ActionPreview],
) -> Result<PreparedFrame, String> {
    validate_tactical_actions(observation, references, previews)?;

    let state = observation
        .get("state")
        .ok_or_else(|| "observation missing state".to_owned())?;
    let player = observation
        .get("player")
        .and_then(Value::as_str)
        .ok_or_else(|| "observation missing player".to_owned())?;
    let actors_map = state
        .get("actors")
        .and_then(Value::as_object)
        .ok_or_else(|| "observation.state missing actors".to_owned())?;

    let mut actor_roles: HashMap<String, String> = HashMap::with_capacity(actors_map.len());
    let mut alive_before: HashMap<String, bool> = HashMap::with_capacity(actors_map.len());
    for (id, actor) in actors_map {
        let role = if id == player {
            "self".to_owned()
        } else {
            actor
                .get("role")
                .and_then(Value::as_str)
                .unwrap_or("enemy")
                .to_owned()
        };
        actor_roles.insert(id.clone(), role);
        let hp = actor.get("hp").and_then(Value::as_i64).unwrap_or(0);
        alive_before.insert(id.clone(), hp > 0);
    }

    let enemy_ids: Vec<String> = observation
        .get("enemy_order")
        .and_then(|v| v.get("items"))
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(Value::as_str)
                .map(str::to_owned)
                .collect()
        })
        .unwrap_or_default();

    let positions: HashMap<String, usize> = enemy_ids
        .iter()
        .enumerate()
        .map(|(idx, id)| (id.clone(), idx))
        .collect();

    let mut actor_ids: Vec<String> = Vec::with_capacity(actors_map.len());
    actor_ids.push(player.to_owned());
    actor_ids.extend(enemy_ids.iter().cloned());
    let mut remaining: Vec<String> = actors_map
        .keys()
        .filter(|id| *id != player && !enemy_ids.contains(id))
        .cloned()
        .collect();
    remaining.sort();
    actor_ids.extend(remaining);

    let zone_view = state
        .get("zones")
        .and_then(|z| z.get(player))
        .ok_or_else(|| format!("observation.state.zones missing player {player}"))?;
    let cards_map = observation
        .get("cards")
        .and_then(Value::as_object)
        .ok_or_else(|| "observation missing cards".to_owned())?;
    let discard_top = zone_view.get("discard_top").and_then(Value::as_str);

    // Cards (split supply vs non-supply)
    let mut supply_entries = Vec::new();
    let mut card_entries = Vec::new();
    for zone in ZONES {
        let pile = zone_view
            .get(zone)
            .ok_or_else(|| format!("zone_view missing {zone}"))?;
        for (card_ref, mut details, pos) in zone_entries(pile) {
            if zone == "discard" && discard_top == Some(card_ref.as_str()) {
                let mut m = Map::new();
                m.insert("discard_top".to_owned(), Value::Bool(true));
                details = Value::Object(m);
            }
            let card_val = cards_map
                .get(&card_ref)
                .ok_or_else(|| format!("observation.cards missing {card_ref}"))?;
            let mut mech = Map::new();
            mech.insert("card".to_owned(), card_val.clone());
            mech.insert("zone_details".to_owned(), details);
            let mechanics = Value::Object(mech);
            let entry = (
                ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(card_ref)),
                make_entity("card", Some(zone), pos, 1, None, mechanics, &actor_roles),
            );
            if zone == "supply" {
                supply_entries.push(entry);
            } else {
                card_entries.push(entry);
            }
        }
    }

    // Powers
    let mut power_entries = Vec::new();
    if let Some(powers_by_actor) = state.get("powers").and_then(Value::as_object) {
        for (id, bag) in powers_by_actor {
            if let Some(mults) = bag.get("multiplicities").and_then(Value::as_array) {
                let owner_role = actor_roles.get(id).map(String::as_str).unwrap_or("enemy");
                let pos = positions.get(id).copied();
                for entry in mults {
                    if let (Some(power), Some(count)) =
                        (entry.get("key"), entry.get("count").and_then(Value::as_u64))
                    {
                        let role =
                            if power.get("source_kind").and_then(Value::as_str) == Some("relic") {
                                "relic"
                            } else {
                                "power"
                            };
                        let mut mech = Map::new();
                        mech.insert(
                            "owner_role".to_owned(),
                            Value::String(owner_role.to_owned()),
                        );
                        mech.insert("installed".to_owned(), power.clone());
                        let mechanics = Value::Object(mech);
                        let key = ElixirTerm::tuple4(
                            ElixirTerm::atom("power"),
                            ElixirTerm::opt_int(pos),
                            ElixirTerm::atom(owner_role),
                            canonical_term(power),
                        );
                        power_entries.push((
                            key,
                            make_entity(
                                role,
                                None,
                                pos,
                                count as usize,
                                None,
                                mechanics,
                                &actor_roles,
                            ),
                        ));
                    }
                }
            }
        }
    }

    // Orbs (only when player has orb_slots > 0)
    let mut orb_entries = Vec::new();
    let player_orb_slots = actors_map
        .get(player)
        .and_then(|a| a.get("orb_slots"))
        .and_then(Value::as_u64)
        .unwrap_or(0);
    if player_orb_slots > 0 {
        if let Some(orb_rules) = state.get("orb_rules") {
            if let Some(effects) = orb_rules.get("effects").and_then(Value::as_object) {
                let supply_map = orb_rules.get("supply").and_then(Value::as_object);
                for (orb, eff) in effects {
                    let orb_supply = supply_map
                        .and_then(|m| m.get(orb))
                        .cloned()
                        .unwrap_or(Value::Null);
                    let mut mech = Map::new();
                    mech.insert("orb".to_owned(), Value::String(orb.clone()));
                    mech.insert("orb_supply".to_owned(), orb_supply);
                    mech.insert("orb_effects".to_owned(), eff.clone());
                    let mechanics = Value::Object(mech);
                    orb_entries.push((
                        ElixirTerm::tuple2(ElixirTerm::atom("orb"), ElixirTerm::atom(orb)),
                        make_entity("context", None, None, 1, None, mechanics, &actor_roles),
                    ));
                }
            }
        }
    }

    // Actors
    let mut actor_entries = Vec::with_capacity(actor_ids.len());
    for id in &actor_ids {
        let actor = actors_map
            .get(id)
            .ok_or_else(|| format!("missing actor {id}"))?;
        let mut actor_rest = actor.as_object().cloned().unwrap_or_default();
        for res in RESOURCES {
            actor_rest.remove(res);
        }
        let role_str = match actor.get("role").and_then(Value::as_str) {
            Some("player") => "player",
            _ => "enemy",
        };
        let pos = positions.get(id).copied();
        let mut mech = Map::new();
        mech.insert("actor".to_owned(), Value::Object(actor_rest));
        mech.insert(
            "intent".to_owned(),
            observation
                .get("enemy_intents")
                .and_then(|m| m.get(id))
                .cloned()
                .unwrap_or(Value::Null),
        );
        mech.insert(
            "pattern".to_owned(),
            observation
                .get("enemy_rules")
                .and_then(|m| m.get(id))
                .cloned()
                .unwrap_or(Value::Null),
        );
        mech.insert(
            "track".to_owned(),
            observation
                .get("enemy_tracks")
                .and_then(|m| m.get(id))
                .cloned()
                .unwrap_or(Value::Null),
        );
        mech.insert(
            "resource_caps".to_owned(),
            state
                .get("resource_caps")
                .and_then(|r| r.get("actors"))
                .and_then(|m| m.get(id))
                .cloned()
                .unwrap_or(Value::Null),
        );
        mech.insert(
            "stance".to_owned(),
            state
                .get("stances")
                .and_then(|m| m.get(id))
                .cloned()
                .unwrap_or(Value::Null),
        );
        mech.insert(
            "shivs".to_owned(),
            state
                .get("shivs")
                .and_then(|m| m.get(id))
                .cloned()
                .unwrap_or(Value::Null),
        );
        mech.insert(
            "poison".to_owned(),
            state
                .get("poison")
                .and_then(|m| m.get(id))
                .cloned()
                .unwrap_or(Value::Null),
        );
        let mechanics = Value::Object(mech);
        actor_entries.push((
            ElixirTerm::tuple2(ElixirTerm::atom("actor"), ElixirTerm::Str(id.clone())),
            make_entity(role_str, None, pos, 1, Some(actor), mechanics, &actor_roles),
        ));
    }

    // Potions & potion offers
    let mut potion_entries = Vec::new();
    if let Some(items) = state
        .get("potions")
        .and_then(|m| m.get(player))
        .and_then(|p| p.get("items"))
        .and_then(|i| i.get("items"))
        .and_then(Value::as_array)
    {
        potion_entries.extend(ordered_entities(items, "potion", "context"));
    }
    if let Some(items) = state
        .get("potion_offers")
        .and_then(|m| m.get(player))
        .and_then(|i| i.get("items"))
        .and_then(Value::as_array)
    {
        potion_entries.extend(ordered_entities(items, "potion_offer", "context"));
    }

    // Context entity (slot 0)
    let mut ctx_mech = Map::new();
    ctx_mech.insert(
        "phase".to_owned(),
        observation.get("phase").cloned().unwrap_or(Value::Null),
    );
    ctx_mech.insert(
        "turn".to_owned(),
        observation.get("turn").cloned().unwrap_or(Value::Null),
    );
    ctx_mech.insert(
        "die".to_owned(),
        state.get("die").cloned().unwrap_or(Value::Null),
    );
    ctx_mech.insert(
        "rules".to_owned(),
        observation
            .get("combat_rules")
            .cloned()
            .unwrap_or(Value::Null),
    );
    ctx_mech.insert(
        "draw_count".to_owned(),
        zone_view.get("draw_count").cloned().unwrap_or(Value::Null),
    );
    ctx_mech.insert(
        "player_block_cap".to_owned(),
        state
            .get("resource_caps")
            .and_then(|r| r.get("actors"))
            .and_then(|m| m.get(player))
            .and_then(|a| a.get("block"))
            .cloned()
            .unwrap_or(Value::Null),
    );
    ctx_mech.insert(
        "player_row".to_owned(),
        state
            .get("enemy_layout")
            .and_then(|l| l.get("player_rows"))
            .and_then(|m| m.get(player))
            .cloned()
            .unwrap_or(Value::Null),
    );
    ctx_mech.insert(
        "draw_blocked".to_owned(),
        zone_view
            .get("draw_blocked")
            .cloned()
            .unwrap_or(Value::Null),
    );
    let context_mechanics = Value::Object(ctx_mech);
    let context_spec = make_entity(
        "context",
        None,
        None,
        1,
        None,
        context_mechanics,
        &actor_roles,
    );

    let mut all_entries = Vec::with_capacity(
        actor_entries.len()
            + card_entries.len()
            + supply_entries.len()
            + power_entries.len()
            + orb_entries.len()
            + potion_entries.len(),
    );
    all_entries.extend(actor_entries);
    all_entries.extend(card_entries);
    all_entries.extend(collapse_entities(supply_entries));
    all_entries.extend(power_entries);
    all_entries.extend(orb_entries);
    all_entries.extend(potion_entries);

    let (entities, slots) = build_board(context_spec, all_entries);

    let mut actions = Vec::with_capacity(references.len());
    for (reference, preview) in references.iter().zip(previews.iter()) {
        actions.push(build_tactical_action(
            observation,
            reference,
            preview,
            &actor_roles,
            &actor_ids,
            &enemy_ids,
            &alive_before,
            &slots,
        ));
    }

    let actors = actor_ids
        .iter()
        .map(|id| {
            let key = ElixirTerm::tuple2(ElixirTerm::atom("actor"), ElixirTerm::Str(id.clone()));
            slots
                .get(&key)
                .copied()
                .ok_or_else(|| format!("missing actor slot for {id}"))
        })
        .collect::<Result<Vec<_>, _>>()?;

    Ok(PreparedFrame {
        entities,
        actors,
        actions,
    })
}

fn validate_tactical_actions(
    observation: &Value,
    references: &[CombatActionRef],
    previews: &[ActionPreview],
) -> Result<(), String> {
    if references.len() != previews.len() {
        return Err("each candidate requires a preview".to_owned());
    }
    let legal_items = observation
        .get("legal_actions")
        .and_then(|la| la.get("items"))
        .and_then(Value::as_array)
        .ok_or_else(|| "observation missing legal_actions.items".to_owned())?;
    let legal: BTreeSet<String> = legal_items.iter().map(canonical_json).collect();
    for r in references {
        if !legal.contains(&canonical_json(&r.to_value())) {
            return Err("action must be a legal reference in this frame".to_owned());
        }
    }
    Ok(())
}

fn zone_entries(pile: &Value) -> Vec<(String, Value, Option<usize>)> {
    let ordering = pile.get("ordering").and_then(Value::as_str);
    let items = pile.get("items");
    match (ordering, items) {
        (Some("ordered"), Some(Value::Array(arr))) => arr
            .iter()
            .enumerate()
            .filter_map(|(idx, v)| v.as_str().map(|s| (s.to_owned(), Value::Null, Some(idx))))
            .collect(),
        (Some("unordered"), Some(Value::Array(arr))) => arr
            .iter()
            .filter_map(|v| v.as_str().map(|s| (s.to_owned(), Value::Null, None)))
            .collect(),
        (Some("unordered"), Some(Value::Object(map))) => map
            .iter()
            .map(|(k, details)| (k.clone(), details.clone(), None))
            .collect(),
        _ => Vec::new(),
    }
}

#[allow(clippy::too_many_arguments)]
fn build_tactical_action(
    observation: &Value,
    reference: &CombatActionRef,
    preview: &ActionPreview,
    roles: &HashMap<String, String>,
    actor_ids: &[String],
    enemy_ids: &[String],
    alive_before: &HashMap<String, bool>,
    slots: &HashMap<ElixirTerm, i32>,
) -> PreparedAction {
    let (copies, explicit_target, energy) = tactical_selection(reference);
    let kind = reference.kind();

    let mut source_keys: Vec<ElixirTerm> = copies
        .iter()
        .map(|c| ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone())))
        .collect();
    if let Some(potion_key) = tactical_potion(reference) {
        source_keys.push(potion_key);
    }

    let affected_enemies: Vec<&String> = enemy_ids
        .iter()
        .filter(|id| preview.consequence.targets.contains_key(*id))
        .collect();

    let target_keys: Vec<ElixirTerm> = match explicit_target {
        ExplicitTarget::Single(ref t) if affected_enemies.len() <= 1 => {
            vec![ElixirTerm::tuple2(
                ElixirTerm::atom("actor"),
                ElixirTerm::Str(t.clone()),
            )]
        }
        ExplicitTarget::NonActor if affected_enemies.len() <= 1 => Vec::new(),
        _ => affected_enemies
            .iter()
            .map(|id| ElixirTerm::tuple2(ElixirTerm::atom("actor"), ElixirTerm::Str((*id).clone())))
            .collect(),
    };

    let route_keys: Vec<ElixirTerm> = if matches!(kind, "choose_cards" | "choose_scry_discards") {
        observation
            .get("state")
            .and_then(|s| s.get("pending_choice"))
            .and_then(|p| p.get("candidates"))
            .and_then(|c| c.get("items"))
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(Value::as_str)
                    .filter(|c| !copies.iter().any(|sel| sel == c))
                    .map(|c| {
                        ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.to_owned()))
                    })
                    .collect()
            })
            .unwrap_or_default()
    } else {
        Vec::new()
    };

    let incoming = preview.enemy_turn.as_ref().and_then(|e| e.incoming_hp_loss);
    let after_loss = preview.enemy_turn.as_ref().and_then(|e| e.after_hp_loss);
    let prevented = preview
        .enemy_turn
        .as_ref()
        .and_then(|e| e.prevented_hp_loss);
    let end_turn = preview.consequence.end_turn.as_ref();
    let number = tactical_action_number(reference);

    let unknown_draws = preview
        .consequence
        .boundary
        .get("unknown_draws_remaining")
        .and_then(Value::as_i64)
        .unwrap_or(0);

    let extra_scalars = [
        flag(kind == "play"),
        flag(energy.is_some()),
        scale_value("energy", energy.unwrap_or(0) as f64),
        flag(kind == "end_turn"),
        flag(incoming.is_some()),
        scale_value("hp", incoming.unwrap_or(0) as f64),
        flag(after_loss.is_some()),
        scale_value("hp", after_loss.unwrap_or(0) as f64),
        flag(prevented.is_some()),
        scale_value("hp", prevented.unwrap_or(0) as f64),
        flag(preview.consequence.outcome == "won"),
        flag(preview.consequence.outcome == "lost"),
        flag(end_turn.and_then(|e| e.survives_enemy_turn) == Some(true)),
        scale_value(
            "hp",
            end_turn
                .and_then(|e| e.net_hp_loss_if_end_turn)
                .unwrap_or(0) as f64,
        ),
        scale_value("count", preview.consequence.known_cards_drawn_count as f64),
        scale_value("count", unknown_draws as f64),
    ];

    let cleared: Vec<Value> = actor_ids
        .iter()
        .filter_map(|id| {
            let t = preview.consequence.targets.get(id)?;
            if t.tokens_cleared.is_empty() {
                return None;
            }
            let pos = enemy_ids.iter().position(|e| e == id);
            Some(json!({
                "actor_role": roles.get(id).map(String::as_str).unwrap_or("enemy"),
                "position": pos,
                "counts": t.tokens_cleared,
            }))
        })
        .collect();

    let queued_reactions = if preview.consequence.queued_reactions.items.is_empty() {
        let mut qr = Map::new();
        qr.insert(
            "ordering".to_owned(),
            Value::String(preview.consequence.queued_reactions.ordering.clone()),
        );
        qr.insert("items".to_owned(), Value::Array(Vec::new()));
        Value::Object(qr)
    } else {
        serde_json::to_value(&preview.consequence.queued_reactions).unwrap_or(Value::Null)
    };

    let mut phase_map = Map::new();
    phase_map.insert(
        "before".to_owned(),
        Value::String(preview.consequence.phase.before.clone()),
    );
    phase_map.insert(
        "after".to_owned(),
        Value::String(preview.consequence.phase.after.clone()),
    );
    let mut detail_map = Map::new();
    detail_map.insert(
        "action_number".to_owned(),
        match number {
            Some(n) => Value::from(n),
            None => Value::Null,
        },
    );
    detail_map.insert("phase".to_owned(), Value::Object(phase_map));
    detail_map.insert(
        "poison_pool_remaining_delta".to_owned(),
        Value::from(preview.consequence.poison_pool_remaining_delta),
    );
    detail_map.insert(
        "shiv_delta".to_owned(),
        Value::from(preview.consequence.shiv_delta),
    );
    detail_map.insert(
        "shivs_gained".to_owned(),
        Value::from(preview.consequence.shivs_gained),
    );
    detail_map.insert(
        "shiv_overflow_count".to_owned(),
        Value::from(preview.consequence.shiv_overflow_count),
    );
    detail_map.insert(
        "card_play_budget_delta".to_owned(),
        Value::from(preview.consequence.card_play_budget_delta),
    );
    detail_map.insert(
        "card_play_budget_spent".to_owned(),
        Value::from(preview.consequence.card_play_budget_spent),
    );
    let mut stance_map = Map::new();
    stance_map.insert(
        "before".to_owned(),
        Value::String(preview.consequence.stance.before.clone()),
    );
    stance_map.insert(
        "after".to_owned(),
        Value::String(preview.consequence.stance.after.clone()),
    );
    let mut mech = Map::new();
    mech.insert("action_kind".to_owned(), Value::String(kind.to_owned()));
    mech.insert(
        "action_source".to_owned(),
        tactical_action_source(observation, reference),
    );
    mech.insert("action_detail".to_owned(), Value::Object(detail_map));
    mech.insert("boundary".to_owned(), preview.consequence.boundary.clone());
    mech.insert("stance".to_owned(), Value::Object(stance_map));
    mech.insert("queued_reactions".to_owned(), queued_reactions);
    mech.insert(
        "tokens_cleared".to_owned(),
        if cleared.is_empty() {
            Value::Null
        } else {
            Value::Array(cleared)
        },
    );
    let mechanics = Value::Object(mech);

    build_action(
        &preview.consequence.status,
        &mechanics,
        roles,
        number,
        [&source_keys, &target_keys, &route_keys],
        extra_scalars,
        actor_ids,
        alive_before,
        &preview.consequence.actors,
        Some(&preview.consequence.targets),
        slots,
    )
}

enum ExplicitTarget {
    None,
    Single(String),
    NonActor,
}

fn tactical_selection(reference: &CombatActionRef) -> (Vec<String>, ExplicitTarget, Option<i64>) {
    match reference {
        CombatActionRef::Play(a) => (
            vec![a.copy.clone()],
            match &a.target {
                Some(t) => ExplicitTarget::Single(t.clone()),
                None => ExplicitTarget::None,
            },
            a.x_energy,
        ),
        CombatActionRef::Discard(c) => (vec![c.clone()], ExplicitTarget::None, None),
        CombatActionRef::ChooseCards(cs) | CombatActionRef::ChooseScryDiscards(cs) => {
            (cs.clone(), ExplicitTarget::None, None)
        }
        CombatActionRef::UseShiv(t) | CombatActionRef::ChoosePlayer(t) => {
            (Vec::new(), ExplicitTarget::Single(t.clone()), None)
        }
        CombatActionRef::ChooseEnemy(ChooseEnemyTarget::Single(t)) => {
            (Vec::new(), ExplicitTarget::Single(t.clone()), None)
        }
        CombatActionRef::ChooseEnemy(ChooseEnemyTarget::Optional(_))
        | CombatActionRef::ChooseShivOverflow(_) => (Vec::new(), ExplicitTarget::NonActor, None),
        _ => (Vec::new(), ExplicitTarget::None, None),
    }
}

fn tactical_potion(reference: &CombatActionRef) -> Option<ElixirTerm> {
    match reference {
        CombatActionRef::UsePotion(slot) | CombatActionRef::DiscardPotion(slot) => Some(
            ElixirTerm::tuple2(ElixirTerm::atom("potion"), ElixirTerm::Int(*slot as i64)),
        ),
        CombatActionRef::ClaimPotionOffer(slot) | CombatActionRef::SkipPotionOffer(slot) => {
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("potion_offer"),
                ElixirTerm::Int(*slot as i64),
            ))
        }
        _ => None,
    }
}

fn tactical_action_source(observation: &Value, reference: &CombatActionRef) -> Value {
    match reference {
        CombatActionRef::Reaction(slot) => {
            let slot_u64 = *slot as u64;
            observation
                .get("state")
                .and_then(|s| s.get("reactions"))
                .and_then(|r| r.get("pending"))
                .and_then(|p| p.get("items"))
                .and_then(Value::as_array)
                .and_then(|batches| {
                    batches.iter().find_map(|batch| {
                        batch
                            .get("items")
                            .and_then(Value::as_array)
                            .and_then(|items| {
                                items.iter().find(|item| {
                                    item.get("slot").and_then(Value::as_u64) == Some(slot_u64)
                                })
                            })
                    })
                })
                .map(|item| {
                    let mut m = item.as_object().cloned().unwrap_or_default();
                    m.remove("slot");
                    Value::Object(m)
                })
                .unwrap_or(Value::Null)
        }
        CombatActionRef::DieControl { slot, .. } => observation
            .get("state")
            .and_then(|s| s.get("die_controls"))
            .and_then(|d| d.get("items"))
            .and_then(|i| i.get(slot.to_string()))
            .cloned()
            .unwrap_or(Value::Null),
        CombatActionRef::UseRelic(_) | CombatActionRef::ActivatePower(_) => {
            activation_source(observation, reference)
                .cloned()
                .unwrap_or(Value::Null)
        }
        CombatActionRef::ChooseOption(choice) => {
            let options = observation
                .get("state")
                .and_then(|s| s.get("pending_choice"))
                .and_then(|p| p.get("spec"))
                .and_then(|sp| sp.get("options"));
            match options {
                Some(Value::Array(arr)) => arr.get(*choice).cloned().unwrap_or(Value::Null),
                Some(Value::Object(map)) => {
                    if let Some(Value::Array(items)) = map.get("items") {
                        items
                            .iter()
                            .find(|item| {
                                item.get("key").and_then(Value::as_u64) == Some(*choice as u64)
                            })
                            .cloned()
                            .unwrap_or(Value::Null)
                    } else {
                        map.get(&choice.to_string()).cloned().unwrap_or(Value::Null)
                    }
                }
                _ => Value::Null,
            }
        }
        _ => Value::Null,
    }
}

fn tactical_action_number(reference: &CombatActionRef) -> Option<i64> {
    match reference {
        CombatActionRef::DieControl { value, .. } => *value,
        CombatActionRef::ActivatePower(n)
        | CombatActionRef::ChooseOption(n)
        | CombatActionRef::ClaimPotionOffer(n)
        | CombatActionRef::DiscardPotion(n)
        | CombatActionRef::FaceRow(n)
        | CombatActionRef::Reaction(n)
        | CombatActionRef::SkipPotionOffer(n)
        | CombatActionRef::UsePotion(n)
        | CombatActionRef::UseRelic(n) => Some(*n as i64),
        _ => None,
    }
}

// ---------------------------------------------------------------------------
// Direct Combat -> PreparedFrame / FastPreparedFrame (Zero JSON Observation)
// ---------------------------------------------------------------------------

trait TokenSink {
    type Token;

    fn new_vec(cap: usize) -> Vec<Self::Token> {
        Vec::with_capacity(cap)
    }

    fn push_raw(
        &self,
        out: &mut Vec<Self::Token>,
        field: &str,
        tag: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        amount: f32,
    );

    fn push_raw_prefixed_tag(
        &self,
        out: &mut Vec<Self::Token>,
        field: &str,
        tag_prefix: &str,
        tag_val: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        amount: f32,
    );

    fn push_prewalked(&self, out: &mut Vec<Self::Token>, pre: &PrewalkedTokens);

    fn push_walked_value(
        &self,
        out: &mut Vec<Self::Token>,
        value: &Value,
        field: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        roles: &HashMap<String, String>,
    );

    fn push_token_spec(&self, out: &mut Vec<Self::Token>, spec: TokenSpec);
}

struct SpecSink;

impl TokenSink for SpecSink {
    type Token = TokenSpec;

    #[inline]
    fn push_raw(
        &self,
        out: &mut Vec<TokenSpec>,
        field: &str,
        tag: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        amount: f32,
    ) {
        out.push(make_token(field, tag, path, depth, amount));
    }

    #[inline]
    fn push_raw_prefixed_tag(
        &self,
        out: &mut Vec<TokenSpec>,
        field: &str,
        tag_prefix: &str,
        tag_val: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        amount: f32,
    ) {
        let tag = prefixed(tag_prefix, tag_val);
        out.push(make_token(field, &tag, path, depth, amount));
    }

    #[inline]
    fn push_prewalked(&self, out: &mut Vec<TokenSpec>, pre: &PrewalkedTokens) {
        out.extend_from_slice(&pre.specs);
    }

    fn push_walked_value(
        &self,
        out: &mut Vec<TokenSpec>,
        value: &Value,
        field: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        roles: &HashMap<String, String>,
    ) {
        walk_into(value, field, path, depth, roles, false, out);
    }

    #[inline]
    fn push_token_spec(&self, out: &mut Vec<TokenSpec>, spec: TokenSpec) {
        out.push(spec);
    }
}

struct FastSink<'v> {
    vocab: &'v Vocab,
}

impl FastSink<'_> {
    #[inline]
    fn lookup_prefixed(&self, prefix: &str, value: &str) -> i32 {
        let total = prefix.len() + value.len();
        if total <= 96 {
            let mut buf = [0u8; 96];
            buf[..prefix.len()].copy_from_slice(prefix.as_bytes());
            buf[prefix.len()..total].copy_from_slice(value.as_bytes());
            // SAFETY: both prefix and value are valid UTF-8.
            let s = unsafe { std::str::from_utf8_unchecked(&buf[..total]) };
            self.vocab.lookup(s)
        } else {
            let s = prefixed(prefix, value);
            self.vocab.lookup(&s)
        }
    }

    #[inline]
    fn build_encoded(
        &self,
        field_id: i32,
        tag_id: i32,
        path: &[PathSegment<'_>],
        depth: usize,
        amount: f32,
    ) -> EncodedToken {
        let mut positions = [0.0f32; ORDERED_PATH_WIDTH];
        let mut pos_count = 0usize;
        let mut last_ancestor: Option<&str> = None;
        let mut scoped_ancestor: Option<&str> = None;

        for seg in path {
            match *seg {
                PathSegment::Pos(p) => {
                    if pos_count < ORDERED_PATH_WIDTH {
                        positions[pos_count] = scale_value("count", p as f64);
                    }
                    pos_count += 1;
                }
                PathSegment::Field(f) => {
                    last_ancestor = Some(f);
                    if SCOPE_ANCESTORS.contains(&f) {
                        scoped_ancestor = Some(f);
                    }
                }
            }
        }
        let scope = scoped_ancestor.or(last_ancestor).unwrap_or("nil");
        let scope_id = self.lookup_prefixed("scope/", scope);

        let mut numbers = [0.0f32; TOKEN_NUMBER_WIDTH];
        numbers[0] = amount;
        numbers[1] = (depth as f64 / 16.0) as f32;
        numbers[2] = (pos_count as f64 / ORDERED_PATH_WIDTH as f64) as f32;
        numbers[3] = flag(amount != 0.0);
        numbers[4] = 1.0;
        let copy_len = pos_count.min(ORDERED_PATH_WIDTH);
        numbers[5..5 + copy_len].copy_from_slice(&positions[..copy_len]);
        let tail = (numbers[2] * 16.0).round().clamp(0.0, 16.0) as usize;
        EncodedToken {
            ids: [field_id, tag_id, scope_id],
            numbers,
            live: (5 + tail) as u8,
        }
    }
}

impl TokenSink for FastSink<'_> {
    type Token = EncodedToken;

    #[inline]
    fn push_raw(
        &self,
        out: &mut Vec<EncodedToken>,
        field: &str,
        tag: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        amount: f32,
    ) {
        let field_id = self.lookup_prefixed("field/", field);
        let tag_id = self.vocab.lookup(tag);
        out.push(self.build_encoded(field_id, tag_id, path, depth, amount));
    }

    #[inline]
    fn push_raw_prefixed_tag(
        &self,
        out: &mut Vec<EncodedToken>,
        field: &str,
        tag_prefix: &str,
        tag_val: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        amount: f32,
    ) {
        let field_id = self.lookup_prefixed("field/", field);
        let tag_id = self.lookup_prefixed(tag_prefix, tag_val);
        out.push(self.build_encoded(field_id, tag_id, path, depth, amount));
    }

    #[inline]
    fn push_prewalked(&self, out: &mut Vec<EncodedToken>, pre: &PrewalkedTokens) {
        out.extend_from_slice(&pre.tactical);
    }

    fn push_walked_value(
        &self,
        out: &mut Vec<EncodedToken>,
        value: &Value,
        field: &str,
        path: &[PathSegment<'_>],
        depth: usize,
        roles: &HashMap<String, String>,
    ) {
        let mut specs = Vec::new();
        walk_into(value, field, path, depth, roles, false, &mut specs);
        for spec in &specs {
            out.push(self.vocab.encode_token(spec));
        }
    }

    #[inline]
    fn push_token_spec(&self, out: &mut Vec<EncodedToken>, spec: TokenSpec) {
        out.push(self.vocab.encode_token(&spec));
    }
}

#[derive(Clone, Copy)]
struct HandDetails {
    retained: bool,
    retain_granted: bool,
    end_protected: bool,
    free_cost: bool,
    discount: i64,
}

enum DirectEntityKind {
    Card {
        cached: Arc<CachedCard>,
        hand: Option<HandDetails>,
        discard_top: bool,
    },
    Power {
        cached: Arc<CachedPower>,
        stacks: i64,
        active_rem: Option<i64>,
        source_kind: &'static str,
        owner_role: &'static str,
    },
    Actor {
        id: String,
        pattern: Option<Arc<CachedEnemyPattern>>,
        idle_status: Option<&'static str>,
    },
    Orb {
        orb: OrbType,
        capacity: i64,
        remaining: i64,
    },
    Potion {
        cached: Arc<CachedPotion>,
        is_offer: bool,
    },
}

struct DirectEntityEntry {
    key: ElixirTerm,
    role: &'static str,
    zone: Option<&'static str>,
    position: Option<usize>,
    count: usize,
    actor_resources: Option<ActorResourceSnapshot>,
    kind: DirectEntityKind,
}

fn actor_snapshot_from_actor(actor: &Actor) -> ActorResourceSnapshot {
    ActorResourceSnapshot {
        hp: actor.hp,
        max_hp: actor.max_hp,
        block: actor.block,
        energy: actor.energy,
        strength: actor.strength,
        weak: actor.weak,
        vulnerable: actor.vulnerable,
        miracles: actor.miracles,
    }
}

fn emit_context_tokens<S: TokenSink>(
    sink: &S,
    combat: &Combat,
    draw_count: usize,
    draw_blocked: bool,
    die_pending_slot: Option<usize>,
    player_row: Option<usize>,
) -> Vec<S::Token> {
    let mut out = S::new_vec(48);
    let p0: [PathSegment<'_>; 0] = [];
    let p1 = [PathSegment::Field("entity")];
    let p_die = [PathSegment::Field("entity"), PathSegment::Field("die")];

    sink.push_raw(&mut out, "entity", "node/record", &p0, 0, 0.0);

    // 1. die (sorted keys: face, initial, locked, pending)
    sink.push_raw(&mut out, "die", "node/record", &p1, 1, 0.0);
    if let Some(face) = combat.state.die.face {
        sink.push_raw(
            &mut out,
            "face",
            "atom/number",
            &p_die,
            2,
            scale_value("face", face as f64),
        );
    }
    if let Some(initial) = combat.state.die.initial {
        sink.push_raw(
            &mut out,
            "initial",
            "atom/number",
            &p_die,
            2,
            scale_value("initial", initial as f64),
        );
    }
    sink.push_raw(
        &mut out,
        "locked",
        if combat.state.die.locked {
            "enum/true"
        } else {
            "enum/false"
        },
        &p_die,
        2,
        0.0,
    );
    if let Some(slot) = die_pending_slot {
        sink.push_raw(
            &mut out,
            "pending",
            "atom/number",
            &p_die,
            2,
            scale_value("pending", slot as f64),
        );
    }

    // 2. draw_blocked
    sink.push_raw(
        &mut out,
        "draw_blocked",
        if draw_blocked {
            "enum/true"
        } else {
            "enum/false"
        },
        &p1,
        1,
        0.0,
    );

    // 3. draw_count
    sink.push_raw(
        &mut out,
        "draw_count",
        "atom/number",
        &p1,
        1,
        scale_value("draw_count", draw_count as f64),
    );

    // 4. phase
    sink.push_raw_prefixed_tag(
        &mut out,
        "phase",
        "enum/",
        combat.phase.as_str(),
        &p1,
        1,
        0.0,
    );

    // 5. player_block_cap
    if let Ok(p) = combat.state.actor(&combat.player) {
        if p.role == ActorRole::Player {
            sink.push_raw(
                &mut out,
                "player_block_cap",
                "atom/number",
                &p1,
                1,
                scale_value("player_block_cap", Actor::PLAYER_BLOCK_CAP as f64),
            );
        }
    }

    // 6. player_row
    if let Some(row) = player_row {
        sink.push_raw(
            &mut out,
            "player_row",
            "atom/number",
            &p1,
            1,
            scale_value("player_row", row as f64),
        );
    }

    // 7. rules (pre-walked static)
    sink.push_prewalked(&mut out, prewalk_combat_rules());

    // 8. turn
    sink.push_raw(
        &mut out,
        "turn",
        "atom/number",
        &p1,
        1,
        scale_value("turn", combat.turn as f64),
    );

    out
}

fn emit_direct_entity_tokens<S: TokenSink>(
    sink: &S,
    entry: &DirectEntityEntry,
    combat: &Combat,
    actor_roles: &HashMap<String, String>,
) -> (Vec<S::Token>, Option<u64>) {
    let p0: [PathSegment<'_>; 0] = [];
    let p1 = [PathSegment::Field("entity")];

    match &entry.kind {
        DirectEntityKind::Card {
            cached,
            hand,
            discard_top,
        } => {
            let mut out = S::new_vec(cached.tokens.specs.len() + 8);
            sink.push_raw(&mut out, "entity", "node/record", &p0, 0, 0.0);
            if cached.tokens.can_reuse(actor_roles) {
                sink.push_prewalked(&mut out, &cached.tokens);
            } else {
                sink.push_walked_value(&mut out, &cached.normalized, "card", &p1, 1, actor_roles);
            }
            let dedup_key = if let Some(h) = hand {
                let p_zd = [
                    PathSegment::Field("entity"),
                    PathSegment::Field("zone_details"),
                ];
                sink.push_raw(&mut out, "zone_details", "node/record", &p1, 1, 0.0);
                sink.push_raw(
                    &mut out,
                    "cost_discount",
                    "quantity/energy",
                    &p_zd,
                    2,
                    scale_value("energy", h.discount as f64),
                );
                sink.push_raw(
                    &mut out,
                    "end_protected",
                    if h.end_protected {
                        "enum/true"
                    } else {
                        "enum/false"
                    },
                    &p_zd,
                    2,
                    0.0,
                );
                sink.push_raw(
                    &mut out,
                    "free_cost",
                    if h.free_cost {
                        "enum/true"
                    } else {
                        "enum/false"
                    },
                    &p_zd,
                    2,
                    0.0,
                );
                sink.push_raw(
                    &mut out,
                    "retain_granted",
                    if h.retain_granted {
                        "enum/true"
                    } else {
                        "enum/false"
                    },
                    &p_zd,
                    2,
                    0.0,
                );
                sink.push_raw(
                    &mut out,
                    "retained",
                    if h.retained {
                        "enum/true"
                    } else {
                        "enum/false"
                    },
                    &p_zd,
                    2,
                    0.0,
                );
                if cached.tokens.can_reuse(actor_roles) && h.discount >= 0 && h.discount < 64 {
                    let flags = (u64::from(h.retained))
                        | (u64::from(h.retain_granted) << 1)
                        | (u64::from(h.end_protected) << 2)
                        | (u64::from(h.free_cost) << 3)
                        | ((h.discount as u64) << 4);
                    Some((1u64 << 56) | (flags << 32) | u64::from(cached.id))
                } else {
                    None
                }
            } else if *discard_top {
                let p_zd = [
                    PathSegment::Field("entity"),
                    PathSegment::Field("zone_details"),
                ];
                sink.push_raw(&mut out, "zone_details", "node/record", &p1, 1, 0.0);
                sink.push_raw(&mut out, "discard_top", "enum/true", &p_zd, 2, 0.0);
                if cached.tokens.can_reuse(actor_roles) {
                    Some((2u64 << 56) | u64::from(cached.id))
                } else {
                    None
                }
            } else if cached.tokens.can_reuse(actor_roles) {
                Some((3u64 << 56) | u64::from(cached.id))
            } else {
                None
            };
            (out, dedup_key)
        }
        DirectEntityKind::Power {
            cached,
            stacks,
            active_rem,
            source_kind,
            owner_role,
        } => {
            let mut out = S::new_vec(cached.tokens.specs.len() + 6);
            let p_inst = [
                PathSegment::Field("entity"),
                PathSegment::Field("installed"),
            ];
            sink.push_raw(&mut out, "entity", "node/record", &p0, 0, 0.0);
            sink.push_raw(&mut out, "installed", "node/record", &p1, 1, 0.0);
            if let Some(rem) = active_rem {
                sink.push_raw(
                    &mut out,
                    "active_uses_remaining",
                    "atom/number",
                    &p_inst,
                    2,
                    scale_value("active_uses_remaining", *rem as f64),
                );
            }
            if cached.tokens.can_reuse(actor_roles) {
                sink.push_prewalked(&mut out, &cached.tokens);
            } else {
                sink.push_walked_value(
                    &mut out,
                    &cached.normalized,
                    "definition",
                    &p_inst,
                    2,
                    actor_roles,
                );
            }
            sink.push_raw_prefixed_tag(
                &mut out,
                "source_kind",
                "enum/",
                source_kind,
                &p_inst,
                2,
                0.0,
            );
            sink.push_raw(
                &mut out,
                "stacks",
                "atom/number",
                &p_inst,
                2,
                scale_value("stacks", *stacks as f64),
            );
            sink.push_raw_prefixed_tag(&mut out, "owner_role", "enum/", owner_role, &p1, 1, 0.0);
            (out, None)
        }
        DirectEntityKind::Actor {
            id,
            pattern,
            idle_status,
        } => {
            let actor = &combat.state.actors[id];
            let mut out = S::new_vec(64);
            let p_actor = [PathSegment::Field("entity"), PathSegment::Field("actor")];
            sink.push_raw(&mut out, "entity", "node/record", &p0, 0, 0.0);

            // 1. actor (sorted remaining keys: enemy_traits, gold, hp_loss_cap_remaining,
            //    hp_lost_this_turn, orb_board, orb_slots, orbs, role)
            sink.push_raw(&mut out, "actor", "node/record", &p1, 1, 0.0);
            sink.push_raw(&mut out, "enemy_traits", "atom/set", &p_actor, 2, 0.0);
            for tr in &actor.enemy_traits {
                let s = match tr {
                    EnemyTrait::GuardedAlly => "guarded_ally",
                };
                sink.push_raw_prefixed_tag(&mut out, "member", "enum/", s, &p_actor, 3, 0.0);
            }
            sink.push_raw(
                &mut out,
                "gold",
                "atom/number",
                &p_actor,
                2,
                scale_value("gold", actor.gold as f64),
            );
            if let Some(cap) = actor.hp_loss_cap_remaining {
                sink.push_raw(
                    &mut out,
                    "hp_loss_cap_remaining",
                    "atom/number",
                    &p_actor,
                    2,
                    scale_value("hp_loss_cap_remaining", cap as f64),
                );
            }
            sink.push_raw(
                &mut out,
                "hp_lost_this_turn",
                "atom/number",
                &p_actor,
                2,
                scale_value("hp_lost_this_turn", actor.hp_lost_this_turn as f64),
            );
            if let Some(board) = actor.orb_board {
                let bs = match board {
                    OrbBoard::Defect => "defect",
                    OrbBoard::Prismatic => "prismatic",
                };
                sink.push_raw_prefixed_tag(&mut out, "orb_board", "enum/", bs, &p_actor, 2, 0.0);
            }
            sink.push_raw(
                &mut out,
                "orb_slots",
                "atom/number",
                &p_actor,
                2,
                scale_value("orb_slots", actor.orb_slots as f64),
            );
            sink.push_raw(&mut out, "orbs", "atom/bag", &p_actor, 2, 0.0);
            if !actor.orbs.is_empty() {
                let mut dark = 0usize;
                let mut frost = 0usize;
                let mut lightning = 0usize;
                for o in &actor.orbs {
                    match o {
                        OrbType::Dark => dark += 1,
                        OrbType::Frost => frost += 1,
                        OrbType::Lightning => lightning += 1,
                    }
                }
                for (name, cnt) in [("dark", dark), ("frost", frost), ("lightning", lightning)] {
                    if cnt > 0 {
                        let mut spec =
                            make_token("member", &prefixed("enum/", name), &p_actor, 3, 0.0);
                        spec.numbers[4] *= scale_value("count", cnt as f64);
                        sink.push_token_spec(&mut out, spec);
                    }
                }
            }
            let role_str = match actor.role {
                ActorRole::Player => "player",
                ActorRole::Enemy => "enemy",
            };
            sink.push_raw_prefixed_tag(&mut out, "role", "enum/", role_str, &p_actor, 2, 0.0);

            // 2. intent
            if let (Some(pat), Some(track)) = (pattern, combat.enemy_tracks.get(id)) {
                if let Some(sel) = track.selection {
                    let move_tokens = match sel.kind {
                        EnemySelectionKind::Script => pat.script_move_tokens.get(sel.index),
                        EnemySelectionKind::Die => pat.die_move_tokens.get(sel.index),
                    };
                    if let Some(mt) = move_tokens {
                        if mt.can_reuse(actor_roles) {
                            sink.push_prewalked(&mut out, &mt.before_idle);
                            if let Some(st) = idle_status {
                                let p_int =
                                    [PathSegment::Field("entity"), PathSegment::Field("intent")];
                                sink.push_raw_prefixed_tag(
                                    &mut out,
                                    "idle_status",
                                    "enum/",
                                    st,
                                    &p_int,
                                    2,
                                    0.0,
                                );
                            }
                            sink.push_prewalked(&mut out, &mt.after_idle);
                        } else {
                            let mv_val = match sel.kind {
                                EnemySelectionKind::Script => &pat.script_moves[sel.index],
                                EnemySelectionKind::Die => &pat.die_moves[sel.index],
                            };
                            let mut val = (**mv_val).clone();
                            if let Value::Object(ref mut m) = val {
                                m.insert("idle_status".to_owned(), json!(idle_status));
                            }
                            sink.push_walked_value(&mut out, &val, "intent", &p1, 1, actor_roles);
                        }
                    }
                }
            }

            // 3. pattern
            if let Some(pat) = pattern {
                if pat.pattern_tokens.can_reuse(actor_roles) {
                    sink.push_prewalked(&mut out, &pat.pattern_tokens);
                } else {
                    sink.push_walked_value(
                        &mut out,
                        &pat.normalized,
                        "pattern",
                        &p1,
                        1,
                        actor_roles,
                    );
                }
            }

            // 4. poison
            if let Some(&poison) = combat.state.poison.get(id) {
                sink.push_raw(
                    &mut out,
                    "poison",
                    "atom/number",
                    &p1,
                    1,
                    scale_value("poison", poison as f64),
                );
            }

            // 5. resource_caps (sorted keys: block?, energy, gold?, hp, miracles?, orbs?, strength, vulnerable, weak)
            let p_rc = [
                PathSegment::Field("entity"),
                PathSegment::Field("resource_caps"),
            ];
            let is_player = actor.role == ActorRole::Player;
            sink.push_raw(&mut out, "resource_caps", "node/record", &p1, 1, 0.0);
            if is_player {
                sink.push_raw(
                    &mut out,
                    "block",
                    "atom/number",
                    &p_rc,
                    2,
                    scale_value("block", Actor::PLAYER_BLOCK_CAP as f64),
                );
            }
            sink.push_raw(
                &mut out,
                "energy",
                "atom/number",
                &p_rc,
                2,
                scale_value("energy", Actor::ENERGY_CAP as f64),
            );
            if is_player {
                sink.push_raw(
                    &mut out,
                    "gold",
                    "atom/number",
                    &p_rc,
                    2,
                    scale_value("gold", Actor::GOLD_CAP as f64),
                );
            }
            sink.push_raw(
                &mut out,
                "hp",
                "atom/number",
                &p_rc,
                2,
                scale_value("hp", actor.max_hp as f64),
            );
            if is_player {
                sink.push_raw(
                    &mut out,
                    "miracles",
                    "atom/number",
                    &p_rc,
                    2,
                    scale_value("miracles", Actor::MIRACLE_CAP as f64),
                );
                sink.push_raw(
                    &mut out,
                    "orbs",
                    "atom/number",
                    &p_rc,
                    2,
                    scale_value("orbs", actor.orb_slots as f64),
                );
            }
            sink.push_raw(
                &mut out,
                "strength",
                "atom/number",
                &p_rc,
                2,
                scale_value("strength", Status::STRENGTH_CAP as f64),
            );
            sink.push_raw(
                &mut out,
                "vulnerable",
                "atom/number",
                &p_rc,
                2,
                scale_value("vulnerable", Status::VULNERABLE_CAP as f64),
            );
            sink.push_raw(
                &mut out,
                "weak",
                "atom/number",
                &p_rc,
                2,
                scale_value("weak", Status::WEAK_CAP as f64),
            );

            // 6. shivs
            if let Some(&shivs) = combat.state.shivs.get(id) {
                sink.push_raw(
                    &mut out,
                    "shivs",
                    "atom/number",
                    &p1,
                    1,
                    scale_value("shivs", shivs as f64),
                );
            }

            // 7. stance (sorted keys: end_turn_damage, exit_energy, hit_bonus, stance)
            if let Some(&stance) = combat.state.stances.get(id) {
                let p_st = [PathSegment::Field("entity"), PathSegment::Field("stance")];
                sink.push_raw(&mut out, "stance", "node/record", &p1, 1, 0.0);
                sink.push_raw(
                    &mut out,
                    "end_turn_damage",
                    "quantity/damage",
                    &p_st,
                    2,
                    scale_value("damage", stance.end_turn_damage() as f64),
                );
                sink.push_raw(
                    &mut out,
                    "exit_energy",
                    "quantity/energy",
                    &p_st,
                    2,
                    scale_value("energy", stance.exit_energy() as f64),
                );
                sink.push_raw(
                    &mut out,
                    "hit_bonus",
                    "quantity/damage",
                    &p_st,
                    2,
                    scale_value("damage", stance.hit_bonus() as f64),
                );
                let sname = match stance {
                    Stance::Neutral => "neutral",
                    Stance::Calm => "calm",
                    Stance::Wrath => "wrath",
                };
                sink.push_raw_prefixed_tag(&mut out, "stance", "enum/", sname, &p_st, 2, 0.0);
            }

            // 8. track (sorted keys: forced_index?, selection?, turns_taken)
            if let Some(track) = combat.enemy_tracks.get(id) {
                let p_tr = [PathSegment::Field("entity"), PathSegment::Field("track")];
                sink.push_raw(&mut out, "track", "node/record", &p1, 1, 0.0);
                if let Some(fi) = track.forced_index {
                    sink.push_raw(
                        &mut out,
                        "forced_index",
                        "atom/number",
                        &p_tr,
                        2,
                        scale_value("forced_index", fi as f64),
                    );
                }
                if let Some(sel) = track.selection {
                    let p_sel = [
                        PathSegment::Field("entity"),
                        PathSegment::Field("track"),
                        PathSegment::Field("selection"),
                    ];
                    sink.push_raw(&mut out, "selection", "node/record", &p_tr, 2, 0.0);
                    sink.push_raw(
                        &mut out,
                        "index",
                        "atom/number",
                        &p_sel,
                        3,
                        scale_value("index", sel.index as f64),
                    );
                    let kind_str = match sel.kind {
                        EnemySelectionKind::Script => "script",
                        EnemySelectionKind::Die => "die",
                    };
                    sink.push_raw_prefixed_tag(&mut out, "kind", "enum/", kind_str, &p_sel, 3, 0.0);
                }
                sink.push_raw(
                    &mut out,
                    "turns_taken",
                    "atom/number",
                    &p_tr,
                    2,
                    scale_value("turns_taken", track.turns_taken as f64),
                );
            }

            (out, None)
        }
        DirectEntityKind::Orb {
            orb,
            capacity,
            remaining,
        } => {
            let pre = prewalk_orb_effects(*orb);
            let mut out = S::new_vec(pre.specs.len() + 6);
            let p_sup = [
                PathSegment::Field("entity"),
                PathSegment::Field("orb_supply"),
            ];
            sink.push_raw(&mut out, "entity", "node/record", &p0, 0, 0.0);
            sink.push_raw_prefixed_tag(
                &mut out,
                "orb",
                "enum/",
                OrbsOps::orb_type_name(*orb),
                &p1,
                1,
                0.0,
            );
            sink.push_prewalked(&mut out, pre);
            sink.push_raw(&mut out, "orb_supply", "node/record", &p1, 1, 0.0);
            sink.push_raw(
                &mut out,
                "capacity",
                "atom/number",
                &p_sup,
                2,
                scale_value("capacity", *capacity as f64),
            );
            sink.push_raw(
                &mut out,
                "remaining",
                "atom/number",
                &p_sup,
                2,
                scale_value("remaining", *remaining as f64),
            );
            (out, None)
        }
        DirectEntityKind::Potion { cached, is_offer } => {
            // Canonical ordered_entities encodes potions without live actor_roles substitution.
            let pre = if *is_offer {
                &cached.offer_tokens
            } else {
                &cached.potion_tokens
            };
            let mut out = S::new_vec(pre.specs.len() + 1);
            sink.push_raw(&mut out, "entity", "node/record", &p0, 0, 0.0);
            sink.push_prewalked(&mut out, pre);
            let tag = if *is_offer { 5u64 } else { 4u64 };
            (out, Some((tag << 56) | u64::from(cached.id)))
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn build_direct_tactical_action<S: TokenSink>(
    sink: &S,
    combat: &Combat,
    reference: &CombatActionRef,
    preview: &ActionPreview,
    roles: &HashMap<String, String>,
    actor_ids: &[String],
    enemy_ids: &[String],
    alive_before: &HashMap<String, bool>,
    slots: &HashMap<ElixirTerm, i32>,
    cache: &StaticObservationCache,
) -> Result<
    (
        Vec<S::Token>,
        [f32; ACTION_SCALAR_WIDTH],
        Vec<ActionJoin>,
        Vec<[f32; ACTOR_DELTA_WIDTH]>,
        Vec<f32>,
    ),
    String,
> {
    let (copies, explicit_target, energy) = tactical_selection(reference);
    let kind = reference.kind();

    let mut source_keys: Vec<ElixirTerm> = copies
        .iter()
        .map(|c| ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone())))
        .collect();
    if let Some(potion_key) = tactical_potion(reference) {
        source_keys.push(potion_key);
    }

    let affected_enemies: Vec<&String> = enemy_ids
        .iter()
        .filter(|id| preview.consequence.targets.contains_key(*id))
        .collect();

    let target_keys: Vec<ElixirTerm> = match explicit_target {
        ExplicitTarget::Single(ref t) if affected_enemies.len() <= 1 => {
            vec![ElixirTerm::tuple2(
                ElixirTerm::atom("actor"),
                ElixirTerm::Str(t.clone()),
            )]
        }
        ExplicitTarget::NonActor if affected_enemies.len() <= 1 => Vec::new(),
        _ => affected_enemies
            .iter()
            .map(|id| ElixirTerm::tuple2(ElixirTerm::atom("actor"), ElixirTerm::Str((*id).clone())))
            .collect(),
    };

    let route_keys: Vec<ElixirTerm> = if matches!(kind, "choose_cards" | "choose_scry_discards") {
        combat
            .state
            .pending_choice
            .as_ref()
            .map(|ch| {
                ch.candidates
                    .iter()
                    .filter_map(|c| match c {
                        ChoiceCandidate::Id(id) if !copies.iter().any(|sel| sel == id) => {
                            Some(ElixirTerm::tuple2(
                                ElixirTerm::atom("card"),
                                ElixirTerm::Str(id.clone()),
                            ))
                        }
                        _ => None,
                    })
                    .collect()
            })
            .unwrap_or_default()
    } else {
        Vec::new()
    };

    let channels: [&[ElixirTerm]; 3] = [&source_keys, &target_keys, &route_keys];
    let mut channel_counts = [0usize; 3];
    let mut joins = Vec::new();
    for (ch_idx, keys) in channels.iter().enumerate() {
        let mut freq: BTreeMap<i32, usize> = BTreeMap::new();
        let mut count = 0usize;
        for key in *keys {
            if let Some(&slot) = slots.get(key) {
                *freq.entry(slot).or_insert(0) += 1;
                count += 1;
            }
        }
        channel_counts[ch_idx] = count;
        if count > 0 {
            for (slot, n) in freq {
                joins.push(ActionJoin {
                    slot,
                    channel: ch_idx as i32,
                    weight: (n as f64 / count as f64) as f32,
                });
            }
        }
    }

    let incoming = preview.enemy_turn.as_ref().and_then(|e| e.incoming_hp_loss);
    let after_loss = preview.enemy_turn.as_ref().and_then(|e| e.after_hp_loss);
    let prevented = preview
        .enemy_turn
        .as_ref()
        .and_then(|e| e.prevented_hp_loss);
    let end_turn = preview.consequence.end_turn.as_ref();
    let number = tactical_action_number(reference);
    let unknown_draws = preview
        .consequence
        .boundary
        .get("unknown_draws_remaining")
        .and_then(Value::as_i64)
        .unwrap_or(0);

    let status = preview.consequence.status.as_str();
    let mut scalars = [0.0f32; ACTION_SCALAR_WIDTH];
    scalars[0] = flag(status == "resolved");
    scalars[1] = flag(status == "requires_choice" || status == "requires_run_choice");
    scalars[2] = flag(status == "requires_chance");
    scalars[3] = flag(status == "requires_reaction");
    scalars[4] = (channel_counts[0] as f64 / 8.0) as f32;
    scalars[5] = (channel_counts[1] as f64 / 8.0) as f32;
    scalars[6] = (channel_counts[2] as f64 / 32.0) as f32;
    scalars[7] = flag(number.is_some());
    scalars[8] = flag(kind == "play");
    scalars[9] = flag(energy.is_some());
    scalars[10] = scale_value("energy", energy.unwrap_or(0) as f64);
    scalars[11] = flag(kind == "end_turn");
    scalars[12] = flag(incoming.is_some());
    scalars[13] = scale_value("hp", incoming.unwrap_or(0) as f64);
    scalars[14] = flag(after_loss.is_some());
    scalars[15] = scale_value("hp", after_loss.unwrap_or(0) as f64);
    scalars[16] = flag(prevented.is_some());
    scalars[17] = scale_value("hp", prevented.unwrap_or(0) as f64);
    scalars[18] = flag(preview.consequence.outcome == "won");
    scalars[19] = flag(preview.consequence.outcome == "lost");
    scalars[20] = flag(end_turn.and_then(|e| e.survives_enemy_turn) == Some(true));
    scalars[21] = scale_value(
        "hp",
        end_turn
            .and_then(|e| e.net_hp_loss_if_end_turn)
            .unwrap_or(0) as f64,
    );
    scalars[22] = scale_value("count", preview.consequence.known_cards_drawn_count as f64);
    scalars[23] = scale_value("count", unknown_draws as f64);

    let mut deltas = Vec::with_capacity(actor_ids.len());
    let mut affected = Vec::with_capacity(actor_ids.len());
    for id in actor_ids {
        let alive_b = alive_before.get(id).copied().unwrap_or(false);
        let (d, aff) = build_actor_delta(
            preview.consequence.actors.get(id),
            preview.consequence.targets.get(id),
            alive_b,
        );
        deltas.push(d);
        affected.push(aff);
    }

    // Emit action tokens directly in exact alphabetical key order:
    // action_detail, action_kind, action_source, boundary, queued_reactions, stance, tokens_cleared
    let mut tokens = S::new_vec(24);
    let p0: [PathSegment<'_>; 0] = [];
    let p_act = [PathSegment::Field("action")];
    let p_det = [
        PathSegment::Field("action"),
        PathSegment::Field("action_detail"),
    ];
    let p_phase = [
        PathSegment::Field("action"),
        PathSegment::Field("action_detail"),
        PathSegment::Field("phase"),
    ];
    let p_stance = [PathSegment::Field("action"), PathSegment::Field("stance")];

    sink.push_raw(&mut tokens, "action", "node/record", &p0, 0, 0.0);

    // 1. action_detail (sorted keys: action_number?, card_play_budget_delta, card_play_budget_spent,
    //    phase { after, before }, poison_pool_remaining_delta, shiv_delta, shiv_overflow_count, shivs_gained)
    sink.push_raw(&mut tokens, "action_detail", "node/record", &p_act, 1, 0.0);
    if let Some(n) = number {
        sink.push_raw(
            &mut tokens,
            "action_number",
            "atom/number",
            &p_det,
            2,
            scale_value("action_number", n as f64),
        );
    }
    sink.push_raw(
        &mut tokens,
        "card_play_budget_delta",
        "atom/number",
        &p_det,
        2,
        scale_value(
            "card_play_budget_delta",
            preview.consequence.card_play_budget_delta as f64,
        ),
    );
    sink.push_raw(
        &mut tokens,
        "card_play_budget_spent",
        "atom/number",
        &p_det,
        2,
        scale_value(
            "card_play_budget_spent",
            preview.consequence.card_play_budget_spent as f64,
        ),
    );
    sink.push_raw(&mut tokens, "phase", "node/record", &p_det, 2, 0.0);
    sink.push_raw_prefixed_tag(
        &mut tokens,
        "after",
        "enum/",
        &preview.consequence.phase.after,
        &p_phase,
        3,
        0.0,
    );
    sink.push_raw_prefixed_tag(
        &mut tokens,
        "before",
        "enum/",
        &preview.consequence.phase.before,
        &p_phase,
        3,
        0.0,
    );
    sink.push_raw(
        &mut tokens,
        "poison_pool_remaining_delta",
        "atom/number",
        &p_det,
        2,
        scale_value(
            "poison_pool_remaining_delta",
            preview.consequence.poison_pool_remaining_delta as f64,
        ),
    );
    sink.push_raw(
        &mut tokens,
        "shiv_delta",
        "atom/number",
        &p_det,
        2,
        scale_value("shiv_delta", preview.consequence.shiv_delta as f64),
    );
    sink.push_raw(
        &mut tokens,
        "shiv_overflow_count",
        "atom/number",
        &p_det,
        2,
        scale_value(
            "shiv_overflow_count",
            preview.consequence.shiv_overflow_count as f64,
        ),
    );
    sink.push_raw(
        &mut tokens,
        "shivs_gained",
        "atom/number",
        &p_det,
        2,
        scale_value("shivs_gained", preview.consequence.shivs_gained as f64),
    );

    // 2. action_kind
    sink.push_raw_prefixed_tag(&mut tokens, "action_kind", "enum/", kind, &p_act, 1, 0.0);

    // 3. action_source (only non-Null for Reaction, DieControl, UseRelic, ActivatePower, ChooseOption)
    if matches!(
        reference,
        CombatActionRef::Reaction(_)
            | CombatActionRef::DieControl { .. }
            | CombatActionRef::UseRelic(_)
            | CombatActionRef::ActivatePower(_)
            | CombatActionRef::ChooseOption(_)
    ) {
        let src = direct_action_source(combat, reference, cache)?;
        if !src.is_null() {
            sink.push_walked_value(&mut tokens, &src, "action_source", &p_act, 1, roles);
        }
    }

    // 4. boundary
    sink.push_walked_value(
        &mut tokens,
        &preview.consequence.boundary,
        "boundary",
        &p_act,
        1,
        roles,
    );

    // 5. queued_reactions
    if preview.consequence.queued_reactions.items.is_empty() {
        let tag = if preview.consequence.queued_reactions.ordering == "ordered" {
            "atom/sequence"
        } else {
            "atom/set"
        };
        sink.push_raw(&mut tokens, "queued_reactions", tag, &p_act, 1, 0.0);
    } else {
        let qr = serde_json::to_value(&preview.consequence.queued_reactions).unwrap_or(Value::Null);
        sink.push_walked_value(&mut tokens, &qr, "queued_reactions", &p_act, 1, roles);
    }

    // 6. stance (sorted keys: after, before)
    sink.push_raw(&mut tokens, "stance", "node/record", &p_act, 1, 0.0);
    sink.push_raw_prefixed_tag(
        &mut tokens,
        "after",
        "enum/",
        &preview.consequence.stance.after,
        &p_stance,
        2,
        0.0,
    );
    sink.push_raw_prefixed_tag(
        &mut tokens,
        "before",
        "enum/",
        &preview.consequence.stance.before,
        &p_stance,
        2,
        0.0,
    );

    // 7. tokens_cleared
    let has_cleared = actor_ids.iter().any(|id| {
        preview
            .consequence
            .targets
            .get(id)
            .is_some_and(|t| !t.tokens_cleared.is_empty())
    });
    if has_cleared {
        let cleared: Vec<Value> = actor_ids
            .iter()
            .filter_map(|id| {
                let t = preview.consequence.targets.get(id)?;
                if t.tokens_cleared.is_empty() {
                    return None;
                }
                let pos = enemy_ids.iter().position(|e| e == id);
                Some(json!({
                    "actor_role": roles.get(id).map(String::as_str).unwrap_or("enemy"),
                    "position": pos,
                    "counts": t.tokens_cleared,
                }))
            })
            .collect();
        sink.push_walked_value(
            &mut tokens,
            &Value::Array(cleared),
            "tokens_cleared",
            &p_act,
            1,
            roles,
        );
    }

    Ok((tokens, scalars, joins, deltas, affected))
}

fn prepare_combat_frame_generic<S: TokenSink>(
    sink: &S,
    combat: &Combat,
    references: &[CombatActionRef],
    previews: &[ActionPreview],
    cache: &StaticObservationCache,
) -> Result<
    (
        Vec<([f32; ENTITY_FIELD_WIDTH], Vec<S::Token>, Option<u64>)>,
        Vec<i32>,
        Vec<(
            Vec<S::Token>,
            [f32; ACTION_SCALAR_WIDTH],
            Vec<ActionJoin>,
            Vec<[f32; ACTOR_DELTA_WIDTH]>,
            Vec<f32>,
        )>,
    ),
    String,
> {
    if references.len() != previews.len() {
        return Err("each candidate requires a preview".to_owned());
    }

    let state = &combat.state;
    let player = combat.player.as_str();

    let mut actor_roles: HashMap<String, String> = HashMap::with_capacity(state.actors.len());
    let mut alive_before: HashMap<String, bool> = HashMap::with_capacity(state.actors.len());
    for (id, actor) in &state.actors {
        let role = if id == player {
            "self"
        } else {
            match actor.role {
                ActorRole::Player => "player",
                ActorRole::Enemy => "enemy",
            }
        };
        actor_roles.insert(id.clone(), role.to_owned());
        alive_before.insert(id.clone(), actor.hp > 0);
    }

    let enemy_ids = &combat.enemy_order;
    let positions: HashMap<&str, usize> = enemy_ids
        .iter()
        .enumerate()
        .map(|(idx, id)| (id.as_str(), idx))
        .collect();

    let mut actor_ids: Vec<String> = Vec::with_capacity(state.actors.len());
    actor_ids.push(player.to_owned());
    actor_ids.extend(enemy_ids.iter().cloned());
    for id in state.actors.keys() {
        if id != player && !enemy_ids.contains(id) {
            actor_ids.push(id.clone());
        }
    }

    let zones = state.zones(player)?;
    let discard_top = zones.discard.last().map(String::as_str);

    let mut entries: Vec<DirectEntityEntry> = Vec::with_capacity(32);

    // 1. Cards (non-supply directly, supply collapsed by cached card ID)
    let mut supply_groups: HashMap<u32, (Arc<CachedCard>, Vec<ElixirTerm>)> = HashMap::new();
    for zone in ZONES {
        match zone {
            "hand" => {
                for copy in &zones.hand {
                    let card = combat.catalog.card_in_state(state, copy)?;
                    let cached = cache.cached_card(card)?;
                    let hand = Some(HandDetails {
                        retained: zones.retained.contains(copy),
                        retain_granted: zones.retain_grants.contains(copy),
                        end_protected: combat.end_protected.contains(copy),
                        free_cost: zones.free_grants.contains(copy),
                        discount: zones.cost_discounts.get(copy).copied().unwrap_or(0),
                    });
                    entries.push(DirectEntityEntry {
                        key: ElixirTerm::tuple2(
                            ElixirTerm::atom("card"),
                            ElixirTerm::Str(copy.clone()),
                        ),
                        role: "card",
                        zone: Some("hand"),
                        position: None,
                        count: 1,
                        actor_resources: None,
                        kind: DirectEntityKind::Card {
                            cached,
                            hand,
                            discard_top: false,
                        },
                    });
                }
            }
            "known_top" | "playing" | "scry" => {
                let pile = match zone {
                    "known_top" => &zones.known_top,
                    "playing" => &zones.playing,
                    "scry" => &zones.scry,
                    _ => unreachable!(),
                };
                for (pos, copy) in pile.iter().enumerate() {
                    let card = combat.catalog.card_in_state(state, copy)?;
                    let cached = cache.cached_card(card)?;
                    entries.push(DirectEntityEntry {
                        key: ElixirTerm::tuple2(
                            ElixirTerm::atom("card"),
                            ElixirTerm::Str(copy.clone()),
                        ),
                        role: "card",
                        zone: Some(zone),
                        position: Some(pos),
                        count: 1,
                        actor_resources: None,
                        kind: DirectEntityKind::Card {
                            cached,
                            hand: None,
                            discard_top: false,
                        },
                    });
                }
            }
            "supply" => {
                for copy in &zones.supply {
                    let card = combat.catalog.card_in_state(state, copy)?;
                    let cached = cache.cached_card(card)?;
                    let key =
                        ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(copy.clone()));
                    supply_groups
                        .entry(cached.id)
                        .and_modify(|(_, keys)| keys.push(key.clone()))
                        .or_insert_with(|| (cached, vec![key]));
                }
            }
            _ => {
                let pile = match zone {
                    "known_draw" => None,
                    "discard" => Some(&zones.discard),
                    "exhaust" => Some(&zones.exhaust),
                    "attached" => Some(&zones.attached),
                    "powers" => Some(&zones.powers),
                    _ => continue,
                };
                for copy in pile.into_iter().flatten().chain(
                    (zone == "known_draw")
                        .then(|| zones.known_draw_tail())
                        .into_iter()
                        .flatten(),
                ) {
                    let card = combat.catalog.card_in_state(state, copy)?;
                    let cached = cache.cached_card(card)?;
                    let is_dtop = zone == "discard" && discard_top == Some(copy.as_str());
                    entries.push(DirectEntityEntry {
                        key: ElixirTerm::tuple2(
                            ElixirTerm::atom("card"),
                            ElixirTerm::Str(copy.clone()),
                        ),
                        role: "card",
                        zone: Some(zone),
                        position: None,
                        count: 1,
                        actor_resources: None,
                        kind: DirectEntityKind::Card {
                            cached,
                            hand: None,
                            discard_top: is_dtop,
                        },
                    });
                }
            }
        }
    }
    for (_, (cached, mut keys)) in supply_groups {
        keys.sort();
        let count = keys.len();
        entries.push(DirectEntityEntry {
            key: ElixirTerm::List(keys),
            role: "card",
            zone: Some("supply"),
            position: None,
            count,
            actor_resources: None,
            kind: DirectEntityKind::Card {
                cached,
                hand: None,
                discard_top: false,
            },
        });
    }

    // 2. Powers / Relics (grouped into per-owner bags matching project_state)
    for (owner, owner_powers) in &state.powers {
        let owner_role: &'static str = if owner == player {
            "self"
        } else {
            match state.actors.get(owner).map(|a| a.role) {
                Some(ActorRole::Player) => "player",
                _ => "enemy",
            }
        };
        let pos = positions.get(owner.as_str()).copied();
        let mut bag: HashMap<
            (u32, i64, Option<Option<i64>>, &'static str),
            (Arc<CachedPower>, usize),
        > = HashMap::new();
        for (key, pentry) in owner_powers {
            let cached = cache.cached_power(&pentry.definition)?;
            let active_rem = if pentry.definition.active.is_some() {
                Some(ActivePowerOps::remaining(state, owner, key))
            } else {
                None
            };
            let sk = source_kind_for(key);
            bag.entry((cached.id, pentry.stacks, active_rem, sk))
                .and_modify(|(_, c)| *c += 1)
                .or_insert_with(|| (cached, 1));
        }
        for ((_, stacks, active_rem, sk), (cached, count)) in bag {
            let role = if sk == "relic" { "relic" } else { "power" };
            // Build exact canonical_term for the installed power map using cached definition term.
            let mut pairs = Vec::with_capacity(4);
            if let Some(rem_opt) = active_rem {
                pairs.push(ElixirTerm::tuple2(
                    ElixirTerm::atom("active_uses_remaining"),
                    match rem_opt {
                        Some(rem) => ElixirTerm::Int(rem),
                        None => ElixirTerm::atom("nil"),
                    },
                ));
            }
            pairs.push(ElixirTerm::tuple2(
                ElixirTerm::atom("definition"),
                ElixirTerm::Shared(Arc::clone(&cached.canonical_term)),
            ));
            pairs.push(ElixirTerm::tuple2(
                ElixirTerm::atom("source_kind"),
                ElixirTerm::atom(sk),
            ));
            pairs.push(ElixirTerm::tuple2(
                ElixirTerm::atom("stacks"),
                ElixirTerm::Int(stacks),
            ));
            let power_term = ElixirTerm::tuple2(ElixirTerm::atom("map"), ElixirTerm::List(pairs));
            let key = ElixirTerm::tuple4(
                ElixirTerm::atom("power"),
                ElixirTerm::opt_int(pos),
                ElixirTerm::atom(owner_role),
                power_term,
            );
            entries.push(DirectEntityEntry {
                key,
                role,
                zone: None,
                position: pos,
                count,
                actor_resources: None,
                kind: DirectEntityKind::Power {
                    cached,
                    stacks,
                    active_rem: active_rem.flatten(),
                    source_kind: sk,
                    owner_role,
                },
            });
        }
    }

    // 3. Orbs (only when player has orb_slots > 0)
    if state.actors.get(player).is_some_and(|a| a.orb_slots > 0) {
        for orb in [OrbType::Dark, OrbType::Frost, OrbType::Lightning] {
            let name = OrbsOps::orb_type_name(orb);
            entries.push(DirectEntityEntry {
                key: ElixirTerm::tuple2(ElixirTerm::atom("orb"), ElixirTerm::atom(name)),
                role: "context",
                zone: None,
                position: None,
                count: 1,
                actor_resources: None,
                kind: DirectEntityKind::Orb {
                    orb,
                    capacity: OrbsOps::supply_cap(orb) as i64,
                    remaining: OrbsOps::remaining(state, orb) as i64,
                },
            });
        }
    }

    // 4. Actors
    let host = m2b_host();
    for id in &actor_ids {
        let actor = state
            .actors
            .get(id)
            .ok_or_else(|| format!("missing actor {id}"))?;
        let role_str = match actor.role {
            ActorRole::Player => "player",
            ActorRole::Enemy => "enemy",
        };
        let pos = positions.get(id.as_str()).copied();
        let (pattern, idle_status) = if let Some(pat) = combat.enemy_rules.get(id) {
            let cached_pat = cache.cached_enemy_pattern(pat)?;
            let status = match combat.enemy_tracks.get(id).and_then(|t| t.selection) {
                None => None,
                Some(_) => {
                    let track = &combat.enemy_tracks[id];
                    let mv = EnemyPatternOps::move_for(pat, track)?;
                    EnemyMoveOps::idle_status(
                        mv,
                        state,
                        &EnemyIntentOps::bindings(id, player),
                        &host,
                    )?
                }
            };
            (Some(cached_pat), status)
        } else {
            (None, None)
        };
        entries.push(DirectEntityEntry {
            key: ElixirTerm::tuple2(ElixirTerm::atom("actor"), ElixirTerm::Str(id.clone())),
            role: role_str,
            zone: None,
            position: pos,
            count: 1,
            actor_resources: Some(actor_snapshot_from_actor(actor)),
            kind: DirectEntityKind::Actor {
                id: id.clone(),
                pattern,
                idle_status,
            },
        });
    }

    // 5. Potions & potion offers
    if let Some(inv) = state.potions.get(player) {
        for (idx, p) in inv.items.iter().enumerate() {
            let cached = cache.cached_potion(p)?;
            entries.push(DirectEntityEntry {
                key: ElixirTerm::tuple2(ElixirTerm::atom("potion"), ElixirTerm::Int(idx as i64)),
                role: "context",
                zone: None,
                position: Some(idx),
                count: 1,
                actor_resources: None,
                kind: DirectEntityKind::Potion {
                    cached,
                    is_offer: false,
                },
            });
        }
    }
    if let Some(offers) = state.potion_offers.get(player) {
        for (idx, p) in offers.iter().enumerate() {
            let cached = cache.cached_potion(p)?;
            entries.push(DirectEntityEntry {
                key: ElixirTerm::tuple2(
                    ElixirTerm::atom("potion_offer"),
                    ElixirTerm::Int(idx as i64),
                ),
                role: "context",
                zone: None,
                position: Some(idx),
                count: 1,
                actor_resources: None,
                kind: DirectEntityKind::Potion {
                    cached,
                    is_offer: true,
                },
            });
        }
    }

    // Sort in exact Elixir `board/2` order
    entries.sort_by(|a, b| {
        a.role
            .cmp(b.role)
            .then_with(|| a.zone.unwrap_or("nil").cmp(b.zone.unwrap_or("nil")))
            .then_with(|| ElixirTerm::opt_int(a.position).cmp(&ElixirTerm::opt_int(b.position)))
            .then_with(|| a.key.cmp(&b.key))
    });

    // Context entity (slot 0)
    let die_pending_slot = if state.die.pending.is_some() && !state.die_controls.is_empty() {
        let die_id = state.die.pending.as_deref().unwrap();
        let mut keyed: Vec<(Value, bool, &String)> = state
            .die_controls
            .iter()
            .map(|(id, ctrl)| {
                let mut val = crate::mechanics::die_control_mechanics(ctrl);
                if let Value::Object(ref mut m) = val {
                    let used = state.die_control_uses.get(id).copied().unwrap_or(0);
                    m.insert(
                        "uses_remaining".to_owned(),
                        crate::mechanics::literal_q("count", (ctrl.max_uses - used).max(0)),
                    );
                }
                (val, id.as_str() == die_id, id)
            })
            .collect();
        keyed.sort_by(|(ra, pa, ida), (rb, pb, idb)| {
            crate::model_observation::cmp_elixir_value(ra, rb)
                .then_with(|| pa.cmp(pb))
                .then_with(|| ida.cmp(idb))
        });
        keyed.iter().position(|(_, _, id)| id.as_str() == die_id)
    } else {
        None
    };

    let ctx_fields = build_entity_fields_inner("context", None, None, 1, None);
    let ctx_tokens = emit_context_tokens(
        sink,
        combat,
        zones.draw.len(),
        zones.draw_blocked,
        die_pending_slot,
        state.enemy_layout.player_rows.get(player).copied(),
    );

    let mut out_entities = Vec::with_capacity(entries.len() + 1);
    out_entities.push((ctx_fields, ctx_tokens, None));

    let mut slots: HashMap<ElixirTerm, i32> = HashMap::with_capacity(entries.len());
    for (idx, entry) in entries.into_iter().enumerate() {
        let slot = (idx + 1) as i32;
        let fields = build_entity_fields_inner(
            entry.role,
            entry.zone,
            entry.position,
            entry.count,
            entry.actor_resources.as_ref(),
        );
        let (tokens, dedup_key) = emit_direct_entity_tokens(sink, &entry, combat, &actor_roles);
        // Only insert joinable keys (cards, actors, potions, potion_offers) into `slots`.
        if !matches!(
            entry.kind,
            DirectEntityKind::Power { .. } | DirectEntityKind::Orb { .. }
        ) {
            match entry.key {
                ElixirTerm::List(keys) => {
                    for k in keys {
                        slots.insert(k, slot);
                    }
                }
                single => {
                    slots.insert(single, slot);
                }
            }
        }
        out_entities.push((fields, tokens, dedup_key));
    }

    let mut out_actions = Vec::with_capacity(references.len());
    for (reference, preview) in references.iter().zip(previews.iter()) {
        out_actions.push(build_direct_tactical_action(
            sink,
            combat,
            reference,
            preview,
            &actor_roles,
            &actor_ids,
            enemy_ids,
            &alive_before,
            &slots,
            cache,
        )?);
    }

    let actors = actor_ids
        .iter()
        .map(|id| {
            let key = ElixirTerm::tuple2(ElixirTerm::atom("actor"), ElixirTerm::Str(id.clone()));
            slots
                .get(&key)
                .copied()
                .ok_or_else(|| format!("missing actor slot for {id}"))
        })
        .collect::<Result<Vec<_>, _>>()?;

    Ok((out_entities, actors, out_actions))
}

/// Builds a tactical `PreparedFrame` directly from `&Combat` + `(actions, previews)` +
/// `&StaticObservationCache`, bypassing `observe_combat_with_cache` JSON materialization.
///
/// Bit-for-bit identical to `prepare_tactical_frame(&observe_combat_with_cache(combat, cache), actions, previews)`.
pub fn prepare_combat_frame_direct(
    combat: &Combat,
    references: &[CombatActionRef],
    previews: &[ActionPreview],
    cache: &StaticObservationCache,
) -> Result<PreparedFrame, String> {
    let (entities_raw, actors, actions_raw) =
        prepare_combat_frame_generic(&SpecSink, combat, references, previews, cache)?;
    let entities = entities_raw
        .into_iter()
        .map(|(fields, tokens, _)| PreparedEntity { fields, tokens })
        .collect();
    let actions = actions_raw
        .into_iter()
        .map(
            |(tokens, scalars, joins, deltas, affected)| PreparedAction {
                tokens,
                scalars,
                joins,
                deltas,
                affected,
            },
        )
        .collect();
    Ok(PreparedFrame {
        entities,
        actors,
        actions,
    })
}

/// Builds a pre-tokenized `FastPreparedFrame` directly from `&Combat` + `(actions, previews)` +
/// `&StaticObservationCache` with zero JSON observation and zero `String` allocations for tokens.
pub fn prepare_combat_fast_frame(
    combat: &Combat,
    references: &[CombatActionRef],
    previews: &[ActionPreview],
    cache: &StaticObservationCache,
) -> Result<FastPreparedFrame, String> {
    let sink = FastSink {
        vocab: tactical_vocab(),
    };
    let (entities_raw, actors, actions_raw) =
        prepare_combat_frame_generic(&sink, combat, references, previews, cache)?;
    let entities = entities_raw
        .into_iter()
        .map(|(fields, tokens, dedup_key)| {
            FastPreparedEntity::with_dedup_key(fields, tokens, dedup_key)
        })
        .collect();
    let actions = actions_raw
        .into_iter()
        .map(
            |(tokens, scalars, joins, deltas, affected)| FastPreparedAction {
                tokens,
                scalars,
                joins,
                deltas,
                affected,
            },
        )
        .collect();
    Ok(FastPreparedFrame {
        entities,
        actors,
        actions,
    })
}
