//! Powers, timed powers, active abilities, restrictions, relics, die controls,
//! die ability copying, run-item handoff suspension, `EnemyHost`, and `M2bHost`
//! matching Elixir `:spire` (`Power`, `PowerChange`, `TimedPower`, `ActivePower`,
//! `PowerRestriction`, `Relic`, `DieControl`, `DieAbilityCopy`, `RunItemHandoff`).

use std::collections::BTreeMap;

use crate::ast::{
    Autoplay, CardAttachment, CardCopy, CardCostGrant, CardEconomy, CardHistory, CardMove, CardRef,
    CardReplay, CardRetention, CardSupply, Condition, DieAbilityCopy, DieControl, DrawAndPlay,
    DrawBranch, DrawControl, Effect, EffectTarget, EnemyEscape, FinishCard, FinishScry,
    HistoryCopy, Orbs, PotionReward, PowerChange, Program, Quantity, QuantityExpr, Rule,
    RunItemHandoff, Scry, Shivs, Shuffle, StanceChange, Summon, Target, TimedPower, Trigger,
};
use crate::card_play::{
    AutoplayOps, CardAttachmentOps, CardCopyOps, CardCostGrantOps, CardCostOps, CardEconomyOps,
    CardHistoryOps, CardMoveOps, CardPlayOps, CardReplayOps, CardRetentionOps, CardSupplyOps,
    FinishCardOps, HistoryCopyOps,
};
use crate::catalog::{Card, Catalog, Power, Relic};
use crate::eval::{
    bind_condition_play, bind_quantity_play, bind_quantity_targets, eval_condition, eval_quantity,
    resolve_target_id, Bindings, CardTraits, EvalHost, PlayContext,
};
use crate::events::{simple_trigger, Event, EventType, Reactions};
use crate::program::{bind_rule_targets, HostRuleOutcome, RuleHost, RunOptions};
use crate::resolver::{
    apply_hp_loss_cap, eval_hit_bonus, EnemyRecoveryTrace, LethalRevival, Resolver, TraceEvent,
    TransitionResult,
};
use crate::state::State;
use crate::subsystems::{
    DrawAndPlayOps, DrawBranchOps, DrawControlOps, DrawOps, FinishScryOps, OrbsOps, PoisonOps,
    PotionInventoryOps, PotionRewardOps, ScryOps, ShivsOps, ShuffleOps, StanceChangeOps,
};
use crate::types::{
    validate_die_control, Actor, ActorRole, CombatAction, Die, OrbBoard, Outcome, PowerEntry,
    RuntimeRule,
};

/// Cross-milestone host trait decoupling M2b (`powers`, `card_play`, `subsystems`)
/// from M3 (`enemies`, `combat`).
pub trait EnemyHost {
    fn intended_hits(&self, state: &State, enemy: &str) -> Result<i64, String>;

    fn attacking_enemy_count(&self, state: &State) -> Result<i64, String>;

    fn enemy_arrival_reserve(
        &self,
        state: State,
        consequence: &TraceEvent,
    ) -> Result<State, String>;

    fn enemy_regrowth_reserve(
        &self,
        state: State,
        consequence: &TraceEvent,
    ) -> Result<State, String>;

    fn enemy_recovery_attempt(
        &self,
        state: State,
        owner: &str,
        at_zero: Actor,
    ) -> Result<(State, Actor, Option<EnemyRecoveryTrace>), String>;

    fn reselect_die(&self, state: State) -> Result<State, String>;

    fn retire_defeated(&self, state: State, consequence: &TraceEvent) -> Result<State, String> {
        PowerChangeOps::retire_defeated(state, consequence)
    }

    fn execute_summon(
        &self,
        state: State,
        rule: &Summon,
        preview: bool,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_enemy_escape(
        &self,
        state: State,
        rule: &EnemyEscape,
    ) -> Result<HostRuleOutcome, String>;
}

/// Complete M2b `EvalHost` + `RuleHost` adapter backed by an M3 `EnemyHost`.
pub struct M2bHost<'a, E: EnemyHost + ?Sized>(pub &'a E);

impl<E: EnemyHost + ?Sized> EvalHost for M2bHost<'_, E> {
    fn card_block_bonus(&self, state: &State, owner: &str) -> Result<i64, String> {
        PowerOps::card_block_bonus(state, owner, self)
    }

    fn card_bonus(
        &self,
        state: &State,
        owner: &str,
        traits: &CardTraits,
        unit: &str,
        fixed_zero: bool,
    ) -> Result<i64, String> {
        PowerOps::card_bonus(state, owner, traits, unit, fixed_zero, self)
    }

    fn history_match(
        &self,
        state: &State,
        catalog: Option<&Catalog>,
        owner: &str,
        cost: i64,
        current_card: Option<&str>,
    ) -> Result<bool, String> {
        CardHistoryOps::eval_history_match(state, catalog, owner, cost, current_card, self)
    }

    fn intended_hits(&self, state: &State, enemy: &str) -> Result<i64, String> {
        self.0.intended_hits(state, enemy)
    }

    fn attacking_enemy_count(&self, state: &State) -> Result<i64, String> {
        self.0.attacking_enemy_count(state)
    }
}

impl<E: EnemyHost + ?Sized> RuleHost for M2bHost<'_, E> {
    fn expire_after_attack(&self, state: State, owner: &str) -> Result<State, String> {
        let (next, _) = PowerChangeOps::expire_after_attack(state, owner, self)?;
        Ok(next)
    }

    fn flush_terminal_attachments(&self, state: State) -> Result<State, String> {
        CardAttachmentOps::flush_terminal(state, self)
    }

    fn resolve_draw(
        &self,
        state: State,
        effect: &Effect,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String> {
        DrawOps::resolve(state, effect, catalog, self)
    }

    fn preview_draw_transition(
        &self,
        state: State,
        effect: &Effect,
        catalog: Option<&Catalog>,
    ) -> Result<TransitionResult, String> {
        DrawOps::preview_transition(state, effect, catalog, self)
    }

    fn draw_uncertain(&self, state: &State, effect: &Effect) -> Result<bool, String> {
        DrawOps::uncertain(state, effect, self)
    }

    fn apply_poison(&self, state: State, effect: &Effect) -> Result<(State, TraceEvent), String> {
        PoisonOps::apply(state, effect, self)
    }

    fn poison_selection_uncertain(&self, state: &State, effect: &Effect) -> Result<bool, String> {
        PoisonOps::selection_uncertain(state, effect, self)
    }

    fn poison_selection_chance(
        &self,
        state: &State,
        effect: &Effect,
    ) -> Result<crate::resolver::BlockedEffect, String> {
        PoisonOps::selection_chance(state, effect, self)
    }

    fn resolve_poison_selection(
        &self,
        state: State,
        effect: &Effect,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        PoisonOps::resolve_selection(state, effect, self)
    }

    fn limit_outgoing_damage(
        &self,
        state: &State,
        source: &str,
        amount: i64,
    ) -> Result<i64, String> {
        PowerOps::limit_outgoing_damage(state, source, amount, self)
    }

    fn limit_hit(&self, state: &State, target: &str, amount: i64) -> Result<i64, String> {
        PowerOps::limit_hit(state, target, amount, self)
    }

    fn incoming_hit_bonus(&self, state: &State, target: &str) -> Result<i64, String> {
        PowerOps::incoming_hit_bonus(state, target, self)
    }

    fn hit_bonus(
        &self,
        state: &State,
        owner: &str,
        kind: &str,
        target: Option<&str>,
    ) -> Result<i64, String> {
        PowerOps::hit_bonus(state, owner, kind, target, self)
    }

    fn hp_floor(&self, state: &State, target: &str) -> Result<i64, String> {
        PowerOps::hp_floor(state, target, self)
    }

    fn blocks_gain(&self, state: &State, owner: &str, resource: &str) -> Result<bool, String> {
        Ok(PowerOps::blocks_gain(state, owner, resource))
    }

    fn attack_retaliation(&self, state: &State, owner: &str) -> Result<i64, String> {
        PowerOps::attack_retaliation(state, owner, self)
    }

    fn damage_block_responses(
        &self,
        state: &State,
        owner: &str,
    ) -> Result<Vec<(Power, i64, Quantity)>, String> {
        PowerOps::damage_block_responses(state, owner)
    }

    fn remove_power(
        &self,
        state: State,
        owner: &str,
        power: &Power,
        stacks: i64,
    ) -> Result<(State, TraceEvent), String> {
        PowerChangeOps::resolve(
            state,
            &PowerChange {
                op: "remove_power".to_owned(),
                owner: Target::Id(owner.to_owned()),
                power: Box::new(power.clone()),
                amount: Quantity::literal("count", stacks),
            },
            self,
        )
    }

    fn revive(&self, state: State, owner: &str) -> Result<(State, Option<LethalRevival>), String> {
        PowerChangeOps::revive(state, owner, self)
    }

    fn retire_defeated(&self, state: State, consequence: &TraceEvent) -> Result<State, String> {
        self.0.retire_defeated(state, consequence)
    }

    fn enemy_arrival_reserve(
        &self,
        state: State,
        consequence: &TraceEvent,
    ) -> Result<State, String> {
        self.0.enemy_arrival_reserve(state, consequence)
    }

    fn enemy_regrowth_reserve(
        &self,
        state: State,
        consequence: &TraceEvent,
    ) -> Result<State, String> {
        self.0.enemy_regrowth_reserve(state, consequence)
    }

    fn enemy_recovery_attempt(
        &self,
        state: State,
        owner: &str,
        at_zero: Actor,
    ) -> Result<(State, Actor, Option<EnemyRecoveryTrace>), String> {
        self.0.enemy_recovery_attempt(state, owner, at_zero)
    }

    fn reselect_die(&self, state: State) -> Result<State, String> {
        self.0.reselect_die(state)
    }

    fn move_card(
        &self,
        state: State,
        owner: &str,
        card: &str,
        from: &str,
        to: &str,
        reason: &str,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String> {
        let move_rule = CardMove {
            owner: Target::Id(owner.to_owned()),
            card: CardRef::Copy(card.to_owned()),
            from: from.to_owned(),
            to: to.to_owned(),
            reason: reason.to_owned(),
        };
        CardMoveOps::resolve(state, &move_rule, catalog, self)
    }

    fn move_card_batch(
        &self,
        state: State,
        moves: &[CardMove],
        catalog: Option<&Catalog>,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        CardMoveOps::resolve_batch(state, moves, catalog, self)
    }

    fn order_card_copies(
        &self,
        state: &State,
        catalog: &Catalog,
        owner: &str,
        copies: &[String],
    ) -> Result<Vec<String>, String> {
        CardCostOps::order_copies(copies, state, catalog, owner, self)
    }

    fn card_history_record(
        &self,
        state: State,
        owner: &str,
        source: Option<&str>,
        card: &Card,
        x_energy: i64,
        fixed_zero: bool,
    ) -> Result<State, String> {
        CardHistoryOps::record(state, owner, source, card, x_energy, fixed_zero)
    }

    fn card_play_complete_or_wait(
        &self,
        state: State,
        owner: &str,
        copy: &str,
        card: &Card,
    ) -> Result<(State, TraceEvent), String> {
        CardPlayOps::complete_or_wait(state, owner, copy, card, self)
    }

    fn scry_uncertain(&self, state: &State, rule: &Scry) -> Result<bool, String> {
        ScryOps::uncertain(state, rule, self)
    }

    fn scry_suspend(
        &self,
        state: State,
        rule: &Scry,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String> {
        ScryOps::suspend(state, rule, catalog, self)
    }

    fn scry_prepare_discards(
        &self,
        state: State,
        rule: &Scry,
        selected: &[String],
        catalog: Option<&Catalog>,
    ) -> Result<(State, Vec<RuntimeRule>, Vec<TraceEvent>), String> {
        ScryOps::prepare_discards(state, rule, selected, catalog, self)
    }

    fn shiv_overflow_after_selection(
        &self,
        rule: &Shivs,
        selected: &[String],
    ) -> Result<Vec<RuntimeRule>, String> {
        ShivsOps::after_selection(rule, selected)
    }

    fn execute_autoplay(
        &self,
        state: State,
        rule: &Autoplay,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        AutoplayOps::execute(state, rule, preview, catalog, self)
    }

    fn execute_card_attachment(
        &self,
        state: State,
        rule: &CardAttachment,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = CardAttachmentOps::resolve(state, rule, self)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_card_cost_grant(
        &self,
        state: State,
        rule: &CardCostGrant,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = CardCostGrantOps::resolve(state, rule, catalog, self)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_card_economy(
        &self,
        state: State,
        rule: &CardEconomy,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let body = CardEconomyOps::expand(state.clone(), rule, catalog, self)?;
        Ok(HostRuleOutcome::Expand {
            state,
            trace: Vec::new(),
            body,
        })
    }

    fn execute_card_move(
        &self,
        state: State,
        rule: &CardMove,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        if preview && CardMoveOps::uncertain(&state, rule)? {
            let owner = resolve_target_id(&rule.owner)?.to_owned();
            Ok(HostRuleOutcome::Chance {
                state,
                trace: Vec::new(),
                blocked_effect: crate::resolver::BlockedEffect {
                    op: "move_card".to_owned(),
                    target: Some(owner),
                    unknown_source: true,
                    ..Default::default()
                },
            })
        } else {
            let (next, tr) = CardMoveOps::resolve(state, rule, catalog, self)?;
            Ok(HostRuleOutcome::Done {
                state: next,
                trace: vec![tr],
            })
        }
    }

    fn execute_card_retention(
        &self,
        state: State,
        rule: &CardRetention,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = CardRetentionOps::resolve(state, rule)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_card_supply(
        &self,
        state: State,
        rule: &CardSupply,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = CardSupplyOps::resolve(state, rule, catalog, self)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_card_copy(
        &self,
        state: State,
        rule: &CardCopy,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        CardCopyOps::execute(state, rule, preview, catalog, self)
    }

    fn execute_card_history(
        &self,
        state: State,
        rule: &CardHistory,
    ) -> Result<HostRuleOutcome, String> {
        let next = CardHistoryOps::enter(state, rule)?;
        let card = crate::eval::resolve_card_copy(&rule.card)?.to_owned();
        let mut tr = TraceEvent::new("card_body_started");
        tr.card = Some(card);
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_card_replay(
        &self,
        state: State,
        rule: &CardReplay,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let (next, body, prefix) = CardReplayOps::expand(state, rule, catalog, self)?;
        Ok(HostRuleOutcome::Expand {
            state: next,
            trace: prefix,
            body,
        })
    }

    fn execute_finish_card(
        &self,
        state: State,
        rule: &FinishCard,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = FinishCardOps::resolve(state, rule, catalog, self)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_finish_scry(
        &self,
        state: State,
        rule: &FinishScry,
    ) -> Result<HostRuleOutcome, String> {
        let (next, trace) = FinishScryOps::resolve(state, rule, self)?;
        Ok(HostRuleOutcome::Done { state: next, trace })
    }

    fn execute_history_copy(
        &self,
        state: State,
        rule: &HistoryCopy,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let (next, body, prefix) = HistoryCopyOps::expand(state, rule, catalog, self)?;
        Ok(HostRuleOutcome::Expand {
            state: next,
            trace: prefix,
            body,
        })
    }

    fn execute_power_change(
        &self,
        state: State,
        rule: &PowerChange,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = PowerChangeOps::resolve(state, rule, self)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_timed_power(
        &self,
        state: State,
        rule: &TimedPower,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = TimedPowerOps::resolve(state, rule, self)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_die_ability_copy(
        &self,
        state: State,
        rule: &DieAbilityCopy,
    ) -> Result<HostRuleOutcome, String> {
        let body = DieAbilityCopyOps::expand(&state, rule, self)?;
        Ok(HostRuleOutcome::Expand {
            state,
            trace: Vec::new(),
            body,
        })
    }

    fn execute_run_item_handoff(
        &self,
        state: State,
        rule: &RunItemHandoff,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = RunItemHandoffOps::suspend(state, rule)?;
        Ok(HostRuleOutcome::Reactions {
            state: next,
            trace: vec![tr],
            rest: Vec::new(),
        })
    }

    fn execute_orbs(
        &self,
        state: State,
        rule: &Orbs,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let (next, trace, body) = OrbsOps::resolve(state, rule, catalog, self)?;
        Ok(HostRuleOutcome::Expand {
            state: next,
            trace,
            body,
        })
    }

    fn execute_shivs(
        &self,
        state: State,
        rule: &Shivs,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        let (next, body, marker) = ShivsOps::expand(state, rule, catalog, self)?;
        Ok(HostRuleOutcome::Expand {
            state: next,
            trace: vec![marker],
            body,
        })
    }

    fn execute_poison(&self, state: State) -> Result<HostRuleOutcome, String> {
        let (next, trace) = PoisonOps::resolve(state, self)?;
        Ok(HostRuleOutcome::Done { state: next, trace })
    }

    fn execute_stance_change(
        &self,
        state: State,
        rule: &StanceChange,
    ) -> Result<HostRuleOutcome, String> {
        let (next, trace) = StanceChangeOps::resolve(state, rule, self)?;
        Ok(HostRuleOutcome::Done { state: next, trace })
    }

    fn execute_draw_and_play(
        &self,
        state: State,
        rule: &DrawAndPlay,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        DrawAndPlayOps::expand(state, rule, preview, catalog, self)
    }

    fn execute_draw_branch(
        &self,
        state: State,
        rule: &DrawBranch,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        DrawBranchOps::expand(state, rule, preview, catalog, self)
    }

    fn execute_draw_control(
        &self,
        state: State,
        rule: &DrawControl,
    ) -> Result<HostRuleOutcome, String> {
        let (next, tr) = DrawControlOps::resolve(state, rule)?;
        Ok(HostRuleOutcome::Done {
            state: next,
            trace: vec![tr],
        })
    }

    fn execute_shuffle(
        &self,
        state: State,
        rule: &Shuffle,
        preview: bool,
    ) -> Result<HostRuleOutcome, String> {
        if preview && ShuffleOps::uncertain(&state, rule)? {
            let owner = resolve_target_id(&rule.owner)?.to_owned();
            Ok(HostRuleOutcome::Chance {
                state,
                trace: Vec::new(),
                blocked_effect: crate::resolver::BlockedEffect {
                    op: "shuffle_draw_pile".to_owned(),
                    target: Some(owner),
                    ..Default::default()
                },
            })
        } else {
            let (next, tr) = ShuffleOps::resolve(state, rule, self)?;
            Ok(HostRuleOutcome::Done {
                state: next,
                trace: vec![tr],
            })
        }
    }

    fn execute_potion_reward(
        &self,
        state: State,
        rule: &PotionReward,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String> {
        PotionRewardOps::resolve(state, rule, preview, catalog, self)
    }

    fn execute_summon(
        &self,
        state: State,
        rule: &Summon,
        preview: bool,
    ) -> Result<HostRuleOutcome, String> {
        self.0.execute_summon(state, rule, preview)
    }

    fn execute_enemy_escape(
        &self,
        state: State,
        rule: &EnemyEscape,
    ) -> Result<HostRuleOutcome, String> {
        self.0.execute_enemy_escape(state, rule)
    }
}

/// URL-safe Base64 without padding matching Elixir `Base.url_encode64(s, padding: false)`.
pub(crate) fn base64_url_encode(input: &str) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    let bytes = input.as_bytes();
    let mut out = String::with_capacity((bytes.len() * 4).div_ceil(3));
    for chunk in bytes.chunks(3) {
        let b0 = chunk[0] as usize;
        out.push(TABLE[b0 >> 2] as char);
        if chunk.len() == 1 {
            out.push(TABLE[(b0 & 0x03) << 4] as char);
        } else if chunk.len() == 2 {
            let b1 = chunk[1] as usize;
            out.push(TABLE[((b0 & 0x03) << 4) | (b1 >> 4)] as char);
            out.push(TABLE[(b1 & 0x0F) << 2] as char);
        } else {
            let b1 = chunk[1] as usize;
            let b2 = chunk[2] as usize;
            out.push(TABLE[((b0 & 0x03) << 4) | (b1 >> 4)] as char);
            out.push(TABLE[((b1 & 0x0F) << 2) | (b2 >> 6)] as char);
            out.push(TABLE[b2 & 0x3F] as char);
        }
    }
    out
}

/// Passive & triggered Power evaluator matching `Spire.Power`.
pub struct PowerOps;

impl PowerOps {
    pub fn bind(
        trigger: &Trigger,
        owner: &str,
        stacks: i64,
        bindings: &Bindings,
    ) -> Result<Trigger, String> {
        let mut scoped = bindings.clone();
        scoped.self_actor = Some(owner.to_owned());
        let bound_targets = crate::events::bind_trigger_targets(trigger, &scoped)?;
        let ctx = PlayContext {
            power_stacks: Some(stacks),
            ..PlayContext::default()
        };
        crate::events::bind_trigger_context(&bound_targets, &ctx)
    }

    pub fn ability_entries(power: &Power, stacks: i64) -> Vec<(String, Trigger, i64)> {
        let mut entries = Vec::new();
        for (index, trigger) in power.triggers.iter().enumerate() {
            match power.trigger_resolution.as_str() {
                "scaled" => entries.push((index.to_string(), trigger.clone(), stacks)),
                "per_stack" => {
                    for n in 1..=stacks {
                        entries.push((format!("{index}/{n}"), trigger.clone(), 1));
                    }
                }
                _ => {}
            }
        }
        if let Some(active) = &power.active {
            entries.push(("active".to_owned(), active.clone(), stacks));
        }
        entries
    }

    pub fn bind_amount(amount: &Quantity, owner: &str, stacks: i64) -> Result<Quantity, String> {
        let bound = bind_quantity_targets(amount, &Bindings::with_self(owner))?;
        bind_quantity_play(
            &bound,
            &PlayContext {
                power_stacks: Some(stacks),
                ..PlayContext::default()
            },
        )
    }

    pub fn limit_hit(
        state: &State,
        target: &str,
        amount: i64,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let mut damage = amount;
        for (_, entry) in PowerChangeOps::sources(state, target) {
            if entry.stacks > 0 {
                if let Some(cap) = &entry.definition.incoming_hit_cap {
                    let bound = Self::bind_amount(cap, target, entry.stacks)?;
                    damage = damage.min(eval_quantity(&bound, state, None, host)?);
                }
            }
        }
        Ok(damage)
    }

    pub fn limit_outgoing_damage(
        state: &State,
        source: &str,
        amount: i64,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let _ = state.actor(source)?;
        let mut damage = amount;
        for (_, entry) in PowerChangeOps::sources(state, source) {
            if entry.stacks > 0 {
                if let Some(cap) = &entry.definition.outgoing_damage_cap {
                    let bound = Self::bind_amount(cap, source, entry.stacks)?;
                    damage = damage.min(eval_quantity(&bound, state, None, host)?);
                }
            }
        }
        Ok(damage)
    }

    pub fn incoming_hit_bonus(
        state: &State,
        target: &str,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let mut extra = 0;
        for (_, entry) in PowerChangeOps::sources(state, target) {
            if entry.stacks > 0 {
                if let Some(bonus) = &entry.definition.incoming_hit_bonus {
                    let bound = Self::bind_amount(bonus, target, entry.stacks)?;
                    extra += eval_quantity(&bound, state, None, host)?;
                }
            }
        }
        Ok(extra)
    }

    pub fn damage_block_responses(
        state: &State,
        owner: &str,
    ) -> Result<Vec<(Power, i64, Quantity)>, String> {
        let mut out = Vec::new();
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks > 0 {
                if let Some(amount) = &entry.definition.block_after_damage {
                    let bound = Self::bind_amount(amount, owner, entry.stacks)?;
                    out.push(((*entry.definition).clone(), entry.stacks, bound));
                }
            }
        }
        Ok(out)
    }

    pub fn retained_on_reset(
        state: &State,
        owner: &str,
        resource: &str,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let actor = state.actor(owner)?;
        let current = match resource {
            "block" => actor.block,
            "energy" => actor.energy,
            other => return Err(format!("invalid reset retention resource: {other}")),
        };
        let mut retained = 0i64;
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks <= 0 {
                continue;
            }
            for rule in &entry.definition.reset_retention {
                let (res_name, qty) = match rule {
                    crate::catalog::ResetRetention::Resource(r) => (
                        r.as_str(),
                        Quantity {
                            struct_tag: Default::default(),
                            unit: r.clone(),
                            expression: QuantityExpr::Resource(
                                Target::Binding("self".to_owned()),
                                r.clone(),
                            ),
                        },
                    ),
                    crate::catalog::ResetRetention::Quantity(q) => (q.unit.as_str(), q.clone()),
                };
                if res_name == resource {
                    let bound = Self::bind_amount(&qty, owner, entry.stacks)?;
                    let val = eval_quantity(&bound, state, None, host)?;
                    retained = retained.max(current.min(val));
                }
            }
        }
        Ok(retained)
    }

    pub fn turn_bonus(
        state: &State,
        owner: &str,
        unit: &str,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let mut total = 0i64;
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks <= 0 {
                continue;
            }
            for bonus in &entry.definition.turn_bonuses {
                if bonus.unit == unit {
                    let bound = Self::bind_amount(bonus, owner, entry.stacks)?;
                    total += eval_quantity(&bound, state, None, host)?;
                }
            }
        }
        Ok(total)
    }

    pub fn blocks_gain(state: &State, owner: &str, resource: &str) -> bool {
        PowerChangeOps::sources(state, owner)
            .into_iter()
            .any(|(_, entry)| {
                entry.stacks > 0 && entry.definition.blocked_gains.iter().any(|r| r == resource)
            })
    }

    pub fn hp_floor(state: &State, owner: &str, host: &dyn EvalHost) -> Result<i64, String> {
        let mut floor = 0i64;
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks > 0 {
                if let Some(q) = &entry.definition.hp_floor {
                    let bound = Self::bind_amount(q, owner, entry.stacks)?;
                    floor = floor.max(eval_quantity(&bound, state, None, host)?);
                }
            }
        }
        Ok(floor)
    }

    pub fn escape_gold_cost(
        state: &State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let mut gold = 0i64;
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks > 0 {
                if let Some(q) = &entry.definition.escape_gold_cost {
                    let bound = Self::bind_amount(q, owner, entry.stacks)?;
                    gold += eval_quantity(&bound, state, None, host)?;
                }
            }
        }
        Ok(gold)
    }

    pub fn attack_retaliation(
        state: &State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let mut total = 0i64;
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks > 0 {
                if let Some(retaliation) = &entry.definition.attack_retaliation {
                    let bound = Self::bind_amount(&retaliation.damage, owner, entry.stacks)?;
                    total += eval_quantity(&bound, state, None, host)?;
                }
            }
        }
        Ok(total)
    }

    pub fn facing_role(state: &State, owner: &str, role: &str) -> bool {
        PowerChangeOps::sources(state, owner)
            .into_iter()
            .any(|(_, entry)| {
                entry.stacks > 0 && entry.definition.facing_role.as_deref() == Some(role)
            })
    }

    pub fn skips_end_turn_discard(state: &State, owner: &str) -> bool {
        PowerChangeOps::sources(state, owner)
            .into_iter()
            .any(|(_, entry)| entry.stacks > 0 && entry.definition.skip_end_turn_discard)
    }

    pub fn card_play_blocked(state: &State, owner: &str, card: &Card) -> bool {
        PowerChangeOps::sources(state, owner)
            .into_iter()
            .any(|(_, entry)| {
                if let Some(restriction) = &entry.definition.restriction {
                    PowerRestrictionOps::is_blocked(Some(restriction), entry.stacks)
                        && !PowerRestrictionOps::is_exempt(restriction, card)
                } else {
                    false
                }
            })
    }

    pub fn card_block_bonus(
        state: &State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let mut total = 0i64;
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks > 0 {
                if let Some(bonus) = &entry.definition.card_block_bonus {
                    let bound = Self::bind_amount(bonus, owner, entry.stacks)?;
                    total += eval_quantity(&bound, state, None, host)?;
                }
            }
        }
        Ok(total)
    }

    pub fn card_bonus(
        state: &State,
        owner: &str,
        traits: &CardTraits,
        unit: &str,
        fixed_zero: bool,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let mut total = if unit == "block" {
            Self::card_block_bonus(state, owner, host)?
        } else {
            0
        };
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks <= 0 {
                continue;
            }
            for bonus in &entry.definition.card_bonuses {
                if bonus.amount.unit == unit
                    && (bonus.cost_requirement == "any" || fixed_zero)
                    && crate::eval::eval_card_filter_traits(&bonus.filter, traits)?
                {
                    let bound = Self::bind_amount(&bonus.amount, owner, entry.stacks)?;
                    total += eval_quantity(&bound, state, None, host)?;
                }
            }
        }
        Ok(total)
    }

    pub fn hit_bonus(
        state: &State,
        owner: &str,
        kind: &str,
        target: Option<&str>,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let binding = if target.is_none() { "owner" } else { "target" };
        let mut targets = Bindings::with_self(owner);
        if let Some(t) = target {
            targets.target = Some(t.to_owned());
        }
        let ctx = PlayContext::default();
        let mut sum = 0i64;
        for (_, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks <= 0 {
                continue;
            }
            let mut p_ctx = ctx.clone();
            p_ctx.power_stacks = Some(entry.stacks);
            for bonus in &entry.definition.hit_bonuses {
                if bonus.binding == binding
                    && (bonus.applies_to == "all_hits" || bonus.applies_to == kind)
                {
                    let bound = crate::ast::HitBonus {
                        struct_tag: bonus.struct_tag,
                        condition: crate::eval::bind_condition_targets(&bonus.condition, &targets)?,
                        amount: bind_quantity_targets(&bonus.amount, &targets)?,
                        applies_to: bonus.applies_to.clone(),
                        binding: bonus.binding.clone(),
                    };
                    let bound = crate::ast::HitBonus {
                        struct_tag: bound.struct_tag,
                        condition: bind_condition_play(&bound.condition, &p_ctx)?,
                        amount: bind_quantity_play(&bound.amount, &p_ctx)?,
                        applies_to: bound.applies_to,
                        binding: bound.binding,
                    };
                    sum += eval_hit_bonus(&bound, state, None, host)?;
                }
            }
        }
        Ok(sum)
    }
}

/// Typed card-play restrictions matching `Spire.PowerRestriction`.
pub struct PowerRestrictionOps;

impl PowerRestrictionOps {
    pub fn validate(rule: &crate::ast::PowerRestriction) -> Result<(), String> {
        let valid_op = matches!(rule.op.as_str(), "block_card_play" | "card_play_budget");
        let valid_counts = rule.spend > 0 && rule.minimum_to_play >= rule.spend;
        let mut sorted_tags = rule.exempt_tags.clone();
        sorted_tags.sort();
        sorted_tags.dedup();
        let valid_tags = sorted_tags == rule.exempt_tags
            && rule
                .exempt_tags
                .iter()
                .all(|t| crate::eval::CARD_TAGS.contains(&t.as_str()));
        let valid_block = rule.op != "block_card_play"
            || (rule.spend == 1 && rule.minimum_to_play == 1 && rule.exempt_tags.is_empty());
        if valid_op && valid_counts && valid_tags && valid_block {
            Ok(())
        } else {
            Err("invalid Power restriction".to_owned())
        }
    }

    pub fn is_budget(rule: Option<&crate::ast::PowerRestriction>) -> bool {
        matches!(rule, Some(r) if r.op == "card_play_budget")
    }

    pub fn is_blocked(rule: Option<&crate::ast::PowerRestriction>, stacks: i64) -> bool {
        match rule {
            None => false,
            Some(r) if r.op == "block_card_play" => true,
            Some(r) if r.op == "card_play_budget" => stacks < r.minimum_to_play,
            Some(_) => false,
        }
    }

    pub fn is_exempt(rule: &crate::ast::PowerRestriction, card: &Card) -> bool {
        rule.exempt_tags
            .iter()
            .any(|tag| card.tags.iter().any(|t| t == tag))
    }
}

/// Power stack application/removal, item installation, expiry, and validation matching `Spire.PowerChange`.
pub struct PowerChangeOps;

impl PowerChangeOps {
    pub fn sources<'a>(state: &'a State, owner: &str) -> Vec<(&'a str, &'a PowerEntry)> {
        match state.powers.get(owner) {
            Some(map) => map.iter().map(|(k, v)| (k.as_str(), v)).collect(),
            None => Vec::new(),
        }
    }

    pub fn retire_defeated(mut state: State, consequence: &TraceEvent) -> Result<State, String> {
        if consequence.defeated == Some(true)
            && consequence
                .before_actor
                .as_ref()
                .is_some_and(|a| a.role == ActorRole::Enemy)
        {
            if let Some(target) = &consequence.target {
                state = Self::retire_owner(state, target)?;
            }
        }
        Ok(state)
    }

    pub fn retire_owner(mut state: State, owner: &str) -> Result<State, String> {
        let entries: Vec<Power> = Self::sources(&state, owner)
            .into_iter()
            .map(|(_, entry)| (*entry.definition).clone())
            .collect();
        for power in entries {
            state = Self::put_instance(state, owner, &power, 0, false)?;
        }
        Ok(state)
    }

    pub fn item_key(kind: &str, instance: &str) -> Result<String, String> {
        if !matches!(kind, "relic" | "potion") {
            return Err(format!("invalid combat item kind: {kind}"));
        }
        Ok(format!("@{kind}/{}", base64_url_encode(instance)))
    }

    pub fn source_kind(key: &str) -> &'static str {
        if key.starts_with("@relic/") {
            "relic"
        } else if key.starts_with("@potion/") {
            "potion"
        } else {
            "power"
        }
    }

    pub fn active_id(owner: &str, key: &str) -> String {
        format!("{}active", Self::prefix(owner, key))
    }

    fn prefix(owner: &str, key: &str) -> String {
        format!(
            "@power/{}/{}/",
            base64_url_encode(owner),
            base64_url_encode(key)
        )
    }

    pub fn install_item(
        state: State,
        owner: &str,
        kind: &str,
        instance: &str,
        abilities: &Power,
        host: &dyn EvalHost,
    ) -> Result<(State, TraceEvent), String> {
        let key = Self::item_key(kind, instance)?;
        let mut power = abilities.clone();
        power.key = key.clone();
        if Self::sources(&state, owner)
            .into_iter()
            .any(|(id, _)| id == key)
        {
            return Err("combat item already installed".to_owned());
        }
        Self::resolve(
            state,
            &PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id(owner.to_owned()),
                power: Box::new(power),
                amount: Quantity::literal("count", 1),
            },
            host,
        )
    }

    pub fn revive(
        state: State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Option<LethalRevival>), String> {
        let found = Self::sources(&state, owner)
            .into_iter()
            .find(|(_, entry)| entry.stacks > 0 && entry.definition.lethal_revival.is_some())
            .map(|(k, e)| (k.to_owned(), e.definition.clone()));
        match found {
            None => PotionInventoryOps::revive(state, owner, host),
            Some((key, def)) => {
                let revival_qty = def
                    .lethal_revival
                    .as_ref()
                    .ok_or_else(|| "missing lethal_revival".to_owned())?
                    .clone();
                let max_hp = state.actor(owner)?.max_hp;
                let hp = eval_quantity(&revival_qty, &state, None, host)?;
                let (next, _) = Self::resolve(
                    state,
                    &PowerChange {
                        op: "remove_power".to_owned(),
                        owner: Target::Id(owner.to_owned()),
                        power: Box::new((*def).clone()),
                        amount: Quantity::literal("count", 1),
                    },
                    host,
                )?;
                Ok((
                    next,
                    Some(LethalRevival {
                        source: key,
                        restored_hp: hp.min(max_hp),
                    }),
                ))
            }
        }
    }

    pub fn resolve(
        mut state: State,
        change: &PowerChange,
        host: &dyn EvalHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&change.owner)?.to_owned();
        let actor = state.actor(&owner)?.clone();
        if actor.role != ActorRole::Enemy
            && (change.power.duration == "enemy_action"
                || !change.power.death_arrival.is_empty()
                || change.power.enemy_recovery.is_some()
                || change.power.regrowth.is_some())
        {
            return Err("enemy-action countdowns and recovery require an enemy owner".to_owned());
        }
        if !matches!(change.op.as_str(), "apply_power" | "remove_power") {
            return Err(format!("unknown power_change op: {}", change.op));
        }

        let current = state
            .powers
            .get(&owner)
            .and_then(|m| m.get(&change.power.key))
            .cloned();
        if let Some(cur) = &current {
            if *cur.definition != *change.power {
                return Err("Power key already has a different definition".to_owned());
            }
        }

        let before = current.as_ref().map_or(0, |e| e.stacks);
        let amount = eval_quantity(&change.amount, &state, None, host)?;
        let mut after_count = if change.op == "remove_power" {
            (before - amount).max(0)
        } else if change.power.stacking == "replace" && amount > 0 {
            amount
        } else {
            before + amount
        };
        if change.op == "apply_power" {
            if let Some(max) = change.power.max_stacks {
                after_count = after_count.min(max);
            }
        }

        let present = after_count > 0
            || (change.op == "apply_power"
                && current.is_some()
                && PowerRestrictionOps::is_budget(change.power.restriction.as_ref()));

        state = Self::put_instance(state, &owner, &change.power, after_count, present)?;

        if change.power.hp_loss_cap.is_some() {
            if change.op == "apply_power" && after_count > 0 {
                if let Some(cap) = &change.power.hp_loss_cap {
                    state = apply_hp_loss_cap(state, &owner, cap, after_count, host)?;
                }
            } else if change.op == "remove_power" {
                let any_cap = state.powers.get(&owner).is_some_and(|m| {
                    m.values()
                        .any(|entry| entry.definition.hp_loss_cap.is_some())
                });
                if !any_cap {
                    let mut next_actor = state.actor(&owner)?.clone();
                    next_actor.hp_loss_cap_remaining = None;
                    state.put_actor(&owner, next_actor)?;
                }
            }
        }

        let mut trace = TraceEvent::new(&change.op);
        trace.owner = Some(owner);
        trace.amount = Some(amount);
        trace.before_count = Some(before);
        trace.after_count = Some(after_count);
        trace.change = Some(after_count - before);
        trace.metadata = Some(serde_json::json!({ "power_key": change.power.key }));
        Ok((state, trace))
    }

    pub fn consume_card_rules(
        mut state: State,
        owner: &str,
        card: &Card,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let matches = crate::card_play::CardPlayRuleOps::matching(&state, owner, card)?;
        let mut by_key: BTreeMap<String, Vec<(Power, i64)>> = BTreeMap::new();
        for (key, entry, rule) in matches {
            if rule.copies == 0 {
                let cnt = crate::card_play::CardPlayRuleOps::consumption(&rule, &entry);
                by_key
                    .entry(key)
                    .or_default()
                    .push(((*entry.definition).clone(), cnt));
            }
        }
        let mut trace = Vec::new();
        for (_key, group) in by_key {
            let def = group[0].0.clone();
            let count = group.iter().map(|(_, c)| *c).max().unwrap_or(0);
            if count > 0 {
                let (next, mut res) = Self::resolve(
                    state,
                    &PowerChange {
                        op: "remove_power".to_owned(),
                        owner: Target::Id(owner.to_owned()),
                        power: Box::new(def),
                        amount: Quantity::literal("count", count),
                    },
                    host,
                )?;
                res.op = "card_rule_consumed".to_owned();
                state = next;
                trace.push(res);
            }
        }
        Ok((state, trace))
    }

    pub fn consume_replay(
        state: State,
        owner: &str,
        card: &Card,
        host: &dyn EvalHost,
    ) -> Result<(State, i64, Vec<TraceEvent>), String> {
        if !crate::eval::eval_card_filter(&crate::card_play::replay_eligible_filter(), card)? {
            return Ok((state, 0, Vec::new()));
        }
        let mut matches: Vec<(String, PowerEntry, crate::ast::CardPlayRule)> =
            crate::card_play::CardPlayRuleOps::matching(&state, owner, card)?
                .into_iter()
                .filter(|(_, _, rule)| rule.copies > 0)
                .collect();
        matches.sort_by(|(ka, _, ra), (kb, _, rb)| {
            (-rb.copies).cmp(&(-ra.copies)).reverse().then(ka.cmp(kb))
        });
        // Exact Elixir sort_by: {-rule.copies, key} ascending -> highest copies first, then smallest key.
        matches
            .sort_by(|(ka, _, ra), (kb, _, rb)| rb.copies.cmp(&ra.copies).then_with(|| ka.cmp(kb)));

        let Some((_, entry, rule)) = matches.into_iter().next() else {
            return Ok((state, 0, Vec::new()));
        };
        let (next, mut res) = Self::resolve(
            state,
            &PowerChange {
                op: "remove_power".to_owned(),
                owner: Target::Id(owner.to_owned()),
                power: Box::new((*entry.definition).clone()),
                amount: Quantity::literal("count", 1),
            },
            host,
        )?;
        res.op = "replay_grant_reserved".to_owned();
        Ok((next, rule.copies, vec![res]))
    }

    pub fn consume_card_play(
        mut state: State,
        owner: &str,
        card: &Card,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let candidates: Vec<PowerEntry> = state
            .powers
            .get(owner)
            .map(|m| {
                m.values()
                    .filter(|entry| {
                        if let Some(r) = &entry.definition.restriction {
                            PowerRestrictionOps::is_budget(Some(r))
                                && entry.stacks >= r.spend
                                && !PowerRestrictionOps::is_exempt(r, card)
                        } else {
                            false
                        }
                    })
                    .cloned()
                    .collect()
            })
            .unwrap_or_default();

        let mut trace = Vec::new();
        for entry in candidates {
            let spend = entry.definition.restriction.as_ref().map_or(1, |r| r.spend);
            let after_count = entry.stacks - spend;
            state = Self::put_instance(state, owner, &entry.definition, after_count, true)?;
            let mut tr = TraceEvent::new("card_play_budget_spent");
            tr.owner = Some(owner.to_owned());
            tr.amount = Some(spend);
            tr.before_count = Some(entry.stacks);
            tr.after_count = Some(after_count);
            tr.metadata = Some(serde_json::json!({ "power_key": entry.definition.key }));
            trace.push(tr);
        }
        Ok((state, trace))
    }

    pub(crate) fn put_instance(
        mut state: State,
        owner: &str,
        power: &Power,
        stacks: i64,
        present: bool,
    ) -> Result<State, String> {
        let mut owner_powers = state.powers.get(owner).cloned().unwrap_or_default();
        if present {
            owner_powers.insert(
                power.key.clone(),
                PowerEntry {
                    definition: crate::types::Shared::new(power.clone()),
                    stacks,
                },
            );
        } else {
            owner_powers.remove(&power.key);
        }
        if owner_powers.is_empty() {
            state.powers.remove(owner);
        } else {
            state.powers.insert(owner.to_owned(), owner_powers);
        }

        let prefix = Self::prefix(owner, &power.key);
        state
            .reactions
            .triggers
            .retain(|id, _| !id.starts_with(&prefix));

        if present && stacks > 0 {
            for (slot, trigger, captured_stacks) in PowerOps::ability_entries(power, stacks) {
                let bound = Self::bind_trigger(&state, &trigger, owner, captured_stacks)?;
                state
                    .reactions
                    .triggers
                    .insert(format!("{prefix}{slot}"), bound);
            }
        }
        Ok(state)
    }

    fn bind_trigger(
        state: &State,
        trigger: &Trigger,
        owner: &str,
        stacks: i64,
    ) -> Result<Trigger, String> {
        let mut bindings = Bindings::default();
        if state.actor(owner)?.role == ActorRole::Enemy {
            let players: Vec<&String> = state
                .actors
                .iter()
                .filter(|(_, a)| a.role == ActorRole::Player)
                .map(|(id, _)| id)
                .collect();
            if players.len() == 1 {
                bindings.row_player = Some(players[0].clone());
                bindings.all_players = Some(players[0].clone());
            }
        }
        PowerOps::bind(trigger, owner, stacks, &bindings)
    }

    pub fn expiring_after_end_turn(state: &State, owner: &str) -> bool {
        state.powers.get(owner).is_some_and(|m| {
            m.values()
                .any(|entry| entry.definition.duration == "end_turn")
        })
    }

    pub fn expire_after_end_turn(
        state: State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        Self::expire_matching(state, owner, "end_turn", "end_turn_expiry", host)
    }

    pub fn expire_before_turn_start(
        state: State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        Self::expire_matching(state, owner, "next_turn", "next_turn_expiry", host)
    }

    pub fn expire_after_turn_reset(
        state: State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        Self::expire_matching(state, owner, "after_reset", "after_reset_expiry", host)
    }

    pub fn expire_after_attack(
        state: State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        Self::expire_matching(state, owner, "attack_end", "attack_end_expiry", host)
    }

    pub fn tick_enemy_action(
        mut state: State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>, Vec<RuntimeRule>), String> {
        let entries: Vec<PowerEntry> = Self::sources(&state, owner)
            .into_iter()
            .filter(|(_, entry)| entry.definition.duration == "enemy_action")
            .map(|(_, entry)| entry.clone())
            .collect();
        let mut trace = Vec::new();
        let mut bodies = Vec::new();
        for entry in entries {
            let power = entry.definition.clone();
            let (next, mut res) = Self::resolve(
                state,
                &PowerChange {
                    op: "remove_power".to_owned(),
                    owner: Target::Id(owner.to_owned()),
                    power: Box::new((*power).clone()),
                    amount: Quantity::literal("count", 1),
                },
                host,
            )?;
            res.reason = Some("enemy_action_countdown".to_owned());
            state = next;
            trace.push(res);
            if entry.stacks == 1 {
                if let Some(expiry) = &power.expiry {
                    let bound = bind_rule_targets(
                        &RuntimeRule::from((**expiry).clone()),
                        &Bindings::with_self(owner),
                    )?;
                    bodies.push(bound);
                }
            }
        }
        Ok((state, trace, bodies))
    }

    fn expire_matching(
        mut state: State,
        owner: &str,
        duration: &str,
        reason: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let matching: Vec<PowerEntry> = Self::sources(&state, owner)
            .into_iter()
            .filter(|(_, entry)| entry.definition.duration == duration)
            .map(|(_, entry)| entry.clone())
            .collect();
        let mut trace = Vec::new();
        for entry in matching {
            let (next, mut res) = Self::resolve(
                state,
                &PowerChange {
                    op: "remove_power".to_owned(),
                    owner: Target::Id(owner.to_owned()),
                    power: Box::new((*entry.definition).clone()),
                    amount: Quantity::literal("count", entry.stacks),
                },
                host,
            )?;
            res.reason = Some(reason.to_owned());
            state = next;
            trace.push(res);
        }
        Ok((state, trace))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        let mut expected: BTreeMap<String, Trigger> = BTreeMap::new();
        for (owner, powers) in &state.powers {
            let _ = state.actor(owner)?;
            for (key, entry) in powers {
                if entry.definition.key != *key
                    || entry.stacks < 0
                    || (entry.stacks == 0
                        && !PowerRestrictionOps::is_budget(entry.definition.restriction.as_ref()))
                    || entry
                        .definition
                        .max_stacks
                        .is_some_and(|m| entry.stacks > m)
                {
                    return Err("invalid Power instance".to_owned());
                }
                if entry.stacks > 0 {
                    let prefix = Self::prefix(owner, key);
                    for (slot, trigger, captured_stacks) in
                        PowerOps::ability_entries(&entry.definition, entry.stacks)
                    {
                        let bound = Self::bind_trigger(state, &trigger, owner, captured_stacks)?;
                        expected.insert(format!("{prefix}{slot}"), bound);
                    }
                }
            }
        }
        let actual: BTreeMap<String, Trigger> = state
            .reactions
            .triggers
            .iter()
            .filter(|(id, _)| id.starts_with("@power/"))
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect();
        if actual != expected {
            return Err("Power stacks and installed abilities disagree".to_owned());
        }
        Ok(())
    }
}

/// Independent finite-round Power instances matching `Spire.TimedPower`.
pub struct TimedPowerOps;

impl TimedPowerOps {
    pub fn resolve(
        state: State,
        rule: &TimedPower,
        host: &dyn EvalHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?;
        let remaining = eval_quantity(&rule.remaining, &state, None, host)?;
        if remaining <= 0 {
            return Err("timed Power duration must be positive".to_owned());
        }
        let first_trigger = rule
            .power
            .triggers
            .first()
            .ok_or_else(|| "timed Power requires one callback trigger".to_owned())?;
        let trigger = PowerOps::bind(first_trigger, owner, 1, &Bindings::default())?;
        let callback = match rule.activation.as_str() {
            "each_tick" => RuntimeRule::from((*trigger.body).clone()),
            "expiry_only" if remaining == 1 => RuntimeRule::from((*trigger.body).clone()),
            "except_final" if remaining > 1 => RuntimeRule::from((*trigger.body).clone()),
            "expiry_only" | "except_final" => RuntimeRule::empty_sequence(),
            other => return Err(format!("unknown timed Power activation: {other}")),
        };
        let tail = if remaining == 1 {
            rule.expiry
                .as_ref()
                .map(|e| RuntimeRule::from((**e).clone()))
                .unwrap_or_else(RuntimeRule::empty_sequence)
        } else {
            RuntimeRule::Ast(Rule::TimedPower(TimedPower {
                owner: rule.owner.clone(),
                power: rule.power.clone(),
                remaining: Quantity::literal("count", remaining - 1),
                activation: rule.activation.clone(),
                expiry: rule.expiry.clone(),
            }))
        };
        let mut scheduled = trigger;
        scheduled.body = Box::new(Rule::from(RuntimeRule::sequence(vec![callback, tail])));
        let (next, id) = Reactions::schedule(state, scheduled)?;
        let mut tr = TraceEvent::new("timed_power");
        tr.owner = Some(owner.to_owned());
        tr.trigger = Some(id);
        tr.amount = Some(remaining);
        Ok((next, tr))
    }
}

/// Optional play-phase activation for Powers and Relics matching `Spire.ActivePower`.
pub struct ActivePowerOps;

impl ActivePowerOps {
    pub fn remaining(state: &State, owner: &str, key: &str) -> Option<i64> {
        let entry = state.powers.get(owner)?.get(key)?;
        let active = entry.definition.active.as_ref()?;
        if entry.stacks <= 0 {
            return Some(0);
        }
        let id = PowerChangeOps::active_id(owner, key);
        let turn_rem = active
            .max_per_turn
            .map(|lim| (lim - state.reactions.turn_uses.get(&id).copied().unwrap_or(0)).max(0));
        let combat_rem = active
            .max_per_combat
            .map(|lim| (lim - state.reactions.combat_uses.get(&id).copied().unwrap_or(0)).max(0));
        match (turn_rem, combat_rem) {
            (None, None) => None,
            (Some(a), None) => Some(a),
            (None, Some(b)) => Some(b),
            (Some(a), Some(b)) => Some(a.min(b)),
        }
    }

    pub fn available(
        state: &State,
        owner: &str,
        timing: &str,
        host: &dyn RuleHost,
    ) -> Result<Vec<String>, String> {
        if state.outcome() != Outcome::Ongoing
            || state.pending_choice.is_some()
            || !state.reaction_continuations.is_empty()
            || !state.reactions.pending.is_empty()
        {
            return Ok(Vec::new());
        }
        let event_type = EventType::from_name(timing)?;
        let ev = Event::count(event_type, owner, 1)?;
        let mut out = Vec::new();
        if let Some(powers) = state.powers.get(owner) {
            for (key, entry) in powers {
                if let Some(active) = &entry.definition.active {
                    if active.event == timing
                        && entry.stacks > 0
                        && Reactions::activatable(
                            state,
                            &PowerChangeOps::active_id(owner, key),
                            &ev,
                            host,
                        )?
                    {
                        out.push(key.clone());
                    }
                }
            }
        }
        Ok(out)
    }

    pub fn activate(
        state: State,
        owner: &str,
        key: &str,
        timing: &str,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let (queued, id) = Self::reserve(state, owner, key, timing, host)?;
        let marker = Self::marker(owner, key, timing);
        match Reactions::resolve(queued, id, options, host)? {
            TransitionResult::Ok { state, trace } => {
                let mut full = Vec::with_capacity(trace.len() + 1);
                full.push(marker);
                full.extend(trace);
                Ok(TransitionResult::Ok { state, trace: full })
            }
            TransitionResult::Chance {
                state,
                trace,
                blocked_effect,
            } => {
                let mut full = Vec::with_capacity(trace.len() + 1);
                full.push(marker);
                full.extend(trace);
                Ok(TransitionResult::Chance {
                    state,
                    trace: full,
                    blocked_effect,
                })
            }
        }
    }

    pub fn preview_transition(
        state: State,
        owner: &str,
        key: &str,
        timing: &str,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let (queued, id) = Self::reserve(state, owner, key, timing, host)?;
        let marker = Self::marker(owner, key, timing);
        match Reactions::preview_transition(queued, id, options, host)? {
            TransitionResult::Ok { state, trace } => {
                let mut full = Vec::with_capacity(trace.len() + 1);
                full.push(marker);
                full.extend(trace);
                Ok(TransitionResult::Ok { state, trace: full })
            }
            TransitionResult::Chance {
                state,
                trace,
                blocked_effect,
            } => {
                let mut full = Vec::with_capacity(trace.len() + 1);
                full.push(marker);
                full.extend(trace);
                Ok(TransitionResult::Chance {
                    state,
                    trace: full,
                    blocked_effect,
                })
            }
        }
    }

    fn reserve(
        state: State,
        owner: &str,
        key: &str,
        timing: &str,
        host: &dyn RuleHost,
    ) -> Result<(State, u64), String> {
        if !Self::available(&state, owner, timing, host)?
            .iter()
            .any(|k| k == key)
        {
            return Err("Power activation is unavailable".to_owned());
        }
        let event_type = EventType::from_name(timing)?;
        let ev = Event::count(event_type, owner, 1)?;
        Reactions::activate(state, &PowerChangeOps::active_id(owner, key), &ev, host)
    }

    fn marker(owner: &str, key: &str, timing: &str) -> TraceEvent {
        let op = if timing == "activate_item" {
            "relic_activated"
        } else {
            "power_activated"
        };
        let mut tr = TraceEvent::new(op);
        tr.owner = Some(owner.to_owned());
        tr.metadata = Some(serde_json::json!({ "power": key }));
        tr
    }
}

/// Relic installation and uninstallation matching `Spire.Relic`.
pub struct RelicOps;

impl RelicOps {
    pub fn install(
        mut state: State,
        owner: &str,
        relic: &Relic,
        host: &dyn EvalHost,
    ) -> Result<State, String> {
        if relic.inventory_marker {
            return Ok(state);
        }
        let mut actor = state.actor(owner)?.clone();
        if actor.role != ActorRole::Player {
            return Err("only players can equip relics".to_owned());
        }
        if relic.orb_board.as_deref() == Some("prismatic") && actor.orb_board.is_none() {
            actor.orb_board = Some(OrbBoard::Prismatic);
            actor.orb_slots = OrbBoard::Prismatic.initial_slots();
            state.put_actor(owner, actor)?;
        }
        let (mut next, _) = PowerChangeOps::install_item(
            state,
            owner,
            "relic",
            &relic.key,
            &relic.abilities,
            host,
        )?;
        if let Some(control) = &relic.die_control {
            let id = PowerChangeOps::item_key("relic", &relic.key)?;
            let bound = DieControl {
                struct_tag: control.struct_tag,
                mode: control.mode.clone(),
                delta: control.delta,
                max_uses: control.max_uses,
                condition: crate::eval::bind_condition_targets(
                    &control.condition,
                    &Bindings {
                        self_actor: Some(owner.to_owned()),
                        target: Some(owner.to_owned()),
                        ..Bindings::default()
                    },
                )?,
            };
            next = DieControlOps::register(next, id, bound)?;
        }
        Ok(next)
    }

    pub fn uninstall(
        mut state: State,
        owner: &str,
        key: &str,
        host: &dyn EvalHost,
    ) -> Result<State, String> {
        let source = PowerChangeOps::item_key("relic", key)?;
        let Some(entry) = state
            .powers
            .get(owner)
            .and_then(|m| m.get(&source))
            .cloned()
        else {
            return Ok(state);
        };
        let (next, _) = PowerChangeOps::resolve(
            state,
            &PowerChange {
                op: "remove_power".to_owned(),
                owner: Target::Id(owner.to_owned()),
                power: Box::new((*entry.definition).clone()),
                amount: Quantity::literal("count", entry.stacks),
            },
            host,
        )?;
        state = next;
        state.die_controls.remove(&source);
        state.die_control_uses.remove(&source);
        Ok(state)
    }
}

/// Reusable pre-lock die control matching `Spire.DieControl`.
pub struct DieControlOps;

impl DieControlOps {
    pub fn register(mut state: State, id: String, control: DieControl) -> Result<State, String> {
        validate_die_control(&control)?;
        if state.die_controls.contains_key(&id) {
            return Err("duplicate die-control instance".to_owned());
        }
        state.die_controls.insert(id, control);
        Ok(state)
    }

    pub fn available(state: &State, host: &dyn EvalHost) -> Result<Vec<String>, String> {
        if state.die.locked || state.die.face.is_none() {
            return Ok(Vec::new());
        }
        let mut out = Vec::new();
        for (id, control) in &state.die_controls {
            let uses = state.die_control_uses.get(id).copied().unwrap_or(0);
            if uses < control.max_uses && eval_condition(&control.condition, state, None, host)? {
                out.push(id.clone());
            }
        }
        Ok(out)
    }

    pub fn choices(state: &State, host: &dyn EvalHost) -> Result<Vec<CombatAction>, String> {
        let mut out = Vec::new();
        for id in Self::available(state, host)? {
            let control = &state.die_controls[&id];
            if control.mode == "select" {
                for face in 1..=6 {
                    if Some(face) != state.die.face {
                        out.push(CombatAction::DieControl {
                            id: id.clone(),
                            choice: Some(face),
                        });
                    }
                }
            } else {
                out.push(CombatAction::DieControl { id, choice: None });
            }
        }
        Ok(out)
    }

    pub fn use_control(
        mut state: State,
        owner: &str,
        id: &str,
        choice: Option<i64>,
        preview: bool,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let legal = Self::choices(&state, host)?;
        let action = CombatAction::DieControl {
            id: id.to_owned(),
            choice,
        };
        if !legal.contains(&action) {
            return Err("die control is not available".to_owned());
        }
        let control = state.die_controls[id].clone();
        match control.mode.as_str() {
            "reroll" => {
                state = Self::charge(state, id)?;
                let mut marker = TraceEvent::new("die_control_used");
                marker.reason = Some(id.to_owned());
                marker.kind = Some("reroll".to_owned());
                let roll_effect = Effect {
                    op: "roll_die".to_owned(),
                    target: EffectTarget::Target(Target::Id(owner.to_owned())),
                    amount: Quantity::literal("count", 6),
                    source: None,
                };
                if preview {
                    state.die.pending = None;
                    state.die.face = state.die.initial;
                    Ok(TransitionResult::Chance {
                        state,
                        trace: vec![marker],
                        blocked_effect: Resolver::chance(&roll_effect),
                    })
                } else {
                    let (next, roll) = Resolver::resolve(state, &roll_effect, None, host)?;
                    Ok(TransitionResult::Ok {
                        state: next,
                        trace: vec![marker, roll],
                    })
                }
            }
            "adjust" => {
                let initial = state
                    .die
                    .initial
                    .ok_or_else(|| "die missing initial face".to_owned())?;
                let adj = (initial - 1 + control.delta).rem_euclid(6) + 1;
                let face =
                    if state.die.pending.as_deref() == Some(id) && state.die.face == Some(adj) {
                        initial
                    } else {
                        adj
                    };
                let (next, tr) = Self::tentative(state, id, face)?;
                Ok(TransitionResult::Ok {
                    state: next,
                    trace: vec![tr],
                })
            }
            "select" => {
                let face = choice.ok_or_else(|| "select die control requires a face".to_owned())?;
                let (next, tr) = Self::tentative(state, id, face)?;
                Ok(TransitionResult::Ok {
                    state: next,
                    trace: vec![tr],
                })
            }
            other => Err(format!("unknown die control mode: {other}")),
        }
    }

    pub fn commit(mut state: State) -> Result<(State, Vec<TraceEvent>), String> {
        let Some(id) = state.die.pending.clone() else {
            return Ok((state, Vec::new()));
        };
        if state.die.face == state.die.initial {
            return Err("unchanged die cannot have a pending control".to_owned());
        }
        state = Self::charge(state, &id)?;
        state.die.pending = None;
        let mut tr = TraceEvent::new("die_control_committed");
        tr.reason = Some(id);
        Ok((state, vec![tr]))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        for (id, control) in &state.die_controls {
            if id.is_empty() {
                return Err("invalid die-control id".to_owned());
            }
            validate_die_control(control)?;
        }
        for (id, &uses) in &state.die_control_uses {
            let Some(control) = state.die_controls.get(id) else {
                return Err("die-control usage references unknown control".to_owned());
            };
            if uses < 0 || uses > control.max_uses {
                return Err("invalid die-control usage".to_owned());
            }
        }
        if let Some(pending_id) = &state.die.pending {
            let control = state
                .die_controls
                .get(pending_id)
                .ok_or_else(|| "pending die control missing".to_owned())?;
            let uses = state.die_control_uses.get(pending_id).copied().unwrap_or(0);
            if !matches!(control.mode.as_str(), "adjust" | "select") || uses >= control.max_uses {
                return Err("invalid pending die-control commitment".to_owned());
            }
            if control.mode == "adjust" {
                let initial = state.die.initial.unwrap_or(0);
                let expected = (initial - 1 + control.delta).rem_euclid(6) + 1;
                if state.die.face != Some(expected) {
                    return Err("pending adjustment does not match the die".to_owned());
                }
            }
        }
        Ok(())
    }

    fn tentative(mut state: State, id: &str, face: i64) -> Result<(State, TraceEvent), String> {
        let pending = if Some(face) == state.die.initial {
            None
        } else {
            Some(id.to_owned())
        };
        let die = Die {
            initial: state.die.initial,
            face: Some(face),
            locked: state.die.locked,
            pending,
        };
        die.validate()?;
        state.die = die;
        let mut tr = TraceEvent::new("die_tentative");
        tr.reason = Some(id.to_owned());
        tr.face = Some(face);
        Ok((state, tr))
    }

    fn charge(mut state: State, id: &str) -> Result<State, String> {
        let control = state
            .die_controls
            .get(id)
            .ok_or_else(|| format!("unknown die control: {id}"))?;
        let uses = state.die_control_uses.get(id).copied().unwrap_or(0);
        if uses >= control.max_uses {
            return Err("die-control uses exhausted".to_owned());
        }
        state.die_control_uses.insert(id.to_owned(), uses + 1);
        Ok(state)
    }
}

/// Die-relic ability duplication matching `Spire.DieAbilityCopy`.
pub struct DieAbilityCopyOps;

impl DieAbilityCopyOps {
    pub fn expand(
        state: &State,
        rule: &DieAbilityCopy,
        host: &dyn EvalHost,
    ) -> Result<RuntimeRule, String> {
        let owner = resolve_target_id(&rule.owner)?;
        let mut candidates: Vec<RuntimeRule> = Vec::new();
        for (key, entry) in PowerChangeOps::sources(state, owner) {
            if PowerChangeOps::source_kind(key) != "relic" || entry.stacks <= 0 {
                continue;
            }
            for trigger in &entry.definition.triggers {
                if trigger.event == "die_locked"
                    && !matches!(trigger.body.as_ref(), Rule::DieAbilityCopy(_))
                {
                    for &face in &rule.faces {
                        let ev = Event::new(
                            EventType::DieLocked,
                            owner,
                            Quantity::literal("die_face", face),
                            None,
                            None,
                        )?;
                        let bound =
                            PowerOps::bind(trigger, owner, entry.stacks, &Bindings::default())?;
                        let captured = crate::events::capture_trigger(&bound, &ev)?;
                        if eval_condition(&captured.condition, state, None, host)? {
                            let body = if captured.resolution_condition == Condition::always() {
                                RuntimeRule::from((*captured.body).clone())
                            } else {
                                RuntimeRule::Ast(Rule::Program(Program::Conditional {
                                    condition: captured.resolution_condition,
                                    yes: captured.body,
                                    no: Box::new(Rule::empty_sequence()),
                                }))
                            };
                            if !candidates.contains(&body) {
                                candidates.push(body);
                            }
                        }
                    }
                }
            }
        }
        match candidates.len() {
            0 => Ok(RuntimeRule::from((*rule.fallback).clone())),
            1 => Ok(candidates.into_iter().next().expect("checked len == 1")),
            _ => Ok(RuntimeRule::Ast(Rule::ChooseOption(
                crate::ast::ChooseOption {
                    owner: Target::Id(owner.to_owned()),
                    options: candidates.into_iter().map(Rule::from).collect(),
                },
            ))),
        }
    }
}

/// Run-item handoff suspension matching `Spire.RunItemHandoff`.
pub struct RunItemHandoffOps;

impl RunItemHandoffOps {
    pub fn suspend(mut state: State, rule: &RunItemHandoff) -> Result<(State, TraceEvent), String> {
        if state.run_item_request.is_some() {
            return Err("a run item request is already open".to_owned());
        }
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        state.run_item_request = Some(rule.clone());
        let mut tr = TraceEvent::new("run_item_requested");
        tr.owner = Some(owner);
        Ok((state, tr))
    }
}

/// Helper to construct an owner-scoped die trigger matching `Spire.Relic.die_trigger/3`.
pub fn die_trigger(owner: Target, faces: &[i64], body: RuntimeRule) -> Result<Trigger, String> {
    if faces.is_empty() || !faces.iter().all(|f| (1..=6).contains(f)) {
        return Err("die trigger requires valid faces 1..=6".to_owned());
    }
    let conds: Vec<Condition> = faces
        .iter()
        .map(|&f| {
            Condition::Eq(
                Quantity {
                    struct_tag: Default::default(),
                    unit: "die_face".to_owned(),
                    expression: QuantityExpr::EventAmount,
                },
                Quantity::literal("die_face", f),
            )
        })
        .collect();
    let mut trig = simple_trigger(EventType::DieLocked, body, Some(owner), None);
    trig.condition = Condition::Any(conds);
    Ok(trig)
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::ast::{HitBonus, PowerRestriction, StructTag};
    use crate::catalog::BoardGameCatalog;
    use crate::eval::NoopEvalHost;
    use crate::state::Zones;

    #[derive(Debug, Default)]
    pub struct MockEnemyHost;

    impl EnemyHost for MockEnemyHost {
        fn intended_hits(&self, _state: &State, _enemy: &str) -> Result<i64, String> {
            Ok(0)
        }
        fn attacking_enemy_count(&self, _state: &State) -> Result<i64, String> {
            Ok(0)
        }
        fn enemy_arrival_reserve(
            &self,
            state: State,
            _consequence: &TraceEvent,
        ) -> Result<State, String> {
            Ok(state)
        }
        fn enemy_regrowth_reserve(
            &self,
            state: State,
            _consequence: &TraceEvent,
        ) -> Result<State, String> {
            Ok(state)
        }
        fn enemy_recovery_attempt(
            &self,
            state: State,
            _owner: &str,
            at_zero: Actor,
        ) -> Result<(State, Actor, Option<EnemyRecoveryTrace>), String> {
            Ok((state, at_zero, None))
        }
        fn reselect_die(&self, state: State) -> Result<State, String> {
            Ok(state)
        }
        fn execute_summon(
            &self,
            state: State,
            _rule: &Summon,
            _preview: bool,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_enemy_escape(
            &self,
            state: State,
            _rule: &EnemyEscape,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
    }

    fn base_state() -> State {
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert(
            "e".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut s = State::new(actors, 7).unwrap();
        s.put_zones("p", Zones::new()).unwrap();
        s
    }

    fn simple_power(key: &str) -> Power {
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

    #[test]
    fn base64_url_encoding_matches_elixir() {
        assert_eq!(base64_url_encode("p"), "cA");
        assert_eq!(
            base64_url_encode("BoardGame:BurningBlood"),
            "Qm9hcmRHYW1lOkJ1cm5pbmdCbG9vZA"
        );
        assert_eq!(base64_url_encode("c1"), "YzE");
    }

    #[test]
    fn power_change_timed_power_and_restrictions_work() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let mut state = base_state();

        let mut p = simple_power("test_end_turn");
        p.duration = "end_turn".to_owned();
        p.hit_bonuses.push(HitBonus {
            struct_tag: StructTag::default(),
            condition: Condition::always(),
            amount: Quantity {
                struct_tag: StructTag::default(),
                unit: "damage".to_owned(),
                expression: QuantityExpr::As(Box::new(Quantity {
                    struct_tag: StructTag::default(),
                    unit: "count".to_owned(),
                    expression: QuantityExpr::Power("stacks".to_owned()),
                })),
            },
            applies_to: "all_hits".to_owned(),
            binding: "owner".to_owned(),
        });

        let (s1, _) = PowerChangeOps::resolve(
            state,
            &PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("p".to_owned()),
                power: Box::new(p.clone()),
                amount: Quantity::literal("count", 2),
            },
            &host,
        )
        .unwrap();
        state = s1;
        assert_eq!(
            PowerOps::hit_bonus(&state, "p", "ordinary", None, &host).unwrap(),
            2
        );
        assert!(PowerChangeOps::expiring_after_end_turn(&state, "p"));
        let (state, expiry_trace) =
            PowerChangeOps::expire_after_end_turn(state, "p", &host).unwrap();
        assert_eq!(expiry_trace.len(), 1);
        assert!(!PowerChangeOps::expiring_after_end_turn(&state, "p"));
        PowerChangeOps::validate_state(&state).unwrap();

        // Card-play budget restriction stays present at 0 stacks
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let strike = &bg.cards["BGStrike_R"];
        let mut budget = simple_power("choker");
        budget.restriction = Some(PowerRestriction {
            struct_tag: StructTag::default(),
            op: "card_play_budget".to_owned(),
            spend: 1,
            minimum_to_play: 1,
            exempt_tags: Vec::new(),
        });
        let (s2, _) = PowerChangeOps::resolve(
            state,
            &PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("p".to_owned()),
                power: Box::new(budget),
                amount: Quantity::literal("count", 1),
            },
            &host,
        )
        .unwrap();
        assert!(!PowerOps::card_play_blocked(&s2, "p", strike));
        let (s3, _) = PowerChangeOps::consume_card_play(s2, "p", strike).unwrap();
        assert!(PowerOps::card_play_blocked(&s3, "p", strike));
        PowerChangeOps::validate_state(&s3).unwrap();

        // TimedPower schedules one-shot trigger
        let mut tp_def = simple_power("bomb");
        tp_def.triggers.push(simple_trigger(
            EventType::TurnEnd,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Binding("self".to_owned())),
                amount: Quantity::literal("block", 3),
                source: None,
            })),
            Some(Target::Binding("self".to_owned())),
            None,
        ));
        let tp = TimedPower {
            owner: Target::Id("p".to_owned()),
            power: Box::new(tp_def),
            remaining: Quantity::literal("count", 2),
            activation: "each_tick".to_owned(),
            expiry: Some(Box::new(Rule::empty_sequence())),
        };
        let (s4, tr) = TimedPowerOps::resolve(s3, &tp, &host).unwrap();
        assert_eq!(tr.op, "timed_power");
        assert!(s4.reactions.triggers.contains_key("@scheduled/0"));
    }

    #[test]
    fn die_control_and_ability_copy_work() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let mut state = base_state();
        state.die = Die {
            initial: Some(3),
            face: Some(3),
            locked: false,
            pending: None,
        };
        state = DieControlOps::register(
            state,
            "@relic/test".to_owned(),
            DieControl {
                struct_tag: StructTag::default(),
                mode: "adjust".to_owned(),
                delta: 1,
                max_uses: 1,
                condition: Condition::always(),
            },
        )
        .unwrap();
        let TransitionResult::Ok { state, .. } =
            DieControlOps::use_control(state, "p", "@relic/test", None, false, &host).unwrap()
        else {
            panic!("expected Ok");
        };
        assert_eq!(state.die.face, Some(4));
        assert_eq!(state.die.pending.as_deref(), Some("@relic/test"));
        let (state, _) = DieControlOps::commit(state).unwrap();
        assert_eq!(state.die.pending, None);
        assert_eq!(state.die_control_uses["@relic/test"], 1);
        DieControlOps::validate_state(&state).unwrap();

        // Relic + DieAbilityCopy
        let mut rel_pow = simple_power("die_relic");
        rel_pow.triggers.push(
            die_trigger(
                Target::Binding("self".to_owned()),
                &[4],
                RuntimeRule::Ast(Rule::Effect(Effect {
                    op: "gain_block".to_owned(),
                    target: EffectTarget::Target(Target::Binding("self".to_owned())),
                    amount: Quantity::literal("block", 5),
                    source: None,
                })),
            )
            .unwrap(),
        );
        let relic = Relic {
            struct_tag: StructTag::default(),
            key: "TestDieRelic".to_owned(),
            abilities: rel_pow,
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
        let state = RelicOps::install(state, "p", &relic, &NoopEvalHost).unwrap();
        let copy_rule = DieAbilityCopy {
            owner: Target::Id("p".to_owned()),
            faces: vec![4],
            fallback: Box::new(Rule::empty_sequence()),
        };
        let expanded = DieAbilityCopyOps::expand(&state, &copy_rule, &NoopEvalHost).unwrap();
        assert!(matches!(expanded, RuntimeRule::Ast(Rule::Effect(_))));
    }
}
