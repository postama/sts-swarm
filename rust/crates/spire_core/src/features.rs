//! Tactical feature extraction (v3) into `PreparedFrame`, matching
//! `SpireTactical.Features` (`ml/portable/spire_tactical/features.ex`).

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, HashMap};

use serde_json::{json, Map, Value};

use crate::consequence::{ActorConsequence, TargetConsequence};
use crate::model_observation::{activation_source, canonical_json, CombatActionRef};
use crate::position::{ActionPreview, PositionFrame};
use crate::tensor::{
    ActionJoin, PreparedAction, PreparedEntity, PreparedFrame, TokenSpec, ACTION_SCALAR_WIDTH,
    ACTOR_DELTA_WIDTH, ENTITY_FIELD_WIDTH, TOKEN_NUMBER_WIDTH,
};
use crate::types::ChooseEnemyTarget;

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
#[derive(Debug, Clone, PartialEq)]
pub(crate) enum ElixirTerm {
    Int(i64),
    Float(f64),
    Atom(String),
    Tuple(Vec<ElixirTerm>),
    List(Vec<ElixirTerm>),
    Str(String),
}

impl Eq for ElixirTerm {}

impl ElixirTerm {
    fn type_rank(&self) -> u8 {
        match self {
            Self::Int(_) | Self::Float(_) => 0,
            Self::Atom(_) => 1,
            Self::Tuple(_) => 2,
            Self::List(_) => 3,
            Self::Str(_) => 4,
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
        let ra = self.type_rank();
        let rb = other.type_rank();
        if ra != rb {
            return ra.cmp(&rb);
        }
        match (self, other) {
            (Self::Int(a), Self::Int(b)) => a.cmp(b),
            (Self::Int(a), Self::Float(b)) => (*a as f64).total_cmp(b),
            (Self::Float(a), Self::Int(b)) => a.total_cmp(&(*b as f64)),
            (Self::Float(a), Self::Float(b)) => a.total_cmp(b),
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
        self.type_rank().hash(state);
        match self {
            Self::Int(n) => n.hash(state),
            Self::Float(f) => {
                let bits = if *f == 0.0 {
                    0.0f64.to_bits()
                } else {
                    f.to_bits()
                };
                bits.hash(state);
            }
            Self::Atom(s) | Self::Str(s) => s.hash(state),
            Self::Tuple(v) | Self::List(v) => v.hash(state),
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

fn walk_into<'a>(
    value: &'a Value,
    field: &'a str,
    path: &[PathSegment<'a>],
    depth: usize,
    roles: &HashMap<String, String>,
    parent_has_op: bool,
    out: &mut Vec<TokenSpec>,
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
            walk_ordered(items, field, path, depth, roles, out);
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
                    walk_ordered(items, field, path, depth, roles, out);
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
                                walk_into(
                                    item,
                                    "member",
                                    path,
                                    depth + 1,
                                    roles,
                                    false,
                                    &mut tokens,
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
                    let mut member_path = path.to_vec();
                    // Note: in Elixir, `walk(%{ordering: :unordered, items: %MapSet{}}, field, path, depth, roles)`
                    // passes `path` (NOT `path ++ [field]`) to `walk(&1, :member, path, depth + 1, roles)`.
                    // Keep `field` check for `targets` via `parent_is_targets`:
                    let in_targets = field == "targets";
                    let mut walked_members: Vec<Vec<TokenSpec>> = Vec::with_capacity(items.len());
                    for item in items {
                        let mut tokens = Vec::new();
                        if in_targets {
                            if let Some(s) = item.as_str() {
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
                                walk_into(
                                    item,
                                    "member",
                                    &member_path,
                                    depth + 1,
                                    roles,
                                    false,
                                    &mut tokens,
                                );
                            }
                        } else {
                            walk_into(
                                item,
                                "member",
                                &member_path,
                                depth + 1,
                                roles,
                                false,
                                &mut tokens,
                            );
                        }
                        walked_members.push(tokens);
                    }
                    let _ = &mut member_path;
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
                    walk_ordered(items, field, path, depth, roles, out);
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
                walk_into(&map[key], key, &child_path, depth + 1, roles, has_op, out);
            }
        }
    }
}

fn walk_ordered<'a>(
    items: &'a [Value],
    field: &'a str,
    path: &[PathSegment<'a>],
    depth: usize,
    roles: &HashMap<String, String>,
    out: &mut Vec<TokenSpec>,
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
                walk_into(item, "item", &child_path, depth + 1, roles, false, out);
            }
        } else {
            walk_into(item, "item", &child_path, depth + 1, roles, false, out);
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
