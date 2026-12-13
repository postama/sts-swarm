//! Prepared feature frame structures, model vocabularies, and STI2 binary tensor codec.

use std::collections::HashMap;
use std::sync::OnceLock;

use serde::{Deserialize, Serialize};

pub const STI2_MAGIC: u32 = 0x3249_5453; // "STI2" little-endian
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
    pub fn new(fields: [f32; ENTITY_FIELD_WIDTH], tokens: Vec<EncodedToken>) -> Self {
        Self {
            fields,
            tokens,
            dedup_key: None,
        }
    }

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

    /// Mutable access to tokens, invalidating any cached static `dedup_key`.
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

/// Pre-tokenized tactical frame ready for direct `B=1` inference without `Sti2Batch` packing.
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
pub struct Sti2Batch {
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
    map: HashMap<&'static str, i32>,
    vocab_size: usize,
}

impl Vocab {
    fn from_prefix(prefix: &[&'static str]) -> Self {
        let mut map = HashMap::with_capacity(prefix.len() + PLAYABLE_CATEGORIES.len());
        let mut next_id = 2i32;
        for &key in prefix.iter().chain(PLAYABLE_CATEGORIES.iter()) {
            if let std::collections::hash_map::Entry::Vacant(entry) = map.entry(key) {
                entry.insert(next_id);
                next_id += 1;
            }
        }
        let vocab_size = map.len() + 2;
        Self { map, vocab_size }
    }

    pub fn lookup(&self, key: &str) -> i32 {
        self.map.get(key).copied().unwrap_or(UNKNOWN_TOKEN_ID)
    }

    pub fn encode_token(&self, spec: &TokenSpec) -> EncodedToken {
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

    pub fn encode_tokens(&self, specs: &[TokenSpec]) -> Vec<EncodedToken> {
        specs.iter().map(|s| self.encode_token(s)).collect()
    }

    pub fn vocab_size(&self) -> usize {
        self.vocab_size
    }

    pub fn len(&self) -> usize {
        self.map.len()
    }

    pub fn is_empty(&self) -> bool {
        self.map.is_empty()
    }

    pub fn entries(&self) -> Vec<(&'static str, i32)> {
        let mut items: Vec<(&'static str, i32)> = self.map.iter().map(|(&k, &v)| (k, v)).collect();
        items.sort_by_key(|&(_, id)| id);
        items
    }
}

pub fn tactical_vocab() -> &'static Vocab {
    static VOCAB: OnceLock<Vocab> = OnceLock::new();
    VOCAB.get_or_init(|| Vocab::from_prefix(TACTICAL_PREFIX_CATEGORIES))
}

pub fn strategic_vocab() -> &'static Vocab {
    static VOCAB: OnceLock<Vocab> = OnceLock::new();
    VOCAB.get_or_init(|| Vocab::from_prefix(STRATEGIC_PREFIX_CATEGORIES))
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

/// Build an unpacked `Sti2Batch` directly from prepared frames and vocabulary.
pub fn prepare_batch(frames: &[PreparedFrame], vocab: &Vocab) -> Result<Sti2Batch, String> {
    let batch = frames.len();
    if batch == 0 {
        return Err("STI2 batch must contain at least one frame".to_string());
    }
    let entities = frames.iter().map(|f| f.entities.len()).max().unwrap_or(0);
    let actions = frames.iter().map(|f| f.actions.len()).max().unwrap_or(0);
    let actors = frames.iter().map(|f| f.actors.len()).max().unwrap_or(0);
    if entities == 0 || actions == 0 || actors > MAX_ACTORS {
        return Err(format!(
            "Invalid STI2 dimensions: batch={batch}, entities={entities}, actions={actions}, actors={actors}"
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

    Ok(Sti2Batch {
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

/// Pack prepared frames into the flat little-endian `STI2` wire format matching
/// `SpireSwarm.Tensor.pack/2` and `tactical_trainer.mjs` `binaryInputs()`.
pub fn pack_sti2(frames: &[PreparedFrame], vocab: &Vocab) -> Result<Vec<u8>, String> {
    let b = prepare_batch(frames, vocab)?;
    let token_count = b.token_owners.len();
    let nnz = b.joins.len();

    let mut compressed_numbers = Vec::with_capacity(token_count * 8);
    for t in 0..token_count {
        let base = t * TOKEN_NUMBER_WIDTH;
        let path = b.token_numbers[base + 2];
        let tail = (path * 16.0).round() as usize;
        compressed_numbers.extend_from_slice(&b.token_numbers[base..base + 5 + tail]);
    }

    let total_words = 7
        + b.tokens.len()
        + b.token_owners.len()
        + b.entity_owners.len()
        + b.entity_fields.len()
        + b.entity_mask.len()
        + b.actor_entity_idx.len()
        + b.actor_mask.len()
        + b.action_owners.len()
        + b.action_scalars.len()
        + b.actor_deltas.len()
        + b.actor_affected.len()
        + b.legal_mask.len()
        + nnz * 4
        + compressed_numbers.len();

    let mut out = Vec::with_capacity(total_words * 4);
    let push_u32 = |buf: &mut Vec<u8>, v: u32| buf.extend_from_slice(&v.to_le_bytes());
    let push_i32 = |buf: &mut Vec<u8>, v: i32| buf.extend_from_slice(&v.to_le_bytes());
    let push_f32 = |buf: &mut Vec<u8>, v: f32| buf.extend_from_slice(&v.to_le_bytes());

    push_u32(&mut out, STI2_MAGIC);
    push_u32(&mut out, b.batch as u32);
    push_u32(&mut out, b.entities as u32);
    push_u32(&mut out, b.actions as u32);
    push_u32(&mut out, b.actors as u32);
    push_u32(&mut out, token_count as u32);
    push_u32(&mut out, nnz as u32);

    for &v in &b.tokens {
        push_i32(&mut out, v);
    }
    for &v in &b.token_owners {
        push_i32(&mut out, v);
    }
    for &v in &b.entity_owners {
        push_i32(&mut out, v);
    }
    for &v in &b.entity_fields {
        push_f32(&mut out, v);
    }
    for &v in &b.entity_mask {
        push_f32(&mut out, v);
    }
    for &v in &b.actor_entity_idx {
        push_i32(&mut out, v);
    }
    for &v in &b.actor_mask {
        push_f32(&mut out, v);
    }
    for &v in &b.action_owners {
        push_i32(&mut out, v);
    }
    for &v in &b.action_scalars {
        push_f32(&mut out, v);
    }
    for &v in &b.actor_deltas {
        push_f32(&mut out, v);
    }
    for &v in &b.actor_affected {
        push_f32(&mut out, v);
    }
    for &v in &b.legal_mask {
        push_f32(&mut out, v);
    }
    for j in &b.joins {
        push_i32(&mut out, j.row);
        push_i32(&mut out, j.slot);
        push_i32(&mut out, j.channel);
        push_f32(&mut out, j.weight);
    }
    for &v in &compressed_numbers {
        push_f32(&mut out, v);
    }

    Ok(out)
}

/// Unpack `STI2` binary bytes into a `Sti2Batch`, matching `tactical_trainer.mjs` `binaryInputs()`.
pub fn unpack_sti2(bytes: &[u8]) -> Result<Sti2Batch, String> {
    if bytes.len() < 28 || bytes.len() % 4 != 0 {
        return Err("Invalid board-once inputs".to_string());
    }
    let read_u32 = |off: usize| -> u32 {
        u32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]])
    };
    let read_i32 = |off: usize| -> i32 {
        i32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]])
    };
    let read_f32 = |off: usize| -> f32 {
        f32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]])
    };

    let magic = read_u32(0);
    let batch = read_u32(4) as usize;
    let entities = read_u32(8) as usize;
    let actions = read_u32(12) as usize;
    let actors = read_u32(16) as usize;
    let token_count = read_u32(20) as usize;
    let nnz = read_u32(24) as usize;

    if magic != STI2_MAGIC || batch == 0 || entities == 0 || actions == 0 || actors > MAX_ACTORS {
        return Err("Invalid board-once input header".to_string());
    }

    let board = batch
        .checked_mul(entities)
        .ok_or_else(|| "STI2 board size overflow".to_string())?;
    let choices = batch
        .checked_mul(actions)
        .ok_or_else(|| "STI2 choices size overflow".to_string())?;
    let actor_count = batch
        .checked_mul(actors)
        .ok_or_else(|| "STI2 actor count overflow".to_string())?;
    let deltas = choices
        .checked_mul(actors)
        .ok_or_else(|| "STI2 deltas size overflow".to_string())?;

    let mut offset = 28usize;
    let take_i32 = |off: &mut usize, count: usize| -> Result<Vec<i32>, String> {
        let byte_len = count
            .checked_mul(4)
            .ok_or_else(|| "STI2 buffer size overflow".to_string())?;
        let end = off
            .checked_add(byte_len)
            .ok_or_else(|| "STI2 offset overflow".to_string())?;
        if end > bytes.len() {
            return Err("Truncated STI2 input buffer".to_string());
        }
        let mut out = Vec::with_capacity(count);
        for i in 0..count {
            out.push(read_i32(*off + i * 4));
        }
        *off = end;
        Ok(out)
    };
    let take_f32 = |off: &mut usize, count: usize| -> Result<Vec<f32>, String> {
        let byte_len = count
            .checked_mul(4)
            .ok_or_else(|| "STI2 buffer size overflow".to_string())?;
        let end = off
            .checked_add(byte_len)
            .ok_or_else(|| "STI2 offset overflow".to_string())?;
        if end > bytes.len() {
            return Err("Truncated STI2 input buffer".to_string());
        }
        let mut out = Vec::with_capacity(count);
        for i in 0..count {
            let v = read_f32(*off + i * 4);
            if !v.is_finite() {
                return Err("Non-finite float in STI2 buffer".to_string());
            }
            out.push(v);
        }
        *off = end;
        Ok(out)
    };

    let token_triples = token_count
        .checked_mul(3)
        .ok_or_else(|| "STI2 token count overflow".to_string())?;
    let entity_field_floats = board
        .checked_mul(ENTITY_FIELD_WIDTH)
        .ok_or_else(|| "STI2 entity fields overflow".to_string())?;
    let action_scalar_floats = choices
        .checked_mul(ACTION_SCALAR_WIDTH)
        .ok_or_else(|| "STI2 action scalars overflow".to_string())?;
    let actor_delta_floats = deltas
        .checked_mul(ACTOR_DELTA_WIDTH)
        .ok_or_else(|| "STI2 actor deltas overflow".to_string())?;

    let tokens = take_i32(&mut offset, token_triples)?;
    let token_owners = take_i32(&mut offset, token_count)?;
    let entity_owners = take_i32(&mut offset, board)?;
    let entity_fields = take_f32(&mut offset, entity_field_floats)?;
    let entity_mask = take_f32(&mut offset, board)?;
    let actor_entity_idx = take_i32(&mut offset, actor_count)?;
    let actor_mask = take_f32(&mut offset, actor_count)?;
    let action_owners = take_i32(&mut offset, choices)?;
    let action_scalars = take_f32(&mut offset, action_scalar_floats)?;
    let actor_deltas = take_f32(&mut offset, actor_delta_floats)?;
    let actor_affected = take_f32(&mut offset, deltas)?;
    let legal_mask = take_f32(&mut offset, choices)?;

    // Validate owner domains: owners must be non-negative and bounded.
    let max_expected_owner = board
        .checked_add(choices)
        .ok_or_else(|| "STI2 owner domain overflow".to_string())?;
    for &o in token_owners
        .iter()
        .chain(entity_owners.iter())
        .chain(action_owners.iter())
    {
        if o < 0 || (o as usize) > max_expected_owner {
            return Err(format!(
                "Invalid STI2 owner id {o} (max={max_expected_owner})"
            ));
        }
    }

    // Validate contiguous prefix masks and frame-local entity/action/actor references.
    let validate_prefix = |slice: &[f32], min_live: usize, label: &str| -> Result<usize, String> {
        let mut live = 0usize;
        let mut saw_zero = false;
        for &m in slice {
            if m == 1.0 {
                if saw_zero {
                    return Err(format!("Non-contiguous STI2 {label} mask"));
                }
                live += 1;
            } else if m == 0.0 {
                saw_zero = true;
            } else {
                return Err(format!("Invalid STI2 {label} mask value {m}"));
            }
        }
        if live < min_live {
            return Err(format!("STI2 {label} live count {live} < {min_live}"));
        }
        Ok(live)
    };

    let mut frame_live_entities = Vec::with_capacity(batch);
    let mut frame_live_actions = Vec::with_capacity(batch);
    for b in 0..batch {
        let live_e = validate_prefix(&entity_mask[b * entities..(b + 1) * entities], 1, "entity")?;
        let live_a = validate_prefix(
            &legal_mask[b * actions..(b + 1) * actions],
            1,
            "legal_action",
        )?;
        let live_m = validate_prefix(&actor_mask[b * actors..(b + 1) * actors], 0, "actor")?;
        for m in 0..live_m {
            let idx = actor_entity_idx[b * actors + m];
            if idx < 0 || (idx as usize) >= live_e {
                return Err(format!(
                    "Invalid STI2 frame[{b}] actor[{m}] entity index {idx} for live_entities={live_e}"
                ));
            }
        }
        for a in 0..live_a {
            let row = b * actions + a;
            for m in live_m..actors {
                if actor_affected[row * actors + m] != 0.0 {
                    return Err(format!(
                        "Invalid STI2 frame[{b}] action[{a}] affected padded actor {m}"
                    ));
                }
            }
        }
        frame_live_entities.push(live_e);
        frame_live_actions.push(live_a);
    }

    let join_bytes = nnz
        .checked_mul(16)
        .ok_or_else(|| "STI2 joins size overflow".to_string())?;
    let join_end = offset
        .checked_add(join_bytes)
        .ok_or_else(|| "STI2 joins offset overflow".to_string())?;
    if join_end > bytes.len() {
        return Err("Truncated STI2 sparse joins".to_string());
    }
    let mut joins = Vec::with_capacity(nnz);
    for i in 0..nnz {
        let base = offset + i * 16;
        let row = read_i32(base);
        let slot = read_i32(base + 4);
        let channel = read_i32(base + 8);
        let weight = read_f32(base + 12);
        if row < 0
            || (row as usize) >= choices
            || channel < 0
            || (channel as usize) >= JOIN_CHANNELS
            || !weight.is_finite()
        {
            return Err(format!(
                "Invalid STI2 sparse join[{i}]: row={row}, slot={slot}, channel={channel}"
            ));
        }
        let b = (row as usize) / actions;
        let a = (row as usize) % actions;
        if a >= frame_live_actions[b] || slot < 0 || (slot as usize) >= frame_live_entities[b] {
            return Err(format!(
                "Invalid STI2 sparse join[{i}]: frame[{b}] action={a} slot={slot} out of frame bounds"
            ));
        }
        joins.push(SparseJoin {
            row,
            slot,
            channel,
            weight,
        });
    }
    offset = join_end;

    let mut join_offsets = vec![0usize; choices + 1];
    let mut join_cursor = 0usize;
    for row in 0..choices {
        join_offsets[row] = join_cursor;
        while join_cursor < joins.len() && joins[join_cursor].row == row as i32 {
            join_cursor += 1;
        }
    }
    if join_cursor != joins.len() {
        return Err("Invalid sparse action join rows".to_string());
    }
    join_offsets[choices] = join_cursor;

    let remaining_floats = (bytes.len() - offset) / 4;
    let mut token_numbers = vec![0.0f32; token_count * TOKEN_NUMBER_WIDTH];
    let mut cursor = 0usize;
    for token in 0..token_count {
        if cursor + 3 > remaining_floats {
            return Err("Invalid mechanics token path".to_string());
        }
        let raw_path = read_f32(offset + (cursor + 2) * 4);
        let rounded = (raw_path * 16.0).round();
        if !raw_path.is_finite() || !(0.0..=16.0).contains(&rounded) {
            return Err("Invalid mechanics token path".to_string());
        }
        let tail = rounded as usize;
        let live = 5 + tail;
        if cursor + live > remaining_floats {
            return Err("Invalid mechanics token path".to_string());
        }
        let dst = token * TOKEN_NUMBER_WIDTH;
        for i in 0..live {
            token_numbers[dst + i] = read_f32(offset + (cursor + i) * 4);
        }
        cursor += live;
    }
    if cursor != remaining_floats {
        return Err("Invalid board-once input length".to_string());
    }

    Ok(Sti2Batch {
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

// Exact Tactical prefix categories from swarm/web/tactical_schema.mjs.
const TACTICAL_PREFIX_CATEGORIES: &[&str] = &[
    "atom/bag",
    "atom/number",
    "atom/probability",
    "atom/sequence",
    "atom/set",
    "actor_ref/self",
    "enum/actor",
    "enum/add",
    "enum/all_players",
    "enum/attack",
    "enum/attack_or_skip",
    "enum/before_evaluation",
    "enum/block",
    "enum/board_game_status",
    "enum/calm",
    "enum/cancel",
    "enum/card_block_bonus",
    "enum/chosen",
    "enum/chosen_enemy",
    "enum/chosen_player",
    "enum/combat",
    "enum/combat_end",
    "enum/combat_start",
    "enum/count",
    "enum/damage",
    "enum/dark",
    "enum/defect",
    "enum/die",
    "enum/die_face",
    "enum/die_locked",
    "enum/discard",
    "enum/draw_top",
    "enum/end_turn",
    "enum/enemy",
    "enum/enemy_reset",
    "enum/enemy_turn_end",
    "enum/exhaust",
    "enum/false",
    "enum/frost",
    "enum/hand",
    "enum/hp",
    "enum/hp_lost",
    "enum/immutable_mechanics",
    "enum/lightning",
    "enum/living_players",
    "enum/manual_discard",
    "enum/neutral",
    "enum/none",
    "enum/on_queue",
    "enum/once_per_hit_group",
    "enum/ordinary",
    "enum/owned_noncopier_die_abilities",
    "enum/play",
    "enum/player",
    "enum/power",
    "enum/power_count",
    "enum/reaction",
    "enum/relic",
    "enum/requires_chance",
    "enum/requires_choice",
    "enum/requires_reaction",
    "enum/resolved",
    "enum/scaled",
    "enum/script",
    "enum/self",
    "enum/sequential",
    "enum/shared_physical_supply",
    "enum/skill",
    "enum/skill_played",
    "enum/sleeping",
    "enum/source",
    "enum/stacks",
    "enum/start_turn",
    "enum/starter_defend",
    "enum/starter_strike",
    "enum/status",
    "enum/strength",
    "enum/supply",
    "enum/take_available",
    "enum/target",
    "enum/true",
    "enum/wrath",
    "field/action",
    "field/action_detail",
    "field/action_kind",
    "field/action_number",
    "field/action_source",
    "field/actor",
    "field/actor_role",
    "field/acts_last",
    "field/additive_bonuses_before_status",
    "field/after",
    "field/after_selection",
    "field/amount",
    "field/amounts",
    "field/arguments",
    "field/auto_single",
    "field/before",
    "field/binding",
    "field/block",
    "field/block_after_damage",
    "field/block_reset",
    "field/blocked_gains",
    "field/body",
    "field/boundary",
    "field/branches",
    "field/capacity",
    "field/card",
    "field/card_bonuses",
    "field/card_play_budget_delta",
    "field/card_play_budget_spent",
    "field/card_rules",
    "field/condition",
    "field/contains_strike",
    "field/copyable",
    "field/copyable_by_history",
    "field/cost",
    "field/cost_discount",
    "field/count",
    "field/counts",
    "field/definition",
    "field/destination",
    "field/die",
    "field/die_moves",
    "field/draw_blocked",
    "field/draw_count",
    "field/duration",
    "field/effects",
    "field/end_protected",
    "field/end_turn",
    "field/end_turn_damage",
    "field/enemy",
    "field/enemy_traits",
    "field/energy",
    "field/entity",
    "field/ethereal",
    "field/event",
    "field/event_binding",
    "field/evoke",
    "field/exhaust_destination",
    "field/exit_energy",
    "field/face",
    "field/face_probability",
    "field/faces",
    "field/fallback",
    "field/field",
    "field/filter",
    "field/free_cost",
    "field/from",
    "field/gold",
    "field/hit_bonus",
    "field/hit_bonuses",
    "field/hits",
    "field/hp",
    "field/hp_lost_this_turn",
    "field/idle_status",
    "field/index",
    "field/initial",
    "field/input",
    "field/installed",
    "field/insufficient_supply",
    "field/intent",
    "field/intrinsic",
    "field/item",
    "field/kind",
    "field/left",
    "field/locked",
    "field/loop_start",
    "field/matching",
    "field/max_stacks",
    "field/maximum",
    "field/member",
    "field/minimum",
    "field/miracles",
    "field/orb",
    "field/orb_board",
    "field/orb_effects",
    "field/orb_modifiers",
    "field/orb_slots",
    "field/orb_supply",
    "field/orbs",
    "field/order_by",
    "field/overflow",
    "field/owner",
    "field/owner_role",
    "field/pattern",
    "field/phase",
    "field/play_condition",
    "field/playable",
    "field/player",
    "field/player_block_cap",
    "field/poison_pool_remaining_delta",
    "field/position",
    "field/power",
    "field/purgeable",
    "field/queued_reactions",
    "field/reason",
    "field/recoverable_from_exhaust",
    "field/remaining",
    "field/replayable",
    "field/reset_retention",
    "field/resolution_condition",
    "field/resource",
    "field/resource_caps",
    "field/retain",
    "field/retain_granted",
    "field/retained",
    "field/right",
    "field/role",
    "field/rules",
    "field/scope",
    "field/script",
    "field/selection",
    "field/setup",
    "field/shiv_delta",
    "field/shiv_overflow_count",
    "field/shivs",
    "field/shivs_gained",
    "field/sleep_until",
    "field/source",
    "field/source_kind",
    "field/stacking",
    "field/stacks",
    "field/stance",
    "field/strength",
    "field/tags",
    "field/target",
    "field/targets",
    "field/template",
    "field/timing",
    "field/to",
    "field/together",
    "field/token_consumption",
    "field/tokens_cleared",
    "field/track",
    "field/trigger_resolution",
    "field/trigger_usage",
    "field/trigger_window_stats",
    "field/triggers",
    "field/turn",
    "field/turn_bonuses",
    "field/turns_taken",
    "field/unit",
    "field/unknown_draws_remaining",
    "field/unplayable_destination",
    "field/vulnerable",
    "field/vulnerable_multiplier",
    "field/weak",
    "field/weak_penalty",
    "field/zero_hit_declaration_consumes_tokens",
    "field/zone",
    "field/zone_details",
    "node/add",
    "node/all",
    "node/any",
    "node/apply_poison",
    "node/apply_power",
    "node/apply_vulnerable",
    "node/apply_weak",
    "node/as",
    "node/change_stance",
    "node/channel_orb",
    "node/choose_cards",
    "node/choose_player",
    "node/combat_stat",
    "node/copy_die_relic_ability",
    "node/damage",
    "node/discard",
    "node/draw",
    "node/eq",
    "node/event_amount",
    "node/evoke_orb",
    "node/gain_block",
    "node/gain_card_from_supply",
    "node/gain_miracles",
    "node/gain_shivs",
    "node/gain_strength",
    "node/gt",
    "node/heal",
    "node/hits",
    "node/move_card",
    "node/multiply",
    "node/power",
    "node/reaction",
    "node/record",
    "node/repeat",
    "node/resource",
    "node/sequence",
    "quantity/block",
    "quantity/count",
    "quantity/damage",
    "quantity/die_face",
    "quantity/energy",
    "quantity/hp",
    "quantity/poison",
    "quantity/strength",
    "quantity/vulnerable",
    "quantity/weak",
    "scope/action",
    "scope/action_detail",
    "scope/action_source",
    "scope/actor",
    "scope/after_selection",
    "scope/amount",
    "scope/block_reset",
    "scope/body",
    "scope/boundary",
    "scope/card",
    "scope/condition",
    "scope/count",
    "scope/counts",
    "scope/definition",
    "scope/die",
    "scope/end_turn",
    "scope/entity",
    "scope/evoke",
    "scope/fallback",
    "scope/filter",
    "scope/hits",
    "scope/input",
    "scope/installed",
    "scope/intent",
    "scope/item",
    "scope/member",
    "scope/nil",
    "scope/orb_effects",
    "scope/orb_supply",
    "scope/owner",
    "scope/pattern",
    "scope/phase",
    "scope/play_condition",
    "scope/power",
    "scope/resolution_condition",
    "scope/resource_caps",
    "scope/right",
    "scope/rules",
    "scope/selection",
    "scope/setup",
    "scope/sleep_until",
    "scope/source",
    "scope/stance",
    "scope/target",
    "scope/template",
    "scope/track",
    "scope/zone_details",
];

// Exact Strategic prefix categories from swarm/web/strategic_vocabulary.mjs.
const STRATEGIC_PREFIX_CATEGORIES: &[&str] = &[
    "atom/bag",
    "atom/number",
    "atom/probability",
    "atom/sequence",
    "atom/set",
    "enum/activate_item",
    "enum/add",
    "enum/adjust",
    "enum/all_hits",
    "enum/all_pending_reactions",
    "enum/all_players",
    "enum/any",
    "enum/attack",
    "enum/available_energy_and_miracles",
    "enum/beyond",
    "enum/block",
    "enum/board_game_status",
    "enum/boss",
    "enum/buy_shop_item",
    "enum/campfire",
    "enum/card_block_bonus",
    "enum/card_start",
    "enum/choose_each_after_previous_play",
    "enum/chosen",
    "enum/chosen_enemy",
    "enum/chosen_player",
    "enum/city",
    "enum/claim_run_reward",
    "enum/close_shop",
    "enum/combat",
    "enum/combat_end",
    "enum/common",
    "enum/count",
    "enum/damage",
    "enum/dark",
    "enum/die_face",
    "enum/die_locked",
    "enum/discard",
    "enum/draw",
    "enum/draw_top",
    "enum/draw_without_replacement",
    "enum/effect",
    "enum/elite",
    "enum/end_turn",
    "enum/enemy",
    "enum/enemy_row",
    "enum/enemy_turn_end",
    "enum/energy",
    "enum/enter_room",
    "enum/event",
    "enum/exhaust",
    "enum/exhaust_count",
    "enum/exordium",
    "enum/false",
    "enum/hand",
    "enum/hand_count",
    "enum/hidden_potion_deck",
    "enum/hp",
    "enum/immutable_mechanics",
    "enum/ironclad",
    "enum/leftover_block",
    "enum/light",
    "enum/living_players",
    "enum/none",
    "enum/normal",
    "enum/once",
    "enum/opening_start",
    "enum/ordered",
    "enum/ordinary",
    "enum/owned_noncopier_die_abilities",
    "enum/player_count",
    "enum/potion",
    "enum/power",
    "enum/power_count",
    "enum/powers",
    "enum/rare",
    "enum/relic",
    "enum/requires_resolution",
    "enum/resolved",
    "enum/rest",
    "enum/right",
    "enum/room",
    "enum/scaled",
    "enum/self",
    "enum/sequential",
    "enum/shared_physical_supply",
    "enum/shiv",
    "enum/shop",
    "enum/shop_remove",
    "enum/simultaneous",
    "enum/skill",
    "enum/skip_reward",
    "enum/skip_run_reward",
    "enum/smith",
    "enum/source",
    "enum/stacks",
    "enum/starter_strike",
    "enum/status",
    "enum/status_face_or_mechanics",
    "enum/strength",
    "enum/supply",
    "enum/take",
    "enum/take_available",
    "enum/target",
    "enum/travel",
    "enum/treasure",
    "enum/true",
    "enum/turn_end",
    "enum/turn_start",
    "enum/unchanged",
    "enum/uncommon",
    "enum/use_potion",
    "enum/vulnerable",
    "enum/weak",
    "enum/x_energy",
    "field/abilities",
    "field/act_four_unlocked",
    "field/act_keys",
    "field/action",
    "field/action_detail",
    "field/action_kind",
    "field/active",
    "field/actor",
    "field/acts_last",
    "field/after_selection",
    "field/amount",
    "field/amounts",
    "field/anchor",
    "field/applies_to",
    "field/arguments",
    "field/ascension",
    "field/attack_plays",
    "field/auto_single",
    "field/binding",
    "field/blocked_gains",
    "field/body",
    "field/boss",
    "field/boss_member",
    "field/bosses_defeated",
    "field/bottled",
    "field/boundary",
    "field/branches",
    "field/burning",
    "field/campfire_action",
    "field/card",
    "field/card_bonuses",
    "field/card_plays",
    "field/card_rarity",
    "field/card_rules",
    "field/cards",
    "field/clear",
    "field/closing",
    "field/condition",
    "field/consume",
    "field/consume_at",
    "field/contains_strike",
    "field/copies",
    "field/copyable",
    "field/copyable_by_history",
    "field/cost",
    "field/cost_requirement",
    "field/count",
    "field/current_room",
    "field/death_arrival",
    "field/definition",
    "field/delta",
    "field/destination",
    "field/die",
    "field/die_control",
    "field/die_faces",
    "field/die_moves",
    "field/discard_order",
    "field/duration",
    "field/effects",
    "field/encounter",
    "field/encounter_gold",
    "field/encounter_room",
    "field/enemy_recovery",
    "field/energy",
    "field/entity",
    "field/ethereal",
    "field/event",
    "field/exclude",
    "field/exhaust_destination",
    "field/face",
    "field/face_probability",
    "field/faces",
    "field/fallback",
    "field/field",
    "field/filter",
    "field/floor",
    "field/free_play_x",
    "field/from",
    "field/gold",
    "field/heal",
    "field/hidden_roster",
    "field/history",
    "field/hit_bonuses",
    "field/if_none",
    "field/inherit_boss",
    "field/initial",
    "field/input",
    "field/insufficient_supply",
    "field/intent",
    "field/intrinsic",
    "field/inventory_marker",
    "field/item",
    "field/key",
    "field/kind",
    "field/left",
    "field/lifetime",
    "field/locked",
    "field/loop_start",
    "field/map_column",
    "field/map_path",
    "field/map_room",
    "field/matching",
    "field/max_per_combat",
    "field/max_stacks",
    "field/max_uses",
    "field/maximum",
    "field/member",
    "field/min_gold",
    "field/minimum",
    "field/mode",
    "field/neow",
    "field/next_index",
    "field/next_stage",
    "field/no",
    "field/no_removable_revealed",
    "field/offer",
    "field/offered_item",
    "field/opens_shop",
    "field/optional",
    "field/orb_modifiers",
    "field/order_by",
    "field/outside_combat",
    "field/owned_card",
    "field/owner",
    "field/packs",
    "field/pattern",
    "field/payment",
    "field/phase",
    "field/placement",
    "field/play_condition",
    "field/playable",
    "field/potion",
    "field/potion_capacity",
    "field/potion_count",
    "field/potion_deck_count",
    "field/potions",
    "field/power",
    "field/price",
    "field/purgeable",
    "field/quantity",
    "field/rarities",
    "field/reason",
    "field/recoverable_from_exhaust",
    "field/region",
    "field/relic",
    "field/relics",
    "field/removal_price",
    "field/replayable",
    "field/requirements",
    "field/reset_retention",
    "field/resolution_condition",
    "field/resource",
    "field/retain",
    "field/revealed_cards",
    "field/reward",
    "field/reward_kind",
    "field/right",
    "field/room",
    "field/roster",
    "field/row",
    "field/run_character",
    "field/run_hooks",
    "field/scope",
    "field/script",
    "field/selection",
    "field/setup",
    "field/shop",
    "field/shop_stock",
    "field/size",
    "field/source",
    "field/sources",
    "field/spends_card_budget",
    "field/stacking",
    "field/stage",
    "field/start_room",
    "field/starting_hp",
    "field/tag",
    "field/tags",
    "field/target",
    "field/targets",
    "field/template",
    "field/timing",
    "field/to",
    "field/token_back",
    "field/traits",
    "field/transforms",
    "field/trigger",
    "field/trigger_resolution",
    "field/triggers",
    "field/turn_bonuses",
    "field/unit",
    "field/unplayable_destination",
    "field/upcoming_boss",
    "field/upgrade_mechanics",
    "field/upgrades",
    "field/uses_remaining",
    "field/wait_for",
    "field/waived",
    "field/yes",
    "field/zone",
    "node/add",
    "node/all",
    "node/any",
    "node/apply_power",
    "node/apply_vulnerable",
    "node/apply_weak",
    "node/as",
    "node/choose_cards",
    "node/choose_enemy",
    "node/choose_player",
    "node/conditional",
    "node/copy_die_relic_ability",
    "node/damage",
    "node/defer",
    "node/draw",
    "node/draw_and_play",
    "node/eq",
    "node/event_amount",
    "node/event_reveal",
    "node/fixed_sort_key",
    "node/gain_block",
    "node/gain_card_from_supply",
    "node/gain_energy",
    "node/gain_strength",
    "node/gt",
    "node/heal",
    "node/hit_bonus",
    "node/hits",
    "node/kind",
    "node/lose_hp",
    "node/lose_strength",
    "node/move_card",
    "node/multiply",
    "node/offer_potions",
    "node/played_card",
    "node/power",
    "node/reaction_checkpoint",
    "node/record",
    "node/relic_acquisition",
    "node/remove_cards",
    "node/remove_vulnerable",
    "node/remove_weak",
    "node/repeat",
    "node/resource",
    "node/run_resolution",
    "node/saved",
    "node/sequence",
    "node/shared",
    "node/snapshot",
    "node/subtract",
    "node/summon_enemy",
    "node/tag",
    "node/transfer_all",
    "node/transform_cards",
    "node/turn_stat",
    "node/virtual_attack",
    "node/x_cost",
    "quantity/block",
    "quantity/count",
    "quantity/damage",
    "quantity/die_face",
    "quantity/die_step",
    "quantity/energy",
    "quantity/gold",
    "quantity/hp",
    "quantity/strength",
    "quantity/vulnerable",
    "quantity/weak",
    "scope/abilities",
    "scope/action",
    "scope/active",
    "scope/actor",
    "scope/after_selection",
    "scope/amount",
    "scope/anchor",
    "scope/body",
    "scope/boss_member",
    "scope/boundary",
    "scope/card",
    "scope/condition",
    "scope/cost",
    "scope/count",
    "scope/definition",
    "scope/die",
    "scope/die_control",
    "scope/discard_order",
    "scope/enemy_recovery",
    "scope/entity",
    "scope/event",
    "scope/fallback",
    "scope/filter",
    "scope/from",
    "scope/heal",
    "scope/history",
    "scope/if_none",
    "scope/input",
    "scope/intent",
    "scope/item",
    "scope/left",
    "scope/map_path",
    "scope/map_room",
    "scope/member",
    "scope/neow",
    "scope/nil",
    "scope/no",
    "scope/offer",
    "scope/offered_item",
    "scope/owned_card",
    "scope/owner",
    "scope/pattern",
    "scope/play_condition",
    "scope/potion",
    "scope/power",
    "scope/quantity",
    "scope/relic",
    "scope/requirements",
    "scope/resolution_condition",
    "scope/reward",
    "scope/right",
    "scope/setup",
    "scope/shop",
    "scope/shop_stock",
    "scope/source",
    "scope/target",
    "scope/targets",
    "scope/template",
    "scope/to",
    "scope/upcoming_boss",
    "scope/upgrade_mechanics",
    "scope/yes",
];

// Exact playable categories from swarm/web/playable_categories.mjs.
const PLAYABLE_CATEGORIES: &[&str] = &[
    "actor_ref/enemy",
    "actor_ref/self",
    "atom/bag",
    "atom/number",
    "atom/probability",
    "atom/sequence",
    "atom/set",
    "enum/activate_item",
    "enum/activate_power",
    "enum/activate_relic",
    "enum/actor",
    "enum/actor_defeated",
    "enum/actor_id",
    "enum/actually_drawn_card",
    "enum/add",
    "enum/adjust",
    "enum/advance_region",
    "enum/after_mandatory_draw_callback",
    "enum/after_relic_offers",
    "enum/all",
    "enum/all_enemies",
    "enum/all_hits",
    "enum/all_pending_reactions",
    "enum/all_players",
    "enum/all_poisoned_enemies",
    "enum/ally_in_row",
    "enum/any",
    "enum/any_hp_loss",
    "enum/any_player_this_turn",
    "enum/any_revealed",
    "enum/attack",
    "enum/attack_hit_hp_lost",
    "enum/attack_hp_damage_dealt",
    "enum/attack_or_skip",
    "enum/attack_played",
    "enum/attacking_enemy_count",
    "enum/attacks_played",
    "enum/available_energy_and_miracles",
    "enum/basic",
    "enum/before_attack",
    "enum/before_evaluation",
    "enum/before_hit",
    "enum/begin_combat",
    "enum/beyond",
    "enum/block",
    "enum/block_gained",
    "enum/board_game_status",
    "enum/boss",
    "enum/boss_defeated",
    "enum/both",
    "enum/buy_item",
    "enum/buy_shop_item",
    "enum/calm",
    "enum/campfire",
    "enum/cancel",
    "enum/card",
    "enum/card_block_bonus",
    "enum/card_drawn",
    "enum/card_exhausted",
    "enum/card_plays_remaining",
    "enum/card_start",
    "enum/card_turn_end",
    "enum/cards",
    "enum/cards_played",
    "enum/choose_cards",
    "enum/choose_each_after_previous_play",
    "enum/choose_enemy",
    "enum/choose_facing",
    "enum/choose_option",
    "enum/choose_player",
    "enum/choose_player_row",
    "enum/choose_run_cards",
    "enum/choose_scry_discards",
    "enum/choose_shiv_overflow",
    "enum/chosen",
    "enum/chosen_ability_resolution",
    "enum/chosen_enemy",
    "enum/chosen_player",
    "enum/city",
    "enum/claim_bonus_potion",
    "enum/claim_gold",
    "enum/claim_potion_offer",
    "enum/claim_reward",
    "enum/claim_run_reward",
    "enum/claim_sapphire",
    "enum/claw_2",
    "enum/close_shop",
    "enum/colorless",
    "enum/combat",
    "enum/combat_end",
    "enum/combat_per_definition",
    "enum/combat_start",
    "enum/common",
    "enum/contains_strike",
    "enum/copyable",
    "enum/copyable_by_history",
    "enum/copying_player_current_cost",
    "enum/count",
    "enum/curse",
    "enum/damage",
    "enum/dark",
    "enum/debuff_applied",
    "enum/defect",
    "enum/depletion",
    "enum/die",
    "enum/die_control",
    "enum/die_face",
    "enum/die_lock",
    "enum/die_locked",
    "enum/die_modify",
    "enum/direct_hp_loss",
    "enum/discard",
    "enum/discard_action",
    "enum/discard_for_reward",
    "enum/discard_potion",
    "enum/discard_shop_potion",
    "enum/discard_without_damage",
    "enum/distinct_enemy_rows",
    "enum/draw",
    "enum/draw_count",
    "enum/draw_pile_shuffled",
    "enum/draw_top",
    "enum/draw_without_replacement",
    "enum/drawn",
    "enum/each_tick",
    "enum/effect",
    "enum/elite",
    "enum/emerald",
    "enum/end_run",
    "enum/end_turn",
    "enum/end_turn_discard",
    "enum/ending",
    "enum/enemy",
    "enum/enemy_action",
    "enum/enemy_after",
    "enum/enemy_body",
    "enum/enemy_expiry",
    "enum/enemy_intents",
    "enum/enemy_next",
    "enum/enemy_reset",
    "enum/enemy_row",
    "enum/enemy_turn_end",
    "enum/energy",
    "enum/energy_desc",
    "enum/energy_first_then_miracles",
    "enum/enter_room",
    "enum/entry",
    "enum/equip",
    "enum/ethereal",
    "enum/event",
    "enum/event_combat",
    "enum/event_die",
    "enum/event_entered",
    "enum/event_entry",
    "enum/evoke",
    "enum/except_final",
    "enum/exhaust",
    "enum/exhaust_after_play",
    "enum/exhaust_count",
    "enum/exhaust_source",
    "enum/exhaust_unless_power",
    "enum/exordium",
    "enum/expiry",
    "enum/expiry_only",
    "enum/face_row",
    "enum/facing",
    "enum/false",
    "enum/finish_combat",
    "enum/finish_room",
    "enum/fixed_costs",
    "enum/fixed_zero",
    "enum/free",
    "enum/frost",
    "enum/frost_count",
    "enum/gold",
    "enum/guarded_ally",
    "enum/hand",
    "enum/hand_count",
    "enum/hidden_potion_deck",
    "enum/hit_dealt",
    "enum/hit_hp_lost",
    "enum/hp",
    "enum/hp_lost",
    "enum/hp_lost_this_turn",
    "enum/ignore_path",
    "enum/immutable_mechanics",
    "enum/independent",
    "enum/inline",
    "enum/intent_effects",
    "enum/ironclad",
    "enum/jump_room",
    "enum/leave",
    "enum/leaving_hand_or_end_turn",
    "enum/left",
    "enum/leftover_block",
    "enum/light",
    "enum/lightning",
    "enum/lightning_count",
    "enum/living_enemy_count",
    "enum/living_on_entry",
    "enum/living_players",
    "enum/living_same_group",
    "enum/lock_die",
    "enum/lock_event_die",
    "enum/lost",
    "enum/manual",
    "enum/manual_card_discarded",
    "enum/manual_discard",
    "enum/manual_discards",
    "enum/max_hp",
    "enum/max_player_powers",
    "enum/miracles",
    "enum/move",
    "enum/neow",
    "enum/neutral",
    "enum/next_turn",
    "enum/next_turn_reset",
    "enum/none",
    "enum/nonphysical",
    "enum/normal",
    "enum/normal_defect",
    "enum/normal_ironclad",
    "enum/normal_silent",
    "enum/normal_watcher",
    "enum/on_queue",
    "enum/once",
    "enum/once_per_attack",
    "enum/once_per_hit_group",
    "enum/open_combat_item",
    "enum/opening_choice",
    "enum/opening_start",
    "enum/orb_count",
    "enum/orb_type_count",
    "enum/ordered",
    "enum/ordinary",
    "enum/owned_noncopier_die_abilities",
    "enum/passive",
    "enum/per_stack",
    "enum/physical_source",
    "enum/play",
    "enum/playable",
    "enum/player",
    "enum/player_count",
    "enum/playing",
    "enum/poison",
    "enum/potion",
    "enum/potions",
    "enum/power",
    "enum/power_count",
    "enum/power_played",
    "enum/powers",
    "enum/powers_played",
    "enum/preserve",
    "enum/prismatic",
    "enum/purchase",
    "enum/purchase_deck",
    "enum/queued",
    "enum/random_target_order",
    "enum/rare",
    "enum/rare_defect",
    "enum/rare_ironclad",
    "enum/rare_silent",
    "enum/rare_watcher",
    "enum/reaction",
    "enum/recall",
    "enum/recoverable_from_exhaust",
    "enum/relic",
    "enum/replace",
    "enum/replayable",
    "enum/requires_chance",
    "enum/requires_choice",
    "enum/requires_reaction",
    "enum/requires_resolution",
    "enum/requires_run_choice",
    "enum/reroll",
    "enum/resolved",
    "enum/rest",
    "enum/resume_combat_item",
    "enum/retain",
    "enum/retained",
    "enum/return_shop_item",
    "enum/return_shop_stock",
    "enum/reveal_encounter_reward",
    "enum/reveal_reward",
    "enum/right",
    "enum/roll",
    "enum/room",
    "enum/rooms",
    "enum/round_start",
    "enum/rounds",
    "enum/rounds_started",
    "enum/row_player",
    "enum/ruby",
    "enum/same_hit",
    "enum/sapphire",
    "enum/scaled",
    "enum/script",
    "enum/scry",
    "enum/scry_discard",
    "enum/select",
    "enum/select_item_deck",
    "enum/self",
    "enum/sequential",
    "enum/setup",
    "enum/shared_physical_supply",
    "enum/shared_status_supply",
    "enum/shiv",
    "enum/shiv_token",
    "enum/shivs",
    "enum/shop",
    "enum/shop_remove",
    "enum/shuffles",
    "enum/silent",
    "enum/simultaneous",
    "enum/skill",
    "enum/skill_played",
    "enum/skip_bonus_potion",
    "enum/skip_encounter_gold",
    "enum/skip_encounter_reward",
    "enum/skip_item_purchase",
    "enum/skip_potion_offer",
    "enum/skip_reward",
    "enum/skip_run_reward",
    "enum/smith",
    "enum/source",
    "enum/source_player",
    "enum/special",
    "enum/stacks",
    "enum/stance_changed",
    "enum/stance_changes",
    "enum/start_turn",
    "enum/start_window",
    "enum/starter_defend",
    "enum/starter_strike",
    "enum/status",
    "enum/status_face_or_mechanics",
    "enum/strength",
    "enum/summoner",
    "enum/supply",
    "enum/take",
    "enum/take_available",
    "enum/target",
    "enum/targeted_once",
    "enum/tighten_remaining",
    "enum/token_specific_hit_bonuses",
    "enum/travel",
    "enum/treasure",
    "enum/true",
    "enum/turn_end",
    "enum/turn_reset",
    "enum/turn_start",
    "enum/turn_start_before_draw",
    "enum/unchanged",
    "enum/uncommon",
    "enum/until_next_turn",
    "enum/upgrade",
    "enum/upgraded_normal",
    "enum/use_miracle",
    "enum/use_potion",
    "enum/use_relic",
    "enum/use_shiv",
    "enum/vulnerable",
    "enum/watcher",
    "enum/weak",
    "enum/won",
    "enum/wrath",
    "enum/x_energy",
    "field/abilities",
    "field/accounts_for",
    "field/act_four_unlocked",
    "field/act_keys",
    "field/action",
    "field/action_detail",
    "field/action_kind",
    "field/action_number",
    "field/action_source",
    "field/activation",
    "field/active",
    "field/active_uses_remaining",
    "field/actor",
    "field/actor_role",
    "field/acts_last",
    "field/additional_snapshot_scope",
    "field/additive_bonuses_before_status",
    "field/after",
    "field/after_selection",
    "field/allocation",
    "field/amount",
    "field/amount_per_target",
    "field/amounts",
    "field/anchor",
    "field/applies_to",
    "field/arguments",
    "field/ascension",
    "field/at",
    "field/attack",
    "field/attack_plays",
    "field/attack_retaliation",
    "field/auto_single",
    "field/before",
    "field/binding",
    "field/block",
    "field/block_after_damage",
    "field/block_reset",
    "field/blocked",
    "field/blocked_gains",
    "field/body",
    "field/bonus",
    "field/bonus_damage",
    "field/bonus_potion",
    "field/boss",
    "field/boss_member",
    "field/bosses_defeated",
    "field/bottled",
    "field/boundary",
    "field/branches",
    "field/burning",
    "field/campfire_action",
    "field/candidates",
    "field/capacity",
    "field/card",
    "field/card_block_bonus",
    "field/card_bonuses",
    "field/card_filter",
    "field/card_play_budget_delta",
    "field/card_play_budget_spent",
    "field/card_plays",
    "field/card_rarity",
    "field/card_reward",
    "field/card_rules",
    "field/card_tag",
    "field/cards",
    "field/charges",
    "field/cleanup",
    "field/clear",
    "field/closing",
    "field/combat_reward",
    "field/condition",
    "field/consume",
    "field/consume_at",
    "field/consume_on",
    "field/consumes_tokens",
    "field/contains_strike",
    "field/copies",
    "field/copy_marker",
    "field/copyable",
    "field/copyable_by_history",
    "field/cost",
    "field/cost_discount",
    "field/cost_requirement",
    "field/cost_rules",
    "field/count",
    "field/counts",
    "field/current_card",
    "field/current_room",
    "field/damage",
    "field/death_arrival",
    "field/decks",
    "field/defeat",
    "field/definition",
    "field/delta",
    "field/destination",
    "field/die",
    "field/die_control",
    "field/die_faces",
    "field/die_moves",
    "field/die_success",
    "field/direct_card_payment",
    "field/discard_limit",
    "field/discard_order",
    "field/discard_top",
    "field/draw_blocked",
    "field/draw_count",
    "field/drawn",
    "field/duration",
    "field/effect",
    "field/effects",
    "field/eligibility",
    "field/eligibility_timing",
    "field/encounter",
    "field/encounter_gold",
    "field/encounter_kind",
    "field/encounter_room",
    "field/end_protected",
    "field/end_turn",
    "field/end_turn_damage",
    "field/enemy",
    "field/enemy_recovery",
    "field/enemy_traits",
    "field/energy",
    "field/energy_cost",
    "field/energy_gained",
    "field/entity",
    "field/escape_gold_cost",
    "field/ethereal",
    "field/event",
    "field/event_binding",
    "field/evoke",
    "field/examines",
    "field/exclude",
    "field/exempt_tags",
    "field/exhaust_destination",
    "field/exit_energy",
    "field/expires",
    "field/expiry",
    "field/face",
    "field/face_probability",
    "field/faces",
    "field/facing",
    "field/facing_role",
    "field/factor",
    "field/fallback",
    "field/field",
    "field/filter",
    "field/flag",
    "field/floor",
    "field/forced_index",
    "field/free_cost",
    "field/free_play_x",
    "field/from",
    "field/gold",
    "field/heal",
    "field/hidden_roster",
    "field/history",
    "field/hit",
    "field/hit_bonus",
    "field/hit_bonuses",
    "field/hits",
    "field/hp",
    "field/hp_floor",
    "field/hp_loss_cap",
    "field/hp_lost_this_turn",
    "field/hp_per_token",
    "field/if_none",
    "field/ignores_block",
    "field/incoming_hit_bonus",
    "field/incoming_hit_cap",
    "field/index",
    "field/inherit_boss",
    "field/initial",
    "field/input",
    "field/installed",
    "field/instances",
    "field/insufficient_supply",
    "field/intent",
    "field/intrinsic",
    "field/inventory_marker",
    "field/item",
    "field/key",
    "field/kind",
    "field/left",
    "field/lethal_revival",
    "field/lifetime",
    "field/limit",
    "field/locked",
    "field/loop_start",
    "field/map_column",
    "field/map_path",
    "field/map_room",
    "field/matched",
    "field/matched_card_binding",
    "field/matching",
    "field/max_per_combat",
    "field/max_per_turn",
    "field/max_stacks",
    "field/max_uses",
    "field/maximum",
    "field/member",
    "field/min_gold",
    "field/minimum",
    "field/minimum_to_play",
    "field/miracles",
    "field/mode",
    "field/neow",
    "field/next_index",
    "field/next_stage",
    "field/no",
    "field/no_removable_revealed",
    "field/offer",
    "field/offered_item",
    "field/on_depletion",
    "field/on_skip",
    "field/opens_shop",
    "field/optional",
    "field/options",
    "field/orb",
    "field/orb_board",
    "field/orb_effects",
    "field/orb_modifiers",
    "field/orb_slots",
    "field/orb_supply",
    "field/orbs",
    "field/order",
    "field/order_by",
    "field/ordinary_energy_cap",
    "field/otherwise",
    "field/outcomes",
    "field/outgoing_damage_cap",
    "field/outside_combat",
    "field/overflow",
    "field/owned_card",
    "field/owner",
    "field/owner_role",
    "field/packs",
    "field/pattern",
    "field/payment",
    "field/pending",
    "field/persists_at_zero",
    "field/phase",
    "field/placement",
    "field/play_condition",
    "field/playable",
    "field/player",
    "field/player_block_cap",
    "field/poison",
    "field/poison_pool_remaining_delta",
    "field/pool_remaining",
    "field/position",
    "field/potion",
    "field/potion_capacity",
    "field/potion_count",
    "field/potion_deck_count",
    "field/potion_offer",
    "field/potions",
    "field/power",
    "field/preserve_known_contents",
    "field/price",
    "field/protects",
    "field/purgeable",
    "field/quantity",
    "field/queued_reactions",
    "field/rarities",
    "field/reapplication",
    "field/reason",
    "field/recoverable_from_exhaust",
    "field/region",
    "field/regrowth",
    "field/relic",
    "field/relics",
    "field/remainder_order",
    "field/remaining",
    "field/removal_mechanics",
    "field/removal_price",
    "field/replayable",
    "field/requirements",
    "field/requires_ongoing_combat",
    "field/reset_retention",
    "field/reshuffle",
    "field/resolution_condition",
    "field/resource",
    "field/resource_caps",
    "field/restriction",
    "field/retain",
    "field/retain_granted",
    "field/retained",
    "field/retriggers_lock",
    "field/reveal_order",
    "field/revealed_card_slot",
    "field/revealed_cards",
    "field/revealed_relic",
    "field/reward",
    "field/reward_kind",
    "field/reward_timing",
    "field/right",
    "field/role",
    "field/room",
    "field/roster",
    "field/row",
    "field/row_player",
    "field/rules",
    "field/run_character",
    "field/run_hooks",
    "field/scarce_allocation",
    "field/scope",
    "field/script",
    "field/selected_count",
    "field/selection",
    "field/setup",
    "field/shiv_delta",
    "field/shiv_overflow_count",
    "field/shivs",
    "field/shivs_gained",
    "field/shop",
    "field/shop_stock",
    "field/size",
    "field/skip_defeated",
    "field/sleep_until",
    "field/source",
    "field/source_kind",
    "field/sources",
    "field/spend",
    "field/spends_card_budget",
    "field/stacking",
    "field/stacks",
    "field/stage",
    "field/stance",
    "field/start_room",
    "field/starting_hp",
    "field/stored_resource",
    "field/strength",
    "field/tag",
    "field/tags",
    "field/target",
    "field/targets",
    "field/template",
    "field/terminal_cleanup",
    "field/tick",
    "field/timing",
    "field/to",
    "field/together",
    "field/token_back",
    "field/token_consumption",
    "field/token_lifetime",
    "field/tokens_cleared",
    "field/tokens_spent",
    "field/total_weight",
    "field/track",
    "field/trait",
    "field/traits",
    "field/transforms",
    "field/trigger",
    "field/trigger_resolution",
    "field/trigger_usage",
    "field/trigger_window_stats",
    "field/triggers",
    "field/turn",
    "field/turn_bonuses",
    "field/turns_taken",
    "field/uniqueness",
    "field/unit",
    "field/unknown_draws_remaining",
    "field/unmatched",
    "field/unplayable_destination",
    "field/upcoming_boss",
    "field/upgrade_mechanics",
    "field/upgraded",
    "field/upgrades",
    "field/use",
    "field/uses_remaining",
    "field/value",
    "field/vulnerability",
    "field/vulnerable",
    "field/vulnerable_multiplier",
    "field/wait_for",
    "field/waived",
    "field/weak",
    "field/weak_penalty",
    "field/weight",
    "field/yes",
    "field/zero_hit_declaration_consumes_tokens",
    "field/zone",
    "field/zone_details",
    "node/act_setup",
    "node/add",
    "node/all",
    "node/any",
    "node/apply_poison",
    "node/apply_power",
    "node/apply_vulnerable",
    "node/apply_weak",
    "node/as",
    "node/attach_card",
    "node/autoplay_card",
    "node/block_card_play",
    "node/block_curses",
    "node/block_rest",
    "node/block_smith",
    "node/bonus",
    "node/card_count",
    "node/card_in",
    "node/card_play_budget",
    "node/card_removal_effect",
    "node/card_retention_granted",
    "node/change_stance",
    "node/channel_orb",
    "node/choose_cards",
    "node/choose_enemy",
    "node/choose_option",
    "node/choose_player",
    "node/chosen_row",
    "node/colorless_packs",
    "node/combat_stat",
    "node/conditional",
    "node/copy_die_relic_ability",
    "node/copy_last_matching_history",
    "node/courier",
    "node/damage",
    "node/defeat_if_hp_at_most",
    "node/defeated_ally",
    "node/defer",
    "node/die_control",
    "node/die_rolled",
    "node/discard",
    "node/discount_card_cost",
    "node/draw",
    "node/draw_and_play",
    "node/draw_branch",
    "node/each_enemy",
    "node/each_player",
    "node/encounter_setup",
    "node/enemy_escape",
    "node/eq",
    "node/equip",
    "node/event_amount",
    "node/event_resolution",
    "node/event_reveal",
    "node/evoke_orb",
    "node/exhaust_for_energy",
    "node/face_row",
    "node/fixed_sort_key",
    "node/flag",
    "node/gain_block",
    "node/gain_card_from_supply",
    "node/gain_curses",
    "node/gain_energy",
    "node/gain_gold",
    "node/gain_miracles",
    "node/gain_normal",
    "node/gain_orb_slots",
    "node/gain_potions",
    "node/gain_rare",
    "node/gain_relic",
    "node/gain_shivs",
    "node/gain_strength",
    "node/gold_offer",
    "node/gt",
    "node/gte",
    "node/guard_hp_loss",
    "node/heal",
    "node/heal_full",
    "node/history_match",
    "node/hit_bonus",
    "node/hits",
    "node/hp_loss_cap",
    "node/ignore_paths",
    "node/intended_hits",
    "node/jump_rooms",
    "node/kind",
    "node/living_summons",
    "node/lose_all_gold",
    "node/lose_block",
    "node/lose_energy",
    "node/lose_gold",
    "node/lose_hp",
    "node/lose_strength",
    "node/lt",
    "node/lte",
    "node/merchant_stock",
    "node/move_card",
    "node/multiply",
    "node/normal_offer",
    "node/normal_packs",
    "node/not",
    "node/offer_potions",
    "node/on_discard_top_cost",
    "node/on_hit_defeat",
    "node/orb_evoke",
    "node/orb_passive",
    "node/pay_potion",
    "node/pay_relic",
    "node/place_orb",
    "node/played_card",
    "node/played_card_retained",
    "node/power",
    "node/proc_poison",
    "node/random_upgrade",
    "node/rare_offer",
    "node/reaction",
    "node/reaction_checkpoint",
    "node/record",
    "node/recover_discard_cost",
    "node/recurse_orb",
    "node/redraw_for_purchase",
    "node/relic_acquisition",
    "node/relic_offer",
    "node/remove_all_orbs",
    "node/remove_cards",
    "node/remove_curses",
    "node/remove_orb",
    "node/remove_power",
    "node/remove_revealed",
    "node/remove_tag",
    "node/remove_vulnerable",
    "node/remove_weak",
    "node/repeat",
    "node/repeat_orb_passive",
    "node/reroll_enemy_die",
    "node/resource",
    "node/rest_hook",
    "node/retain_card",
    "node/reward_reveal",
    "node/roll",
    "node/roll_die",
    "node/run_item",
    "node/run_item_handoff",
    "node/run_resolution",
    "node/saved",
    "node/scale",
    "node/scry",
    "node/selected_hits",
    "node/selection_count",
    "node/sequence",
    "node/set_draw_blocked",
    "node/set_max_hp",
    "node/shared",
    "node/shuffle_draw_pile",
    "node/snapshot",
    "node/spend_energy",
    "node/stance_is",
    "node/subtract",
    "node/summon_enemy",
    "node/tag",
    "node/take_hidden_relic",
    "node/take_revealed_relic",
    "node/timed_power",
    "node/trade_relic",
    "node/transfer_all",
    "node/transform_cards",
    "node/turn_stat",
    "node/upgrade_cards",
    "node/upgrade_first",
    "node/upgrade_obtained",
    "node/use_shiv",
    "node/virtual_attack",
    "node/waive_card_cost",
    "node/x_cost",
    "quantity/block",
    "quantity/count",
    "quantity/damage",
    "quantity/die_face",
    "quantity/die_step",
    "quantity/energy",
    "quantity/gold",
    "quantity/hp",
    "quantity/poison",
    "quantity/strength",
    "quantity/vulnerable",
    "quantity/weak",
    "scope/abilities",
    "scope/action",
    "scope/action_detail",
    "scope/action_source",
    "scope/active",
    "scope/actor",
    "scope/after_selection",
    "scope/allocation",
    "scope/amount",
    "scope/anchor",
    "scope/attack",
    "scope/attack_retaliation",
    "scope/block_reset",
    "scope/body",
    "scope/bonus",
    "scope/bonus_potion",
    "scope/boss_member",
    "scope/boundary",
    "scope/card",
    "scope/card_block_bonus",
    "scope/card_filter",
    "scope/combat_reward",
    "scope/condition",
    "scope/cost",
    "scope/count",
    "scope/counts",
    "scope/current_card",
    "scope/damage",
    "scope/definition",
    "scope/die",
    "scope/die_control",
    "scope/discard_order",
    "scope/effect",
    "scope/eligibility",
    "scope/end_turn",
    "scope/enemy_recovery",
    "scope/entity",
    "scope/escape_gold_cost",
    "scope/event",
    "scope/evoke",
    "scope/expiry",
    "scope/facing",
    "scope/fallback",
    "scope/filter",
    "scope/from",
    "scope/heal",
    "scope/history",
    "scope/hit",
    "scope/hits",
    "scope/hp_floor",
    "scope/hp_loss_cap",
    "scope/if_none",
    "scope/input",
    "scope/installed",
    "scope/intent",
    "scope/item",
    "scope/left",
    "scope/map_path",
    "scope/map_room",
    "scope/matched",
    "scope/maximum",
    "scope/member",
    "scope/neow",
    "scope/nil",
    "scope/no",
    "scope/offer",
    "scope/offered_item",
    "scope/orb_effects",
    "scope/orb_supply",
    "scope/otherwise",
    "scope/owned_card",
    "scope/owner",
    "scope/pattern",
    "scope/phase",
    "scope/play_condition",
    "scope/potion",
    "scope/potion_offer",
    "scope/power",
    "scope/quantity",
    "scope/regrowth",
    "scope/relic",
    "scope/removal_mechanics",
    "scope/requirements",
    "scope/resolution_condition",
    "scope/resource_caps",
    "scope/restriction",
    "scope/revealed_relic",
    "scope/reward",
    "scope/right",
    "scope/row_player",
    "scope/rules",
    "scope/selection",
    "scope/setup",
    "scope/shop",
    "scope/shop_stock",
    "scope/sleep_until",
    "scope/source",
    "scope/stance",
    "scope/stored_resource",
    "scope/target",
    "scope/targets",
    "scope/template",
    "scope/to",
    "scope/track",
    "scope/trigger",
    "scope/unmatched",
    "scope/upcoming_boss",
    "scope/upgrade_mechanics",
    "scope/use",
    "scope/yes",
    "scope/zone_details",
];
