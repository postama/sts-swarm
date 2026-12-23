//! Per-episode token-group dictionary and compact JSON frame encoding matching
//! `SpireSwarm.Experience` (`swarm/portable/spire_swarm/experience.ex`) and consumed by
//! `swarm/web/experience_inputs.mjs`.

use std::collections::HashMap;

use serde_json::{json, Value};

use crate::tensor::{ActionJoin, PreparedFrame, TokenSpec, TOKEN_NUMBER_WIDTH};

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct OwnedTokenKey {
    field: String,
    tag: String,
    scope: String,
    numbers_bits: [u32; TOKEN_NUMBER_WIDTH],
}

fn token_group_key(tokens: &[TokenSpec]) -> Vec<OwnedTokenKey> {
    tokens
        .iter()
        .map(|t| {
            let mut numbers_bits = [0u32; TOKEN_NUMBER_WIDTH];
            for (dst, &src) in numbers_bits.iter_mut().zip(t.numbers.iter()) {
                *dst = if src == 0.0 {
                    0.0f32.to_bits()
                } else {
                    src.to_bits()
                };
            }
            OwnedTokenKey {
                field: t.field.clone(),
                tag: t.tag.clone(),
                scope: t.scope.clone(),
                numbers_bits,
            }
        })
        .collect()
}

/// Encodes a slice of `TokenSpec`s into the compact JSON array
/// `[[field, tag, scope, [n0..n20]], ...]` expected by `experience_inputs.mjs`.
pub fn encode_tokens(tokens: &[TokenSpec]) -> Value {
    Value::Array(
        tokens
            .iter()
            .map(|t| json!([t.field, t.tag, t.scope, t.numbers.as_slice()]))
            .collect(),
    )
}

/// Encodes a `PreparedFrame` with inline token arrays (`[board, actor_slots, candidates]`),
/// matching `SpireSwarm.Experience.encode_frame/1`.
pub fn encode_frame(frame: &PreparedFrame) -> Value {
    encode_frame_with(frame, encode_tokens)
}

fn encode_frame_with<F>(frame: &PreparedFrame, mut encode_toks: F) -> Value
where
    F: FnMut(&[TokenSpec]) -> Value,
{
    let board: Vec<Value> = frame
        .entities
        .iter()
        .map(|entity| json!([entity.fields.as_slice(), encode_toks(&entity.tokens)]))
        .collect();

    let candidates: Vec<Value> = frame
        .actions
        .iter()
        .map(|action| {
            let mut sorted_joins: Vec<&ActionJoin> =
                action.joins.iter().filter(|j| j.weight != 0.0).collect();
            sorted_joins.sort_by_key(|j| (j.channel, j.slot));
            let joins: Vec<Value> = sorted_joins
                .into_iter()
                .map(|j| json!([j.slot, j.channel, j.weight]))
                .collect();

            let deltas: Vec<Value> = action.deltas.iter().map(|d| json!(d.as_slice())).collect();

            json!([
                action.scalars.as_slice(),
                encode_toks(&action.tokens),
                joins,
                deltas,
                action.affected.as_slice(),
            ])
        })
        .collect();

    json!([board, frame.actors, candidates])
}

/// Per-episode token-group dictionary where index `0` is always `[]`, deduplicating
/// identical `Vec<TokenSpec>` across all frames in an episode.
#[derive(Debug, Clone)]
pub struct TokenDictionary {
    groups: HashMap<Vec<OwnedTokenKey>, usize>,
    entries: Vec<Value>,
    added_cursor: usize,
}

impl Default for TokenDictionary {
    fn default() -> Self {
        Self::new()
    }
}

impl TokenDictionary {
    /// Creates a new dictionary with index `0` reserved for the empty token list `[]`.
    pub fn new() -> Self {
        let mut groups = HashMap::new();
        groups.insert(Vec::new(), 0);
        Self {
            groups,
            entries: vec![Value::Array(Vec::new())],
            added_cursor: 0,
        }
    }

    /// Interns `tokens` and returns its dictionary index (`0` for empty).
    pub fn intern(&mut self, tokens: &[TokenSpec]) -> usize {
        if tokens.is_empty() {
            return 0;
        }
        let key = token_group_key(tokens);
        if let Some(&idx) = self.groups.get(&key) {
            return idx;
        }
        let next = self.entries.len();
        self.groups.insert(key, next);
        self.entries.push(encode_tokens(tokens));
        next
    }

    /// Encodes a `PreparedFrame` into `[board, actor_slots, candidates]` using integer
    /// dictionary indices in place of inline token arrays (`SpireSwarm.Experience.encode_shared_frame/1`).
    pub fn encode_shared_frame(&mut self, frame: &PreparedFrame) -> Value {
        encode_frame_with(frame, |tokens| json!(self.intern(tokens)))
    }

    /// Returns all encoded dictionary entries in index order (starting with `entries[0] == []`).
    pub fn entries(&self) -> &[Value] {
        &self.entries
    }

    /// Returns the full dictionary as a JSON array suitable for `experience_inputs.mjs`.
    pub fn to_json(&self) -> Value {
        Value::Array(self.entries.clone())
    }

    /// Returns all entries added since creation (or since the previous `take_added` call).
    pub fn take_added(&mut self) -> Vec<Value> {
        let added = self.entries[self.added_cursor..].to_vec();
        self.added_cursor = self.entries.len();
        added
    }

    /// Number of token groups in the dictionary (always at least 1 for index `0`).
    pub fn len(&self) -> usize {
        self.entries.len()
    }

    /// Always `false` since index `0` (`[]`) is always present.
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
}
