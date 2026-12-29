//! Single-player 20-phase fixed-intent combat state machine matching Elixir `Spire.Combat`
//! (`sim/lib/spire/combat.ex`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::json;

use crate::ast::{Effect, EffectTarget, Quantity, Rule, Target};
use crate::card_play::{
    CardAbilitiesOps, CardAttachmentOps, CardCopyOps, CardHistoryOps, CardMoveOps, CardPlayOps,
};
use crate::catalog::{Catalog, EncounterReward, EnemyMove, EnemyPattern, Potion, Relic};
use crate::choices::Choices;
use crate::enemies::{
    m2b_host, EncounterRewardOps, EnemyArrivalOps, EnemyEscapeOps, EnemyIntentOps, EnemyLayoutOps,
    EnemyMoveOps, EnemyPatternOps, EnemyRecoveryOps, EnemyRegrowthOps, SummonOps,
};
use crate::eval::bind_condition_targets;
use crate::events::{Event, EventType, Reactions};
use crate::powers::{ActivePowerOps, DieControlOps, PowerChangeOps, PowerOps, RelicOps};
use crate::program::{
    bind_rule_targets, preview_transition, resume_after_reactions, run, RunOptions,
};
use crate::resolver::{BlockedEffect, DieOps, Resolver, TraceEvent, TransitionResult};
use crate::state::State;
use crate::subsystems::{OrbsOps, PoisonOps, PotionInventoryOps, ShivsOps, StanceChangeOps};
use crate::types::{
    ActorRole, Combat, CombatAction, CombatPhase, Die, EnemyTrack, Outcome, RuntimeRule, Stance,
    SummonPlacement,
};

/// Options for constructing a `Combat` via `Combat::new`.
#[derive(Debug, Clone, Default)]
pub struct CombatOptions {
    pub relics: Vec<Relic>,
    pub potion_deck: Option<Vec<Potion>>,
    pub encounter_reward: Option<EncounterReward>,
    pub run_encounter: Option<i64>,
    pub phase: Option<CombatPhase>,
    pub turn: Option<usize>,
    pub hand_size: Option<usize>,
    pub energy_per_turn: Option<i64>,
    pub remaining_enemies: Option<Vec<String>>,
    pub enemy_tracks: Option<BTreeMap<String, EnemyTrack>>,
    pub pending_intents: Option<Vec<String>>,
    pub end_protected: Option<Vec<String>>,
    pub ethereal_reactions: Option<Vec<u64>>,
    pub wrath_end_pending: Option<bool>,
    pub acting_enemy: Option<String>,
}

/// Public preview transition boundary returned by `Combat::preview_transition`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum CombatTransition {
    Resolved {
        combat: Combat,
        trace: Vec<TraceEvent>,
    },
    RequiresChoice {
        combat: Combat,
        trace: Vec<TraceEvent>,
    },
    RequiresRunChoice {
        combat: Combat,
        trace: Vec<TraceEvent>,
    },
    RequiresChance {
        combat: Combat,
        trace: Vec<TraceEvent>,
        blocked_effect: BlockedEffect,
    },
}

/// Active decision window for `Combat::decision_window` and `Combat::legal_actions`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DecisionWindow {
    Choice,
    DieModify,
    Reaction,
    Won,
    ChooseFacing,
    PotionReward,
    Play,
    Discard,
    Closed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Mode {
    Execute,
    Preview,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TrackSource {
    Reaction(u64),
    Choice,
}

#[inline(never)]
fn take_state(slot: &mut State) -> State {
    std::mem::replace(
        slot,
        State::new(BTreeMap::new(), 0).expect("empty placeholder state"),
    )
}

#[inline(never)]
fn init_combat_state(
    mut state: State,
    catalog: &Catalog,
    player: &str,
    turn: usize,
    options: &CombatOptions,
) -> Result<State, String> {
    let host = m2b_host();
    if let Some(deck) = &options.potion_deck {
        state = PotionInventoryOps::put_deck(state, deck.clone());
    }
    for relic in &options.relics {
        state = RelicOps::install(state, player, relic, &host)?;
    }
    if state.actor(player)?.role != ActorRole::Player {
        return Err("combat rounds belong to a player".to_owned());
    }
    let mut stats = state.combat_stats.get(player).cloned().unwrap_or_default();
    stats.rounds_started = i64::try_from(turn).map_err(|_| "invalid combat turn".to_owned())?;
    state.combat_stats.insert(player.to_owned(), stats);
    CardAbilitiesOps::sync(state, catalog, player)
}

impl Combat {
    /// All 20 `Spire.Combat` phases in canonical order (`@phases`).

    /// Constructs and validates a single-player `Combat` matching `Spire.Combat.new/6`.
    pub fn new(
        state: State,
        catalog: Catalog,
        player: String,
        enemy_order: Vec<String>,
        enemy_rules: BTreeMap<String, EnemyPattern>,
        options: CombatOptions,
    ) -> Result<Self, String> {
        let turn = options.turn.unwrap_or(0);
        let state = init_combat_state(state, &catalog, &player, turn, &options)?;

        for pattern in enemy_rules.values() {
            EnemyPatternOps::validate_pattern(pattern)?;
        }

        let enemy_tracks = match options.enemy_tracks {
            Some(tracks) => tracks,
            None => {
                let mut tracks = BTreeMap::new();
                for (id, pattern) in &enemy_rules {
                    let track = EnemyTrack::default();
                    let track = if state.die.locked {
                        EnemyPatternOps::select(pattern, &track, state.die.face)?
                    } else {
                        track
                    };
                    tracks.insert(id.clone(), track);
                }
                tracks
            }
        };

        let mut combat = Self {
            state,
            catalog,
            player,
            enemy_order,
            enemy_rules: crate::types::SharedEnemyRules::new(enemy_rules),
            acting_enemy: options.acting_enemy,
            encounter_reward: options.encounter_reward,
            run_encounter: options.run_encounter,
            phase: options.phase.unwrap_or(CombatPhase::Setup),
            turn,
            hand_size: options.hand_size.unwrap_or(5),
            energy_per_turn: options.energy_per_turn.unwrap_or(3),
            remaining_enemies: options.remaining_enemies.unwrap_or_default(),
            enemy_tracks,
            pending_intents: options.pending_intents.unwrap_or_default(),
            end_protected: options.end_protected.unwrap_or_default(),
            ethereal_reactions: options.ethereal_reactions.unwrap_or_default(),
            wrath_end_pending: options.wrath_end_pending.unwrap_or(false),
        };

        EnemyIntentOps::sync(&mut combat)?;
        combat.validate()?;
        Ok(combat)
    }

    /// Enforces all invariants matching `Spire.Combat.validate!/1`.
    pub fn validate(&self) -> Result<(), String> {
        let host = m2b_host();
        Catalog::validate_instances(&self.state, Some(&self.catalog))?;
        if let Some(reward) = &self.encounter_reward {
            EncounterRewardOps::validate(reward)?;
        }
        if let Some(seq) = self.run_encounter {
            if seq <= 0 {
                return Err("invalid run encounter sequence".to_owned());
            }
        }

        CardHistoryOps::validate_state(&self.state)?;
        CardAttachmentOps::validate_state(&self.state)?;
        validate_hp_loss_guards(&self.state)?;
        CardCopyOps::validate_state(&self.state)?;
        EnemyIntentOps::validate_state(&self.state)?;

        if *self.state.enemy_intents != EnemyIntentOps::selected(self)? {
            return Err("selected enemy intents disagree with combat tracks".to_owned());
        }

        self.state.enemy_layout.validate(&self.state.actors)?;
        SummonOps::validate_state(&self.state)?;
        EnemyArrivalOps::validate_state(&self.state)?;
        EnemyRecoveryOps::validate_state(&self.state)?;
        EnemyRegrowthOps::validate_state(&self.state)?;
        EnemyEscapeOps::validate_state(&self.state)?;
        StanceChangeOps::validate_state(&self.state)?;
        ShivsOps::validate_state(&self.state)?;
        OrbsOps::validate_state(&self.state)?;
        PoisonOps::validate_state(&self.state)?;
        self.state.die.validate()?;
        DieControlOps::validate_state(&self.state)?;
        PotionInventoryOps::validate_state(&self.state)?;
        PowerChangeOps::validate_state(&self.state)?;
        Choices::validate_state(&self.state, &host)?;

        for (id, stats) in &self.state.turn_stats {
            let _ = self.state.actor(id)?;
            stats.validate()?;
        }
        for (id, stats) in &self.state.combat_stats {
            let _ = self.state.actor(id)?;
            stats.validate()?;
        }

        let players: Vec<&String> = self
            .state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Player)
            .map(|(id, _)| id)
            .collect();
        let enemies: Vec<&String> = self
            .state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Enemy)
            .map(|(id, _)| id)
            .collect();

        let mut sorted_order: Vec<&String> = self.enemy_order.iter().collect();
        sorted_order.sort();
        let uniq_order: BTreeSet<&str> = self.enemy_order.iter().map(String::as_str).collect();
        let enemy_set: BTreeSet<&str> = enemies.iter().map(|s| s.as_str()).collect();
        let rule_keys: Vec<&String> = self.enemy_rules.keys().collect();
        let track_keys: Vec<&String> = self.enemy_tracks.keys().collect();

        let player_zones = self.state.zones(&self.player)?;
        let uniq_end_protected: BTreeSet<&str> =
            self.end_protected.iter().map(String::as_str).collect();
        let uniq_ethereal: BTreeSet<u64> = self.ethereal_reactions.iter().copied().collect();
        let uniq_remaining: BTreeSet<&str> =
            self.remaining_enemies.iter().map(String::as_str).collect();
        let rounds_started = self
            .state
            .combat_stats
            .get(&self.player)
            .map_or(0, |s| s.rounds_started);

        if players != vec![&self.player]
            || sorted_order != enemies
            || uniq_order.len() != self.enemy_order.len()
            || enemies.is_empty()
            || rule_keys != enemies
            || track_keys != enemies
            || !self
                .pending_intents
                .iter()
                .all(|id| enemy_set.contains(id.as_str()))
            || uniq_end_protected.len() != self.end_protected.len()
            || !self
                .end_protected
                .iter()
                .all(|c| player_zones.hand.contains(c))
            || uniq_ethereal.len() != self.ethereal_reactions.len()
            || !self
                .ethereal_reactions
                .iter()
                .all(|id| self.state.reactions.pending.iter().any(|r| r.id == *id))
            || rounds_started != self.turn as i64
            || self.hand_size == 0
            || !(1..=6).contains(&self.energy_per_turn)
            || !self
                .remaining_enemies
                .iter()
                .all(|id| enemy_set.contains(id.as_str()))
            || uniq_remaining.len() != self.remaining_enemies.len()
            || self
                .acting_enemy
                .as_ref()
                .is_some_and(|id| !enemy_set.contains(id.as_str()))
        {
            return Err("invalid single-player combat configuration".to_owned());
        }

        let outcome = self.state.outcome();
        let terminal_phase_ok = match self.phase {
            CombatPhase::Won => outcome == Outcome::Won,
            CombatPhase::Lost => outcome == Outcome::Lost,
            _ => true,
        };
        let shivs_zero_if_terminal = !matches!(self.phase, CombatPhase::Won | CombatPhase::Lost)
            || self.state.shivs.values().all(|&n| n == 0);

        if (self.wrath_end_pending
            && !matches!(
                self.phase,
                CombatPhase::Discard | CombatPhase::Won | CombatPhase::Lost
            ))
            || (self.wrath_end_pending
                && !matches!(self.phase, CombatPhase::Won | CombatPhase::Lost)
                && self.state.reactions.pending.is_empty()
                && self.state.pending_choice.is_none())
            || (self.phase == CombatPhase::Setup
                && (self.turn != 0 || !self.state.reactions.pending.is_empty()))
            || (!matches!(
                self.phase,
                CombatPhase::Setup
                    | CombatPhase::StartTurn
                    | CombatPhase::CombatEnd
                    | CombatPhase::Won
                    | CombatPhase::Lost
            ) && self.turn == 0)
            || (matches!(
                self.phase,
                CombatPhase::EnemyBody | CombatPhase::EnemyAfter | CombatPhase::EnemyExpiry
            ) && self.acting_enemy.is_none())
            || (self.phase == CombatPhase::CombatEnd && outcome != Outcome::Won)
            || !terminal_phase_ok
            || !shivs_zero_if_terminal
        {
            return Err("inconsistent combat phase checkpoint".to_owned());
        }

        for zones in self.state.zones.values() {
            let mut z = zones.clone();
            z.validate()?;
            for copy in zones
                .draw
                .iter()
                .chain(zones.hand.iter())
                .chain(zones.discard.iter())
                .chain(zones.exhaust.iter())
                .chain(zones.playing.iter())
                .chain(zones.powers.iter())
                .chain(zones.supply.iter())
            {
                let _ = self.catalog.card_in_state(&self.state, copy)?;
            }
        }

        for (id, pattern) in &self.enemy_rules {
            let track = self
                .enemy_tracks
                .get(id)
                .ok_or_else(|| format!("missing enemy track for {id}"))?;
            EnemyPatternOps::validate_track(pattern, track)?;
            let bindings = EnemyIntentOps::bindings(id, &self.player);
            for mv in pattern.script.iter().chain(pattern.die_moves.iter()) {
                let _ = bind_rule_targets(&RuntimeRule::from((*mv.body).clone()), &bindings)?;
                let _ = bind_rule_targets(&RuntimeRule::from((*mv.intent).clone()), &bindings)?;
                if let Some(facing) = &mv.facing {
                    let _ = bind_rule_targets(&RuntimeRule::from((**facing).clone()), &bindings)?;
                }
                if let Some(sleep_until) = &mv.sleep_until {
                    let _ = bind_condition_targets(sleep_until, &bindings)?;
                }
                for branch in &mv.branches {
                    let _ = bind_condition_targets(&branch.items.0, &bindings)?;
                }
            }
        }

        let selected_phase = matches!(
            self.phase,
            CombatPhase::IntentEffects
                | CombatPhase::StartWindow
                | CombatPhase::Facing
                | CombatPhase::ChooseFacing
                | CombatPhase::Play
                | CombatPhase::Discard
                | CombatPhase::EnemyReset
                | CombatPhase::EnemyNext
                | CombatPhase::EnemyBody
                | CombatPhase::EnemyAfter
                | CombatPhase::EnemyExpiry
        );
        if selected_phase
            && (!self.state.die.locked || self.enemy_tracks.values().any(|t| t.selection.is_none()))
        {
            return Err("combat phase requires selected, locked enemy intents".to_owned());
        }

        if self.phase == CombatPhase::DieModify
            && (self.state.die.locked
                || !matches!(self.state.die.face, Some(f) if (1..=6).contains(&f))
                || self.enemy_tracks.values().any(|t| t.selection.is_none()))
        {
            return Err("die window requires a tentative observed face".to_owned());
        }

        Ok(())
    }

    /// Starts combat from `CombatPhase::Setup` (`Spire.Combat.start/1`).
    pub fn start(mut self) -> Result<(Combat, Vec<TraceEvent>), String> {
        if self.phase != CombatPhase::Setup {
            return Err("combat can only start from setup phase".to_owned());
        }
        let mut trace = Vec::new();
        if settle_mut(&mut self, &mut trace, Mode::Execute, None)?.is_some() {
            return Err("unexpected chance boundary during combat execution".to_owned());
        }
        Ok((self, trace))
    }

    /// Current decision window (`Spire.Combat.decision_window/1`).
    pub fn decision_window(&self) -> DecisionWindow {
        let state = &self.state;
        if state.run_item_request.is_some() {
            return DecisionWindow::Closed;
        }
        if matches!(self.phase, CombatPhase::Lost | CombatPhase::Setup)
            || (!matches!(self.phase, CombatPhase::CombatEnd | CombatPhase::Won)
                && state.outcome() != Outcome::Ongoing)
        {
            return DecisionWindow::Closed;
        }
        if state.pending_choice.is_some() {
            return DecisionWindow::Choice;
        }
        if self.phase == CombatPhase::DieModify {
            return DecisionWindow::DieModify;
        }
        if self.phase == CombatPhase::DieLock {
            return DecisionWindow::Closed;
        }
        if !state.reactions.pending.is_empty() {
            return DecisionWindow::Reaction;
        }
        if !state.reaction_continuations.is_empty() {
            return DecisionWindow::Closed;
        }
        if self.phase == CombatPhase::Play
            && !PotionInventoryOps::offers(state, &self.player).is_empty()
        {
            return DecisionWindow::PotionReward;
        }
        match self.phase {
            CombatPhase::Won => DecisionWindow::Won,
            CombatPhase::ChooseFacing => DecisionWindow::ChooseFacing,
            CombatPhase::Play => DecisionWindow::Play,
            CombatPhase::Discard => DecisionWindow::Discard,
            _ => DecisionWindow::Closed,
        }
    }

    /// Legal combat actions in exact Elixir concatenation order (`Spire.Combat.legal_actions/1`).
    pub fn legal_actions(&self) -> Result<Vec<CombatAction>, String> {
        let host = m2b_host();
        match self.decision_window() {
            DecisionWindow::Choice => Ok(Choices::available(&self.state)),
            DecisionWindow::DieModify => {
                let mut actions = DieControlOps::choices(&self.state, &host)?;
                actions.push(CombatAction::LockDie);
                Ok(actions)
            }
            DecisionWindow::Reaction => Ok(Reactions::available(&self.state)
                .into_iter()
                .map(CombatAction::Reaction)
                .collect()),
            DecisionWindow::Won => {
                let actions = PotionInventoryOps::available(&self.state, &self.player, true);
                if PotionInventoryOps::offers(&self.state, &self.player).is_empty() {
                    Ok(actions)
                } else {
                    let mut out = PotionInventoryOps::reward_actions(&self.state, &self.player);
                    out.extend(actions);
                    Ok(out)
                }
            }
            DecisionWindow::ChooseFacing => Ok(facing_rows(self)?
                .into_iter()
                .map(CombatAction::FaceRow)
                .collect()),
            DecisionWindow::PotionReward => {
                let mut out = PotionInventoryOps::reward_actions(&self.state, &self.player);
                out.extend(PotionInventoryOps::available(
                    &self.state,
                    &self.player,
                    false,
                ));
                Ok(out)
            }
            DecisionWindow::Play => {
                let mut out = PotionInventoryOps::available(&self.state, &self.player, false);
                for key in
                    ActivePowerOps::available(&self.state, &self.player, "activate_item", &host)?
                {
                    out.push(CombatAction::UseRelic(key));
                }
                for key in ActivePowerOps::available(&self.state, &self.player, "turn_end", &host)?
                {
                    out.push(CombatAction::ActivatePower(key));
                }
                for action in
                    CardPlayOps::legal_actions(&self.state, &self.catalog, &self.player, &host)?
                {
                    out.push(CombatAction::Play(action));
                }
                if ShivsOps::count(&self.state, &self.player)? > 0 {
                    for target in ShivsOps::targets(&self.state, &self.player, &host)? {
                        out.push(CombatAction::UseShiv(target));
                    }
                }
                if self.state.actor(&self.player)?.miracles > 0 {
                    out.push(CombatAction::UseMiracle);
                }
                out.push(CombatAction::EndTurn);
                Ok(out)
            }
            DecisionWindow::Discard => Ok(discardable(self)?
                .into_iter()
                .map(CombatAction::Discard)
                .collect()),
            DecisionWindow::Closed => Ok(Vec::new()),
        }
    }

    /// Checks whether `action` is currently legal (`Spire.Combat.legal_action?/2`).
    pub fn is_legal_action(&self, action: &CombatAction) -> Result<bool, String> {
        if self.decision_window() == DecisionWindow::Choice {
            return Ok(Choices::is_legal(&self.state, action));
        }
        match action {
            CombatAction::EndTurn => Ok(self.decision_window() == DecisionWindow::Play),
            CombatAction::Play(a) => Ok(self.decision_window() == DecisionWindow::Play
                && CardPlayOps::legal_action(
                    &self.state,
                    &self.catalog,
                    &self.player,
                    a,
                    &m2b_host(),
                )?),
            _ => Ok(self.legal_actions()?.contains(action)),
        }
    }

    /// Executes a legal combat action and settles to the next window (`Spire.Combat.step/2`).
    pub fn step(mut self, action: &CombatAction) -> Result<(Combat, Vec<TraceEvent>), String> {
        let legal = self.is_legal_action(action)?;
        if !legal {
            return Err("illegal combat action".to_owned());
        }
        let mut trace = Vec::new();
        if act_mut(&mut self, action, Mode::Execute, &mut trace)?.is_some() {
            return Err("unexpected chance boundary during combat step".to_owned());
        }
        if settle_mut(&mut self, &mut trace, Mode::Execute, None)?.is_some() {
            return Err("unexpected chance boundary during combat execution".to_owned());
        }
        Ok((self, trace))
    }

    /// Previews a legal action up to the next boundary (`Spire.Combat.preview_transition/2`).
    pub fn preview_transition(self, action: &CombatAction) -> Result<CombatTransition, String> {
        let _suspended = crate::coupled_rng::suspend();
        if !self.is_legal_action(action)? {
            return Err("illegal combat action".to_owned());
        }
        do_preview_transition(self, action, None)
    }

    /// Previews through the next-turn pre-draw checkpoint when `turn` is the root turn.
    /// The checkpoint is `CombatPhase::Draw` at `turn + 1`, after enemy turns, death arrivals,
    /// regrowth, turn reset, power expiry, and `TurnStartBeforeDraw` reaction registration.
    pub(crate) fn preview_turn_transition(
        self,
        action: &CombatAction,
        turn: usize,
    ) -> Result<CombatTransition, String> {
        let _suspended = crate::coupled_rng::suspend();
        if !self.is_legal_action(action)? {
            return Err("illegal combat action".to_owned());
        }
        do_preview_transition(self, action, Some(turn))
    }

    /// Executes a legal action through the same next-turn pre-draw checkpoint as preview.
    pub(crate) fn step_turn_transition(
        mut self,
        action: &CombatAction,
        turn: usize,
    ) -> Result<Combat, String> {
        if !self.is_legal_action(action)? {
            return Err("illegal combat action".to_owned());
        }
        let mut trace = Vec::new();
        if act_mut(&mut self, action, Mode::Execute, &mut trace)?.is_some() {
            return Err("unexpected chance boundary during combat step".to_owned());
        }
        if settle_mut(&mut self, &mut trace, Mode::Execute, Some(turn))?.is_some() {
            return Err("unexpected chance boundary during combat execution".to_owned());
        }
        Ok(self)
    }

    pub(crate) fn advance_turn_start(mut self) -> Result<Combat, String> {
        if self.phase != CombatPhase::Draw {
            return Err("combat must be at the draw phase".to_owned());
        }
        let mut trace = Vec::new();
        if settle_mut(&mut self, &mut trace, Mode::Execute, None)?.is_some() {
            return Err("unexpected chance boundary while advancing turn start".to_owned());
        }
        Ok(self)
    }

    /// Previews `action` if legal, returning `Ok(None)` otherwise (`Spire.Combat.preview_transition_if_legal/2`).
    pub fn preview_transition_if_legal(
        self,
        action: &CombatAction,
    ) -> Result<Option<CombatTransition>, String> {
        if self.is_legal_action(action)? {
            Ok(Some(do_preview_transition(self, action, None)?))
        } else {
            Ok(None)
        }
    }

    /// Resumes combat after an external run-item handoff cleared `state.run_item_request` (`Spire.Combat.resume_run_item/1`).
    pub fn resume_run_item(mut self) -> Result<(Combat, Vec<TraceEvent>), String> {
        if self.state.run_item_request.is_some() {
            return Err("run_item_request must be cleared before resuming".to_owned());
        }
        let host = m2b_host();
        let state = take_state(&mut self.state);
        let result = resume_after_reactions(
            state,
            RunOptions {
                combat: false,
                catalog: Some(&self.catalog),
            },
            false,
            &host,
        )?;
        let mut trace = Vec::new();
        if apply_transition_result(&mut self, result, &mut trace)?.is_some() {
            return Err("unexpected chance boundary during resume_run_item".to_owned());
        }
        if settle_mut(&mut self, &mut trace, Mode::Execute, None)?.is_some() {
            return Err("unexpected chance boundary during combat execution".to_owned());
        }
        Ok((self, trace))
    }

    /// Returns the list of cards that must still be manually discarded in `Discard` (`discardable/1`).
    #[cfg(test)]
    pub fn end_turn_discardable(&self) -> Result<Vec<String>, String> {
        discardable(self)
    }
}

fn validate_hp_loss_guards(state: &State) -> Result<(), String> {
    for (owner, guards) in &state.hp_loss_guards {
        if state.actor(owner)?.role != ActorRole::Player || guards.is_empty() {
            return Err("invalid physical HP-loss guards".to_owned());
        }
        let zones = state.zones(owner)?;
        let mut seen = BTreeSet::new();
        for guard in guards {
            if guard.remaining <= 0
                || (!zones.playing.contains(&guard.card) && !zones.powers.contains(&guard.card))
                || !seen.insert(guard.card.as_str())
            {
                return Err("invalid physical HP-loss guards".to_owned());
            }
        }
    }
    Ok(())
}

fn do_preview_transition(
    mut combat: Combat,
    action: &CombatAction,
    stop_after_turn: Option<usize>,
) -> Result<CombatTransition, String> {
    let mut trace = Vec::new();
    let blocked = match act_mut(&mut combat, action, Mode::Preview, &mut trace)? {
        Some(blocked_effect) => Some(blocked_effect),
        None => settle_mut(&mut combat, &mut trace, Mode::Preview, stop_after_turn)?,
    };

    if let Some(blocked_effect) = blocked {
        return Ok(CombatTransition::RequiresChance {
            combat,
            trace,
            blocked_effect,
        });
    }

    if combat.state.pending_choice.is_some() || combat.phase == CombatPhase::ChooseFacing {
        Ok(CombatTransition::RequiresChoice { combat, trace })
    } else if combat.state.run_item_request.is_some() {
        Ok(CombatTransition::RequiresRunChoice { combat, trace })
    } else {
        Ok(CombatTransition::Resolved { combat, trace })
    }
}

#[inline(never)]
fn act_mut(
    combat: &mut Combat,
    action: &CombatAction,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    match action {
        CombatAction::Play(card_action) => act_play(combat, card_action, mode, trace),
        CombatAction::DiscardPotion(_)
        | CombatAction::SkipPotionOffer(_)
        | CombatAction::ClaimPotionOffer(_) => act_potion_reward(combat, action, trace),
        CombatAction::UsePotion(index) => act_use_potion(combat, *index, mode, trace),
        CombatAction::ActivatePower(key) => {
            act_activate_power(combat, key, "turn_end", mode, trace)
        }
        CombatAction::UseRelic(key) => {
            act_activate_power(combat, key, "activate_item", mode, trace)
        }
        CombatAction::Reaction(id) => act_reaction(combat, *id, mode, trace),
        CombatAction::FaceRow(row) => act_face_row(combat, *row, mode, trace),
        CombatAction::UseMiracle => act_use_miracle(combat, mode, trace),
        CombatAction::UseShiv(target) => act_use_shiv(combat, target, mode, trace),
        CombatAction::ChooseCards(_)
        | CombatAction::ChooseEnemy(_)
        | CombatAction::ChoosePlayer(_)
        | CombatAction::ChooseOption(_)
        | CombatAction::ChooseScryDiscards(_)
        | CombatAction::ChooseShivOverflow(_) => act_choice(combat, action, mode, trace),
        CombatAction::EndTurn => act_end_turn(combat, trace),
        CombatAction::Discard(copy) => act_discard(combat, copy, trace),
        CombatAction::DieControl { id, choice } => {
            act_die_control(combat, id, *choice, mode, trace)
        }
        CombatAction::LockDie => {
            combat.phase = CombatPhase::DieLock;
            Ok(None)
        }
    }
}

#[inline(never)]
fn act_play(
    combat: &mut Combat,
    card_action: &crate::types::Action,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    if mode == Mode::Execute {
        act_play_execute(combat, card_action, trace)?;
        Ok(None)
    } else {
        act_play_preview(combat, card_action, trace)
    }
}

#[inline(never)]
fn act_play_execute(
    combat: &mut Combat,
    card_action: &crate::types::Action,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (next_state, effects) =
        CardPlayOps::play(state, &combat.catalog, &combat.player, card_action, &host)?;
    combat.state = next_state;
    trace.extend(effects);
    Ok(())
}

#[inline(never)]
fn act_play_preview(
    combat: &mut Combat,
    card_action: &crate::types::Action,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let res = CardPlayOps::preview_transition(
        state,
        &combat.catalog,
        &combat.player,
        card_action,
        &host,
    )?;
    apply_transition_result(combat, res, trace)
}

#[inline(never)]
fn act_potion_reward(
    combat: &mut Combat,
    action: &CombatAction,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let state = take_state(&mut combat.state);
    let (next_state, tr) = PotionInventoryOps::resolve_reward(state, &combat.player, action)?;
    combat.state = next_state;
    trace.push(tr);
    Ok(None)
}

#[inline(never)]
fn act_use_potion(
    combat: &mut Combat,
    index: usize,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let opts = RunOptions {
        combat: combat.phase != CombatPhase::Won,
        catalog: Some(&combat.catalog),
    };
    let state = take_state(&mut combat.state);
    let res = PotionInventoryOps::use_potion(
        state,
        &combat.player,
        index,
        mode == Mode::Preview,
        opts,
        &host,
    )?;
    apply_transition_result(combat, res, trace)
}

#[inline(never)]
fn act_activate_power(
    combat: &mut Combat,
    key: &str,
    timing: &str,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let res = act_activate_power_inner(combat, key, timing, mode)?;
    apply_transition_result(combat, res, trace)
}

#[inline(never)]
fn act_activate_power_inner(
    combat: &mut Combat,
    key: &str,
    timing: &str,
    mode: Mode,
) -> Result<TransitionResult, String> {
    let host = m2b_host();
    let opts = RunOptions {
        combat: true,
        catalog: Some(&combat.catalog),
    };
    let state = take_state(&mut combat.state);
    if mode == Mode::Execute {
        ActivePowerOps::activate(state, &combat.player, key, timing, opts, &host)
    } else {
        ActivePowerOps::preview_transition(state, &combat.player, key, timing, opts, &host)
    }
}

#[inline(never)]
fn act_reaction(
    combat: &mut Combat,
    id: u64,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let old_pending_choice_ethereal = combat
        .state
        .pending_choice
        .as_ref()
        .is_some_and(|pc| pc.ethereal);
    let old_ids: BTreeSet<u64> = combat
        .state
        .reactions
        .pending
        .iter()
        .map(|r| r.id)
        .collect();
    let res = act_reaction_inner(combat, id, mode)?;
    track_end_turn(
        combat,
        TrackSource::Reaction(id),
        old_pending_choice_ethereal,
        &old_ids,
        res,
        trace,
    )
}

#[inline(never)]
fn act_reaction_inner(
    combat: &mut Combat,
    id: u64,
    mode: Mode,
) -> Result<TransitionResult, String> {
    let host = m2b_host();
    let opts = RunOptions {
        combat: !matches!(combat.phase, CombatPhase::CombatEnd | CombatPhase::Won),
        catalog: Some(&combat.catalog),
    };
    let state = take_state(&mut combat.state);
    if mode == Mode::Execute {
        Reactions::resolve(state, id, opts, &host)
    } else {
        Reactions::preview_transition(state, id, opts, &host)
    }
}

#[inline(never)]
fn act_face_row(
    combat: &mut Combat,
    row: usize,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let mut rules = Vec::new();
    for (id, mv) in facing_moves(combat)? {
        if combat.state.enemy_layout.row(&id)? == row {
            let facing = mv
                .facing
                .as_ref()
                .ok_or_else(|| "facing move missing facing body".to_owned())?;
            rules.push(bind_rule_targets(
                &RuntimeRule::from((**facing).clone()),
                &EnemyIntentOps::bindings(&id, &combat.player),
            )?);
        }
    }
    let rule = RuntimeRule::sequence(rules);
    let state = take_state(&mut combat.state);
    combat.state = EnemyLayoutOps::put_player_row(state, &combat.player, row)?;
    combat.phase = CombatPhase::Play;
    run_mode(combat, &rule, true, trace, mode)
}

#[inline(never)]
fn act_use_miracle(
    combat: &mut Combat,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let rule = RuntimeRule::sequence(vec![
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "spend_miracles".to_owned(),
            target: EffectTarget::Target(Target::Id(combat.player.clone())),
            amount: Quantity::literal("count", 1),
            source: None,
        })),
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "gain_energy".to_owned(),
            target: EffectTarget::Target(Target::Id(combat.player.clone())),
            amount: Quantity::literal("energy", 1),
            source: None,
        })),
    ]);
    run_mode(combat, &rule, true, trace, mode)
}

#[inline(never)]
fn act_use_shiv(
    combat: &mut Combat,
    target: &str,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let rule = RuntimeRule::Ast(Rule::Shivs(crate::ast::Shivs {
        op: "use_shiv".to_owned(),
        owner: Target::Id(combat.player.clone()),
        target: Some(Target::Id(target.to_owned())),
        count: None,
        bonus_damage: Some(Quantity::literal("damage", 0)),
    }));
    run_mode(combat, &rule, true, trace, mode)
}

#[inline(never)]
fn act_choice(
    combat: &mut Combat,
    action: &CombatAction,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let old_pending_choice_ethereal = combat
        .state
        .pending_choice
        .as_ref()
        .is_some_and(|pc| pc.ethereal);
    let old_ids: BTreeSet<u64> = combat
        .state
        .reactions
        .pending
        .iter()
        .map(|r| r.id)
        .collect();
    let res = act_choice_inner(combat, action, mode)?;
    track_end_turn(
        combat,
        TrackSource::Choice,
        old_pending_choice_ethereal,
        &old_ids,
        res,
        trace,
    )
}

#[inline(never)]
fn act_choice_inner(
    combat: &mut Combat,
    action: &CombatAction,
    mode: Mode,
) -> Result<TransitionResult, String> {
    let host = m2b_host();
    let opts = RunOptions {
        combat: !matches!(combat.phase, CombatPhase::CombatEnd | CombatPhase::Won),
        catalog: Some(&combat.catalog),
    };
    let state = take_state(&mut combat.state);
    if mode == Mode::Execute {
        Choices::resolve(state, action, opts, &host)
    } else {
        Choices::preview_transition(state, action, opts, &host)
    }
}

#[inline(never)]
fn act_end_turn(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let cards = combat.state.zones(&combat.player)?.hand.clone();
    let mut events = Vec::with_capacity(1 + cards.len());
    events.push(Event::count(EventType::TurnEnd, &combat.player, 1)?);
    for copy in cards {
        events.push(Event::new(
            EventType::CardTurnEnd,
            &combat.player,
            Quantity::literal("count", 1),
            Some(copy),
            None,
        )?);
    }
    let state = take_state(&mut combat.state);
    combat.state = finish_end_turn_state(state, &combat.player, &events)?;
    combat.phase = CombatPhase::Discard;
    combat.end_protected.clear();
    combat.ethereal_reactions.clear();
    let mut tr = TraceEvent::new("end_turn");
    tr.metadata = Some(json!({ "turn": combat.turn }));
    trace.push(tr);
    Ok(None)
}

#[inline(never)]
fn queue_end_turn_passives(state: State, player: &str) -> Result<State, String> {
    let state = OrbsOps::queue_passives(state, player)?;
    queue_stance_damage(state, player)
}

#[inline(never)]
fn finish_end_turn_state(state: State, player: &str, events: &[Event]) -> Result<State, String> {
    let host = m2b_host();
    let state = queue_end_turn_passives(state, player)?;
    Reactions::record_window(state, events, &host)
}

#[inline(never)]
fn act_discard(
    combat: &mut Combat,
    copy: &str,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let mv = crate::ast::CardMove {
        owner: Target::Id(combat.player.clone()),
        card: crate::ast::CardRef::Copy(copy.to_owned()),
        from: "hand".to_owned(),
        to: "discard".to_owned(),
        reason: "end_turn".to_owned(),
    };
    let state = take_state(&mut combat.state);
    let (state, movement) = CardMoveOps::resolve(state, &mv, Some(&combat.catalog), &host)?;
    combat.state = state;
    let mut tr = TraceEvent::new("discard");
    tr.card = Some(copy.to_owned());
    tr.metadata = serde_json::to_value(&movement)
        .ok()
        .map(|m| json!({ "movement": m }));
    trace.push(tr);
    Ok(None)
}

#[inline(never)]
fn act_die_control(
    combat: &mut Combat,
    id: &str,
    choice: Option<i64>,
    mode: Mode,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    match DieControlOps::use_control(
        state,
        &combat.player,
        id,
        choice,
        mode == Mode::Preview,
        &host,
    )? {
        TransitionResult::Ok {
            state,
            trace: effects,
        } => {
            combat.state = state;
            combat.enemy_tracks = select_tracks(combat)?;
            EnemyIntentOps::sync(combat)?;
            trace.extend(effects);
            Ok(None)
        }
        TransitionResult::Chance {
            state,
            trace: effects,
            blocked_effect,
        } => {
            combat.state = state;
            combat.enemy_tracks = select_tracks(combat)?;
            EnemyIntentOps::sync(combat)?;
            sync_summons_mut(combat)?;
            trace.extend(effects);
            Ok(Some(blocked_effect))
        }
    }
}

#[inline(never)]
fn run_mode(
    combat: &mut Combat,
    rule: &RuntimeRule,
    opts_combat: bool,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let res = run_mode_inner(combat, rule, opts_combat, mode)?;
    apply_transition_result(combat, res, trace)
}

#[inline(never)]
fn run_mode_inner(
    combat: &mut Combat,
    rule: &RuntimeRule,
    opts_combat: bool,
    mode: Mode,
) -> Result<TransitionResult, String> {
    let host = m2b_host();
    let opts = RunOptions {
        combat: opts_combat,
        catalog: Some(&combat.catalog),
    };
    let state = take_state(&mut combat.state);
    if mode == Mode::Execute {
        run(state, rule, opts, &host)
    } else {
        preview_transition(state, rule, opts, &host)
    }
}

/// `stop_after_turn` stops at the next-turn pre-draw checkpoint (`Draw`, root turn + 1),
/// after enemy turns, death arrivals, regrowth, turn reset, power expiry, and
/// `TurnStartBeforeDraw` reaction registration.
#[inline(never)]
fn settle_mut(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
    stop_after_turn: Option<usize>,
) -> Result<Option<BlockedEffect>, String> {
    loop {
        sync_summons_mut(combat)?;
        let outcome = combat.state.outcome();

        if combat.state.run_item_request.is_some() {
            return Ok(None);
        }
        if outcome == Outcome::Lost {
            finish_terminal_mut(combat, CombatPhase::Lost)?;
            return Ok(None);
        }
        if outcome == Outcome::Won
            && !matches!(combat.phase, CombatPhase::CombatEnd | CombatPhase::Won)
        {
            begin_combat_end_mut(combat, trace)?;
            continue;
        }
        if combat.phase == CombatPhase::CombatEnd
            && combat.state.pending_choice.is_none()
            && combat.state.reactions.pending.is_empty()
            && combat.state.reaction_continuations.is_empty()
        {
            finish_terminal_mut(combat, CombatPhase::Won)?;
            return Ok(None);
        }
        if stop_after_turn.is_some_and(|turn| combat.turn > turn) {
            return Ok(None);
        }
        if combat.state.pending_choice.is_some() {
            return Ok(None);
        }
        if !combat.state.reactions.pending.is_empty()
            && !matches!(combat.phase, CombatPhase::DieModify | CombatPhase::DieLock)
        {
            return Ok(None);
        }
        if combat.phase == CombatPhase::Won && !combat.state.reaction_continuations.is_empty() {
            combat.phase = CombatPhase::CombatEnd;
            if let Some(blocked) = advance_step(combat, trace, mode)? {
                return Ok(Some(blocked));
            }
            continue;
        }
        if matches!(combat.phase, CombatPhase::Play | CombatPhase::Won)
            || combat.phase == CombatPhase::ChooseFacing
            || combat.phase == CombatPhase::DieModify
        {
            return Ok(None);
        }
        if combat.phase == CombatPhase::Discard && combat.wrath_end_pending {
            if let Some(blocked) = finish_end_damage_mut(combat, trace, mode)? {
                return Ok(Some(blocked));
            }
            continue;
        }
        if combat.phase == CombatPhase::Discard
            && PowerChangeOps::expiring_after_end_turn(&combat.state, &combat.player)
        {
            expire_discard_powers_mut(combat, trace)?;
            continue;
        }
        if combat.phase == CombatPhase::Discard && !discardable(combat)?.is_empty() {
            return Ok(None);
        }
        if let Some(blocked) = advance_step(combat, trace, mode)? {
            return Ok(Some(blocked));
        }
    }
}

#[inline(never)]
fn expire_discard_powers_mut(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (state, expiry) = PowerChangeOps::expire_after_end_turn(state, &combat.player, &host)?;
    combat.state = state;
    trace.extend(expiry);
    Ok(())
}

#[inline(never)]
fn finish_terminal_mut(combat: &mut Combat, outcome: CombatPhase) -> Result<(), String> {
    let state = take_state(&mut combat.state);
    let state = ShivsOps::clear(state);
    let mut state = OrbsOps::finish(state, &combat.player)?;
    state.reactions.pending.clear();
    state.pending_choice = None;
    state.reaction_continuations.clear();

    combat.phase = outcome;
    combat.state = state;
    combat.end_protected.clear();
    combat.ethereal_reactions.clear();
    combat.wrath_end_pending = false;
    Ok(())
}

#[inline(never)]
fn begin_combat_end_mut(combat: &mut Combat, trace: &mut Vec<TraceEvent>) -> Result<(), String> {
    let host = m2b_host();
    // Victory closes the previous window before combat-end abilities are queued.
    combat.state.reactions.pending.clear();
    combat.state.pending_choice = None;
    combat.state.reaction_continuations.clear();

    let event = Event::count(EventType::CombatEnd, &combat.player, 1)?;
    let state = take_state(&mut combat.state);
    combat.state = Reactions::record(state, &event, &host)?;
    combat.phase = CombatPhase::CombatEnd;
    combat.end_protected.clear();
    combat.ethereal_reactions.clear();
    combat.wrath_end_pending = false;

    trace.push(TraceEvent::new("combat_end"));
    Ok(())
}

#[inline(never)]
fn queue_stance_damage(mut state: State, player: &str) -> Result<State, String> {
    let amount = state.stance(player)?.end_turn_damage();
    if amount > 0 {
        let body = RuntimeRule::Ast(Rule::Effect(Effect {
            op: "damage".to_owned(),
            target: EffectTarget::Target(Target::Id(player.to_owned())),
            amount: Quantity::literal("damage", amount),
            source: None,
        }));
        let trig = crate::events::simple_trigger(
            EventType::TurnEnd,
            body,
            Some(Target::Id(player.to_owned())),
            None,
        );
        let (next, _) = Reactions::schedule(state, trig)?;
        state = next;
    }
    Ok(state)
}

#[inline(never)]
fn finish_end_damage_mut(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let amount = combat.state.stance(&combat.player)?.end_turn_damage();
    combat.wrath_end_pending = false;
    if amount == 0 {
        Ok(None)
    } else {
        let rule = RuntimeRule::Ast(Rule::Effect(Effect {
            op: "damage".to_owned(),
            target: EffectTarget::Target(Target::Id(combat.player.clone())),
            amount: Quantity::literal("damage", amount),
            source: None,
        }));
        run_mode(combat, &rule, true, trace, mode)
    }
}

#[inline(never)]
fn advance_step(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    match combat.phase {
        CombatPhase::CombatEnd => advance_combat_end(combat, trace, mode),
        CombatPhase::Setup => advance_setup(combat, trace, mode),
        CombatPhase::StartTurn => advance_start_turn(combat, trace, mode),
        CombatPhase::Draw => advance_draw(combat, trace, mode),
        CombatPhase::Roll => advance_roll(combat, trace, mode),
        CombatPhase::DieLock => advance_die_lock(combat, trace),
        CombatPhase::IntentEffects => advance_intent_effects(combat, trace, mode),
        CombatPhase::StartWindow => advance_start_window(combat),
        CombatPhase::Facing => advance_facing(combat),
        CombatPhase::Discard => advance_discard(combat, trace),
        CombatPhase::EnemyReset => advance_enemy_reset(combat, trace),
        CombatPhase::EnemyNext => advance_enemy_next(combat),
        CombatPhase::EnemyBody => advance_enemy_body(combat, trace, mode),
        CombatPhase::EnemyAfter => advance_enemy_after(combat),
        CombatPhase::EnemyExpiry => advance_enemy_expiry(combat, trace, mode),
        other => Err(format!("cannot advance combat from phase {other:?}")),
    }
}

#[inline(never)]
fn advance_combat_end(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let res = resume_after_reactions(
        state,
        RunOptions {
            combat: false,
            catalog: Some(&combat.catalog),
        },
        mode != Mode::Execute,
        &host,
    )?;
    apply_transition_result(combat, res, trace)
}

#[inline(never)]
fn advance_setup(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let mut state = take_state(&mut combat.state);
    state.put_stance(&combat.player, Stance::Neutral)?;
    let mut state = OrbsOps::setup(state, &combat.player)?;
    state.combat_stats.clear();

    let mut zones = state.zones(&combat.player)?.clone();
    if mode == Mode::Preview && zones.draw.len() > 1 {
        combat.state = state;
        return Ok(Some(BlockedEffect {
            op: "shuffle".to_owned(),
            target: Some(combat.player.clone()),
            ..Default::default()
        }));
    }

    let mut rng = state.rng;
    if !crate::coupled_rng::priority_shuffle(&mut zones.draw, Some(&combat.catalog), &state) {
        rng.shuffle(&mut zones.draw);
    }
    zones.forget_draw_order();
    state.rng = rng;
    state.put_zones(&combat.player, zones)?;
    combat.state = state;

    let mut setups = Vec::with_capacity(combat.enemy_order.len());
    for id in &combat.enemy_order {
        let bound = bind_rule_targets(
            &RuntimeRule::from((*combat.enemy_rules[id].setup).clone()),
            &EnemyIntentOps::bindings(id, &combat.player),
        )?;
        setups.push(bound);
    }
    let setup = RuntimeRule::sequence(setups);
    combat.phase = CombatPhase::StartTurn;
    trace.push(TraceEvent::new("combat_setup"));
    run_mode(combat, &setup, true, trace, mode)
}

#[inline(never)]
fn advance_start_turn(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    if !combat.state.death_arrivals.is_empty() {
        return advance_start_turn_death_arrivals(combat, trace, mode);
    }
    if !combat.state.regrowing.is_empty() {
        advance_start_turn_regrowth(combat, trace)?;
        return Ok(None);
    }
    advance_start_turn_reset(combat, trace)?;
    Ok(None)
}

#[inline(never)]
fn advance_start_turn_death_arrivals(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let owner = combat
        .enemy_order
        .iter()
        .find(|id| combat.state.death_arrivals.contains_key(*id))
        .cloned()
        .ok_or_else(|| "death_arrival owner missing from enemy_order".to_owned())?;
    let rules = combat
        .state
        .death_arrivals
        .get(&owner)
        .cloned()
        .ok_or_else(|| "missing death_arrivals entry".to_owned())?;
    let rule = RuntimeRule::sequence(rules);
    let blocked = run_mode(combat, &rule, true, trace, mode)?;
    if blocked.is_none() {
        combat.state.death_arrivals.remove(&owner);
    }
    Ok(blocked)
}

#[inline(never)]
fn advance_start_turn_regrowth(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (effects, state) = EnemyRegrowthOps::restore(state, &host)?;
    for tr in &effects {
        if let Some(owner) = &tr.owner {
            combat
                .enemy_tracks
                .insert(owner.clone(), EnemyTrack::default());
        }
    }
    combat.state = state;
    if !effects.is_empty() {
        EnemyIntentOps::sync(combat)?;
    }
    trace.extend(effects);
    Ok(())
}

#[inline(never)]
fn start_turn_reset_reactions(combat: &mut Combat) -> Result<(), String> {
    let state = take_state(&mut combat.state);
    combat.state = Reactions::reset_turn(state)?;
    Ok(())
}

#[inline(never)]
fn start_turn_expire_before(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (state, expiry) = PowerChangeOps::expire_before_turn_start(state, &combat.player, &host)?;
    combat.state = state;
    trace.extend(expiry);
    Ok(())
}

#[inline(never)]
fn start_turn_actor_reset(combat: &mut Combat, trace: &mut Vec<TraceEvent>) -> Result<(), String> {
    let host = m2b_host();
    let actor = combat.state.actor(&combat.player)?.clone();

    let block = PowerOps::retained_on_reset(&combat.state, &combat.player, "block", &host)?;
    let carryover = PowerOps::retained_on_reset(&combat.state, &combat.player, "energy", &host)?;
    let bonus = PowerOps::turn_bonus(&combat.state, &combat.player, "energy", &host)?;
    let energy = 6.min(carryover + combat.energy_per_turn + bonus);
    let mut next_actor = actor.clone();
    next_actor.energy = energy;
    next_actor.block = block;
    next_actor.hp_lost_this_turn = 0;

    combat.state.die = Die::default();
    combat.state.put_actor(&combat.player, next_actor.clone())?;
    let leftover_block = (actor.block - block).max(0);
    if leftover_block > 0 {
        combat
            .state
            .turn_stats
            .entry(combat.player.clone())
            .or_default()
            .leftover_block = leftover_block;
    }

    let mut reset = TraceEvent::new("turn_reset");
    reset.owner = Some(combat.player.clone());
    reset.before_actor = Some(Box::new(actor));
    reset.after_actor = Some(Box::new(next_actor));
    trace.push(reset);
    Ok(())
}

#[inline(never)]
fn start_turn_expire_after(combat: &mut Combat, trace: &mut Vec<TraceEvent>) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (mut state, after_reset) =
        PowerChangeOps::expire_after_turn_reset(state, &combat.player, &host)?;
    let mut zones = state.zones(&combat.player)?.clone();
    zones.draw_blocked = false;
    state.put_zones(&combat.player, zones)?;
    combat.state = state;
    trace.extend(after_reset);
    Ok(())
}

#[inline(never)]
fn start_turn_record_before_draw(combat: &mut Combat) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let ev = Event::count(EventType::TurnStartBeforeDraw, &combat.player, 1)?;
    combat.state = Reactions::record(state, &ev, &host)?;
    Ok(())
}

#[inline(never)]
fn advance_start_turn_reset(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    EnemyLayoutOps::validate_distinct_rows(&combat.state)?;
    start_turn_reset_reactions(combat)?;
    start_turn_expire_before(combat, trace)?;
    start_turn_actor_reset(combat, trace)?;
    start_turn_expire_after(combat, trace)?;
    start_turn_record_before_draw(combat)?;
    for track in combat.enemy_tracks.values_mut() {
        track.selection = None;
    }
    EnemyIntentOps::sync(combat)?;
    combat.turn += 1;
    crate::coupled_rng::set_combat_turn(combat.turn);
    combat.phase = CombatPhase::Draw;
    Ok(())
}

#[inline(never)]
fn advance_draw(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    combat.phase = CombatPhase::Roll;
    let draw_count = (combat.hand_size as i64)
        + PowerOps::turn_bonus(&combat.state, &combat.player, "count", &host)?;
    let draw = RuntimeRule::Ast(Rule::Effect(Effect {
        op: "draw".to_owned(),
        target: EffectTarget::Target(Target::Id(combat.player.clone())),
        amount: Quantity::literal("count", draw_count),
        source: None,
    }));
    run_mode(combat, &draw, true, trace, mode)
}

#[inline(never)]
fn advance_roll(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let effect = Effect {
        op: "roll_die".to_owned(),
        target: EffectTarget::Target(Target::Id(combat.player.clone())),
        amount: Quantity::literal("count", 6),
        source: None,
    };
    if mode == Mode::Preview {
        Ok(Some(Resolver::chance(&effect)))
    } else {
        advance_roll_execute(combat, &effect, trace)?;
        Ok(None)
    }
}

#[inline(never)]
fn roll_die_step(
    combat: &mut Combat,
    effect: &Effect,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (state, result) = Resolver::resolve(state, effect, Some(&combat.catalog), &host)?;
    combat.state = state;
    trace.push(result);
    Ok(())
}

#[inline(never)]
fn register_die_controls_step(combat: &mut Combat) -> Result<(), String> {
    let state = take_state(&mut combat.state);
    combat.state = PotionInventoryOps::register_die_controls(state, &combat.player)?;
    Ok(())
}

#[inline(never)]
fn advance_roll_execute(
    combat: &mut Combat,
    effect: &Effect,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    roll_die_step(combat, effect, trace)?;
    register_die_controls_step(combat)?;
    let phase = if DieControlOps::available(&combat.state, &host)?.is_empty() {
        CombatPhase::DieLock
    } else {
        CombatPhase::DieModify
    };
    combat.enemy_tracks = select_tracks(combat)?;
    EnemyIntentOps::sync(combat)?;
    combat.phase = phase;
    Ok(())
}

#[inline(never)]
fn commit_die_control_step(combat: &mut Combat, trace: &mut Vec<TraceEvent>) -> Result<(), String> {
    let state = take_state(&mut combat.state);
    let (state, control_trace) = DieControlOps::commit(state)?;
    combat.state = state;
    trace.extend(control_trace);
    Ok(())
}

#[inline(never)]
fn commit_potion_die_control_step(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let state = take_state(&mut combat.state);
    let (mut state, potion_trace) = PotionInventoryOps::commit_die_control(state, &combat.player)?;
    state.die = DieOps::lock(&state.die)?;
    combat.state = state;
    trace.extend(potion_trace);
    Ok(())
}

#[inline(never)]
fn advance_die_lock(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    commit_die_control_step(combat, trace)?;
    commit_potion_die_control_step(combat, trace)?;
    let face = combat.state.die.face;

    combat.enemy_tracks = select_tracks(combat)?;
    EnemyIntentOps::sync(combat)?;
    combat.pending_intents = combat.enemy_order.clone();
    combat.phase = CombatPhase::IntentEffects;

    let mut locked_tr = TraceEvent::new("die_locked");
    locked_tr.face = face;
    trace.push(locked_tr);
    Ok(None)
}

#[inline(never)]
fn advance_intent_effects(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    if combat.pending_intents.is_empty() {
        combat.phase = CombatPhase::StartWindow;
        Ok(None)
    } else {
        let id = combat.pending_intents.remove(0);
        if combat.state.actor(&id)?.hp == 0 {
            Ok(None)
        } else {
            let mv =
                EnemyPatternOps::move_for(&combat.enemy_rules[&id], &combat.enemy_tracks[&id])?;
            let rule = bind_rule_targets(
                &RuntimeRule::from((*mv.intent).clone()),
                &EnemyIntentOps::bindings(&id, &combat.player),
            )?;
            run_mode(combat, &rule, true, trace, mode)
        }
    }
}

#[inline(never)]
fn advance_start_window(combat: &mut Combat) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let face = combat
        .state
        .die
        .face
        .ok_or_else(|| "start_window requires die face".to_owned())?;
    let mut events = vec![
        Event::count(EventType::TurnStart, &combat.player, 1)?,
        Event::new(
            EventType::DieLocked,
            &combat.player,
            Quantity::literal("die_face", face),
            None,
            None,
        )?,
    ];
    if combat.turn == 1 {
        events.push(Event::count(EventType::CombatStart, &combat.player, 1)?);
    }
    let state = take_state(&mut combat.state);
    let state = Reactions::record_window(state, &events, &host)?;
    let phase = if PowerOps::facing_role(&state, &combat.player, "choose_player_row") {
        CombatPhase::Facing
    } else {
        CombatPhase::Play
    };
    combat.state = state;
    combat.phase = phase;
    Ok(None)
}

#[inline(never)]
fn advance_facing(combat: &mut Combat) -> Result<Option<BlockedEffect>, String> {
    let phase = if PowerOps::facing_role(&combat.state, &combat.player, "choose_player_row")
        && !facing_rows(combat)?.is_empty()
    {
        CombatPhase::ChooseFacing
    } else {
        CombatPhase::Play
    };
    combat.phase = phase;
    Ok(None)
}

#[inline(never)]
fn advance_discard(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let mut zones = combat.state.zones(&combat.player)?.clone();
    let mut excluded = Vec::new();
    for copy in &combat.end_protected {
        let card = combat.catalog.card_in_state(&combat.state, copy)?;
        if !(card.retain || zones.retain_grants.contains(copy)) {
            excluded.push(copy.clone());
        }
    }
    excluded.extend(ordinary_discards(combat)?);
    let mut retained: Vec<String> = zones
        .hand
        .iter()
        .filter(|c| !excluded.contains(c))
        .cloned()
        .collect();
    retained.sort();

    zones.retained = retained.clone();
    zones.retain_grants.clear();
    zones.free_grants.clear();
    zones.cost_discounts.clear();
    combat.state.put_zones(&combat.player, zones)?;

    if !retained.is_empty() {
        let mut tr = TraceEvent::new("retain");
        tr.cards = retained;
        trace.push(tr);
    }
    combat.phase = CombatPhase::EnemyReset;
    combat.end_protected.clear();
    combat.ethereal_reactions.clear();
    Ok(None)
}

#[inline(never)]
fn reset_single_enemy_expire_before(
    combat: &mut Combat,
    id: &str,
    reset_trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (s1, before_reset) = PowerChangeOps::expire_before_turn_start(state, id, &host)?;
    combat.state = s1;
    reset_trace.extend(before_reset);
    Ok(())
}

#[inline(never)]
fn reset_single_enemy_lose_block(
    combat: &mut Combat,
    id: &str,
    reset_trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let remaining = PowerOps::retained_on_reset(&combat.state, id, "block", &host)?;
    let amount = combat.state.actor(id)?.block - remaining;
    let lose_block = Effect {
        op: "lose_block".to_owned(),
        target: EffectTarget::Target(Target::Id(id.to_owned())),
        amount: Quantity::literal("block", amount),
        source: None,
    };
    let s1 = take_state(&mut combat.state);
    let (s2, result) = Resolver::resolve(s1, &lose_block, None, &host)?;
    combat.state = s2;
    reset_trace.push(result);
    Ok(())
}

#[inline(never)]
fn reset_single_enemy_after(
    combat: &mut Combat,
    id: &str,
    reset_trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let s2 = take_state(&mut combat.state);
    let (s3, after_reset) = PowerChangeOps::expire_after_turn_reset(s2, id, &host)?;
    combat.state = s3;
    reset_trace.extend(after_reset);
    Ok(())
}

#[inline(never)]
fn advance_enemy_reset(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    let mut reset_trace = Vec::new();
    for id in combat.enemy_order.clone() {
        reset_single_enemy_expire_before(combat, &id, &mut reset_trace)?;
        reset_single_enemy_lose_block(combat, &id, &mut reset_trace)?;
        reset_single_enemy_after(combat, &id, &mut reset_trace)?;
    }

    let mut acts_last_map = BTreeMap::new();
    for id in &combat.enemy_order {
        let mv = EnemyPatternOps::move_for(&combat.enemy_rules[id], &combat.enemy_tracks[id])?;
        acts_last_map.insert(id.clone(), mv.acts_last);
    }
    let remaining_enemies = combat
        .state
        .enemy_layout
        .action_order(&combat.enemy_order, |id| {
            acts_last_map.get(id).copied().unwrap_or(false)
        });

    combat.phase = CombatPhase::EnemyNext;
    combat.remaining_enemies = remaining_enemies;
    trace.extend(reset_trace);
    Ok(None)
}

#[inline(never)]
fn advance_enemy_next(combat: &mut Combat) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    if combat.remaining_enemies.is_empty() {
        combat.phase = CombatPhase::StartTurn;
        combat.acting_enemy = None;
        Ok(None)
    } else {
        let id = combat.remaining_enemies.remove(0);
        combat.acting_enemy = Some(id.clone());
        combat.phase = CombatPhase::EnemyBody;
        if combat.state.actor(&id)?.hp > 0 {
            let state = take_state(&mut combat.state);
            combat.state = Reactions::record(
                state,
                &Event::count(EventType::EnemyTurnStart, &id, 1)?,
                &host,
            )?;
        }
        Ok(None)
    }
}

#[inline(never)]
fn advance_enemy_body(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let id = combat
        .acting_enemy
        .as_ref()
        .ok_or_else(|| "missing acting_enemy".to_owned())?
        .clone();
    if combat.state.actor(&id)?.hp == 0 {
        combat.phase = CombatPhase::EnemyNext;
        Ok(None)
    } else {
        let mv = EnemyPatternOps::move_for(&combat.enemy_rules[&id], &combat.enemy_tracks[&id])?;
        let bindings = EnemyIntentOps::bindings(&id, &combat.player);
        let rule = bind_rule_targets(&RuntimeRule::from((*mv.body).clone()), &bindings)?;
        if let Some(status) = EnemyMoveOps::idle_status(mv, &combat.state, &bindings, &host)? {
            let mut tr = TraceEvent::new("enemy_idle");
            tr.owner = Some(id);
            tr.kind = Some(status.to_owned());
            trace.push(tr);
        }
        combat.phase = CombatPhase::EnemyAfter;
        run_mode(combat, &rule, true, trace, mode)
    }
}

#[inline(never)]
fn advance_enemy_after(combat: &mut Combat) -> Result<Option<BlockedEffect>, String> {
    let host = m2b_host();
    let id = combat
        .acting_enemy
        .as_ref()
        .ok_or_else(|| "missing acting_enemy".to_owned())?
        .clone();
    let track = EnemyPatternOps::advance(
        &combat.enemy_rules[&id],
        &combat.enemy_tracks[&id],
        &combat.state,
        &EnemyIntentOps::bindings(&id, &combat.player),
        &host,
    )?;
    combat.enemy_tracks.insert(id.clone(), track);
    EnemyIntentOps::sync(combat)?;
    if combat.state.actor(&id)?.hp > 0 {
        let state = take_state(&mut combat.state);
        combat.state = Reactions::record(
            state,
            &Event::count(EventType::EnemyTurnEnd, &id, 1)?,
            &host,
        )?;
    }
    combat.phase = CombatPhase::EnemyExpiry;
    Ok(None)
}

#[inline(never)]
fn expire_enemy_after_end_turn(
    combat: &mut Combat,
    id: &str,
    trace: &mut Vec<TraceEvent>,
) -> Result<(), String> {
    let host = m2b_host();
    let state = take_state(&mut combat.state);
    let (state, expiry) = PowerChangeOps::expire_after_end_turn(state, id, &host)?;
    combat.state = state;
    trace.extend(expiry);
    Ok(())
}

#[inline(never)]
fn tick_enemy_expiry(
    combat: &mut Combat,
    id: &str,
    trace: &mut Vec<TraceEvent>,
) -> Result<RuntimeRule, String> {
    let host = m2b_host();
    expire_enemy_after_end_turn(combat, id, trace)?;
    let state = take_state(&mut combat.state);
    let (state, effects, mut bodies) = PowerChangeOps::tick_enemy_action(state, id, &host)?;
    combat.state = state;
    bodies.reverse();
    trace.extend(effects);
    Ok(RuntimeRule::sequence(bodies))
}

#[inline(never)]
fn advance_enemy_expiry(
    combat: &mut Combat,
    trace: &mut Vec<TraceEvent>,
    mode: Mode,
) -> Result<Option<BlockedEffect>, String> {
    let id = combat
        .acting_enemy
        .as_ref()
        .ok_or_else(|| "missing acting_enemy".to_owned())?
        .clone();
    let rule = tick_enemy_expiry(combat, &id, trace)?;
    combat.phase = CombatPhase::EnemyNext;
    run_mode(combat, &rule, true, trace, mode)
}

#[inline(never)]
fn select_tracks(combat: &Combat) -> Result<BTreeMap<String, EnemyTrack>, String> {
    let mut tracks = BTreeMap::new();
    for (id, pattern) in &combat.enemy_rules {
        let track = combat
            .enemy_tracks
            .get(id)
            .ok_or_else(|| format!("missing enemy track for {id}"))?;
        tracks.insert(
            id.clone(),
            EnemyPatternOps::select(pattern, track, combat.state.die.face)?,
        );
    }
    Ok(tracks)
}

fn facing_rows(combat: &Combat) -> Result<Vec<usize>, String> {
    let layout = &combat.state.enemy_layout;
    let mut rows = Vec::new();
    if PowerOps::facing_role(&combat.state, &combat.player, "choose_player_row") {
        for (id, pattern) in &combat.enemy_rules {
            if pattern
                .script
                .iter()
                .chain(pattern.die_moves.iter())
                .any(|mv| mv.facing.is_some())
            {
                rows.push(layout.row(id)?);
            }
        }
    } else {
        for (id, _) in facing_moves(combat)? {
            rows.push(layout.row(&id)?);
        }
    }
    rows.sort_unstable();
    rows.dedup();
    Ok(rows)
}

fn facing_moves(combat: &Combat) -> Result<Vec<(String, EnemyMove)>, String> {
    let mut out = Vec::new();
    for id in &combat.enemy_order {
        if combat.state.actor(id)?.hp > 0 {
            let mv = EnemyPatternOps::move_for(&combat.enemy_rules[id], &combat.enemy_tracks[id])?;
            if mv.facing.is_some() {
                out.push((id.clone(), mv.clone()));
            }
        }
    }
    Ok(out)
}

fn discardable(combat: &Combat) -> Result<Vec<String>, String> {
    if PowerOps::skips_end_turn_discard(&combat.state, &combat.player) {
        Ok(Vec::new())
    } else {
        ordinary_discards(combat)
    }
}

fn ordinary_discards(combat: &Combat) -> Result<Vec<String>, String> {
    let zones = combat.state.zones(&combat.player)?;
    let mut out = Vec::new();
    for copy in &zones.hand {
        let card = combat.catalog.card_in_state(&combat.state, copy)?;
        if !(card.retain
            || combat.end_protected.contains(copy)
            || zones.retain_grants.contains(copy))
        {
            out.push(copy.clone());
        }
    }
    Ok(out)
}

#[inline(never)]
fn track_end_turn(
    combat: &mut Combat,
    source: TrackSource,
    old_pending_choice_ethereal: bool,
    old_ids: &BTreeSet<u64>,
    result: TransitionResult,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    if combat.phase != CombatPhase::Discard {
        return apply_transition_result(combat, result, trace);
    }

    let (mut state, effects, blocked_effect) = match result {
        TransitionResult::Ok { state, trace } => (state, trace, None),
        TransitionResult::Chance {
            state,
            trace,
            blocked_effect,
        } => (state, trace, Some(blocked_effect)),
    };

    let caused_by_source = match source {
        TrackSource::Reaction(id) => combat.ethereal_reactions.contains(&id),
        TrackSource::Choice => old_pending_choice_ethereal,
    };
    let caused = caused_by_source
        || effects
            .iter()
            .any(|t| t.op == "move_card" && t.reason.as_deref() == Some("ethereal"));

    if let Some(pc) = state.pending_choice.as_mut() {
        pc.ethereal = caused;
    }

    let new_ids: Vec<u64> = state
        .reactions
        .pending
        .iter()
        .filter(|r| !old_ids.contains(&r.id))
        .map(|r| r.id)
        .collect();

    let mut descendants: Vec<u64> = match source {
        TrackSource::Reaction(id) => combat
            .ethereal_reactions
            .iter()
            .copied()
            .filter(|&x| x != id)
            .collect(),
        TrackSource::Choice => combat.ethereal_reactions.clone(),
    };
    if caused {
        descendants.extend(new_ids);
    }
    descendants.sort_unstable();

    let mut protected = combat.end_protected.clone();
    for t in &effects {
        if t.op == "draw" && caused {
            for c in &t.cards {
                if !protected.contains(c) {
                    protected.push(c.clone());
                }
            }
        } else if t.op == "move_card" && t.from.as_deref() == Some("hand") {
            if let Some(copy) = &t.card {
                protected.retain(|c| c != copy);
            }
        }
    }
    let hand = &state.zones(&combat.player)?.hand;
    protected.retain(|c| hand.contains(c));
    protected.sort();

    combat.end_protected = protected;
    combat.ethereal_reactions = descendants;

    combat.state = state;
    if blocked_effect.is_some() {
        sync_summons_mut(combat)?;
    }
    trace.extend(effects);
    Ok(blocked_effect)
}

#[inline(never)]
fn apply_transition_result(
    combat: &mut Combat,
    result: TransitionResult,
    trace: &mut Vec<TraceEvent>,
) -> Result<Option<BlockedEffect>, String> {
    match result {
        TransitionResult::Ok {
            state,
            trace: results,
        } => {
            combat.state = state;
            trace.extend(results);
            Ok(None)
        }
        TransitionResult::Chance {
            state,
            trace: results,
            blocked_effect,
        } => {
            combat.state = state;
            sync_summons_mut(combat)?;
            trace.extend(results);
            Ok(Some(blocked_effect))
        }
    }
}

fn sync_summons_mut(combat: &mut Combat) -> Result<(), String> {
    let mut new_summons: Vec<(String, crate::types::SummonEntry)> = combat
        .state
        .summons
        .iter()
        .filter(|(id, _)| !combat.enemy_rules.contains_key(*id))
        .map(|(id, entry)| (id.clone(), entry.clone()))
        .collect();
    new_summons.sort_by_key(|(_, entry)| entry.index);

    let had_summons = !new_summons.is_empty();
    for (id, entry) in new_summons {
        let pattern = entry.definition.pattern.clone();
        let track = EnemyTrack::default();
        let track = if combat.state.die.face.is_some() {
            EnemyPatternOps::select(&pattern, &track, combat.state.die.face)?
        } else {
            track
        };

        let owner_pos = combat
            .enemy_order
            .iter()
            .position(|x| x == &entry.owner)
            .ok_or_else(|| format!("summon owner {} missing from enemy_order", entry.owner))?;
        let insert_pos = match entry.placement {
            SummonPlacement::Left => owner_pos,
            SummonPlacement::Right => {
                let mut pos = owner_pos + 1;
                while pos < combat.enemy_order.len() {
                    let other_id = &combat.enemy_order[pos];
                    if matches!(
                        combat.state.summons.get(other_id),
                        Some(other) if other.owner == entry.owner && other.placement == SummonPlacement::Right
                    ) {
                        pos += 1;
                    } else {
                        break;
                    }
                }
                pos
            }
        };
        combat.enemy_order.insert(insert_pos, id.clone());
        combat.enemy_rules.make_mut().insert(id.clone(), pattern);
        combat.enemy_tracks.insert(id, track);
    }

    let jumps_changed = sync_intent_jumps_mut(combat)?;
    let die_changed = sync_die_intents_mut(combat)?;
    if had_summons
        || jumps_changed
        || die_changed
        || combat.state.enemy_intents.len() != combat.enemy_tracks.len()
    {
        EnemyIntentOps::sync(combat)?;
    }
    Ok(())
}

fn sync_die_intents_mut(combat: &mut Combat) -> Result<bool, String> {
    let mut changed = false;
    if combat.state.die.locked {
        let face = combat.state.die.face;
        for (owner, pattern) in &combat.enemy_rules {
            let track = combat
                .enemy_tracks
                .get_mut(owner)
                .ok_or_else(|| format!("missing enemy track for {owner}"))?;
            let next = EnemyPatternOps::reselect_die(pattern, track, face)?;
            if next != *track {
                *track = next;
                changed = true;
            }
        }
    }
    Ok(changed)
}

fn sync_intent_jumps_mut(combat: &mut Combat) -> Result<bool, String> {
    let jumps = std::mem::take(&mut combat.state.enemy_jumps);
    if jumps.is_empty() {
        return Ok(false);
    }
    for (owner, index) in jumps {
        let pattern = combat
            .enemy_rules
            .get(&owner)
            .ok_or_else(|| format!("missing enemy rule for {owner}"))?;
        let mut track = combat
            .enemy_tracks
            .get(&owner)
            .cloned()
            .ok_or_else(|| format!("missing enemy track for {owner}"))?;
        track.forced_index = Some(index);
        EnemyPatternOps::validate_track(pattern, &track)?;
        if combat.state.die.face.is_some() {
            track = EnemyPatternOps::select(pattern, &track, combat.state.die.face)?;
        }
        combat.enemy_tracks.insert(owner, track);
    }
    Ok(true)
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::ast::{
        ChooseOption, Condition, DieControl, EnemyRecovery, HitTargets, Program, RunItemHandoff,
        StructTag, Summon,
    };
    use crate::catalog::{BoardGameCatalog, EnemyDefinition, Power};
    use crate::events::simple_trigger;
    use crate::state::Zones;
    use crate::types::{Action, Actor, ChooseEnemyTarget, EnemySelectionKind, EnemyTrackSelection};

    pub(crate) fn bg_catalog() -> &'static BoardGameCatalog {
        static BG: std::sync::OnceLock<BoardGameCatalog> = std::sync::OnceLock::new();
        BG.get_or_init(|| {
            BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
                .unwrap()
        })
    }

    pub(crate) fn catalog_play_combat(
        hand: &[&str],
        draw: &[&str],
        enemies: &[(&str, i64, usize)],
    ) -> Combat {
        let cards = hand.iter().chain(draw).map(|&key| &bg_catalog().cards[key]);
        let catalog = Catalog::new(
            cards.clone().cloned().collect(),
            cards
                .map(|card| (card.key.clone(), card.key.clone()))
                .collect(),
        )
        .unwrap();
        let mut player = Actor::new(ActorRole::Player, 40, 40).unwrap();
        player.energy = 3;
        let mut actors = BTreeMap::from([("p".to_owned(), player)]);
        let mut rules = BTreeMap::new();
        for &(id, hp, _) in enemies {
            actors.insert(id.to_owned(), Actor::new(ActorRole::Enemy, hp, hp).unwrap());
            rules.insert(id.to_owned(), fixed_pattern(attack_player_rule(1)));
        }
        let mut state = State::new(actors, 5).unwrap();
        for &(id, _, row) in enemies {
            state.enemy_layout.rows.insert(id.to_owned(), row);
        }
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };
        let mut zones = Zones::new();
        zones.hand = hand.iter().map(|&id| id.to_owned()).collect();
        zones.draw = draw.iter().map(|&id| id.to_owned()).collect();
        state.put_zones("p", zones).unwrap();
        Combat::new(
            state,
            catalog,
            "p".to_owned(),
            enemies.iter().map(|&(id, _, _)| id.to_owned()).collect(),
            rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap()
    }

    fn empty_power(key: &str) -> Power {
        Power {
            struct_tag: StructTag::default(),
            key: key.to_owned(),
            triggers: Vec::new(),
            max_stacks: None,
            card_rules: Vec::new(),
            card_bonuses: Vec::new(),
            hit_bonuses: Vec::new(),
            orb_modifiers: Vec::new(),
            card_block_bonus: None,
            active: None,
            hp_loss_cap: None,
            hp_floor: None,
            incoming_hit_cap: None,
            outgoing_damage_cap: None,
            incoming_hit_bonus: None,
            block_after_damage: None,
            reset_retention: Vec::new(),
            turn_bonuses: Vec::new(),
            blocked_gains: Vec::new(),
            skip_end_turn_discard: false,
            lethal_revival: None,
            stacking: "add".to_owned(),
            trigger_resolution: "scaled".to_owned(),
            duration: "combat".to_owned(),
            expiry: None,
            death_arrival: Vec::new(),
            enemy_recovery: None,
            regrowth: None,
            escape_gold_cost: None,
            attack_retaliation: None,
            facing_role: None,
            restriction: None,
        }
    }

    fn simple_move(body: Rule) -> EnemyMove {
        EnemyMove {
            struct_tag: StructTag::default(),
            body: Box::new(body),
            next_index: None,
            facing: None,
            sleep_until: None,
            faces: Vec::new(),
            intent: Box::new(Rule::empty_sequence()),
            branches: Vec::new(),
            acts_last: false,
        }
    }

    fn attack_player_rule(dmg: i64) -> Rule {
        Rule::Program(Program::Hits {
            source: Target::Binding("self".to_owned()),
            targets: HitTargets::Targets(vec![Target::Binding("target".to_owned())]),
            amounts: vec![Quantity::literal("damage", dmg)],
            count: Quantity::literal("count", 1),
            kind: "ordinary".to_owned(),
        })
    }

    fn fixed_pattern(body: Rule) -> EnemyPattern {
        EnemyPattern {
            struct_tag: StructTag::default(),
            script: vec![simple_move(body)],
            die_moves: Vec::new(),
            loop_start: Some(0),
            setup: Box::new(Rule::empty_sequence()),
        }
    }

    fn die_pattern() -> EnemyPattern {
        let m1 = EnemyMove {
            faces: vec![1, 2, 3],
            ..simple_move(attack_player_rule(2))
        };
        let m2 = EnemyMove {
            faces: vec![4, 5, 6],
            ..simple_move(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Binding("self".to_owned())),
                amount: Quantity::literal("block", 3),
                source: None,
            }))
        };
        EnemyPattern {
            struct_tag: StructTag::default(),
            script: Vec::new(),
            die_moves: vec![m1, m2],
            loop_start: None,
            setup: Box::new(Rule::empty_sequence()),
        }
    }

    fn basic_combat(seed: i64) -> Combat {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let defend = bg.cards["BGDefend_R"].clone();
        let mut copies = BTreeMap::new();
        for i in 1..=5 {
            copies.insert(format!("s{i}"), strike.key.clone());
            copies.insert(format!("d{i}"), defend.key.clone());
        }
        let catalog = Catalog::new(vec![strike, defend], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 40, 40).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 12, 12).unwrap(),
        );
        let mut state = State::new(actors, seed).unwrap();
        let mut zones = Zones::new();
        zones.draw = (1..=5)
            .flat_map(|i| vec![format!("s{i}"), format!("d{i}")])
            .collect();
        state.put_zones("p", zones).unwrap();

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), fixed_pattern(attack_player_rule(2)));

        Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned()],
            rules,
            CombatOptions::default(),
        )
        .unwrap()
    }

    #[test]
    fn search_defends_for_a_finisher_and_deals_immediate_damage_for_a_weak_draw() {
        use crate::model_observation::{CombatActionRef, StaticObservationCache};
        use crate::search::{run_search_direct, SearchConfig, SearchGuideOutput};

        let cache = StaticObservationCache::new();
        for (next_card, first_play, hp_remaining) in [
            ("BGStrike_R+", "BGDefend_R", 2),
            ("BGStrike_G", "BGStrike_R", 1),
        ] {
            let mut combat =
                catalog_play_combat(&["BGStrike_R", "BGDefend_R"], &[next_card], &[("e", 2, 0)]);
            let mut player = combat.state.actor("p").unwrap().clone();
            player.hp = 2;
            player.energy = 1;
            combat.state.put_actor("p", player).unwrap();
            combat.hand_size = 1;
            combat.energy_per_turn = 1;

            let mut pattern = fixed_pattern(attack_player_rule(1));
            pattern.script[0].next_index = Some(1);
            pattern.script.push(simple_move(attack_player_rule(2)));
            pattern.loop_start = Some(1);
            combat.enemy_tracks.insert(
                "e".to_owned(),
                EnemyPatternOps::select(&pattern, &Default::default(), Some(1)).unwrap(),
            );
            combat.enemy_rules =
                crate::types::SharedEnemyRules::new(BTreeMap::from([("e".to_owned(), pattern)]));
            EnemyIntentOps::sync(&mut combat).unwrap();

            // Two physical copies of the same next card, with no publicly ordered prefix.
            let mut zones = combat.state.zones("p").unwrap().clone();
            let card = combat.catalog.card(next_card).unwrap().clone();
            zones
                .draw
                .push(combat.catalog.instantiate(&mut combat.state, card).unwrap());
            zones.known_draw = zones.draw.clone();
            zones.known_draw.sort();
            combat.state.put_zones("p", zones).unwrap();
            assert!(combat.state.zones("p").unwrap().known_top.is_empty());

            let mut uniform_guide = |_: &Combat, actions: &[CombatActionRef], _: &[_]| {
                Ok(SearchGuideOutput {
                    policy: vec![1.0 / actions.len() as f64; actions.len()],
                    value: [0.0, 0.0],
                })
            };
            let result = run_search_direct(
                &combat,
                None,
                None,
                &mut crate::rng::Rng::new(99),
                &mut uniform_guide,
                &SearchConfig {
                    simulations: 96,
                    depth: 7,
                    dirichlet_noise: false,
                    ..Default::default()
                },
                &cache,
            )
            .unwrap();
            let action = crate::model_observation::engine_combat_action_with_cache(
                &combat,
                &result.action,
                &cache,
            )
            .unwrap();
            assert!(
                matches!(&action, CombatAction::Play(play) if play.copy == first_play),
                "{action:?}"
            );
            let (combat, _) = combat.step(&action).unwrap();
            let (combat, _) = combat.step(&CombatAction::EndTurn).unwrap();
            let discard = combat.legal_actions().unwrap();
            assert!(matches!(&discard[..], [CombatAction::Discard(_)]));
            let (combat, _) = combat.step(&discard[0]).unwrap();
            assert_eq!(combat.state.actor("p").unwrap().hp, hp_remaining);
            let lethal = combat
                .legal_actions()
                .unwrap()
                .into_iter()
                .find(|action| matches!(action, CombatAction::Play(_)))
                .unwrap();
            let (won, _) = combat.step(&lethal).unwrap();
            assert_eq!(won.phase, CombatPhase::Won);
        }
    }

    #[test]
    fn combat_new_validate_and_start_reaches_play_and_previews_shuffle() {
        let combat = basic_combat(42);
        assert_eq!(combat.phase, CombatPhase::Setup);
        assert_eq!(combat.turn, 0);
        assert_eq!(combat.decision_window(), DecisionWindow::Closed);
        assert!(combat.legal_actions().unwrap().is_empty());

        // Preview from Setup before shuffle exposes shuffle chance
        let mut preview_combat = combat.clone();
        let mut preview_trace = Vec::new();
        let preview =
            settle_mut(&mut preview_combat, &mut preview_trace, Mode::Preview, None).unwrap();
        assert!(matches!(
            preview,
            Some(BlockedEffect { ref op, .. }) if op == "shuffle"
        ));

        let (started, trace) = combat.start().unwrap();
        assert_eq!(started.phase, CombatPhase::Play);
        assert_eq!(started.turn, 1);
        assert!(started.state.die.locked);
        assert!(started.state.die.face.is_some());
        assert_eq!(started.state.zones("p").unwrap().hand.len(), 5);
        assert!(trace.iter().any(|t| t.op == "combat_setup"));
        assert!(trace.iter().any(|t| t.op == "turn_reset"));
        assert!(trace.iter().any(|t| t.op == "die_locked"));
        assert_eq!(started.decision_window(), DecisionWindow::Play);

        let legal = started.legal_actions().unwrap();
        assert_eq!(legal.last(), Some(&CombatAction::EndTurn));
        started.validate().unwrap();
    }

    #[test]
    fn combat_validate_rejects_broken_invariants() {
        let mut bad = basic_combat(1);
        bad.hand_size = 0;
        assert!(bad.validate().is_err());

        let mut bad_e = basic_combat(1);
        bad_e.energy_per_turn = 7;
        assert!(bad_e.validate().is_err());

        let mut bad_phase = basic_combat(1);
        bad_phase.phase = CombatPhase::Play;
        assert!(bad_phase.validate().is_err());

        let mut bad_die_mod = basic_combat(1);
        bad_die_mod.turn = 1;
        bad_die_mod
            .state
            .combat_stats
            .get_mut("p")
            .unwrap()
            .rounds_started = 1;
        bad_die_mod.phase = CombatPhase::DieModify;
        assert!(bad_die_mod.validate().is_err());
    }

    #[test]
    fn die_modify_select_adjust_reroll_and_potion_commit() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        for i in 1..=5 {
            copies.insert(format!("s{i}"), strike.key.clone());
        }
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 40, 40).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 12, 12).unwrap(),
        );
        let mut state = State::new(actors, 7).unwrap();
        let mut zones = Zones::new();
        zones.draw = (1..=5).map(|i| format!("s{i}")).collect();
        state.put_zones("p", zones).unwrap();

        // Give player BGTheDieRelic (adjust) + BGGamblersBrew-like die control potion (reroll)
        let mut die_potion = bg.potions["BGGamblersBrew"].clone();
        die_potion.die_control = Some(DieControl {
            struct_tag: StructTag::default(),
            mode: "reroll".to_owned(),
            delta: 0,
            max_uses: 1,
            condition: Condition::always(),
        });
        state = PotionInventoryOps::put(
            state,
            "p",
            crate::types::PotionInventory::new(vec![die_potion], 3).unwrap(),
        )
        .unwrap();

        let relic = Relic {
            struct_tag: StructTag::default(),
            key: "TestDieControl".to_owned(),
            abilities: empty_power("TestDieControl"),
            die_control: Some(DieControl {
                struct_tag: StructTag::default(),
                mode: "adjust".to_owned(),
                delta: 1,
                max_uses: 1,
                condition: Condition::always(),
            }),
            orb_board: None,
            stored_resource: None,
            price: None,
            charges: None,
            consume_on: None,
            payment: false,
            run_hooks: Vec::new(),
            inventory_marker: false,
        };

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), die_pattern());

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned()],
            rules,
            CombatOptions {
                relics: vec![relic],
                ..CombatOptions::default()
            },
        )
        .unwrap();

        let (c, _) = combat.start().unwrap();
        assert_eq!(c.phase, CombatPhase::DieModify);
        assert_eq!(c.decision_window(), DecisionWindow::DieModify);
        let initial_face = c.state.die.face.unwrap();
        let legal = c.legal_actions().unwrap();
        assert!(legal.contains(&CombatAction::LockDie));

        // Preview reroll exposes roll_die chance AND keeps enemy_tracks updated
        let reroll_action = CombatAction::DieControl {
            id: "@potion-die/0".to_owned(),
            choice: None,
        };
        let preview = c.clone().preview_transition(&reroll_action).unwrap();
        assert!(matches!(
            preview,
            CombatTransition::RequiresChance {
                blocked_effect: BlockedEffect { ref op, .. },
                ..
            } if op == "roll_die"
        ));

        // Use adjust relic tentatively
        let adjust_action = CombatAction::DieControl {
            id: "@relic/VGVzdERpZUNvbnRyb2w".to_owned(),
            choice: None,
        };
        let (c, _) = c.step(&adjust_action).unwrap();
        assert_eq!(c.state.die.face, Some((initial_face % 6) + 1));
        assert!(c.state.die.pending.is_some());
        let expected_track = EnemyPatternOps::select(
            &c.enemy_rules["e1"],
            &EnemyTrack::default(),
            c.state.die.face,
        )
        .unwrap();
        assert_eq!(c.enemy_tracks["e1"], expected_track);

        // Lock die commits tentative control and cleans up potion die controls
        let (c, tr) = c.step(&CombatAction::LockDie).unwrap();
        assert_eq!(c.phase, CombatPhase::Play);
        assert!(c.state.die.locked);
        assert!(tr.iter().any(|t| t.op == "die_control_committed"));
        assert!(tr.iter().any(|t| t.op == "die_locked"));
    }

    #[test]
    fn choose_facing_and_distinct_enemy_rows() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        for i in 1..=5 {
            copies.insert(format!("s{i}"), strike.key.clone());
        }
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 40, 40).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 12, 12).unwrap(),
        );
        actors.insert(
            "e2".to_owned(),
            Actor::new(ActorRole::Enemy, 12, 12).unwrap(),
        );
        let mut state = State::new(actors, 5).unwrap();
        let mut z = Zones::new();
        z.draw = (1..=5).map(|i| format!("s{i}")).collect();
        state.put_zones("p", z).unwrap();
        state.enemy_layout.rows.insert("e1".to_owned(), 0);
        state.enemy_layout.rows.insert("e2".to_owned(), 1);

        let mut choose_row = empty_power("choose_row");
        choose_row.facing_role = Some("choose_player_row".to_owned());
        let mut distinct = empty_power("distinct_rows");
        distinct.facing_role = Some("distinct_enemy_rows".to_owned());

        let (next, _) = PowerChangeOps::resolve(
            state,
            &crate::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("p".to_owned()),
                power: Box::new(choose_row),
                amount: Quantity::literal("count", 1),
            },
            &m2b_host(),
        )
        .unwrap();
        let (state, _) = PowerChangeOps::resolve(
            next,
            &crate::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("e1".to_owned()),
                power: Box::new(distinct),
                amount: Quantity::literal("count", 1),
            },
            &m2b_host(),
        )
        .unwrap();

        let mut mv1 = simple_move(attack_player_rule(2));
        mv1.facing = Some(Box::new(Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(Target::Binding("self".to_owned())),
            amount: Quantity::literal("block", 4),
            source: None,
        })));
        let mv2 = simple_move(attack_player_rule(3));

        let mut rules = BTreeMap::new();
        rules.insert(
            "e1".to_owned(),
            EnemyPattern {
                struct_tag: StructTag::default(),
                script: vec![mv1],
                die_moves: Vec::new(),
                loop_start: Some(0),
                setup: Box::new(Rule::empty_sequence()),
            },
        );
        rules.insert(
            "e2".to_owned(),
            EnemyPattern {
                struct_tag: StructTag::default(),
                script: vec![mv2],
                die_moves: Vec::new(),
                loop_start: Some(0),
                setup: Box::new(Rule::empty_sequence()),
            },
        );

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned(), "e2".to_owned()],
            rules,
            CombatOptions::default(),
        )
        .unwrap();

        let (c, _) = combat.start().unwrap();
        assert_eq!(c.phase, CombatPhase::ChooseFacing);
        assert_eq!(c.decision_window(), DecisionWindow::ChooseFacing);
        assert_eq!(c.legal_actions().unwrap(), vec![CombatAction::FaceRow(0)]);

        let (c, _) = c.step(&CombatAction::FaceRow(0)).unwrap();
        assert_eq!(c.phase, CombatPhase::Play);
        assert_eq!(c.state.enemy_layout.player_rows.get("p"), Some(&0));
        assert_eq!(c.state.actor("e1").unwrap().block, 4);
    }

    #[test]
    fn discard_ethereal_reaction_protects_drawn_card_and_end_turn_advances_round() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let dazed = bg.cards["BGDazed"].clone();
        let defend = bg.cards["BGDefend_R"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        copies.insert("dz1".to_owned(), dazed.key.clone());
        copies.insert("d1".to_owned(), defend.key.clone());
        copies.insert("s2".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike, dazed, defend], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 40, 40).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut state = State::new(actors, 9).unwrap();
        let mut z = Zones::new();
        z.hand = vec!["s1".to_owned(), "dz1".to_owned()];
        z.draw = vec!["s2".to_owned(), "d1".to_owned()];
        z.known_top = vec!["d1".to_owned()];
        state.put_zones("p", z).unwrap();

        // Trigger on CardExhausted that draws 1 card (simulating Dark Embrace during Discard)
        let draw_trig = simple_trigger(
            EventType::CardExhausted,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "draw".to_owned(),
                target: EffectTarget::Target(Target::Id("p".to_owned())),
                amount: Quantity::literal("count", 1),
                source: None,
            })),
            Some(Target::Id("p".to_owned())),
            None,
        );
        state = Reactions::register(state, "dark_embrace".to_owned(), draw_trig).unwrap();
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), fixed_pattern(attack_player_rule(3)));

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned()],
            rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                hand_size: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap();

        // End turn queues card_turn_end ethereal reaction for dz1
        let (c, _) = combat.step(&CombatAction::EndTurn).unwrap();
        assert_eq!(c.phase, CombatPhase::Discard);
        assert_eq!(c.decision_window(), DecisionWindow::Reaction);
        let reactions = c.legal_actions().unwrap();
        assert_eq!(reactions.len(), 1);

        // Resolve ethereal move -> exhausts dz1 and triggers dark_embrace reaction
        let (c, _) = c.step(&reactions[0]).unwrap();
        assert_eq!(c.phase, CombatPhase::Discard);
        assert_eq!(c.decision_window(), DecisionWindow::Reaction);
        assert_eq!(c.ethereal_reactions.len(), 1);

        // Resolve dark_embrace -> draws d1, which becomes end_protected!
        let rx2 = c.legal_actions().unwrap();
        let (c, _) = c.step(&rx2[0]).unwrap();
        assert_eq!(c.phase, CombatPhase::Discard);
        assert_eq!(c.decision_window(), DecisionWindow::Discard);
        assert_eq!(c.end_protected, vec!["d1".to_owned()]);
        // Only s1 is discardable (d1 is protected from discard)
        assert_eq!(
            c.legal_actions().unwrap(),
            vec![CombatAction::Discard("s1".to_owned())]
        );

        // Discard s1 -> advances through EnemyReset -> EnemyNext -> EnemyBody (3 dmg) -> StartTurn -> Draw -> Roll -> Play
        let (c, tr) = c.step(&CombatAction::Discard("s1".to_owned())).unwrap();
        assert_eq!(c.phase, CombatPhase::Play);
        assert_eq!(c.turn, 2);
        assert_eq!(c.state.actor("p").unwrap().hp, 37);
        assert!(tr.iter().any(|t| t.op == "turn_reset"));
        assert!(c.state.zones("p").unwrap().hand.contains(&"d1".to_owned()));
    }

    #[test]
    fn combat_end_reaction_and_won_potion_reward_flow() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 40).unwrap(),
        );
        actors.insert("e1".to_owned(), Actor::new(ActorRole::Enemy, 1, 1).unwrap());
        let mut state = State::new(actors, 3).unwrap();
        let mut z = Zones::new();
        z.hand = vec!["s1".to_owned()];
        state.put_zones("p", z).unwrap();
        state.actor_mut("p").unwrap().energy = 1;
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };

        // Add combat_end trigger with ChooseOption (heal 2 vs gain 1 gold)
        let trig = simple_trigger(
            EventType::CombatEnd,
            RuntimeRule::Ast(Rule::ChooseOption(ChooseOption {
                owner: Target::Id("p".to_owned()),
                options: vec![
                    Rule::Effect(Effect {
                        op: "heal".to_owned(),
                        target: EffectTarget::Target(Target::Id("p".to_owned())),
                        amount: Quantity::literal("hp", 2),
                        source: None,
                    }),
                    Rule::Effect(Effect {
                        op: "gain_gold".to_owned(),
                        target: EffectTarget::Target(Target::Id("p".to_owned())),
                        amount: Quantity::literal("gold", 1),
                        source: None,
                    }),
                ],
            })),
            Some(Target::Id("p".to_owned())),
            None,
        );
        state = Reactions::register(state, "post_combat".to_owned(), trig).unwrap();

        let mut potion = bg.potions["BGBloodPotion"].clone();
        potion.outside_combat = true;
        state = PotionInventoryOps::put(
            state,
            "p",
            crate::types::PotionInventory::new(vec![potion], 3).unwrap(),
        )
        .unwrap();

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), fixed_pattern(attack_player_rule(1)));

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned()],
            rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap();

        // Play strike -> kills e1 -> enters CombatEnd with pending reaction
        let play_s1 =
            CombatAction::Play(Action::play_card("s1", Some("e1".to_owned()), None).unwrap());
        let (c, tr) = combat.step(&play_s1).unwrap();
        assert_eq!(c.phase, CombatPhase::CombatEnd);
        assert!(tr.iter().any(|t| t.op == "combat_end"));
        assert_eq!(c.decision_window(), DecisionWindow::Reaction);

        let rx = c.legal_actions().unwrap();
        let prev = c.clone().preview_transition(&rx[0]).unwrap();
        assert!(matches!(prev, CombatTransition::RequiresChoice { .. }));

        let (c, _) = c.step(&rx[0]).unwrap();
        assert_eq!(c.decision_window(), DecisionWindow::Choice);
        let (c, _) = c.step(&CombatAction::ChooseOption(0)).unwrap();
        assert_eq!(c.phase, CombatPhase::Won);
        assert_eq!(c.state.actor("p").unwrap().hp, 32);
        assert_eq!(c.decision_window(), DecisionWindow::Won);
        assert_eq!(c.legal_actions().unwrap(), vec![CombatAction::UsePotion(0)]);
    }

    #[test]
    fn enemy_turn_start_reaction_killing_acting_enemy_skips_enemy_body() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert("e1".to_owned(), Actor::new(ActorRole::Enemy, 5, 5).unwrap());
        let mut state = State::new(actors, 2).unwrap();
        let mut z = Zones::new();
        z.draw = vec!["s1".to_owned()];
        z.known_top = vec!["s1".to_owned()];
        state.put_zones("p", z).unwrap();
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };

        let kill_trig = simple_trigger(
            EventType::EnemyTurnStart,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "damage".to_owned(),
                target: EffectTarget::Target(Target::Event("actor".to_owned())),
                amount: Quantity::literal("damage", 5),
                source: None,
            })),
            None,
            None,
        );
        state = Reactions::register(state, "mercury".to_owned(), kill_trig).unwrap();

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), fixed_pattern(attack_player_rule(9)));

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned()],
            rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                hand_size: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap();

        let (c, _) = combat.step(&CombatAction::EndTurn).unwrap();
        assert_eq!(c.phase, CombatPhase::EnemyBody);
        assert_eq!(c.acting_enemy.as_deref(), Some("e1"));
        assert_eq!(c.decision_window(), DecisionWindow::Reaction);
        let rx = c.legal_actions().unwrap();
        let (c, _) = c.step(&rx[0]).unwrap();
        assert_eq!(c.phase, CombatPhase::Won);
        assert_eq!(c.state.actor("p").unwrap().hp, 30);
    }

    #[test]
    fn regrowth_summons_and_recovery_jumps_integrate_in_combat_loop() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 40, 40).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 10, 10).unwrap(),
        );
        actors.insert(
            "e2".to_owned(),
            Actor::new(ActorRole::Enemy, 10, 10).unwrap(),
        );
        let mut state = State::new(actors, 11).unwrap();
        let mut z = Zones::new();
        z.draw = vec!["s1".to_owned()];
        z.known_top = vec!["s1".to_owned()];
        state.put_zones("p", z).unwrap();
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };

        // Give e1 regrowth power and simulate e1 defeated & regrowing while e2 is alive
        let mut reg_power = empty_power("regrowth");
        reg_power.regrowth = Some(crate::ast::EnemyRegrowth {
            struct_tag: StructTag::default(),
            group: "darklings".to_owned(),
            hp: Quantity::literal("hp", 5),
        });
        let (s1, _) = PowerChangeOps::resolve(
            state,
            &crate::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("e2".to_owned()),
                power: Box::new(reg_power.clone()),
                amount: Quantity::literal("count", 1),
            },
            &m2b_host(),
        )
        .unwrap();
        let mut state = s1;
        state.actor_mut("e1").unwrap().hp = 0;
        state.regrowing.insert("e1".to_owned(), reg_power);

        // Give e2 a summon move on turn 1 and recovery on e2
        let mut rec_power = empty_power("rec");
        rec_power.enemy_recovery = Some(EnemyRecovery {
            struct_tag: StructTag::default(),
            heal: Quantity::literal("hp", 6),
            strength: None,
            clear: Vec::new(),
            next_index: Some(1),
        });
        let (s2, _) = PowerChangeOps::resolve(
            state,
            &crate::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("e2".to_owned()),
                power: Box::new(rec_power),
                amount: Quantity::literal("count", 1),
            },
            &m2b_host(),
        )
        .unwrap();
        state = s2;

        let minion = EnemyDefinition {
            struct_tag: StructTag::default(),
            key: "Minion".to_owned(),
            hp: 4,
            pattern: fixed_pattern(attack_player_rule(1)),
            traits: Vec::new(),
        };
        let summon_rule = Rule::Summon(Summon {
            owner: Target::Binding("self".to_owned()),
            roster: vec![minion],
            count: Quantity::literal("count", 1),
            limit: None,
            group: None,
            placement: "left".to_owned(),
            pool: None,
            inherit_boss: false,
            hidden_roster: false,
            on_arrival: None,
        });

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), fixed_pattern(attack_player_rule(2)));
        rules.insert(
            "e2".to_owned(),
            EnemyPattern {
                struct_tag: StructTag::default(),
                script: vec![simple_move(summon_rule), simple_move(attack_player_rule(2))],
                die_moves: Vec::new(),
                loop_start: Some(0),
                setup: Box::new(Rule::empty_sequence()),
            },
        );

        let mut tracks = BTreeMap::new();
        tracks.insert(
            "e1".to_owned(),
            EnemyTrack {
                turns_taken: 2,
                forced_index: None,
                selection: Some(EnemyTrackSelection {
                    kind: EnemySelectionKind::Script,
                    index: 0,
                }),
            },
        );
        tracks.insert(
            "e2".to_owned(),
            EnemyTrack {
                turns_taken: 0,
                forced_index: None,
                selection: Some(EnemyTrackSelection {
                    kind: EnemySelectionKind::Script,
                    index: 0,
                }),
            },
        );

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned(), "e2".to_owned()],
            rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                hand_size: Some(1),
                enemy_tracks: Some(tracks),
                ..CombatOptions::default()
            },
        )
        .unwrap();

        // End turn -> e2 summons @summon/1 to its left, then StartTurn regrows e1 (resetting ONLY e1's turns_taken to 0!)
        let (c, tr) = combat.step(&CombatAction::EndTurn).unwrap();
        assert_eq!(c.turn, 2);
        assert_eq!(c.state.actor("e1").unwrap().hp, 5);
        assert_eq!(c.enemy_tracks["e1"].turns_taken, 0);
        assert_eq!(c.enemy_tracks["e2"].turns_taken, 1);
        assert_eq!(c.enemy_order, vec!["e1", "@summon/1", "e2"]);
        assert!(tr.iter().any(|t| t.op == "enemy_regrown"));
        assert!(tr.iter().any(|t| t.op == "summon_enemy"));
    }

    #[test]
    fn feed_grants_strength_and_exhausts_on_direct_summon_defeat() {
        let feed = bg_catalog().cards["BGFeed"].clone();
        let catalog = Catalog::new(
            vec![feed.clone()],
            BTreeMap::from([("feed".to_owned(), feed.key)]),
        )
        .unwrap();
        let mut state = State::new(
            BTreeMap::from([
                (
                    "p".to_owned(),
                    Actor::new(ActorRole::Player, 40, 40).unwrap(),
                ),
                (
                    "summoner".to_owned(),
                    Actor::new(ActorRole::Enemy, 12, 12).unwrap(),
                ),
            ]),
            5,
        )
        .unwrap();
        let mut zones = Zones::new();
        zones.draw.push("feed".to_owned());
        state.put_zones("p", zones).unwrap();

        let mut summoner = fixed_pattern(attack_player_rule(1));
        summoner.setup = Box::new(Rule::Summon(Summon {
            owner: Target::Binding("self".to_owned()),
            roster: vec![EnemyDefinition {
                struct_tag: StructTag::default(),
                key: "Minion".to_owned(),
                hp: 3,
                pattern: fixed_pattern(attack_player_rule(1)),
                traits: Vec::new(),
            }],
            count: Quantity::literal("count", 1),
            limit: None,
            group: None,
            placement: "left".to_owned(),
            pool: None,
            inherit_boss: false,
            hidden_roster: false,
            on_arrival: None,
        }));
        let (combat, _) = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["summoner".to_owned()],
            BTreeMap::from([("summoner".to_owned(), summoner)]),
            CombatOptions::default(),
        )
        .unwrap()
        .start()
        .unwrap();

        assert_eq!(combat.state.summons.len(), 1);
        let summon = combat.state.summons.keys().next().unwrap().clone();
        let play =
            CombatAction::Play(Action::play_card("feed", Some(summon.clone()), None).unwrap());
        assert!(combat.legal_actions().unwrap().contains(&play));
        let (after, _) = combat.step(&play).unwrap();
        assert_eq!(after.state.actor(&summon).unwrap().hp, 0);
        assert_eq!(after.state.actor("summoner").unwrap().hp, 12);
        assert_eq!(after.state.actor("p").unwrap().strength, 1);
        assert_eq!(after.state.zones("p").unwrap().exhaust, ["feed"]);
    }

    #[test]
    fn grand_finale_requires_empty_draw_and_hits_chosen_row_and_boss() {
        let copies = BTreeMap::from([
            ("finale".to_owned(), "BGGrandFinale".to_owned()),
            ("backflip".to_owned(), "BGBackflip".to_owned()),
            ("strike1".to_owned(), "BGStrike_G".to_owned()),
            ("strike2".to_owned(), "BGStrike_G".to_owned()),
        ]);
        let cards = ["BGGrandFinale", "BGBackflip", "BGStrike_G"]
            .map(|key| bg_catalog().cards[key].clone());
        let catalog = Catalog::new(cards.to_vec(), copies).unwrap();

        let enemy_order = ["other", "chosen", "neighbor", "boss"].map(str::to_owned);
        let mut actors = BTreeMap::new();
        let mut rules = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 40, 40).unwrap(),
        );
        for id in &enemy_order {
            actors.insert(id.clone(), Actor::new(ActorRole::Enemy, 20, 20).unwrap());
            rules.insert(id.clone(), fixed_pattern(attack_player_rule(1)));
        }
        let mut state = State::new(actors, 5).unwrap();
        state.enemy_layout.rows.insert("chosen".to_owned(), 1);
        state.enemy_layout.rows.insert("neighbor".to_owned(), 1);
        state.enemy_layout.bosses.push("boss".to_owned());
        state.actor_mut("p").unwrap().energy = 1;
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };
        let mut zones = Zones::new();
        zones.hand = vec!["finale".to_owned(), "backflip".to_owned()];
        zones.draw = vec!["strike1".to_owned(), "strike2".to_owned()];
        state.put_zones("p", zones).unwrap();
        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            enemy_order.to_vec(),
            rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap();

        let finale = CombatAction::Play(Action::play_card("finale", None, None).unwrap());
        assert!(!combat.legal_actions().unwrap().contains(&finale));

        let backflip = CombatAction::Play(Action::play_card("backflip", None, None).unwrap());
        let (combat, _) = combat.step(&backflip).unwrap();
        assert!(combat.state.zones("p").unwrap().draw.is_empty());
        assert_eq!(combat.state.zones("p").unwrap().discard, ["backflip"]);
        assert_eq!(combat.state.actor("p").unwrap().energy, 0);
        assert!(combat.legal_actions().unwrap().contains(&finale));

        let (combat, _) = combat.step(&finale).unwrap();
        let choose_row =
            CombatAction::ChooseEnemy(crate::types::ChooseEnemyTarget::Single("chosen".to_owned()));
        assert!(combat.legal_actions().unwrap().contains(&choose_row));
        let (after, _) = combat.step(&choose_row).unwrap();
        assert_eq!(after.state.actor("chosen").unwrap().hp, 10);
        assert_eq!(after.state.actor("neighbor").unwrap().hp, 10);
        assert_eq!(after.state.actor("boss").unwrap().hp, 10);
        assert_eq!(after.state.actor("other").unwrap().hp, 20);
    }

    #[test]
    fn burst_corpse_explosion_attaches_once_and_detonates_on_poison_defeat() {
        let corpse = "BGCorpseExplosion";
        let mut combat = catalog_play_combat(
            &["BGBurst", corpse],
            &["BGStrike_G"],
            &[("marked", 4, 0), ("neighbor", 20, 0), ("other", 20, 1)],
        );
        // Leave both played cards in discard when the next turn draws.
        combat.hand_size = 1;

        let burst = CombatAction::Play(Action::play_card("BGBurst", None, None).unwrap());
        let (combat, _) = combat.step(&burst).unwrap();
        let explosion =
            CombatAction::Play(Action::play_card(corpse, Some("marked".to_owned()), None).unwrap());
        let (combat, _) = combat.step(&explosion).unwrap();
        let copy_target = CombatAction::ChooseEnemy(ChooseEnemyTarget::Single("marked".to_owned()));
        let (combat, _) = combat.step(&copy_target).unwrap();

        let zones = combat.state.zones("p").unwrap();
        assert_eq!(combat.state.poison.get("marked"), Some(&4));
        assert_eq!(combat.state.actor("marked").unwrap().hp, 4);
        assert_eq!(combat.state.card_attachments.len(), 1);
        assert_eq!(combat.state.card_attachments[corpse].target, "marked");
        assert_eq!(zones.attached, [corpse]);
        assert_eq!(zones.discard, ["BGBurst"]);

        let (combat, _) = combat.step(&CombatAction::EndTurn).unwrap();
        let actions = combat.legal_actions().unwrap();
        let [poison @ CombatAction::Reaction(_)] = actions.as_slice() else {
            panic!("expected the end-of-turn Poison reaction, got {actions:?}");
        };
        let (combat, _) = combat.step(poison).unwrap();
        assert_eq!(combat.state.actor("marked").unwrap().hp, 0);
        assert_eq!(combat.state.zones("p").unwrap().attached, [corpse]);
        assert_eq!(combat.state.actor("neighbor").unwrap().hp, 20);

        let actions = combat.legal_actions().unwrap();
        let [detonation @ CombatAction::Reaction(_)] = actions.as_slice() else {
            panic!("expected one detonation reaction, got {actions:?}");
        };
        let (after, _) = combat.step(detonation).unwrap();
        assert_eq!(after.state.actor("marked").unwrap().hp, 0);
        assert_eq!(after.state.actor("neighbor").unwrap().hp, 14);
        assert_eq!(after.state.actor("other").unwrap().hp, 20);
        assert!(after.state.card_attachments.is_empty());
        let zones = after.state.zones("p").unwrap();
        assert!(zones.attached.is_empty());
        assert_eq!(zones.discard, ["BGBurst", corpse]);
    }

    #[test]
    fn omniscience_resolves_both_scry_choices_before_exhaust_and_shuffle() {
        let parent = "BGOmniscience";
        let child = "BGThirdEye";
        let discard = "BGStrike_W";
        let combat = catalog_play_combat(
            &[parent],
            &[child, discard, "BGDefend_W", "BGCrescendo"],
            &[("enemy", 20, 0)],
        );
        let initial_rng = combat.state.rng;
        let play = CombatAction::Play(Action::play_card(parent, None, None).unwrap());
        let (combat, _) = combat.step(&play).unwrap();
        let search = CombatAction::ChooseCards(vec![child.to_owned()]);
        let (combat, _) = combat.step(&search).unwrap();
        assert_eq!(combat.state.actor("p").unwrap().block, 2);

        let first_scry = CombatAction::ChooseScryDiscards(vec![discard.to_owned()]);
        let (combat, _) = combat.step(&first_scry).unwrap();
        let zones = combat.state.zones("p").unwrap();
        assert_eq!(zones.discard, [discard]);
        assert_eq!(zones.known_top, ["BGCrescendo", "BGDefend_W"]);
        assert!(zones.playing.iter().any(|card| card == parent));
        assert!(zones.playing.iter().any(|card| card == child));
        assert!(zones.exhaust.is_empty());
        assert_eq!(combat.state.actor("p").unwrap().block, 4);
        assert_eq!(combat.state.rng, initial_rng);

        let second_scry = CombatAction::ChooseScryDiscards(vec![]);
        let (after, trace) = combat.step(&second_scry).unwrap();
        let cleanup: Vec<_> = trace
            .iter()
            .filter(|event| matches!(event.op.as_str(), "card_cleanup" | "shuffle_draw_pile"))
            .map(|event| (event.op.as_str(), event.card.as_deref()))
            .collect();
        assert_eq!(
            cleanup,
            [
                ("card_cleanup", Some(child)),
                ("shuffle_draw_pile", None),
                ("card_cleanup", Some(parent)),
            ]
        );
        let zones = after.state.zones("p").unwrap();
        assert_eq!(zones.exhaust, [child, parent]);
        assert!(zones.playing.is_empty());
        assert_eq!(after.state.actor("p").unwrap().energy, 0);
    }

    #[test]
    fn time_eater_replaces_card_allowance_and_exempts_shivs() {
        let card_keys = [
            "BGBladeDance",
            "BGDeflect",
            "BGNeutralize",
            "BGBackstab",
            "BGDefend_G",
            "BGStrike_G",
        ];
        let catalog = Catalog::new(
            card_keys
                .iter()
                .map(|key| bg_catalog().cards[*key].clone())
                .collect(),
            card_keys
                .iter()
                .map(|&key| (key.to_owned(), key.to_owned()))
                .collect(),
        )
        .unwrap();
        let eater = &bg_catalog().monsters["BGTimeEater"];
        let mut state = State::new(
            BTreeMap::from([
                (
                    "p".to_owned(),
                    Actor::new(ActorRole::Player, 40, 40).unwrap(),
                ),
                (
                    "boss".to_owned(),
                    Actor::new(ActorRole::Enemy, eater.hp, eater.hp).unwrap(),
                ),
            ]),
            5,
        )
        .unwrap();
        state.enemy_layout.bosses.push("boss".to_owned());
        let mut zones = Zones::new();
        zones.draw = card_keys.map(str::to_owned).to_vec();
        state.put_zones("p", zones).unwrap();
        let (combat, _) = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["boss".to_owned()],
            BTreeMap::from([("boss".to_owned(), eater.pattern.clone())]),
            CombatOptions {
                hand_size: Some(card_keys.len()),
                ..CombatOptions::default()
            },
        )
        .unwrap()
        .start()
        .unwrap();

        let allowance = |combat: &Combat| combat.state.powers["p"]["BGTimeWarpPower"].stacks;
        let play = |card, target: Option<&str>| {
            CombatAction::Play(Action::play_card(card, target.map(str::to_owned), None).unwrap())
        };
        assert_eq!(allowance(&combat), 5);
        let (combat, _) = combat.step(&play("BGBladeDance", None)).unwrap();
        assert_eq!(allowance(&combat), 4);
        let shiv = CombatAction::UseShiv("boss".to_owned());
        let (combat, _) = combat.step(&shiv).unwrap();
        assert_eq!(combat.state.actor("boss").unwrap().hp, eater.hp - 1);
        assert_eq!(allowance(&combat), 4);
        let (combat, _) = combat.step(&play("BGDeflect", None)).unwrap();
        assert_eq!(allowance(&combat), 3);

        let (mut combat, _) = combat.step(&CombatAction::EndTurn).unwrap();
        for copy in combat.end_turn_discardable().unwrap() {
            (combat, _) = combat.step(&CombatAction::Discard(copy)).unwrap();
        }
        assert_eq!(combat.turn, 2);
        assert_eq!(allowance(&combat), 4);
        for action in [
            play("BGDeflect", None),
            play("BGNeutralize", Some("boss")),
            play("BGBackstab", Some("boss")),
            play("BGDefend_G", None),
        ] {
            (combat, _) = combat.step(&action).unwrap();
        }
        assert_eq!(allowance(&combat), 0);
        assert!(combat
            .state
            .zones("p")
            .unwrap()
            .hand
            .iter()
            .any(|card| card == "BGStrike_G"));
        let strike = play("BGStrike_G", Some("boss"));
        assert!(!combat.legal_actions().unwrap().contains(&strike));

        let hp = combat.state.actor("boss").unwrap().hp;
        let (after, _) = combat.step(&shiv).unwrap();
        assert_eq!(after.state.actor("boss").unwrap().hp, hp - 1);
        assert_eq!(allowance(&after), 0);
        assert!(!after.legal_actions().unwrap().contains(&strike));
    }

    #[test]
    fn scry_replaces_each_weave_discard_with_a_play_unless_conclusion_blocks_it() {
        let first = "BGWeave";
        let second = "weave-2";
        let mut combat = catalog_play_combat(
            &["BGConclude"],
            &[first],
            &[("left", 20, 0), ("right", 20, 1)],
        );
        combat
            .catalog
            .copies
            .insert(second.to_owned(), first.to_owned());
        let mut zones = combat.state.zones("p").unwrap().clone();
        zones.draw.insert(0, second.to_owned());
        zones.known_top.clear();
        combat.state.put_zones("p", zones).unwrap();
        let golden_eye = &bg_catalog().relics["BGGoldenEye"];
        combat.state = RelicOps::install(combat.state, "p", golden_eye, &m2b_host()).unwrap();

        let scry =
            CombatAction::UseRelic(PowerChangeOps::item_key("relic", &golden_eye.key).unwrap());
        let discard_weaves =
            CombatAction::ChooseScryDiscards(vec![first.to_owned(), second.to_owned()]);
        let target = |id: &str| CombatAction::ChooseEnemy(ChooseEnemyTarget::Single(id.to_owned()));

        let (open, _) = combat.clone().step(&scry).unwrap();
        let (open, _) = open.step(&discard_weaves).unwrap();
        let (open, _) = open.step(&target("left")).unwrap();
        let zones = open.state.zones("p").unwrap();
        assert_eq!(open.state.actor("left").unwrap().hp, 14);
        assert_eq!(open.state.actor("right").unwrap().hp, 20);
        assert_eq!(zones.discard, [first]);
        assert_eq!(zones.scry, [second]);

        let (open, _) = open.step(&target("right")).unwrap();
        assert_eq!(open.state.actor("left").unwrap().hp, 14);
        assert_eq!(open.state.actor("right").unwrap().hp, 14);
        assert_eq!(open.state.actor("p").unwrap().energy, 3);
        let zones = open.state.zones("p").unwrap();
        assert_eq!(zones.discard, [first, second]);
        assert!(zones.scry.is_empty());

        let conclude = CombatAction::Play(Action::play_card("BGConclude", None, None).unwrap());
        let (locked, _) = combat.step(&conclude).unwrap();
        let (locked, _) = locked.step(&target("left")).unwrap();
        let (locked, _) = locked.step(&scry).unwrap();
        let (locked, trace) = locked.step(&discard_weaves).unwrap();
        let discarded: Vec<_> = trace
            .iter()
            .filter(|event| event.op == "move_card" && event.reason.as_deref() == Some("scry"))
            .filter_map(|event| event.card.as_deref())
            .collect();
        assert_eq!(discarded, [first, second]);
        assert_eq!(locked.decision_window(), DecisionWindow::Play);
        assert_eq!(locked.state.actor("left").unwrap().hp, 18);
        assert_eq!(locked.state.actor("right").unwrap().hp, 20);
        let zones = locked.state.zones("p").unwrap();
        assert_eq!(zones.discard, ["BGConclude", first, second]);
        assert!(zones.scry.is_empty());
    }

    #[test]
    fn evolve_draws_only_for_printed_statuses_after_offering_exhausts() {
        for (top, triggers_evolve) in [("BGDazed", true), ("BGStrike_R", false)] {
            let combat = catalog_play_combat(
                &["BGEvolve", "BGOffering"],
                &["BGDefend_R", "BGDuality2Block", "BGClumsy", top],
                &[("enemy", 20, 0)],
            );
            let evolve = CombatAction::Play(Action::play_card("BGEvolve", None, None).unwrap());
            let (combat, _) = combat.step(&evolve).unwrap();
            let offering = CombatAction::Play(Action::play_card("BGOffering", None, None).unwrap());
            let (combat, _) = combat.step(&offering).unwrap();

            let zones = combat.state.zones("p").unwrap();
            assert_eq!(zones.hand, [top, "BGClumsy", "BGDuality2Block"]);
            assert_eq!(zones.draw, ["BGDefend_R"]);
            assert_eq!(zones.exhaust, ["BGOffering"]);

            if triggers_evolve {
                let actions = combat.legal_actions().unwrap();
                let [draw @ CombatAction::Reaction(_)] = actions.as_slice() else {
                    panic!("expected one Evolve reaction for {top}, got {actions:?}");
                };
                let (after, _) = combat.step(draw).unwrap();
                let zones = after.state.zones("p").unwrap();
                assert_eq!(
                    zones.hand,
                    [top, "BGClumsy", "BGDuality2Block", "BGDefend_R"]
                );
                assert!(zones.draw.is_empty());
                assert_eq!(after.decision_window(), DecisionWindow::Play);
            } else {
                assert_eq!(combat.decision_window(), DecisionWindow::Play);
            }
        }
    }

    #[test]
    fn fire_breathing_defers_row_damage_for_status_and_curse_draws() {
        for (top, triggers_fire_breathing) in
            [("BGDazed", true), ("BGClumsy", true), ("BGDefend_R", false)]
        {
            let mut combat = catalog_play_combat(
                &["BGFire Breathing", "BGOffering"],
                &["BGStrike_R", "BGDuality2Block", top],
                &[("left", 20, 0), ("right", 20, 1), ("shared-boss", 20, 0)],
            );
            combat
                .state
                .enemy_layout
                .bosses
                .push("shared-boss".to_owned());
            let fire_breathing =
                CombatAction::Play(Action::play_card("BGFire Breathing", None, None).unwrap());
            let (combat, _) = combat.step(&fire_breathing).unwrap();
            let offering = CombatAction::Play(Action::play_card("BGOffering", None, None).unwrap());
            let (combat, _) = combat.step(&offering).unwrap();

            let zones = combat.state.zones("p").unwrap();
            assert_eq!(zones.hand, [top, "BGDuality2Block", "BGStrike_R"]);
            assert!(zones.draw.is_empty());
            assert_eq!(zones.exhaust, ["BGOffering"]);
            assert_eq!(combat.state.actor("left").unwrap().hp, 20);
            assert_eq!(combat.state.actor("right").unwrap().hp, 20);
            assert_eq!(combat.state.actor("shared-boss").unwrap().hp, 20);

            if triggers_fire_breathing {
                let actions = combat.legal_actions().unwrap();
                let [damage @ CombatAction::Reaction(_)] = actions.as_slice() else {
                    panic!("expected one Fire Breathing reaction for {top}, got {actions:?}");
                };
                let (combat, _) = combat.step(damage).unwrap();
                let select_right =
                    CombatAction::ChooseEnemy(ChooseEnemyTarget::Single("right".to_owned()));
                let (after, _) = combat.step(&select_right).unwrap();
                assert_eq!(after.state.actor("left").unwrap().hp, 20);
                assert_eq!(after.state.actor("right").unwrap().hp, 18);
                assert_eq!(after.state.actor("shared-boss").unwrap().hp, 18);
                assert_eq!(after.decision_window(), DecisionWindow::Play);
            } else {
                assert_eq!(combat.decision_window(), DecisionWindow::Play);
            }
        }
    }

    #[test]
    fn run_item_handoff_suspends_and_resumes_cleanly() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut state = State::new(actors, 5).unwrap();
        let mut z = Zones::new();
        z.hand = vec!["s1".to_owned()];
        state.put_zones("p", z).unwrap();
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };

        let handoff = RunItemHandoff {
            owner: Target::Binding("self".to_owned()),
            effect: crate::ast::RunItemEffect {
                struct_tag: StructTag::default(),
                op: "upgrade_card".to_owned(),
                amount: Some(Quantity::literal("count", 1)),
                filter: None,
                minimum: 1,
            },
            suspended_frames: 0,
        };
        let mut relic_power = empty_power("handoff_relic");
        relic_power.active = Some(simple_trigger(
            EventType::ActivateItem,
            RuntimeRule::Ast(Rule::RunItemHandoff(handoff)),
            Some(Target::Binding("self".to_owned())),
            None,
        ));
        let relic = Relic {
            struct_tag: StructTag::default(),
            key: "HandoffRelic".to_owned(),
            abilities: relic_power,
            die_control: None,
            orb_board: None,
            stored_resource: None,
            price: None,
            charges: None,
            consume_on: None,
            payment: false,
            run_hooks: Vec::new(),
            inventory_marker: false,
        };

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), fixed_pattern(attack_player_rule(2)));

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned()],
            rules,
            CombatOptions {
                relics: vec![relic],
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap();

        let use_relic = CombatAction::UseRelic("@relic/SGFuZG9mZlJlbGlj".to_owned());
        let preview = combat.clone().preview_transition(&use_relic).unwrap();
        assert!(matches!(
            preview,
            CombatTransition::RequiresRunChoice { .. }
        ));

        let (mut c, _) = combat.step(&use_relic).unwrap();
        assert!(c.state.run_item_request.is_some());
        assert_eq!(c.decision_window(), DecisionWindow::Closed);

        c.state.run_item_request = None;
        let (resumed, _) = c.resume_run_item().unwrap();
        assert_eq!(resumed.decision_window(), DecisionWindow::Play);
    }

    #[test]
    fn lost_terminal_state_clears_shivs_and_orbs() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::with_orb_board(
                ActorRole::Player,
                2,
                30,
                Some(crate::types::OrbBoard::Defect),
            )
            .unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut state = State::new(actors, 5).unwrap();
        let mut z = Zones::new();
        z.draw = vec!["s1".to_owned()];
        z.known_top = vec!["s1".to_owned()];
        state.put_zones("p", z).unwrap();
        state.shivs.insert("p".to_owned(), 3);
        state
            .actor_mut("p")
            .unwrap()
            .orbs
            .push(crate::types::OrbType::Frost);
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };

        let mut rules = BTreeMap::new();
        rules.insert("e1".to_owned(), fixed_pattern(attack_player_rule(5)));

        let combat = Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned()],
            rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                hand_size: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap();

        let (c, _) = combat.step(&CombatAction::EndTurn).unwrap();
        assert_eq!(c.phase, CombatPhase::Discard);
        assert_eq!(c.decision_window(), DecisionWindow::Reaction);
        let rx = c.legal_actions().unwrap();
        let (lost, _) = c.step(&rx[0]).unwrap();
        assert_eq!(lost.phase, CombatPhase::Lost);
        assert_eq!(lost.state.shivs["p"], 0);
        assert!(lost.state.actor("p").unwrap().orbs.is_empty());
        assert_eq!(lost.decision_window(), DecisionWindow::Closed);
        lost.validate().unwrap();
    }

    #[inline(never)]
    fn setup_play_actions_combat() -> Combat {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike], copies).unwrap();

        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 30, 30).unwrap();
        p.miracles = 1;
        actors.insert("p".to_owned(), p);
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 10, 10).unwrap(),
        );
        actors.insert(
            "e2".to_owned(),
            Actor::new(ActorRole::Enemy, 10, 10).unwrap(),
        );
        let mut state = State::new(actors, 5).unwrap();
        let mut z = Zones::new();
        z.draw = vec!["s1".to_owned()];
        z.known_top = vec!["s1".to_owned()];
        state.put_zones("p", z).unwrap();
        state.shivs.insert("p".to_owned(), 1);
        state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };
        state.put_stance("p", Stance::Wrath).unwrap();

        // Add potion offer + active relic + active power + recovery on e1
        let pot = bg.potions["BGBloodPotion"].clone();
        state.potion_offers.insert("p".to_owned(), vec![pot]);
        state.potion_deck = Some(Vec::new().into());

        let mut relic_pow = empty_power("TestActiveRelic");
        relic_pow.active = Some(simple_trigger(
            EventType::ActivateItem,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Binding("self".to_owned())),
                amount: Quantity::literal("block", 2),
                source: None,
            })),
            Some(Target::Binding("self".to_owned())),
            None,
        ));
        let relic = Relic {
            struct_tag: StructTag::default(),
            key: "TestActiveRelic".to_owned(),
            abilities: relic_pow,
            die_control: None,
            orb_board: None,
            stored_resource: None,
            price: None,
            charges: None,
            consume_on: None,
            payment: false,
            run_hooks: Vec::new(),
            inventory_marker: false,
        };

        let mut active_pow = empty_power("active_pow");
        let mut active_trig = simple_trigger(
            EventType::TurnEnd,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Binding("self".to_owned())),
                amount: Quantity::literal("block", 1),
                source: None,
            })),
            Some(Target::Binding("self".to_owned())),
            None,
        );
        active_trig.max_per_turn = Some(1);
        active_pow.active = Some(active_trig);
        let (s1, _) = PowerChangeOps::resolve(
            state,
            &crate::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("p".to_owned()),
                power: Box::new(active_pow),
                amount: Quantity::literal("count", 1),
            },
            &m2b_host(),
        )
        .unwrap();
        let mut rec_pow = empty_power("rec_e1");
        rec_pow.enemy_recovery = Some(EnemyRecovery {
            struct_tag: StructTag::default(),
            heal: Quantity::literal("hp", 5),
            strength: None,
            clear: Vec::new(),
            next_index: Some(1),
        });
        let (state, _) = PowerChangeOps::resolve(
            s1,
            &crate::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("e1".to_owned()),
                power: Box::new(rec_pow),
                amount: Quantity::literal("count", 1),
            },
            &m2b_host(),
        )
        .unwrap();

        let mut sleep_mv = simple_move(Rule::empty_sequence());
        sleep_mv.sleep_until = Some(Condition::Lt(
            Quantity::literal("hp", 1),
            Quantity::literal("hp", 0),
        ));
        let mut rules = BTreeMap::new();
        rules.insert(
            "e1".to_owned(),
            EnemyPattern {
                struct_tag: StructTag::default(),
                script: vec![sleep_mv, simple_move(attack_player_rule(2))],
                die_moves: Vec::new(),
                loop_start: Some(0),
                setup: Box::new(Rule::empty_sequence()),
            },
        );
        rules.insert(
            "e2".to_owned(),
            fixed_pattern(Rule::EnemyEscape(crate::ast::EnemyEscape {
                owner: Target::Binding("self".to_owned()),
                row_player: Target::Binding("row_player".to_owned()),
            })),
        );

        Combat::new(
            state,
            catalog,
            "p".to_owned(),
            vec!["e1".to_owned(), "e2".to_owned()],
            rules,
            CombatOptions {
                relics: vec![relic],
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                hand_size: Some(1),
                ..CombatOptions::default()
            },
        )
        .unwrap()
    }

    #[test]
    fn play_actions_potion_offers_wrath_end_recovery_escape_and_idle() {
        let combat = setup_play_actions_combat();

        assert_eq!(combat.decision_window(), DecisionWindow::PotionReward);
        assert!(!combat.is_legal_action(&CombatAction::EndTurn).unwrap());
        assert!(combat
            .clone()
            .preview_transition_if_legal(&CombatAction::EndTurn)
            .unwrap()
            .is_none());

        // Claim potion offer -> opens Play window
        let (c, _) = combat.step(&CombatAction::ClaimPotionOffer(0)).unwrap();
        assert_eq!(c.decision_window(), DecisionWindow::Play);
        assert!(c.is_legal_action(&CombatAction::UseMiracle).unwrap());
        assert!(c
            .is_legal_action(&CombatAction::UseRelic(
                "@relic/VGVzdEFjdGl2ZVJlbGlj".to_owned()
            ))
            .unwrap());
        assert!(c
            .is_legal_action(&CombatAction::ActivatePower("active_pow".to_owned()))
            .unwrap());
        assert!(c
            .is_legal_action(&CombatAction::UseShiv("e1".to_owned()))
            .unwrap());

        let (c, _) = c.step(&CombatAction::UseMiracle).unwrap();
        assert_eq!(c.state.actor("p").unwrap().energy, 1);
        let (c, _) = c
            .step(&CombatAction::UseRelic(
                "@relic/VGVzdEFjdGl2ZVJlbGlj".to_owned(),
            ))
            .unwrap();
        let (c, _) = c
            .step(&CombatAction::ActivatePower("active_pow".to_owned()))
            .unwrap();
        assert_eq!(c.state.actor("p").unwrap().block, 3);
        let (c, _) = c.step(&CombatAction::UseShiv("e1".to_owned())).unwrap();
        assert_eq!(c.state.shivs["p"], 0);

        // End turn -> Wrath reaction deals 1 damage (absorbed by block), e1 sleeps (enemy_idle), e2 escapes!
        let (c, _) = c.step(&CombatAction::EndTurn).unwrap();
        assert_eq!(c.decision_window(), DecisionWindow::Reaction);
        let rx = c.legal_actions().unwrap();
        let (c, tr) = c.step(&rx[0]).unwrap();
        assert!(tr
            .iter()
            .any(|t| t.op == "enemy_idle" && t.kind.as_deref() == Some("sleeping")));
        assert!(tr.iter().any(|t| t.op == "enemy_escape"));
        assert!(c.state.escaped.contains(&"e2".to_owned()));
        assert_eq!(c.turn, 2);
        c.validate().unwrap();
    }
}
