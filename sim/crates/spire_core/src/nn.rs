//! Float32 Encode-Board-Once Transformer inference and STW2/SWC2 model codecs.

use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering as AtomicOrdering};

use crate::tensor::{
    prepare_batch, EncodedToken, FastPreparedFrame, PreparedBatch, PreparedFrame, Vocab,
    ACTION_SCALAR_WIDTH, ACTOR_DELTA_WIDTH, ENTITY_FIELD_WIDTH, JOIN_CHANNELS, MAX_ACTORS,
    TOKEN_NUMBER_WIDTH, UNKNOWN_TOKEN_ID,
};
use crate::tensor::{strategic_vocab, tactical_vocab};

pub const STW2_MAGIC: u32 = 0x3257_5453; // "STW2" little-endian
pub const SWC2_MAGIC: u32 = 0x3243_5753; // "SWC2" little-endian

const STW2_HEADER_BYTES: usize = 28;
const SWC2_HEADER_BYTES: usize = 8;
const TAG_WIDTH: usize = 8;
const MECHANICS_FEATURE_WIDTH: usize = 3 * TAG_WIDTH + TOKEN_NUMBER_WIDTH; // 45
const RMS_NORM_EPS: f32 = 1e-6;

#[derive(Debug, Clone, PartialEq)]
pub struct Prediction {
    pub policy: Vec<f32>,
    pub value: [f32; 2],
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ModelConfig {
    pub width: usize,
    pub heads: usize,
    pub layers: usize,
    pub vocab_size: usize,
    pub(crate) adam_step: u32,
}

#[derive(Debug, Clone)]
struct DenseLayer {
    input_width: usize,
    output_width: usize,
    bias: Vec<f32>,
    kernel: Vec<f32>,
}

#[derive(Debug, Clone)]
struct BoardBlock {
    attention_norm_gamma: Vec<f32>,
    query: DenseLayer,
    key: DenseLayer,
    value: DenseLayer,
    output: DenseLayer,
    ffn_norm_gamma: Vec<f32>,
    ffn: DenseLayer,
}

static NEXT_MODEL_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Clone)]
pub struct Stw2Model {
    model_id: u64,
    config: ModelConfig,
    token_width: usize,
    mechanics_tags: Vec<f32>,
    mechanics_tokens: DenseLayer,
    mechanics_scores: DenseLayer,
    entities: DenseLayer,
    blocks: Vec<BoardBlock>,
    actor_effects: DenseLayer,
    action_features: DenseLayer,
    policy_logits: DenseLayer,
    value_hidden: DenseLayer,
    value: DenseLayer,
}

#[derive(Debug, Clone)]
pub struct CampaignModel {
    pub strategic: Stw2Model,
    pub tactical: Stw2Model,
}

/// Checked expected number of `f32` weight parameters for an architecture matching
/// `modelWeights` in `swarm/web/tactical_schema.mjs` and `strategic_schema.mjs`.
pub fn checked_expected_weight_count(
    width: usize,
    layers: usize,
    vocab_size: usize,
) -> Option<usize> {
    let token_width = width / 2;
    let dense = |input: usize, output: usize| -> Option<usize> {
        output.checked_add(input.checked_mul(output)?)
    };
    let ww = dense(width, width)?;
    let block = width
        .checked_add(4usize.checked_mul(ww)?)?
        .checked_add(width)?
        .checked_add(ww)?;
    let mut total = vocab_size.checked_mul(TAG_WIDTH)?;
    total = total.checked_add(dense(MECHANICS_FEATURE_WIDTH, token_width)?)?;
    total = total.checked_add(dense(token_width, 1)?)?;
    total = total.checked_add(dense(token_width.checked_add(ENTITY_FIELD_WIDTH)?, width)?)?;
    total = total.checked_add(layers.checked_mul(block)?)?;
    total = total.checked_add(dense(width.checked_add(ACTOR_DELTA_WIDTH)?, width)?)?;
    let action_in = 6usize
        .checked_mul(width)?
        .checked_add(token_width)?
        .checked_add(ACTION_SCALAR_WIDTH)?;
    total = total.checked_add(dense(action_in, width)?)?;
    total = total.checked_add(dense(width, 1)?)?;
    total = total.checked_add(dense(2usize.checked_mul(width)?, width)?)?;
    total = total.checked_add(dense(width, 2)?)?;
    Some(total)
}

/// Expected number of `f32` weight parameters for an architecture matching
/// `modelWeights` in `swarm/web/tactical_schema.mjs` and `strategic_schema.mjs`.
#[cfg(test)]
pub fn expected_weight_count(width: usize, layers: usize, vocab_size: usize) -> usize {
    checked_expected_weight_count(width, layers, vocab_size)
        .expect("model architecture weight count overflow")
}

impl Stw2Model {
    /// Parse an `STW2` binary model (28-byte header + weights + Adam 1st/2nd moments).
    pub(crate) fn from_stw2_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < STW2_HEADER_BYTES {
            return Err("Invalid browser model: too short".to_string());
        }
        let read_u32 = |off: usize| -> u32 {
            u32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]])
        };
        let magic = read_u32(0);
        let flags = read_u32(4);
        let width = read_u32(8) as usize;
        let heads = read_u32(12) as usize;
        let layers = read_u32(16) as usize;
        let vocab_size = read_u32(20) as usize;
        let adam_step = read_u32(24);

        let body_bytes = bytes.len() - STW2_HEADER_BYTES;
        if magic != STW2_MAGIC || flags != 0 || body_bytes % 12 != 0 {
            return Err("Invalid browser model".to_string());
        }
        if width == 0 || heads == 0 || width % heads != 0 || width < 2 || vocab_size < 2 {
            return Err(format!(
                "Invalid model dimensions: width={width}, heads={heads}, layers={layers}, vocab_size={vocab_size}"
            ));
        }

        let weight_count = body_bytes / 12;
        let expected = checked_expected_weight_count(width, layers, vocab_size).ok_or_else(|| {
            format!(
                "Model dimensions overflow weight count: width={width}, layers={layers}, vocab_size={vocab_size}"
            )
        })?;
        if weight_count != expected {
            return Err(format!(
                "Invalid Tactical weights length: got {weight_count} floats, expected {expected}"
            ));
        }

        let read_f32 = |off: usize| -> f32 {
            f32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]])
        };

        let weight_bytes = weight_count * 4;
        let mut weights = Vec::with_capacity(weight_count);
        for i in 0..weight_count {
            let v = read_f32(STW2_HEADER_BYTES + i * 4);
            if !v.is_finite() {
                return Err("Invalid Tactical weight".to_string());
            }
            weights.push(v);
        }

        // Validate Adam moment buffers match browser_model.mjs checks.
        let first_offset = STW2_HEADER_BYTES + weight_bytes;
        let second_offset = first_offset + weight_bytes;
        for i in 0..weight_count {
            let m1 = read_f32(first_offset + i * 4);
            let m2 = read_f32(second_offset + i * 4);
            if !m1.is_finite() || !m2.is_finite() || m2 < 0.0 {
                return Err("Invalid browser Adam state".to_string());
            }
        }

        let config = ModelConfig {
            width,
            heads,
            layers,
            vocab_size,
            adam_step,
        };
        Self::from_weights(config, &weights)
    }

    /// Construct a model directly from a `ModelConfig` and flat weight slice.
    pub(crate) fn from_weights(config: ModelConfig, weights: &[f32]) -> Result<Self, String> {
        let ModelConfig {
            width,
            heads,
            layers,
            vocab_size,
            ..
        } = config;
        if width == 0 || heads == 0 || width % heads != 0 || width < 2 || vocab_size < 2 {
            return Err("Invalid model dimensions".to_string());
        }
        let expected = checked_expected_weight_count(width, layers, vocab_size).ok_or_else(|| {
            format!(
                "Model dimensions overflow weight count: width={width}, layers={layers}, vocab_size={vocab_size}"
            )
        })?;
        if weights.len() != expected {
            return Err(format!(
                "Invalid weights length: got {}, expected {expected}",
                weights.len()
            ));
        }
        if !weights.iter().all(|v| v.is_finite()) {
            return Err("Non-finite model weight".to_string());
        }

        let token_width = width / 2;
        let mut cursor = 0usize;
        let take_vec = |cursor: &mut usize, len: usize| -> Vec<f32> {
            let slice = weights[*cursor..*cursor + len].to_vec();
            *cursor += len;
            slice
        };
        let take_dense =
            |cursor: &mut usize, input_width: usize, output_width: usize| -> DenseLayer {
                // Bias precedes kernel in STW2 / SpireML.Export.Graph.parameters/2.
                let bias = take_vec(cursor, output_width);
                let kernel = take_vec(cursor, input_width * output_width);
                DenseLayer {
                    input_width,
                    output_width,
                    bias,
                    kernel,
                }
            };

        let mechanics_tags = take_vec(&mut cursor, vocab_size * TAG_WIDTH);
        let mechanics_tokens = take_dense(&mut cursor, MECHANICS_FEATURE_WIDTH, token_width);
        let mechanics_scores = take_dense(&mut cursor, token_width, 1);
        let entities = take_dense(&mut cursor, token_width + ENTITY_FIELD_WIDTH, width);

        let mut blocks = Vec::with_capacity(layers);
        for _ in 0..layers {
            let attention_norm_gamma = take_vec(&mut cursor, width);
            let query = take_dense(&mut cursor, width, width);
            let key = take_dense(&mut cursor, width, width);
            let value = take_dense(&mut cursor, width, width);
            let output = take_dense(&mut cursor, width, width);
            let ffn_norm_gamma = take_vec(&mut cursor, width);
            let ffn = take_dense(&mut cursor, width, width);
            blocks.push(BoardBlock {
                attention_norm_gamma,
                query,
                key,
                value,
                output,
                ffn_norm_gamma,
                ffn,
            });
        }

        let actor_effects = take_dense(&mut cursor, width + ACTOR_DELTA_WIDTH, width);
        let action_features = take_dense(
            &mut cursor,
            6 * width + token_width + ACTION_SCALAR_WIDTH,
            width,
        );
        let policy_logits = take_dense(&mut cursor, width, 1);
        let value_hidden = take_dense(&mut cursor, 2 * width, width);
        let value = take_dense(&mut cursor, width, 2);
        debug_assert_eq!(cursor, weights.len());

        Ok(Self {
            model_id: NEXT_MODEL_ID.fetch_add(1, AtomicOrdering::Relaxed),
            config,
            token_width,
            mechanics_tags,
            mechanics_tokens,
            mechanics_scores,
            entities,
            blocks,
            actor_effects,
            action_features,
            policy_logits,
            value_hidden,
            value,
        })
    }

    pub fn config(&self) -> ModelConfig {
        self.config
    }

    /// Run Float32 inference on an unpacked `PreparedBatch`, returning one `Prediction` per frame.
    pub(crate) fn predict_batch(&self, batch: &PreparedBatch) -> Vec<Prediction> {
        let pool = self.pool_mechanics(batch);
        let mut scratch = ForwardScratch::new();
        let mut predictions = Vec::with_capacity(batch.batch);
        for frame in 0..batch.batch {
            predictions.push(self.predict_batch_frame(batch, frame, &pool, &mut scratch));
        }
        predictions
    }

    /// Fallible Float32 batch inference validating that all predictions are finite.
    pub(crate) fn try_predict_batch(
        &self,
        batch: &PreparedBatch,
    ) -> Result<Vec<Prediction>, String> {
        let predictions = self.predict_batch(batch);
        for (i, pred) in predictions.iter().enumerate() {
            if !pred.value[0].is_finite()
                || !pred.value[1].is_finite()
                || pred.policy.iter().any(|p| !p.is_finite())
            {
                return Err(format!(
                    "Non-finite prediction output from Stw2Model at batch index {i}"
                ));
            }
        }
        Ok(predictions)
    }

    /// Run Float32 inference on a single `PreparedFrame`.
    #[cfg(test)]
    pub(crate) fn predict_frame(&self, frame: &PreparedFrame, vocab: &Vocab) -> Prediction {
        self.try_predict_frame(frame, vocab)
            .expect("valid PreparedFrame")
    }

    /// Fallible version of `predict_frame`.
    pub(crate) fn try_predict_frame(
        &self,
        frame: &PreparedFrame,
        vocab: &Vocab,
    ) -> Result<Prediction, String> {
        let batch = prepare_batch(std::slice::from_ref(frame), vocab)?;
        Ok(self.try_predict_batch(&batch)?.pop().unwrap())
    }

    /// Zero-batch-packing `B=1` Float32 inference directly on a pre-tokenized [`FastPreparedFrame`],
    /// reusing scratch buffers and memoizing pooled embeddings for immutable static entities.
    ///
    /// Produces bit-for-bit identical Float32 outputs to `try_predict_frame` on the equivalent
    /// `PreparedFrame`.
    pub(crate) fn predict_fast_frame(
        &self,
        frame: &FastPreparedFrame,
        ctx: &mut FastInferenceContext,
    ) -> Result<Prediction, String> {
        let entity_count = frame.entities.len();
        let action_count = frame.actions.len();
        let actor_count = frame.actors.len();
        if entity_count == 0 || action_count == 0 || actor_count > MAX_ACTORS {
            return Err(format!(
                "Invalid fast frame dimensions: entities={entity_count}, actions={action_count}, actors={actor_count}"
            ));
        }
        for (m, &slot) in frame.actors.iter().enumerate() {
            if slot < 0 || (slot as usize) >= entity_count {
                return Err(format!(
                    "Invalid fast frame actor[{m}] entity index {slot} for entities={entity_count}"
                ));
            }
        }
        if ctx.model_id != Some(self.model_id) {
            ctx.pooled_static.clear();
            ctx.model_id = Some(self.model_id);
        }

        let width = self.config.width;
        let heads = self.config.heads;
        let token_width = self.token_width;
        let entity_width = token_width + ENTITY_FIELD_WIDTH;
        let actor_width = width + ACTOR_DELTA_WIDTH;
        let action_width = 6 * width + token_width + ACTION_SCALAR_WIDTH;

        let scratch = &mut ctx.scratch;
        scratch.fields.clear();
        scratch.fields.resize(entity_count * entity_width, 0.0);

        for (e, entity) in frame.entities.iter().enumerate() {
            let dst = e * entity_width;
            if let Some(key) = entity.dedup_key {
                if let Some(cached_vec) = ctx.pooled_static.get(&key) {
                    scratch.fields[dst..dst + token_width].copy_from_slice(cached_vec);
                } else {
                    self.pool_single_tokens(
                        entity.tokens(),
                        &mut scratch.mech_features,
                        &mut scratch.mech_tokens,
                        &mut scratch.mech_scores,
                        &mut scratch.fields[dst..dst + token_width],
                    )?;
                    ctx.pooled_static
                        .insert(key, scratch.fields[dst..dst + token_width].to_vec());
                }
            } else {
                self.pool_single_tokens(
                    entity.tokens(),
                    &mut scratch.mech_features,
                    &mut scratch.mech_tokens,
                    &mut scratch.mech_scores,
                    &mut scratch.fields[dst..dst + token_width],
                )?;
            }
            scratch.fields[dst + token_width..dst + entity_width].copy_from_slice(&entity.fields);
        }

        dense(&self.entities, &scratch.fields, &mut scratch.hidden, true);

        for block in &self.blocks {
            rms_norm(
                &block.attention_norm_gamma,
                &scratch.hidden,
                width,
                &mut scratch.normalized,
            );
            dense(&block.query, &scratch.normalized, &mut scratch.q, false);
            dense(&block.key, &scratch.normalized, &mut scratch.k, false);
            dense(&block.value, &scratch.normalized, &mut scratch.v, false);
            attention(
                &scratch.q,
                &scratch.k,
                &scratch.v,
                width,
                heads,
                &mut scratch.attended,
                &mut scratch.attn_scores,
            );
            dense(&block.output, &scratch.attended, &mut scratch.proj, false);
            add_slices(&scratch.hidden, &scratch.proj, &mut scratch.residual);

            rms_norm(
                &block.ffn_norm_gamma,
                &scratch.residual,
                width,
                &mut scratch.normalized,
            );
            dense(&block.ffn, &scratch.normalized, &mut scratch.proj, true);
            add_slices(&scratch.residual, &scratch.proj, &mut scratch.hidden);
        }

        scratch.board.clear();
        scratch.board.resize(2 * width, 0.0);
        for entity in 0..entity_count {
            let src = entity * width;
            for j in 0..width {
                scratch.board[j] += scratch.hidden[src + j];
            }
        }
        let denom = entity_count.max(1) as f32;
        for j in 0..width {
            scratch.board[j] /= denom;
        }
        scratch.board[width..2 * width].copy_from_slice(&scratch.hidden[0..width]);

        dense(
            &self.value_hidden,
            &scratch.board,
            &mut scratch.value_hidden,
            true,
        );
        dense(
            &self.value,
            &scratch.value_hidden,
            &mut scratch.value_logits,
            false,
        );
        let value = [
            1.0 / (1.0 + (-scratch.value_logits[0]).exp()),
            1.0 / (1.0 + (-scratch.value_logits[1]).exp()),
        ];

        scratch.action_features.clear();
        scratch
            .action_features
            .resize(action_count * action_width, 0.0);
        scratch.effect_actions.clear();
        scratch.effect_actors.clear();
        scratch.effect_slots.clear();

        for (a, action) in frame.actions.iter().enumerate() {
            if action.deltas.len() > actor_count || action.affected.len() > actor_count {
                return Err(format!(
                    "Action actor data exceeds actors={actor_count}: deltas={}, affected={}",
                    action.deltas.len(),
                    action.affected.len()
                ));
            }
            let offset = a * action_width;
            scratch.action_features[offset..offset + 2 * width].copy_from_slice(&scratch.board);
            self.pool_single_tokens(
                &action.tokens,
                &mut scratch.mech_features,
                &mut scratch.mech_tokens,
                &mut scratch.mech_scores,
                &mut scratch.action_features[offset + 6 * width..offset + 6 * width + token_width],
            )?;
            scratch.action_features[offset + 6 * width + token_width..offset + action_width]
                .copy_from_slice(&action.scalars);

            for join in &action.joins {
                if join.weight == 0.0 {
                    continue;
                }
                if join.channel < 0
                    || join.channel >= JOIN_CHANNELS as i32
                    || join.slot < 0
                    || (join.slot as usize) >= entity_count
                {
                    return Err(format!(
                        "Invalid action join: slot={}, channel={} for entities={entity_count}",
                        join.slot, join.channel
                    ));
                }
                let slot = join.slot as usize * width;
                let to = offset + (2 + join.channel as usize) * width;
                let weight = join.weight;
                for j in 0..width {
                    scratch.action_features[to + j] += scratch.hidden[slot + j] * weight;
                }
            }

            for (m, &aff) in action.affected.iter().enumerate() {
                if aff != 0.0 {
                    if m >= action.deltas.len() {
                        return Err(format!(
                            "Action[{a}] affected actor {m} missing delta (deltas={})",
                            action.deltas.len()
                        ));
                    }
                    scratch.effect_actions.push(a);
                    scratch.effect_actors.push(m);
                    scratch.effect_slots.push(frame.actors[m] as usize);
                }
            }
        }

        if !scratch.effect_actions.is_empty() {
            let effect_count = scratch.effect_actions.len();
            scratch.actor_inputs.clear();
            scratch.actor_inputs.resize(effect_count * actor_width, 0.0);
            for i in 0..effect_count {
                let slot = scratch.effect_slots[i] * width;
                let dst = i * actor_width;
                scratch.actor_inputs[dst..dst + width]
                    .copy_from_slice(&scratch.hidden[slot..slot + width]);
                let a = scratch.effect_actions[i];
                let m = scratch.effect_actors[i];
                scratch.actor_inputs[dst + width..dst + actor_width]
                    .copy_from_slice(&frame.actions[a].deltas[m]);
            }
            dense(
                &self.actor_effects,
                &scratch.actor_inputs,
                &mut scratch.effects,
                true,
            );
            for i in 0..effect_count {
                let action = scratch.effect_actions[i];
                let offset = action * action_width + 5 * width;
                let e_src = i * width;
                for j in 0..width {
                    scratch.action_features[offset + j] += scratch.effects[e_src + j];
                }
            }
        }

        dense(
            &self.action_features,
            &scratch.action_features,
            &mut scratch.queries,
            true,
        );
        dense(
            &self.policy_logits,
            &scratch.queries,
            &mut scratch.logits,
            false,
        );
        softmax_in_place(&mut scratch.logits);

        if !value[0].is_finite()
            || !value[1].is_finite()
            || scratch.logits.iter().any(|p| !p.is_finite())
        {
            return Err("Non-finite prediction output from Stw2Model".to_string());
        }

        Ok(Prediction {
            policy: scratch.logits.clone(),
            value,
        })
    }

    fn pool_single_tokens(
        &self,
        tokens: &[EncodedToken],
        features: &mut Vec<f32>,
        mech_tokens: &mut Vec<f32>,
        scores: &mut Vec<f32>,
        out: &mut [f32],
    ) -> Result<(), String> {
        out.fill(0.0);
        let count = tokens.len();
        if count == 0 {
            return Ok(());
        }
        features.clear();
        features.resize(count * MECHANICS_FEATURE_WIDTH, 0.0);
        let fallback_tag = (UNKNOWN_TOKEN_ID as usize).min(self.config.vocab_size - 1);
        for (row, tok) in tokens.iter().enumerate() {
            let live = tok.live as usize;
            if live > TOKEN_NUMBER_WIDTH {
                return Err(format!(
                    "Invalid encoded token live width {live} > {TOKEN_NUMBER_WIDTH}"
                ));
            }
            let dst_row = row * MECHANICS_FEATURE_WIDTH;
            for i in 0..3 {
                let raw_tag = tok.ids[i];
                let tag = if raw_tag >= 0 && (raw_tag as usize) < self.config.vocab_size {
                    raw_tag as usize
                } else {
                    fallback_tag
                };
                let emb_start = tag * TAG_WIDTH;
                features[dst_row + i * TAG_WIDTH..dst_row + (i + 1) * TAG_WIDTH]
                    .copy_from_slice(&self.mechanics_tags[emb_start..emb_start + TAG_WIDTH]);
            }
            features[dst_row + 3 * TAG_WIDTH..dst_row + 3 * TAG_WIDTH + live]
                .copy_from_slice(&tok.numbers[..live]);
        }

        dense(&self.mechanics_tokens, features, mech_tokens, true);
        dense(&self.mechanics_scores, mech_tokens, scores, false);

        let mut total = 0.0f32;
        for i in 0..count {
            let weight = scores[i].clamp(-10.0, 10.0).exp();
            total += weight;
            let src = i * self.token_width;
            for j in 0..self.token_width {
                out[j] += weight * mech_tokens[src + j];
            }
        }
        let denom = total.max(1e-9);
        for v in out.iter_mut() {
            *v /= denom;
        }
        Ok(())
    }

    fn pool_mechanics(&self, batch: &PreparedBatch) -> Vec<f32> {
        let mut count = 0usize;
        let mut max_owner = 0usize;
        for &owner in &batch.token_owners {
            if owner > 0 {
                count += 1;
                max_owner = max_owner.max(owner as usize);
            }
        }

        let mut pool = vec![0.0f32; (max_owner + 1) * self.token_width];
        if count == 0 {
            return pool;
        }

        let mut features = vec![0.0f32; count * MECHANICS_FEATURE_WIDTH];
        let mut groups = Vec::with_capacity(count);
        let fallback_tag = UNKNOWN_TOKEN_ID as usize;
        let mut row = 0usize;

        for (src, &owner) in batch.token_owners.iter().enumerate() {
            if owner <= 0 {
                continue;
            }
            groups.push(owner as usize);
            let dst_row = row * MECHANICS_FEATURE_WIDTH;
            for i in 0..3 {
                let raw_tag = batch.tokens[src * 3 + i];
                let tag = if raw_tag >= 0 && (raw_tag as usize) < self.config.vocab_size {
                    raw_tag as usize
                } else {
                    fallback_tag.min(self.config.vocab_size - 1)
                };
                let emb_start = tag * TAG_WIDTH;
                features[dst_row + i * TAG_WIDTH..dst_row + (i + 1) * TAG_WIDTH]
                    .copy_from_slice(&self.mechanics_tags[emb_start..emb_start + TAG_WIDTH]);
            }
            let num_start = src * TOKEN_NUMBER_WIDTH;
            features[dst_row + 3 * TAG_WIDTH..dst_row + MECHANICS_FEATURE_WIDTH]
                .copy_from_slice(&batch.token_numbers[num_start..num_start + TOKEN_NUMBER_WIDTH]);
            row += 1;
        }

        let mut tokens = Vec::new();
        dense(&self.mechanics_tokens, &features, &mut tokens, true);
        let mut scores = Vec::new();
        dense(&self.mechanics_scores, &tokens, &mut scores, false);

        let mut totals = vec![0.0f32; max_owner + 1];
        for i in 0..count {
            let weight = scores[i].clamp(-10.0, 10.0).exp();
            let group = groups[i];
            totals[group] += weight;
            let dst = group * self.token_width;
            let src = i * self.token_width;
            for j in 0..self.token_width {
                pool[dst + j] += weight * tokens[src + j];
            }
        }
        for group in 1..=max_owner {
            let denom = totals[group].max(1e-9);
            let dst = group * self.token_width;
            for j in 0..self.token_width {
                pool[dst + j] /= denom;
            }
        }
        pool
    }

    fn predict_batch_frame(
        &self,
        batch: &PreparedBatch,
        frame: usize,
        pool: &[f32],
        scratch: &mut ForwardScratch,
    ) -> Prediction {
        let width = self.config.width;
        let heads = self.config.heads;
        let token_width = self.token_width;
        let max_owner = pool.len() / token_width;

        let board_offset = frame * batch.entities;
        let action_offset = frame * batch.actions;
        let actor_offset = frame * batch.actors;

        let entity_count = live_count(&batch.entity_mask, board_offset, batch.entities);
        let action_count = live_count(&batch.legal_mask, action_offset, batch.actions);
        let actor_count = live_count(&batch.actor_mask, actor_offset, batch.actors);

        let entity_width = token_width + ENTITY_FIELD_WIDTH;
        let actor_width = width + ACTOR_DELTA_WIDTH;
        let action_width = 6 * width + token_width + ACTION_SCALAR_WIDTH;

        scratch.fields.clear();
        scratch.fields.resize(entity_count * entity_width, 0.0);
        for entity in 0..entity_count {
            let board_row = board_offset + entity;
            let owner = safe_owner(batch.entity_owners[board_row], max_owner) * token_width;
            let dst = entity * entity_width;
            scratch.fields[dst..dst + token_width]
                .copy_from_slice(&pool[owner..owner + token_width]);
            let f_src = board_row * ENTITY_FIELD_WIDTH;
            scratch.fields[dst + token_width..dst + entity_width]
                .copy_from_slice(&batch.entity_fields[f_src..f_src + ENTITY_FIELD_WIDTH]);
        }

        dense(&self.entities, &scratch.fields, &mut scratch.hidden, true);

        for block in &self.blocks {
            rms_norm(
                &block.attention_norm_gamma,
                &scratch.hidden,
                width,
                &mut scratch.normalized,
            );
            dense(&block.query, &scratch.normalized, &mut scratch.q, false);
            dense(&block.key, &scratch.normalized, &mut scratch.k, false);
            dense(&block.value, &scratch.normalized, &mut scratch.v, false);
            attention(
                &scratch.q,
                &scratch.k,
                &scratch.v,
                width,
                heads,
                &mut scratch.attended,
                &mut scratch.attn_scores,
            );
            dense(&block.output, &scratch.attended, &mut scratch.proj, false);
            add_slices(&scratch.hidden, &scratch.proj, &mut scratch.residual);

            rms_norm(
                &block.ffn_norm_gamma,
                &scratch.residual,
                width,
                &mut scratch.normalized,
            );
            dense(&block.ffn, &scratch.normalized, &mut scratch.proj, true);
            add_slices(&scratch.residual, &scratch.proj, &mut scratch.hidden);
        }

        scratch.board.clear();
        scratch.board.resize(2 * width, 0.0);
        for entity in 0..entity_count {
            let src = entity * width;
            for j in 0..width {
                scratch.board[j] += scratch.hidden[src + j];
            }
        }
        let denom = entity_count.max(1) as f32;
        for j in 0..width {
            scratch.board[j] /= denom;
        }
        if entity_count > 0 {
            scratch.board[width..2 * width].copy_from_slice(&scratch.hidden[0..width]);
        }

        dense(
            &self.value_hidden,
            &scratch.board,
            &mut scratch.value_hidden,
            true,
        );
        dense(
            &self.value,
            &scratch.value_hidden,
            &mut scratch.value_logits,
            false,
        );
        let value = [
            1.0 / (1.0 + (-scratch.value_logits[0]).exp()),
            1.0 / (1.0 + (-scratch.value_logits[1]).exp()),
        ];

        if action_count == 0 {
            return Prediction {
                policy: Vec::new(),
                value,
            };
        }

        scratch.action_features.clear();
        scratch
            .action_features
            .resize(action_count * action_width, 0.0);
        scratch.effect_rows.clear();
        scratch.effect_slots.clear();

        for action in 0..action_count {
            let row = action_offset + action;
            let offset = action * action_width;
            scratch.action_features[offset..offset + 2 * width].copy_from_slice(&scratch.board);
            let owner = safe_owner(batch.action_owners[row], max_owner) * token_width;
            scratch.action_features[offset + 6 * width..offset + 6 * width + token_width]
                .copy_from_slice(&pool[owner..owner + token_width]);
            let s_src = row * ACTION_SCALAR_WIDTH;
            scratch.action_features[offset + 6 * width + token_width..offset + action_width]
                .copy_from_slice(&batch.action_scalars[s_src..s_src + ACTION_SCALAR_WIDTH]);

            for actor in 0..actor_count {
                let aff_row = row * batch.actors + actor;
                if batch.actor_affected[aff_row] != 0.0 {
                    scratch.effect_rows.push(aff_row);
                    scratch
                        .effect_slots
                        .push(batch.actor_entity_idx[actor_offset + actor] as usize);
                }
            }
        }

        let join_start = batch.join_offsets[action_offset];
        let join_end = batch.join_offsets[action_offset + action_count];
        for join in &batch.joins[join_start..join_end] {
            let action = join.row as usize - action_offset;
            let slot = join.slot as usize * width;
            let to = action * action_width + (2 + join.channel as usize) * width;
            let weight = join.weight;
            for j in 0..width {
                scratch.action_features[to + j] += scratch.hidden[slot + j] * weight;
            }
        }

        if !scratch.effect_rows.is_empty() {
            let effect_count = scratch.effect_rows.len();
            scratch.actor_inputs.clear();
            scratch.actor_inputs.resize(effect_count * actor_width, 0.0);
            for i in 0..effect_count {
                let slot = scratch.effect_slots[i] * width;
                let dst = i * actor_width;
                scratch.actor_inputs[dst..dst + width]
                    .copy_from_slice(&scratch.hidden[slot..slot + width]);
                let d_src = scratch.effect_rows[i] * ACTOR_DELTA_WIDTH;
                scratch.actor_inputs[dst + width..dst + actor_width]
                    .copy_from_slice(&batch.actor_deltas[d_src..d_src + ACTOR_DELTA_WIDTH]);
            }
            dense(
                &self.actor_effects,
                &scratch.actor_inputs,
                &mut scratch.effects,
                true,
            );
            for i in 0..effect_count {
                let action = scratch.effect_rows[i] / batch.actors - action_offset;
                let offset = action * action_width + 5 * width;
                let e_src = i * width;
                for j in 0..width {
                    scratch.action_features[offset + j] += scratch.effects[e_src + j];
                }
            }
        }

        dense(
            &self.action_features,
            &scratch.action_features,
            &mut scratch.queries,
            true,
        );
        dense(
            &self.policy_logits,
            &scratch.queries,
            &mut scratch.logits,
            false,
        );
        softmax_in_place(&mut scratch.logits);

        Prediction {
            policy: scratch.logits.clone(),
            value,
        }
    }
}

impl CampaignModel {
    /// Creates a deterministic zero-weight model for evaluation and tests.
    pub fn zero(width: usize, heads: usize, layers: usize) -> Result<Self, String> {
        let make = |vocab_size| {
            let count = checked_expected_weight_count(width, layers, vocab_size)
                .ok_or_else(|| "Invalid model dimensions".to_string())?;
            Stw2Model::from_weights(
                ModelConfig {
                    width,
                    heads,
                    layers,
                    vocab_size,
                    adam_step: 0,
                },
                &vec![0.0; count],
            )
        };
        Ok(Self {
            strategic: make(strategic_vocab().vocab_size())?,
            tactical: make(tactical_vocab().vocab_size())?,
        })
    }

    /// Parse an `SWC2` campaign bundle (8-byte header + strategic `STW2` + tactical `STW2`).
    pub fn from_swc2_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < SWC2_HEADER_BYTES {
            return Err("Invalid campaign model".to_string());
        }
        let magic = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
        let strategic_len = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]) as usize;
        let split = SWC2_HEADER_BYTES
            .checked_add(strategic_len)
            .ok_or_else(|| "Invalid campaign model".to_string())?;
        if magic != SWC2_MAGIC || split >= bytes.len() {
            return Err("Invalid campaign model".to_string());
        }
        let strategic = Stw2Model::from_stw2_bytes(&bytes[SWC2_HEADER_BYTES..split])?;
        let tactical = Stw2Model::from_stw2_bytes(&bytes[split..])?;
        Ok(Self {
            strategic,
            tactical,
        })
    }

    #[cfg(test)]
    pub(crate) fn predict_tactical_frame(&self, frame: &PreparedFrame) -> Prediction {
        self.tactical.predict_frame(frame, tactical_vocab())
    }

    #[cfg(test)]
    pub(crate) fn predict_strategic_frame(&self, frame: &PreparedFrame) -> Prediction {
        self.strategic.predict_frame(frame, strategic_vocab())
    }
}

/// Reusable inference scratch buffers and per-model pooled static-entity cache.
///
/// Must only be reused across calls against the **same** immutable [`Stw2Model`].
pub struct FastInferenceContext {
    model_id: Option<u64>,
    scratch: ForwardScratch,
    pooled_static: HashMap<u64, Vec<f32>>,
}

impl Default for FastInferenceContext {
    fn default() -> Self {
        Self::new()
    }
}

impl FastInferenceContext {
    pub(crate) fn new() -> Self {
        Self {
            model_id: None,
            scratch: ForwardScratch::new(),
            pooled_static: HashMap::new(),
        }
    }
}

struct ForwardScratch {
    mech_features: Vec<f32>,
    mech_tokens: Vec<f32>,
    mech_scores: Vec<f32>,
    fields: Vec<f32>,
    hidden: Vec<f32>,
    normalized: Vec<f32>,
    q: Vec<f32>,
    k: Vec<f32>,
    v: Vec<f32>,
    attended: Vec<f32>,
    attn_scores: Vec<f32>,
    proj: Vec<f32>,
    residual: Vec<f32>,
    board: Vec<f32>,
    value_hidden: Vec<f32>,
    value_logits: Vec<f32>,
    action_features: Vec<f32>,
    effect_rows: Vec<usize>,
    effect_actions: Vec<usize>,
    effect_actors: Vec<usize>,
    effect_slots: Vec<usize>,
    actor_inputs: Vec<f32>,
    effects: Vec<f32>,
    queries: Vec<f32>,
    logits: Vec<f32>,
}

impl ForwardScratch {
    fn new() -> Self {
        Self {
            mech_features: Vec::new(),
            mech_tokens: Vec::new(),
            mech_scores: Vec::new(),
            fields: Vec::new(),
            hidden: Vec::new(),
            normalized: Vec::new(),
            q: Vec::new(),
            k: Vec::new(),
            v: Vec::new(),
            attended: Vec::new(),
            attn_scores: Vec::new(),
            proj: Vec::new(),
            residual: Vec::new(),
            board: Vec::new(),
            value_hidden: Vec::new(),
            value_logits: Vec::new(),
            action_features: Vec::new(),
            effect_rows: Vec::new(),
            effect_actions: Vec::new(),
            effect_actors: Vec::new(),
            effect_slots: Vec::new(),
            actor_inputs: Vec::new(),
            effects: Vec::new(),
            queries: Vec::new(),
            logits: Vec::new(),
        }
    }
}

#[inline]
fn live_count(mask: &[f32], offset: usize, capacity: usize) -> usize {
    let mut live = 0;
    while live < capacity && mask[offset + live] != 0.0 {
        live += 1;
    }
    live
}

#[inline]
fn safe_owner(owner: i32, max_owner: usize) -> usize {
    if owner >= 0 && (owner as usize) < max_owner {
        owner as usize
    } else {
        0
    }
}

fn dense(layer: &DenseLayer, input: &[f32], out: &mut Vec<f32>, use_tanh: bool) {
    let in_w = layer.input_width;
    let out_w = layer.output_width;
    let rows = input.len() / in_w;
    out.clear();
    out.resize(rows * out_w, 0.0);

    for r in 0..rows {
        let in_row = &input[r * in_w..(r + 1) * in_w];
        let out_row = &mut out[r * out_w..(r + 1) * out_w];
        for i in 0..in_w {
            let value = in_row[i];
            let k_row = &layer.kernel[i * out_w..(i + 1) * out_w];
            for j in 0..out_w {
                out_row[j] += value * k_row[j];
            }
        }
        if use_tanh {
            for j in 0..out_w {
                out_row[j] = (out_row[j] + layer.bias[j]).tanh();
            }
        } else {
            for j in 0..out_w {
                out_row[j] += layer.bias[j];
            }
        }
    }
}

fn rms_norm(gamma: &[f32], input: &[f32], width: usize, out: &mut Vec<f32>) {
    out.clear();
    out.resize(input.len(), 0.0);
    let rows = input.len() / width;
    let inv_width = 1.0f32 / width as f32;
    for r in 0..rows {
        let base = r * width;
        let row = &input[base..base + width];
        let mut squares = 0.0f32;
        for &x in row {
            squares += x * x;
        }
        let scale = 1.0f32 / (squares * inv_width + RMS_NORM_EPS).sqrt();
        let out_row = &mut out[base..base + width];
        for j in 0..width {
            out_row[j] = row[j] * scale * gamma[j];
        }
    }
}

fn add_slices(a: &[f32], b: &[f32], out: &mut Vec<f32>) {
    out.clear();
    out.resize(a.len(), 0.0);
    for i in 0..a.len() {
        out[i] = a[i] + b[i];
    }
}

fn softmax_in_place(scores: &mut [f32]) {
    if scores.is_empty() {
        return;
    }
    let mut max = f32::NEG_INFINITY;
    for &s in scores.iter() {
        if s > max {
            max = s;
        }
    }
    let mut total = 0.0f32;
    for s in scores.iter_mut() {
        let w = (*s - max).exp();
        total += w;
        *s = w;
    }
    for s in scores.iter_mut() {
        *s /= total;
    }
}

fn attention(
    q: &[f32],
    k: &[f32],
    v: &[f32],
    width: usize,
    heads: usize,
    out: &mut Vec<f32>,
    scores: &mut Vec<f32>,
) {
    let count = q.len() / width;
    let depth = width / heads;
    let scale = 1.0f32 / (depth as f32).sqrt();
    out.clear();
    out.resize(q.len(), 0.0);
    scores.clear();
    scores.resize(count, 0.0);

    for h_idx in 0..heads {
        let h = h_idx * depth;
        for i in 0..count {
            let q_off = i * width + h;
            for j in 0..count {
                let k_off = j * width + h;
                let mut dot = 0.0f32;
                for d in 0..depth {
                    dot += q[q_off + d] * k[k_off + d];
                }
                scores[j] = dot * scale;
            }
            softmax_in_place(scores);
            let r_off = i * width + h;
            for j in 0..count {
                let p = scores[j];
                let v_off = j * width + h;
                for d in 0..depth {
                    out[r_off + d] += p * v[v_off + d];
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tensor::{ActionJoin, EncodedToken, FastPreparedAction, FastPreparedEntity};

    fn make_nonuniform_model(width: usize, heads: usize, layers: usize, seed: f32) -> Stw2Model {
        let vocab_size = crate::tensor::tactical_vocab().vocab_size();
        let count = expected_weight_count(width, layers, vocab_size);
        let weights: Vec<f32> = (0..count)
            .map(|i| (((i as f32) * 0.013 + seed).sin()) * 0.15)
            .collect();
        Stw2Model::from_weights(
            ModelConfig {
                width,
                heads,
                layers,
                vocab_size,
                adam_step: 0,
            },
            &weights,
        )
        .expect("valid model")
    }

    #[test]
    fn checked_weight_count_detects_overflow() {
        assert!(checked_expected_weight_count(usize::MAX, 1, 10).is_none());
        assert!(checked_expected_weight_count(16, usize::MAX, 10).is_none());
    }

    #[test]
    fn fast_context_scopes_cache_per_model_and_validates_bounds() {
        let m1 = make_nonuniform_model(16, 2, 1, 0.5);
        let m2 = make_nonuniform_model(16, 2, 1, 2.3);
        let tok = EncodedToken {
            ids: [2, 3, 4],
            numbers: [0.0; TOKEN_NUMBER_WIDTH],
            live: 3,
        };
        let frame = FastPreparedFrame {
            entities: vec![
                FastPreparedEntity::with_dedup_key([0.1; ENTITY_FIELD_WIDTH], vec![tok], Some(42)),
                FastPreparedEntity::with_dedup_key([0.2; ENTITY_FIELD_WIDTH], vec![tok], Some(42)),
            ],
            actors: vec![0],
            actions: vec![FastPreparedAction {
                tokens: vec![tok],
                scalars: [0.0; ACTION_SCALAR_WIDTH],
                joins: vec![ActionJoin {
                    slot: 1,
                    channel: 0,
                    weight: 1.0,
                }],
                deltas: vec![[0.0; ACTOR_DELTA_WIDTH]],
                affected: vec![1.0],
            }],
        };

        let mut shared_ctx = FastInferenceContext::new();
        let p1_shared = m1.predict_fast_frame(&frame, &mut shared_ctx).unwrap();
        let p2_shared = m2.predict_fast_frame(&frame, &mut shared_ctx).unwrap();

        let mut fresh_ctx = FastInferenceContext::new();
        let p2_fresh = m2.predict_fast_frame(&frame, &mut fresh_ctx).unwrap();
        assert_eq!(
            p2_shared.policy, p2_fresh.policy,
            "reusing FastInferenceContext across models must not serve stale pooled embeddings"
        );
        assert_eq!(p2_shared.value, p2_fresh.value);
        assert_ne!(p1_shared.value, p2_shared.value);

        // Out-of-bounds actor index
        let mut bad_actor = frame.clone();
        bad_actor.actors = vec![99];
        assert!(m1.predict_fast_frame(&bad_actor, &mut shared_ctx).is_err());

        // Out-of-bounds join slot
        let mut bad_join = frame.clone();
        bad_join.actions[0].joins[0].slot = 99;
        assert!(m1.predict_fast_frame(&bad_join, &mut shared_ctx).is_err());

        // Mutating tokens via tokens_mut() must clear dedup_key so invalid live width is caught
        let mut bad_tok = frame.clone();
        bad_tok.entities[0].tokens_mut()[0].live = (TOKEN_NUMBER_WIDTH + 1) as u8;
        assert!(m1.predict_fast_frame(&bad_tok, &mut shared_ctx).is_err());
    }
}
