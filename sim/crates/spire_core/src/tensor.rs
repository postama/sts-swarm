//! Prepared feature frame structures and model vocabularies.

use std::collections::HashMap;
use std::sync::OnceLock;

use serde::{Deserialize, Serialize};

pub const TOKEN_NUMBER_WIDTH: usize = 21;
pub const ENTITY_FIELD_WIDTH: usize = 28;
pub const ACTION_SCALAR_WIDTH: usize = 24;
pub const ACTOR_DELTA_WIDTH: usize = 22;
pub const MAX_ACTORS: usize = 8;
pub const JOIN_CHANNELS: usize = 3;
pub const PAD_TOKEN_ID: i32 = 0;
pub const UNKNOWN_TOKEN_ID: i32 = 1;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TokenSpec {
    pub field: String,
    pub tag: String,
    pub scope: String,
    pub numbers: [f32; TOKEN_NUMBER_WIDTH],
}

/// Pre-tokenized mechanics token with resolved vocabulary IDs and live number count.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct EncodedToken {
    pub ids: [i32; 3],
    pub numbers: [f32; TOKEN_NUMBER_WIDTH],
    pub live: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PreparedEntity {
    pub fields: [f32; ENTITY_FIELD_WIDTH],
    pub tokens: Vec<TokenSpec>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ActionJoin {
    pub slot: i32,
    pub channel: i32,
    pub weight: f32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PreparedAction {
    pub tokens: Vec<TokenSpec>,
    pub scalars: [f32; ACTION_SCALAR_WIDTH],
    pub joins: Vec<ActionJoin>,
    pub deltas: Vec<[f32; ACTOR_DELTA_WIDTH]>,
    pub affected: Vec<f32>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PreparedFrame {
    pub entities: Vec<PreparedEntity>,
    pub actors: Vec<i32>,
    pub actions: Vec<PreparedAction>,
}

/// Pre-tokenized entity for zero-JSON, zero-String-lookup `B=1` tactical inference.
#[derive(Debug, Clone, PartialEq)]
pub struct FastPreparedEntity {
    pub fields: [f32; ENTITY_FIELD_WIDTH],
    tokens: Vec<EncodedToken>,
    /// Optional O(1) deduplication key for static/identical entities (e.g. duplicate cards).
    pub(crate) dedup_key: Option<u64>,
}

impl FastPreparedEntity {
    pub(crate) fn with_dedup_key(
        fields: [f32; ENTITY_FIELD_WIDTH],
        tokens: Vec<EncodedToken>,
        dedup_key: Option<u64>,
    ) -> Self {
        Self {
            fields,
            tokens,
            dedup_key,
        }
    }

    pub fn tokens(&self) -> &[EncodedToken] {
        &self.tokens
    }

    #[cfg(test)]
    pub fn tokens_mut(&mut self) -> &mut Vec<EncodedToken> {
        self.dedup_key = None;
        &mut self.tokens
    }
}

/// Pre-tokenized action for zero-JSON, zero-String-lookup `B=1` tactical inference.
#[derive(Debug, Clone, PartialEq)]
pub struct FastPreparedAction {
    pub tokens: Vec<EncodedToken>,
    pub scalars: [f32; ACTION_SCALAR_WIDTH],
    pub joins: Vec<ActionJoin>,
    pub deltas: Vec<[f32; ACTOR_DELTA_WIDTH]>,
    pub affected: Vec<f32>,
}

/// Pre-tokenized tactical frame ready for direct `B=1` inference without batch packing.
#[derive(Debug, Clone, PartialEq)]
pub struct FastPreparedFrame {
    pub entities: Vec<FastPreparedEntity>,
    pub actors: Vec<i32>,
    pub actions: Vec<FastPreparedAction>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SparseJoin {
    pub row: i32,
    pub slot: i32,
    pub channel: i32,
    pub weight: f32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PreparedBatch {
    pub batch: usize,
    pub entities: usize,
    pub actions: usize,
    pub actors: usize,
    pub tokens: Vec<i32>,
    pub token_owners: Vec<i32>,
    pub token_numbers: Vec<f32>,
    pub entity_owners: Vec<i32>,
    pub entity_fields: Vec<f32>,
    pub entity_mask: Vec<f32>,
    pub actor_entity_idx: Vec<i32>,
    pub actor_mask: Vec<f32>,
    pub action_owners: Vec<i32>,
    pub action_scalars: Vec<f32>,
    pub actor_deltas: Vec<f32>,
    pub actor_affected: Vec<f32>,
    pub legal_mask: Vec<f32>,
    pub joins: Vec<SparseJoin>,
    pub join_offsets: Vec<usize>,
}

#[derive(Debug, Clone)]
pub struct Vocab {
    map: HashMap<String, i32>,
    vocab_size: usize,
}

impl Vocab {
    fn from_categories(categories: Vec<String>) -> Self {
        let mut map = HashMap::with_capacity(categories.len());
        for (index, key) in categories.into_iter().enumerate() {
            assert!(!key.is_empty(), "vocabulary categories must be non-empty");
            let id = i32::try_from(index + 2).expect("vocabulary ID fits in i32");
            match map.entry(key) {
                std::collections::hash_map::Entry::Vacant(entry) => {
                    entry.insert(id);
                }
                std::collections::hash_map::Entry::Occupied(entry) => {
                    panic!("duplicate vocabulary category: {}", entry.key());
                }
            }
        }
        Self {
            vocab_size: map.len() + 2,
            map,
        }
    }

    pub(crate) fn lookup(&self, key: &str) -> i32 {
        self.map.get(key).copied().unwrap_or(UNKNOWN_TOKEN_ID)
    }

    pub(crate) fn encode_token(&self, spec: &TokenSpec) -> EncodedToken {
        let tail = (spec.numbers[2] * 16.0).round().clamp(0.0, 16.0) as usize;
        let live = 5 + tail;
        let mut numbers = [0.0f32; TOKEN_NUMBER_WIDTH];
        numbers[..live].copy_from_slice(&spec.numbers[..live]);
        EncodedToken {
            ids: [
                self.lookup(&spec.field),
                self.lookup(&spec.tag),
                self.lookup(&spec.scope),
            ],
            numbers,
            live: live as u8,
        }
    }

    pub(crate) fn encode_tokens(&self, specs: &[TokenSpec]) -> Vec<EncodedToken> {
        specs.iter().map(|s| self.encode_token(s)).collect()
    }

    pub fn vocab_size(&self) -> usize {
        self.vocab_size
    }

    #[cfg(test)]
    pub(crate) fn len(&self) -> usize {
        self.map.len()
    }
}

pub fn tactical_vocab() -> &'static Vocab {
    &vocabulary().tactical
}

pub fn strategic_vocab() -> &'static Vocab {
    &vocabulary().strategic
}

#[derive(Deserialize)]
struct VocabularyAsset {
    reserved: ReservedTokens,
    tactical: Vec<String>,
    strategic: Vec<String>,
}

#[derive(Deserialize)]
struct ReservedTokens {
    pad: i32,
    unk: i32,
}

struct Vocabularies {
    tactical: Vocab,
    strategic: Vocab,
}

fn vocabulary() -> &'static Vocabularies {
    static VOCABULARIES: OnceLock<Vocabularies> = OnceLock::new();
    VOCABULARIES.get_or_init(|| {
        let asset: VocabularyAsset = serde_json::from_str(include_str!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../../swarm/web/vocabulary.json"
        )))
        .expect("embedded vocabulary.json is valid JSON");
        assert_eq!(
            asset.reserved.pad, PAD_TOKEN_ID,
            "vocabulary PAD ID changed"
        );
        assert_eq!(
            asset.reserved.unk, UNKNOWN_TOKEN_ID,
            "vocabulary UNK ID changed"
        );
        Vocabularies {
            tactical: Vocab::from_categories(asset.tactical),
            strategic: Vocab::from_categories(asset.strategic),
        }
    })
}

#[derive(Hash, PartialEq, Eq)]
struct TokenKey<'a> {
    field: &'a str,
    tag: &'a str,
    scope: &'a str,
    numbers_bits: [u32; TOKEN_NUMBER_WIDTH],
}

fn token_group_key(tokens: &[TokenSpec]) -> Vec<TokenKey<'_>> {
    tokens
        .iter()
        .map(|t| {
            let mut numbers_bits = [0u32; TOKEN_NUMBER_WIDTH];
            for (dst, &src) in numbers_bits.iter_mut().zip(t.numbers.iter()) {
                *dst = src.to_bits();
            }
            TokenKey {
                field: t.field.as_str(),
                tag: t.tag.as_str(),
                scope: t.scope.as_str(),
                numbers_bits,
            }
        })
        .collect()
}

fn assign_owner<'a>(
    tokens: &'a [TokenSpec],
    groups: &mut HashMap<Vec<TokenKey<'a>>, i32>,
    ordered_groups: &mut Vec<&'a [TokenSpec]>,
) -> i32 {
    if tokens.is_empty() {
        return 0;
    }
    let key = token_group_key(tokens);
    if let Some(&id) = groups.get(&key) {
        return id;
    }
    let id = (ordered_groups.len() + 1) as i32;
    groups.insert(key, id);
    ordered_groups.push(tokens);
    id
}

fn validate_path_tail(numbers: &[f32; TOKEN_NUMBER_WIDTH]) -> Result<usize, String> {
    let raw = numbers[2];
    if !raw.is_finite() {
        return Err("Non-finite mechanics token path length".to_string());
    }
    let rounded = (raw * 16.0).round();
    if !(0.0..=16.0).contains(&rounded) {
        return Err(format!("Invalid mechanics token path length: {raw}"));
    }
    Ok(rounded as usize)
}

/// Build a padded batch directly from prepared frames and vocabulary.
pub fn prepare_batch(frames: &[PreparedFrame], vocab: &Vocab) -> Result<PreparedBatch, String> {
    let batch = frames.len();
    if batch == 0 {
        return Err("Prepared batch must contain at least one frame".to_string());
    }
    let entities = frames.iter().map(|f| f.entities.len()).max().unwrap_or(0);
    let actions = frames.iter().map(|f| f.actions.len()).max().unwrap_or(0);
    let actors = frames.iter().map(|f| f.actors.len()).max().unwrap_or(0);
    if entities == 0 || actions == 0 || actors > MAX_ACTORS {
        return Err(format!(
            "Invalid batch dimensions: batch={batch}, entities={entities}, actions={actions}, actors={actors}"
        ));
    }

    let mut groups: HashMap<Vec<TokenKey<'_>>, i32> = HashMap::new();
    let mut ordered_groups: Vec<&[TokenSpec]> = Vec::new();
    let mut entity_owners = vec![0i32; batch * entities];
    let mut action_owners = vec![0i32; batch * actions];

    for (b, frame) in frames.iter().enumerate() {
        for (e, entity) in frame.entities.iter().enumerate() {
            entity_owners[b * entities + e] =
                assign_owner(&entity.tokens, &mut groups, &mut ordered_groups);
        }
        for (a, action) in frame.actions.iter().enumerate() {
            action_owners[b * actions + a] =
                assign_owner(&action.tokens, &mut groups, &mut ordered_groups);
        }
    }

    let total_tokens: usize = ordered_groups.iter().map(|g| g.len()).sum();
    let mut tokens = Vec::with_capacity(total_tokens * 3);
    let mut token_owners = Vec::with_capacity(total_tokens);
    let mut token_numbers = vec![0.0f32; total_tokens * TOKEN_NUMBER_WIDTH];

    let mut token_idx = 0usize;
    for (group_idx, group) in ordered_groups.iter().enumerate() {
        let owner_id = (group_idx + 1) as i32;
        for spec in *group {
            let tail = validate_path_tail(&spec.numbers)?;
            tokens.push(vocab.lookup(&spec.field));
            tokens.push(vocab.lookup(&spec.tag));
            tokens.push(vocab.lookup(&spec.scope));
            token_owners.push(owner_id);
            let live = 5 + tail;
            let dst = token_idx * TOKEN_NUMBER_WIDTH;
            token_numbers[dst..dst + live].copy_from_slice(&spec.numbers[..live]);
            token_idx += 1;
        }
    }

    let board = batch * entities;
    let choices = batch * actions;
    let actor_count = batch * actors;
    let deltas_count = choices * actors;

    let mut entity_fields = vec![0.0f32; board * ENTITY_FIELD_WIDTH];
    let mut entity_mask = vec![0.0f32; board];
    let mut actor_entity_idx = vec![0i32; actor_count];
    let mut actor_mask = vec![0.0f32; actor_count];
    let mut action_scalars = vec![0.0f32; choices * ACTION_SCALAR_WIDTH];
    let mut actor_deltas = vec![0.0f32; deltas_count * ACTOR_DELTA_WIDTH];
    let mut actor_affected = vec![0.0f32; deltas_count];
    let mut legal_mask = vec![0.0f32; choices];

    let mut joins = Vec::new();
    let mut join_offsets = vec![0usize; choices + 1];

    for (b, frame) in frames.iter().enumerate() {
        let live_entities = frame.entities.len();
        for (e, entity) in frame.entities.iter().enumerate() {
            let row = b * entities + e;
            entity_fields[row * ENTITY_FIELD_WIDTH..(row + 1) * ENTITY_FIELD_WIDTH]
                .copy_from_slice(&entity.fields);
            entity_mask[row] = 1.0;
        }
        for (m, &slot) in frame.actors.iter().enumerate() {
            if slot < 0 || (slot as usize) >= live_entities {
                return Err(format!(
                    "Frame[{b}] actor[{m}] entity index {slot} out of bounds for entities={live_entities}"
                ));
            }
            let idx = b * actors + m;
            actor_entity_idx[idx] = slot;
            actor_mask[idx] = 1.0;
        }
        for (a, action) in frame.actions.iter().enumerate() {
            if action.deltas.len() > actors || action.affected.len() > actors {
                return Err(format!(
                    "Action actor data exceeds batch actors={actors}: deltas={}, affected={}",
                    action.deltas.len(),
                    action.affected.len()
                ));
            }
            let row = b * actions + a;
            action_scalars[row * ACTION_SCALAR_WIDTH..(row + 1) * ACTION_SCALAR_WIDTH]
                .copy_from_slice(&action.scalars);
            for (m, delta) in action.deltas.iter().enumerate() {
                let d_idx = (row * actors + m) * ACTOR_DELTA_WIDTH;
                actor_deltas[d_idx..d_idx + ACTOR_DELTA_WIDTH].copy_from_slice(delta);
            }
            for (m, &aff) in action.affected.iter().enumerate() {
                if aff != 0.0 && m >= frame.actors.len() {
                    return Err(format!(
                        "Frame[{b}] action[{a}] affected actor {m} out of bounds for actors={}",
                        frame.actors.len()
                    ));
                }
                actor_affected[row * actors + m] = aff;
            }
            legal_mask[row] = 1.0;

            join_offsets[row] = joins.len();
            let mut sorted_joins: Vec<&ActionJoin> =
                action.joins.iter().filter(|j| j.weight != 0.0).collect();
            sorted_joins.sort_by_key(|j| (j.channel, j.slot));
            for j in sorted_joins {
                if j.channel < 0
                    || j.channel >= JOIN_CHANNELS as i32
                    || j.slot < 0
                    || (j.slot as usize) >= live_entities
                {
                    return Err(format!(
                        "Invalid action join: slot={}, channel={} for entities={live_entities}",
                        j.slot, j.channel
                    ));
                }
                joins.push(SparseJoin {
                    row: row as i32,
                    slot: j.slot,
                    channel: j.channel,
                    weight: j.weight,
                });
            }
        }
        for a in frame.actions.len()..actions {
            let row = b * actions + a;
            join_offsets[row] = joins.len();
        }
    }
    join_offsets[choices] = joins.len();

    Ok(PreparedBatch {
        batch,
        entities,
        actions,
        actors,
        tokens,
        token_owners,
        token_numbers,
        entity_owners,
        entity_fields,
        entity_mask,
        actor_entity_idx,
        actor_mask,
        action_owners,
        action_scalars,
        actor_deltas,
        actor_affected,
        legal_mask,
        joins,
        join_offsets,
    })
}
