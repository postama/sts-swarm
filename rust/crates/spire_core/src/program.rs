//! AST rule interpreter, `RuleHost` cross-milestone boundary trait, continuation stack,
//! target/event/context binding, and lethal termination bypass matching `Spire.Program`.

use crate::ast::{
    Autoplay, CardAttachment, CardCopy, CardCostGrant, CardEconomy, CardFilter, CardHistory,
    CardMove, CardRef, CardReplay, CardRetention, CardSupply, ChooseCards, ChooseEnemy,
    ChooseOption, ChoosePlayer, Condition, DieAbilityCopy, DrawAndPlay, DrawBranch, DrawControl,
    Effect, EffectTarget, EnemyEscape, FinishCard, FinishScry, HistoryCopy, HitTargets, Orbs,
    PotionReward, PowerChange, Program, Quantity, QuantityExpr, Rule, RunItemHandoff, Scry, Shivs,
    Shuffle, StanceChange, Summon, Target, TimedPower,
};
use crate::catalog::{Card, Catalog, Power};
use crate::choices::Choices;
use crate::eval::{
    bind_card_ref, bind_condition_event, bind_condition_play, bind_condition_targets,
    bind_enemy_selection_targets, bind_quantity_event, bind_quantity_play, bind_quantity_targets,
    bind_target, eval_card_filter, eval_condition, eval_quantity, resolve_enemy_selection,
    resolve_target_id, Bindings, EvalHost, PlayContext,
};
use crate::events::{bind_deferred_context, bind_deferred_targets, resolve_deferred};
use crate::resolver::{
    BlockedEffect, DefeatBonusOps, EnemyRecoveryTrace, Hits, HitsOptions, HpLossGuardOps,
    LethalRevival, PreviewResult, Resolver, SelectedHitsOps, TraceEvent, TransitionResult,
    VirtualAttackOps,
};
use crate::state::State;
use crate::types::{Actor, Outcome, ReactionContinuation, RuntimeRule};

/// Outcome returned by `RuleHost` when executing an M2b or M3 `RuntimeRule`.
#[derive(Debug, Clone, PartialEq)]
pub enum HostRuleOutcome {
    Done {
        state: State,
        trace: Vec<TraceEvent>,
    },
    Expand {
        state: State,
        trace: Vec<TraceEvent>,
        body: RuntimeRule,
    },
    Reactions {
        state: State,
        trace: Vec<TraceEvent>,
        rest: Vec<RuntimeRule>,
    },
    Chance {
        state: State,
        trace: Vec<TraceEvent>,
        blocked_effect: BlockedEffect,
    },
}

/// Cross-milestone host trait decoupling M2a (`events`, `resolver`, `program`, `choices`)
/// from M2b (`card_play`, `powers`, `subsystems`) and M3 (`enemies`, `combat`).
pub trait RuleHost: EvalHost {
    // --- Events / Reactions hooks ---
    fn expire_after_attack(&self, state: State, owner: &str) -> Result<State, String>;
    fn flush_terminal_attachments(&self, state: State) -> Result<State, String>;

    // --- Resolver / Hits / Power / Enemy hooks ---
    fn resolve_draw(
        &self,
        state: State,
        effect: &Effect,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String>;

    fn preview_draw_transition(
        &self,
        state: State,
        effect: &Effect,
        catalog: Option<&Catalog>,
    ) -> Result<TransitionResult, String>;

    fn draw_uncertain(&self, state: &State, effect: &Effect) -> Result<bool, String>;

    fn apply_poison(&self, state: State, effect: &Effect) -> Result<(State, TraceEvent), String>;

    fn poison_selection_uncertain(&self, state: &State, effect: &Effect) -> Result<bool, String>;

    fn poison_selection_chance(
        &self,
        state: &State,
        effect: &Effect,
    ) -> Result<BlockedEffect, String>;

    fn resolve_poison_selection(
        &self,
        state: State,
        effect: &Effect,
    ) -> Result<(State, Vec<TraceEvent>), String>;

    fn limit_outgoing_damage(
        &self,
        state: &State,
        source: &str,
        amount: i64,
    ) -> Result<i64, String>;

    fn limit_hit(&self, state: &State, target: &str, amount: i64) -> Result<i64, String>;

    fn incoming_hit_bonus(&self, state: &State, target: &str) -> Result<i64, String>;

    fn hit_bonus(
        &self,
        state: &State,
        owner: &str,
        kind: &str,
        target: Option<&str>,
    ) -> Result<i64, String>;

    fn hp_floor(&self, state: &State, target: &str) -> Result<i64, String>;

    fn blocks_gain(&self, state: &State, owner: &str, resource: &str) -> Result<bool, String>;

    fn attack_retaliation(&self, state: &State, owner: &str) -> Result<i64, String>;

    fn damage_block_responses(
        &self,
        state: &State,
        owner: &str,
    ) -> Result<Vec<(Power, i64, Quantity)>, String>;

    fn remove_power(
        &self,
        state: State,
        owner: &str,
        power: &Power,
        stacks: i64,
    ) -> Result<(State, TraceEvent), String>;

    fn revive(&self, state: State, owner: &str) -> Result<(State, Option<LethalRevival>), String>;

    fn retire_defeated(&self, state: State, consequence: &TraceEvent) -> Result<State, String>;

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

    // --- Card lifecycle / movement / ordering hooks ---
    #[allow(clippy::too_many_arguments)]
    fn move_card(
        &self,
        state: State,
        owner: &str,
        card: &str,
        from: &str,
        to: &str,
        reason: &str,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String>;

    fn move_card_batch(
        &self,
        state: State,
        moves: &[CardMove],
        catalog: Option<&Catalog>,
    ) -> Result<(State, Vec<TraceEvent>), String>;

    fn order_card_copies(
        &self,
        state: &State,
        catalog: &Catalog,
        owner: &str,
        copies: &[String],
    ) -> Result<Vec<String>, String>;

    fn card_history_record(
        &self,
        state: State,
        owner: &str,
        source: Option<&str>,
        card: &Card,
        x_energy: i64,
        fixed_zero: bool,
    ) -> Result<State, String>;

    fn card_play_complete_or_wait(
        &self,
        state: State,
        owner: &str,
        copy: &str,
        card: &Card,
    ) -> Result<(State, TraceEvent), String>;

    // --- Scry / Shivs choice hooks ---
    fn scry_uncertain(&self, state: &State, rule: &Scry) -> Result<bool, String>;

    fn scry_suspend(
        &self,
        state: State,
        rule: &Scry,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String>;

    fn scry_prepare_discards(
        &self,
        state: State,
        rule: &Scry,
        selected: &[String],
        catalog: Option<&Catalog>,
    ) -> Result<(State, Vec<RuntimeRule>, Vec<TraceEvent>), String>;

    fn shiv_overflow_after_selection(
        &self,
        rule: &Shivs,
        selected: &[String],
    ) -> Result<Vec<RuntimeRule>, String>;

    // --- M2b & M3 RuntimeRule execution hooks ---
    fn execute_autoplay(
        &self,
        state: State,
        rule: &Autoplay,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_attachment(
        &self,
        state: State,
        rule: &CardAttachment,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_cost_grant(
        &self,
        state: State,
        rule: &CardCostGrant,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_economy(
        &self,
        state: State,
        rule: &CardEconomy,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_move(
        &self,
        state: State,
        rule: &CardMove,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_retention(
        &self,
        state: State,
        rule: &CardRetention,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_supply(
        &self,
        state: State,
        rule: &CardSupply,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_copy(
        &self,
        state: State,
        rule: &CardCopy,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_history(
        &self,
        state: State,
        rule: &CardHistory,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_card_replay(
        &self,
        state: State,
        rule: &CardReplay,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_finish_card(
        &self,
        state: State,
        rule: &FinishCard,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_finish_scry(
        &self,
        state: State,
        rule: &FinishScry,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_history_copy(
        &self,
        state: State,
        rule: &HistoryCopy,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_power_change(
        &self,
        state: State,
        rule: &PowerChange,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_timed_power(
        &self,
        state: State,
        rule: &TimedPower,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_die_ability_copy(
        &self,
        state: State,
        rule: &DieAbilityCopy,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_run_item_handoff(
        &self,
        state: State,
        rule: &RunItemHandoff,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_orbs(
        &self,
        state: State,
        rule: &Orbs,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_shivs(
        &self,
        state: State,
        rule: &Shivs,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_poison(&self, state: State) -> Result<HostRuleOutcome, String>;

    fn execute_stance_change(
        &self,
        state: State,
        rule: &StanceChange,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_draw_and_play(
        &self,
        state: State,
        rule: &DrawAndPlay,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_draw_branch(
        &self,
        state: State,
        rule: &DrawBranch,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_draw_control(
        &self,
        state: State,
        rule: &DrawControl,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_shuffle(
        &self,
        state: State,
        rule: &Shuffle,
        preview: bool,
    ) -> Result<HostRuleOutcome, String>;

    fn execute_potion_reward(
        &self,
        state: State,
        rule: &PotionReward,
        preview: bool,
        catalog: Option<&Catalog>,
    ) -> Result<HostRuleOutcome, String>;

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

/// Execution options (`combat`, `catalog`).
#[derive(Debug, Clone, Copy, Default)]
pub struct RunOptions<'a> {
    pub combat: bool,
    pub catalog: Option<&'a Catalog>,
}

#[derive(Debug, Clone, Copy)]
struct ExecutionMode<'a> {
    combat: bool,
    preview: bool,
    catalog: Option<&'a Catalog>,
}

enum ExecFlow {
    Done {
        state: State,
        trace: Vec<TraceEvent>,
    },
    Reactions {
        state: State,
        trace: Vec<TraceEvent>,
        rest: Vec<RuntimeRule>,
    },
    Chance {
        state: State,
        trace: Vec<TraceEvent>,
        blocked_effect: BlockedEffect,
    },
}

pub fn run(
    state: State,
    rule: &RuntimeRule,
    options: RunOptions<'_>,
    host: &dyn RuleHost,
) -> Result<TransitionResult, String> {
    if state.pending_choice.is_some() {
        return Err("resolve the pending choice before running another program".to_owned());
    }
    let mode = ExecutionMode {
        combat: options.combat,
        preview: false,
        catalog: options.catalog,
    };
    let flow = execute(state, rule, Vec::new(), mode, host)?;
    Ok(finalize_execution(flow, mode))
}

pub fn preview(
    state: State,
    rule: &RuntimeRule,
    options: RunOptions<'_>,
    host: &dyn RuleHost,
) -> Result<PreviewResult, String> {
    match preview_transition(state, rule, options, host)? {
        TransitionResult::Ok { state, trace } => Ok(crate::choices::result(state, trace)),
        TransitionResult::Chance {
            state,
            trace,
            blocked_effect,
        } => Ok(PreviewResult::RequiresChance {
            state,
            trace,
            blocked_effect,
        }),
    }
}

pub fn preview_transition(
    state: State,
    rule: &RuntimeRule,
    options: RunOptions<'_>,
    host: &dyn RuleHost,
) -> Result<TransitionResult, String> {
    if state.pending_choice.is_some() {
        return Err("resolve the pending choice before previewing another program".to_owned());
    }
    let mode = ExecutionMode {
        combat: options.combat,
        preview: true,
        catalog: options.catalog,
    };
    let flow = execute(state, rule, Vec::new(), mode, host)?;
    Ok(finalize_execution(flow, mode))
}

fn finalize_execution(flow: ExecFlow, mode: ExecutionMode<'_>) -> TransitionResult {
    match flow {
        ExecFlow::Reactions {
            mut state,
            trace,
            rest,
        } => {
            let frame = ReactionContinuation {
                body: RuntimeRule::sequence(rest),
                combat: mode.combat,
                catalog: mode.catalog.cloned(),
            };
            state.reaction_continuations.insert(0, frame);
            if let Some(req) = &mut state.run_item_request {
                req.suspended_frames = state.reaction_continuations.len() as i64;
            }
            TransitionResult::Ok { state, trace }
        }
        ExecFlow::Done { state, trace } => TransitionResult::Ok { state, trace },
        ExecFlow::Chance {
            state,
            trace,
            blocked_effect,
        } => TransitionResult::Chance {
            state,
            trace,
            blocked_effect,
        },
    }
}

pub fn resume_after_reactions(
    mut state: State,
    options: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<TransitionResult, String> {
    if state.run_item_request.is_some() {
        return Ok(TransitionResult::Ok {
            state,
            trace: Vec::new(),
        });
    }
    let Some(frame) = state.reaction_continuations.first().cloned() else {
        return Ok(TransitionResult::Ok {
            state,
            trace: Vec::new(),
        });
    };
    let terminal = frame.combat && state.outcome() != Outcome::Ongoing;
    if state.pending_choice.is_none() && (state.reactions.pending.is_empty() || terminal) {
        state.reaction_continuations.remove(0);
        let run_opts = RunOptions {
            combat: frame.combat,
            catalog: frame.catalog.as_ref().or(options.catalog),
        };
        let result = if preview_mode {
            preview_transition(state, &frame.body, run_opts, host)?
        } else {
            run(state, &frame.body, run_opts, host)?
        };
        after_result(result, options, preview_mode, host)
    } else {
        Ok(TransitionResult::Ok {
            state,
            trace: Vec::new(),
        })
    }
}

pub fn after_result(
    result: TransitionResult,
    options: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<TransitionResult, String> {
    match result {
        TransitionResult::Chance { .. } => Ok(result),
        TransitionResult::Ok { state, mut trace } => {
            match resume_after_reactions(state, options, preview_mode, host)? {
                TransitionResult::Ok {
                    state: done,
                    trace: more,
                } => {
                    trace.extend(more);
                    Ok(TransitionResult::Ok { state: done, trace })
                }
                TransitionResult::Chance {
                    state: done,
                    trace: more,
                    blocked_effect,
                } => {
                    trace.extend(more);
                    Ok(TransitionResult::Chance {
                        state: done,
                        trace,
                        blocked_effect,
                    })
                }
            }
        }
    }
}

pub fn append_completion(mut state: State, rule: RuntimeRule) -> Result<State, String> {
    let Some(frame) = state.reaction_continuations.first_mut() else {
        return Err("append_completion requires an active reaction continuation frame".to_owned());
    };
    frame.body = RuntimeRule::sequence(vec![frame.body.clone(), rule]);
    Ok(state)
}

/// Returns true for terminal cleanup rules that MUST execute even after combat outcome becomes Won/Lost
/// (`program.ex:761-784`).
fn bypasses_lethal_termination(rule: &RuntimeRule) -> bool {
    match rule {
        RuntimeRule::FinishScry(_) | RuntimeRule::FinishCard(_) => true,
        RuntimeRule::CardCopy(c) => c.op == "finish_card_copy",
        RuntimeRule::Ast(ast) => match ast {
            Rule::VirtualAttack(v) => v.op == "finish_virtual_attack",
            Rule::CardAttachment(a) => a.op == "release_card_attachment",
            Rule::SelectedHits(s) => s.op == "finish_selected_hits",
            Rule::CardMove(m) => m.reason == "expiry",
            Rule::Program(Program::Sequence(_)) => true,
            Rule::Runtime(inner) => bypasses_lethal_termination(inner),
            _ => false,
        },
        _ => false,
    }
}

#[inline(never)]
fn execute(
    state: State,
    rule: &RuntimeRule,
    trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    if mode.combat && state.outcome() != Outcome::Ongoing && !bypasses_lethal_termination(rule) {
        return Ok(ExecFlow::Done { state, trace });
    }
    execute_rule(state, rule, trace, mode, host)
}

#[inline(never)]
fn execute_rule(
    state: State,
    rule: &RuntimeRule,
    trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    match rule {
        RuntimeRule::Poison(_) => finish_host(host.execute_poison(state)?, trace, mode, host),
        RuntimeRule::CardCopy(c) => finish_host(
            host.execute_card_copy(state, c, mode.preview, mode.catalog)?,
            trace,
            mode,
            host,
        ),
        RuntimeRule::CardHistory(ch) => {
            finish_host(host.execute_card_history(state, ch)?, trace, mode, host)
        }
        RuntimeRule::CardReplay(cr) => finish_host(
            host.execute_card_replay(state, cr, mode.catalog)?,
            trace,
            mode,
            host,
        ),
        RuntimeRule::FinishScry(fs) => {
            finish_host(host.execute_finish_scry(state, fs)?, trace, mode, host)
        }
        RuntimeRule::FinishCard(fc) => finish_host(
            host.execute_finish_card(state, fc, mode.catalog)?,
            trace,
            mode,
            host,
        ),
        RuntimeRule::Ast(Rule::Runtime(inner)) => execute_rule(state, inner, trace, mode, host),
        RuntimeRule::Ast(Rule::RunItemEffect(_)) => {
            Err("RunItemEffect cannot be executed directly outside RunItemHandoff".to_owned())
        }
        RuntimeRule::Ast(Rule::Program(prog)) => execute_program_op(state, prog, trace, mode, host),
        RuntimeRule::Ast(Rule::Effect(effect)) => {
            execute_effect_op(state, effect, trace, mode, host)
        }
        RuntimeRule::Ast(
            Rule::DefeatBonus(_)
            | Rule::HpLossGuard(_)
            | Rule::SelectedHits(_)
            | Rule::Deferred(_)
            | Rule::VirtualAttack(_),
        ) => execute_m2a_rule(state, rule, trace, mode, host),
        RuntimeRule::Ast(
            Rule::ChooseCards(_)
            | Rule::ChooseOption(_)
            | Rule::ChoosePlayer(_)
            | Rule::ChooseEnemy(_)
            | Rule::Scry(_),
        ) => execute_choice_op(state, rule, trace, mode, host),
        RuntimeRule::Ast(
            Rule::Autoplay(_)
            | Rule::CardAttachment(_)
            | Rule::CardCostGrant(_)
            | Rule::CardEconomy(_)
            | Rule::CardMove(_)
            | Rule::CardRetention(_)
            | Rule::CardSupply(_)
            | Rule::HistoryCopy(_),
        ) => execute_host_card_op(state, rule, trace, mode, host),
        RuntimeRule::Ast(_) => execute_host_subsystem_op(state, rule, trace, mode, host),
    }
}

#[inline(never)]
fn execute_program_op(
    state: State,
    prog: &Program,
    mut trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    match prog {
        Program::ReactionCheckpoint => {
            let waiting = !state.reactions.pending.is_empty();
            let mut marker = TraceEvent::new("reaction_checkpoint");
            marker.waiting = Some(waiting);
            trace.push(marker);
            if waiting {
                Ok(ExecFlow::Reactions {
                    state,
                    trace,
                    rest: Vec::new(),
                })
            } else {
                Ok(ExecFlow::Done { state, trace })
            }
        }
        Program::Sequence(rules) => {
            let rt_rules: Vec<RuntimeRule> = rules.iter().cloned().map(RuntimeRule::from).collect();
            execute_sequence(state, &rt_rules, trace, mode, host)
        }
        Program::Conditional { condition, yes, no } => {
            let chosen = if eval_condition(condition, &state, mode.catalog, host)? {
                RuntimeRule::from((**yes).clone())
            } else {
                RuntimeRule::from((**no).clone())
            };
            execute(state, &chosen, trace, mode, host)
        }
        Program::EachEnemy { selection, body } => {
            let targets = resolve_enemy_selection(&state, selection, host)?;
            let mut rules = Vec::with_capacity(targets.len());
            for id in targets {
                let alive = Condition::Gt(
                    Quantity {
                        struct_tag: Default::default(),
                        unit: "hp".to_owned(),
                        expression: QuantityExpr::Resource(Target::Id(id.clone()), "hp".to_owned()),
                    },
                    Quantity::literal("hp", 0),
                );
                let bound_body = bind_rule_targets(
                    &RuntimeRule::from((**body).clone()),
                    &Bindings {
                        chosen_enemy: Some(Target::Id(id)),
                        ..Bindings::default()
                    },
                )?;
                rules.push(RuntimeRule::Ast(Rule::Program(Program::Conditional {
                    condition: alive,
                    yes: Box::new(Rule::from(bound_body)),
                    no: Box::new(Rule::empty_sequence()),
                })));
            }
            execute_sequence(state, &rules, trace, mode, host)
        }
        Program::Repeat { count, body } => {
            let n = eval_quantity(count, &state, mode.catalog, host)?;
            if n <= 0 {
                Ok(ExecFlow::Done { state, trace })
            } else {
                let rt_body = RuntimeRule::from((**body).clone());
                let rules = vec![rt_body; n as usize];
                execute_sequence(state, &rules, trace, mode, host)
            }
        }
        Program::Snapshot { quantity, body } => {
            let val = eval_quantity(quantity, &state, mode.catalog, host)?;
            let saved = Quantity::literal(&quantity.unit, val);
            let bound = bind_rule_context(
                &RuntimeRule::from((**body).clone()),
                &PlayContext {
                    saved_quantity: Some(saved),
                    ..PlayContext::default()
                },
            )?;
            execute(state, &bound, trace, mode, host)
        }
        Program::TransferAll {
            owner,
            from,
            to,
            reason,
            filter,
            order_by,
        } => {
            let empty_filter = matches!(filter, CardFilter::All(v) if v.is_empty());
            if !empty_filter && mode.catalog.is_none() {
                return Err("filtered bulk transfers require catalog context".to_owned());
            }
            let owner_id = resolve_target_id(owner)?;
            let zones = state.zones(owner_id)?;
            if mode.preview
                && from == "draw"
                && zones.draw.iter().any(|c| !zones.known_top.contains(c))
            {
                return Ok(ExecFlow::Chance {
                    state,
                    trace,
                    blocked_effect: BlockedEffect {
                        op: "transfer_all".to_owned(),
                        target: Some(owner_id.to_owned()),
                        unknown_source: true,
                        ..BlockedEffect::default()
                    },
                });
            }
            let mut copies = zones.zone(from)?.clone();
            if from == "draw" {
                copies.reverse();
            }
            if !empty_filter {
                let cat = mode.catalog.expect("checked above");
                let mut filtered = Vec::new();
                for copy in copies {
                    let card = cat.card_in_state(&state, &copy)?;
                    if eval_card_filter(filter, card)? {
                        filtered.push(copy);
                    }
                }
                copies = filtered;
            }
            if order_by == "energy_desc" {
                let cat = mode
                    .catalog
                    .ok_or_else(|| "ordered transfers require a catalog".to_owned())?;
                copies = host.order_card_copies(&state, cat, owner_id, &copies)?;
            }
            let moves: Vec<CardMove> = copies
                .into_iter()
                .map(|copy| CardMove {
                    owner: Target::Id(owner_id.to_owned()),
                    card: CardRef::Copy(copy),
                    from: from.clone(),
                    to: to.clone(),
                    reason: reason.clone(),
                })
                .collect();
            let (next, results) = host.move_card_batch(state, &moves, mode.catalog)?;
            trace.extend(results);
            Ok(ExecFlow::Done { state: next, trace })
        }
        Program::Hits {
            source,
            targets,
            amounts,
            count,
            kind,
        } => {
            let source_id = resolve_target_id(source)?;
            let (next, hit_trace) = Hits::resolve(
                state,
                source_id,
                targets,
                amounts,
                count,
                HitsOptions {
                    combat: mode.combat,
                    kind,
                    cleanup: true,
                    catalog: mode.catalog,
                    modifiers: None,
                    vulnerability: None,
                },
                host,
            )?;
            trace.extend(hit_trace);
            Ok(ExecFlow::Done { state: next, trace })
        }
    }
}

#[inline(never)]
fn execute_effect_op(
    state: State,
    effect: &Effect,
    mut trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    let mut bound = effect.clone();
    bound.amount = bind_quantity_counts(&effect.amount, &state, mode.catalog, host)?;
    match &bound.target {
        EffectTarget::Selection(sel) => {
            if bound.op == "apply_poison" {
                if mode.preview && host.poison_selection_uncertain(&state, &bound)? {
                    let blocked = host.poison_selection_chance(&state, &bound)?;
                    Ok(ExecFlow::Chance {
                        state,
                        trace,
                        blocked_effect: blocked,
                    })
                } else {
                    let (next, results) = host.resolve_poison_selection(state, &bound)?;
                    trace.extend(results);
                    Ok(ExecFlow::Done { state: next, trace })
                }
            } else {
                let target_ids = resolve_enemy_selection(&state, sel, host)?;
                let amount_val = eval_quantity(&bound.amount, &state, mode.catalog, host)?;
                let lit = Quantity::literal(&bound.amount.unit, amount_val);
                let effects: Vec<Effect> = target_ids
                    .into_iter()
                    .map(|id| Effect {
                        op: bound.op.clone(),
                        target: EffectTarget::Target(Target::Id(id)),
                        amount: lit.clone(),
                        source: bound.source.clone(),
                    })
                    .collect();
                let (next, results) = Resolver::resolve_batch(state, &effects, host)?;
                trace.extend(results);
                Ok(ExecFlow::Done { state: next, trace })
            }
        }
        EffectTarget::Target(_) => {
            if mode.preview && bound.op == "draw" {
                match host.preview_draw_transition(state, &bound, mode.catalog)? {
                    TransitionResult::Ok {
                        state: next,
                        trace: res,
                    } => {
                        trace.extend(res);
                        Ok(ExecFlow::Done { state: next, trace })
                    }
                    TransitionResult::Chance {
                        state: next,
                        trace: res,
                        blocked_effect,
                    } => {
                        trace.extend(res);
                        Ok(ExecFlow::Chance {
                            state: next,
                            trace,
                            blocked_effect,
                        })
                    }
                }
            } else if mode.preview && Resolver::uncertain(&state, &bound, host)? {
                Ok(ExecFlow::Chance {
                    state,
                    trace,
                    blocked_effect: Resolver::chance(&bound),
                })
            } else {
                let (next, res) = Resolver::resolve(state, &bound, mode.catalog, host)?;
                trace.push(res);
                Ok(ExecFlow::Done { state: next, trace })
            }
        }
    }
}

#[inline(never)]
fn execute_m2a_rule(
    state: State,
    rule: &RuntimeRule,
    mut trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    match rule {
        RuntimeRule::Ast(Rule::DefeatBonus(db)) => {
            let (next, results) =
                DefeatBonusOps::resolve(state, db, mode.combat, mode.catalog, host)?;
            trace.extend(results);
            Ok(ExecFlow::Done { state: next, trace })
        }
        RuntimeRule::Ast(Rule::HpLossGuard(guard)) => {
            let (next, result) = HpLossGuardOps::install(state, guard, mode.catalog, host)?;
            trace.push(result);
            Ok(ExecFlow::Done { state: next, trace })
        }
        RuntimeRule::Ast(Rule::SelectedHits(sh)) => match sh.op.as_str() {
            "selected_hits" => {
                let started = SelectedHitsOps::start(&state, sh, mode.catalog, host)?;
                execute(
                    state,
                    &RuntimeRule::Ast(Rule::SelectedHits(started)),
                    trace,
                    mode,
                    host,
                )
            }
            "selected_hit" => {
                let (next, results, continuation) =
                    SelectedHitsOps::step(state, sh, mode.combat, mode.catalog, host)?;
                trace.extend(results);
                execute(next, &continuation, trace, mode, host)
            }
            "finish_selected_hits" => {
                let (next, results) = SelectedHitsOps::finish(state, sh, host)?;
                trace.extend(results);
                Ok(ExecFlow::Done { state: next, trace })
            }
            other => Err(format!("unknown SelectedHits op: {other}")),
        },
        RuntimeRule::Ast(Rule::Deferred(def)) => {
            let (next, result) = resolve_deferred(state, def)?;
            trace.push(result);
            Ok(ExecFlow::Done { state: next, trace })
        }
        RuntimeRule::Ast(Rule::VirtualAttack(va)) => match va.op.as_str() {
            "virtual_attack" => {
                let owner = resolve_target_id(&va.owner)?.to_owned();
                let (next, body) = VirtualAttackOps::start(state, va, host)?;
                let mut marker = TraceEvent::new("virtual_attack_started");
                marker.owner = Some(owner);
                trace.push(marker);
                execute(next, &body, trace, mode, host)
            }
            "finish_virtual_attack" => {
                let (next, result) = VirtualAttackOps::complete(state, va, host)?;
                trace.push(result);
                Ok(ExecFlow::Done { state: next, trace })
            }
            other => Err(format!("unknown VirtualAttack op: {other}")),
        },
        _ => unreachable!(),
    }
}

#[inline(never)]
fn execute_choice_op(
    state: State,
    rule: &RuntimeRule,
    mut trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    match rule {
        RuntimeRule::Ast(Rule::ChooseCards(choice)) => {
            if mode.preview && Choices::choose_cards_uncertain(&state, choice)? {
                let owner = resolve_target_id(&choice.owner)?.to_owned();
                Ok(ExecFlow::Chance {
                    state,
                    trace,
                    blocked_effect: BlockedEffect {
                        op: "choose_cards".to_owned(),
                        target: Some(owner),
                        unknown_contents: true,
                        ..BlockedEffect::default()
                    },
                })
            } else {
                let (next, res) = Choices::suspend_choose_cards(state, choice, mode.catalog, host)?;
                trace.push(res);
                if next.pending_choice.is_some() {
                    Ok(ExecFlow::Done { state: next, trace })
                } else {
                    let after_sel = choice
                        .after_selection
                        .as_ref()
                        .map(|r| RuntimeRule::from((**r).clone()))
                        .unwrap_or_else(RuntimeRule::empty_sequence);
                    let bound = bind_rule_context(
                        &after_sel,
                        &PlayContext {
                            selection_count: Some(0),
                            ..PlayContext::default()
                        },
                    )?;
                    execute(next, &bound, trace, mode, host)
                }
            }
        }
        RuntimeRule::Ast(Rule::ChooseOption(co)) => {
            let (next, res) = Choices::suspend_choose_option(state, co, mode.catalog)?;
            trace.push(res);
            Ok(ExecFlow::Done { state: next, trace })
        }
        RuntimeRule::Ast(Rule::ChoosePlayer(cp)) => {
            if cp.all {
                let candidates = Choices::choose_player_candidates(&state, cp)?;
                let body_rt = RuntimeRule::from((*cp.body).clone());
                let mut bodies = Vec::with_capacity(candidates.len());
                for owner in candidates {
                    bodies.push(bind_rule_targets(
                        &body_rt,
                        &Bindings {
                            chosen_player: Some(Target::Id(owner)),
                            ..Bindings::default()
                        },
                    )?);
                }
                execute_sequence(state, &bodies, trace, mode, host)
            } else {
                let candidates = Choices::choose_player_candidates(&state, cp)?;
                if cp.auto_single && candidates.len() == 1 {
                    let target = candidates[0].clone();
                    let owner = resolve_target_id(&cp.owner)?.to_owned();
                    let body = bind_rule_targets(
                        &RuntimeRule::from((*cp.body).clone()),
                        &Bindings {
                            chosen_player: Some(Target::Id(target.clone())),
                            ..Bindings::default()
                        },
                    )?;
                    let mut marker = TraceEvent::new("player_chosen");
                    marker.owner = Some(owner);
                    marker.target = Some(target);
                    marker.automatic = Some(true);
                    trace.push(marker);
                    execute(state, &body, trace, mode, host)
                } else {
                    let (next, res) = Choices::suspend_choose_player(state, cp, mode.catalog)?;
                    trace.push(res);
                    Ok(ExecFlow::Done { state: next, trace })
                }
            }
        }
        RuntimeRule::Ast(Rule::ChooseEnemy(ce)) => {
            let (next, res) = Choices::suspend_choose_enemy(state, ce, mode.catalog, host)?;
            trace.push(res);
            if next.pending_choice.is_none() {
                let if_none = RuntimeRule::from((*ce.if_none).clone());
                execute(next, &if_none, trace, mode, host)
            } else {
                Ok(ExecFlow::Done { state: next, trace })
            }
        }
        RuntimeRule::Ast(Rule::Scry(scry)) => {
            if mode.preview && host.scry_uncertain(&state, scry)? {
                let owner = resolve_target_id(&scry.owner)?.to_owned();
                Ok(ExecFlow::Chance {
                    state,
                    trace,
                    blocked_effect: BlockedEffect {
                        op: "scry".to_owned(),
                        target: Some(owner),
                        ..BlockedEffect::default()
                    },
                })
            } else {
                let (next, res) = host.scry_suspend(state, scry, mode.catalog)?;
                trace.push(res);
                Ok(ExecFlow::Done { state: next, trace })
            }
        }
        _ => unreachable!(),
    }
}

#[inline(never)]
fn execute_host_card_op(
    state: State,
    rule: &RuntimeRule,
    trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    let outcome = dispatch_host_card_op(state, rule, mode, host)?;
    finish_host(outcome, trace, mode, host)
}

#[inline(never)]
fn dispatch_host_card_op(
    state: State,
    rule: &RuntimeRule,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<HostRuleOutcome, String> {
    match rule {
        RuntimeRule::Ast(Rule::Autoplay(r)) => {
            host.execute_autoplay(state, r, mode.preview, mode.catalog)
        }
        RuntimeRule::Ast(Rule::CardAttachment(r)) => host.execute_card_attachment(state, r),
        RuntimeRule::Ast(Rule::CardCostGrant(r)) => {
            host.execute_card_cost_grant(state, r, mode.catalog)
        }
        RuntimeRule::Ast(Rule::CardEconomy(r)) => host.execute_card_economy(state, r, mode.catalog),
        RuntimeRule::Ast(Rule::CardMove(r)) => {
            host.execute_card_move(state, r, mode.preview, mode.catalog)
        }
        RuntimeRule::Ast(Rule::CardRetention(r)) => host.execute_card_retention(state, r),
        RuntimeRule::Ast(Rule::CardSupply(r)) => host.execute_card_supply(state, r, mode.catalog),
        RuntimeRule::Ast(Rule::HistoryCopy(r)) => host.execute_history_copy(state, r, mode.catalog),
        _ => unreachable!(),
    }
}

#[inline(never)]
fn execute_host_subsystem_op(
    state: State,
    rule: &RuntimeRule,
    trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    let outcome = dispatch_host_subsystem_op(state, rule, mode, host)?;
    finish_host(outcome, trace, mode, host)
}

#[inline(never)]
fn dispatch_host_subsystem_op(
    state: State,
    rule: &RuntimeRule,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<HostRuleOutcome, String> {
    match rule {
        RuntimeRule::Ast(Rule::PowerChange(r)) => host.execute_power_change(state, r),
        RuntimeRule::Ast(Rule::TimedPower(r)) => host.execute_timed_power(state, r),
        RuntimeRule::Ast(Rule::DieAbilityCopy(r)) => host.execute_die_ability_copy(state, r),
        RuntimeRule::Ast(Rule::RunItemHandoff(r)) => host.execute_run_item_handoff(state, r),
        RuntimeRule::Ast(Rule::Orbs(r)) => host.execute_orbs(state, r, mode.catalog),
        RuntimeRule::Ast(Rule::Shivs(r)) => host.execute_shivs(state, r, mode.catalog),
        RuntimeRule::Ast(Rule::StanceChange(r)) => host.execute_stance_change(state, r),
        RuntimeRule::Ast(Rule::DrawAndPlay(r)) => {
            host.execute_draw_and_play(state, r, mode.preview, mode.catalog)
        }
        RuntimeRule::Ast(Rule::DrawBranch(r)) => {
            host.execute_draw_branch(state, r, mode.preview, mode.catalog)
        }
        RuntimeRule::Ast(Rule::DrawControl(r)) => host.execute_draw_control(state, r),
        RuntimeRule::Ast(Rule::Shuffle(r)) => host.execute_shuffle(state, r, mode.preview),
        RuntimeRule::Ast(Rule::PotionReward(r)) => {
            host.execute_potion_reward(state, r, mode.preview, mode.catalog)
        }
        RuntimeRule::Ast(Rule::Summon(r)) => host.execute_summon(state, r, mode.preview),
        RuntimeRule::Ast(Rule::EnemyEscape(r)) => host.execute_enemy_escape(state, r),
        _ => unreachable!(),
    }
}

#[inline(never)]
fn finish_host(
    outcome: HostRuleOutcome,
    mut trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    match outcome {
        HostRuleOutcome::Done { state, trace: more } => {
            trace.extend(more);
            Ok(ExecFlow::Done { state, trace })
        }
        HostRuleOutcome::Expand {
            state,
            trace: more,
            body,
        } => {
            trace.extend(more);
            execute(state, &body, trace, mode, host)
        }
        HostRuleOutcome::Reactions {
            state,
            trace: more,
            rest,
        } => {
            trace.extend(more);
            Ok(ExecFlow::Reactions { state, trace, rest })
        }
        HostRuleOutcome::Chance {
            state,
            trace: more,
            blocked_effect,
        } => {
            trace.extend(more);
            Ok(ExecFlow::Chance {
                state,
                trace,
                blocked_effect,
            })
        }
    }
}

#[inline(never)]
fn execute_sequence(
    mut state: State,
    rules: &[RuntimeRule],
    mut trace: Vec<TraceEvent>,
    mode: ExecutionMode<'_>,
    host: &dyn RuleHost,
) -> Result<ExecFlow, String> {
    for (idx, rule) in rules.iter().enumerate() {
        match execute(state, rule, trace, mode, host)? {
            ExecFlow::Reactions {
                state: next,
                trace: next_trace,
                mut rest,
            } => {
                rest.extend(rules[idx + 1..].iter().cloned());
                return Ok(ExecFlow::Reactions {
                    state: next,
                    trace: next_trace,
                    rest,
                });
            }
            ExecFlow::Chance {
                state: next,
                trace: next_trace,
                blocked_effect,
            } => {
                return Ok(ExecFlow::Chance {
                    state: next,
                    trace: next_trace,
                    blocked_effect,
                });
            }
            ExecFlow::Done {
                state: next,
                trace: next_trace,
            } => {
                state = next;
                trace = next_trace;
                if let Some(pending) = state.pending_choice.as_mut() {
                    pending
                        .continuation
                        .extend(rules[idx + 1..].iter().cloned());
                    return Ok(ExecFlow::Done { state, trace });
                }
            }
        }
    }
    Ok(ExecFlow::Done { state, trace })
}

// --- Target, event-amount, and play-context binding across all 40 RuntimeRule variants ---

pub fn bind_rule_targets(rule: &RuntimeRule, bindings: &Bindings) -> Result<RuntimeRule, String> {
    match rule {
        RuntimeRule::Poison(p) => Ok(RuntimeRule::Poison(*p)),
        RuntimeRule::CardCopy(c) => Ok(RuntimeRule::CardCopy(bind_card_copy_targets(c, bindings)?)),
        RuntimeRule::CardHistory(ch) => Ok(RuntimeRule::CardHistory(CardHistory {
            owner: bind_target(&ch.owner, bindings)?,
            card: bind_card_ref(&ch.card, bindings)?,
        })),
        RuntimeRule::CardReplay(cr) => Ok(RuntimeRule::CardReplay(CardReplay {
            owner: bind_target(&cr.owner, bindings)?,
            card: bind_card_ref(&cr.card, bindings)?,
            target: match &cr.target {
                Some(t) => Some(bind_target(t, bindings)?),
                None => None,
            },
            body: cr.body.clone(),
            x_energy: cr.x_energy,
            retained_last_turn: cr.retained_last_turn,
            manual_play: cr.manual_play,
        })),
        RuntimeRule::FinishScry(fs) => Ok(RuntimeRule::FinishScry(FinishScry {
            owner: bind_target(&fs.owner, bindings)?,
            cards: fs
                .cards
                .iter()
                .map(|c| bind_card_ref(c, bindings))
                .collect::<Result<Vec<_>, _>>()?,
        })),
        RuntimeRule::FinishCard(fc) => Ok(RuntimeRule::FinishCard(FinishCard {
            owner: bind_target(&fc.owner, bindings)?,
            card: bind_card_ref(&fc.card, bindings)?,
            kind: fc.kind.clone(),
            destination: fc.destination.clone(),
            force_destination: fc.force_destination,
        })),
        RuntimeRule::Ast(ast) => bind_ast_targets(ast, bindings),
    }
}

fn bind_ast_targets(ast: &Rule, bindings: &Bindings) -> Result<RuntimeRule, String> {
    let wrapped = match ast {
        Rule::Runtime(inner) => return bind_rule_targets(inner, bindings),
        Rule::RunItemEffect(e) => Rule::RunItemEffect(e.clone()),
        Rule::Program(prog) => Rule::Program(match prog {
            Program::ReactionCheckpoint => Program::ReactionCheckpoint,
            Program::Sequence(rules) => Program::Sequence(
                rules
                    .iter()
                    .map(|r| {
                        Ok(Rule::from(bind_rule_targets(
                            &RuntimeRule::from(r.clone()),
                            bindings,
                        )?))
                    })
                    .collect::<Result<Vec<_>, String>>()?,
            ),
            Program::Conditional { condition, yes, no } => Program::Conditional {
                condition: bind_condition_targets(condition, bindings)?,
                yes: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((**yes).clone()),
                    bindings,
                )?)),
                no: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((**no).clone()),
                    bindings,
                )?)),
            },
            Program::EachEnemy { selection, body } => {
                let mut nested = bindings.clone();
                nested.chosen_enemy = Some(Target::Binding("chosen_enemy".to_owned()));
                Program::EachEnemy {
                    selection: bind_enemy_selection_targets(selection, bindings)?,
                    body: Box::new(Rule::from(bind_rule_targets(
                        &RuntimeRule::from((**body).clone()),
                        &nested,
                    )?)),
                }
            }
            Program::Repeat { count, body } => Program::Repeat {
                count: bind_quantity_targets(count, bindings)?,
                body: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((**body).clone()),
                    bindings,
                )?)),
            },
            Program::Snapshot { quantity, body } => Program::Snapshot {
                quantity: bind_quantity_targets(quantity, bindings)?,
                body: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((**body).clone()),
                    bindings,
                )?)),
            },
            Program::TransferAll {
                owner,
                from,
                to,
                reason,
                filter,
                order_by,
            } => Program::TransferAll {
                owner: bind_target(owner, bindings)?,
                from: from.clone(),
                to: to.clone(),
                reason: reason.clone(),
                filter: filter.clone(),
                order_by: order_by.clone(),
            },
            Program::Hits {
                source,
                targets,
                amounts,
                count,
                kind,
            } => Program::Hits {
                source: bind_target(source, bindings)?,
                targets: match targets {
                    HitTargets::Selection(sel) => {
                        HitTargets::Selection(bind_enemy_selection_targets(sel, bindings)?)
                    }
                    HitTargets::Targets(ts) => HitTargets::Targets(
                        ts.iter()
                            .map(|t| bind_target(t, bindings))
                            .collect::<Result<Vec<_>, _>>()?,
                    ),
                },
                amounts: amounts
                    .iter()
                    .map(|a| bind_quantity_targets(a, bindings))
                    .collect::<Result<Vec<_>, _>>()?,
                count: bind_quantity_targets(count, bindings)?,
                kind: kind.clone(),
            },
        }),
        Rule::Effect(e) => Rule::Effect(Effect {
            op: e.op.clone(),
            target: match &e.target {
                EffectTarget::Selection(sel) => {
                    EffectTarget::Selection(bind_enemy_selection_targets(sel, bindings)?)
                }
                EffectTarget::Target(t) => EffectTarget::Target(bind_target(t, bindings)?),
            },
            amount: bind_quantity_targets(&e.amount, bindings)?,
            source: match &e.source {
                Some(s) => Some(bind_target(s, bindings)?),
                None => None,
            },
        }),
        Rule::Autoplay(r) => Rule::Autoplay(Autoplay {
            owner: bind_target(&r.owner, bindings)?,
            from: r.from.clone(),
            card: bind_card_ref(&r.card, bindings)?,
            target: match &r.target {
                Some(t) => Some(bind_target(t, bindings)?),
                None => None,
            },
            body: r.body.clone(),
            cleanup: r.cleanup.clone(),
            on_skip: r.on_skip.clone(),
            copies: r.copies,
        }),
        Rule::CardAttachment(r) => Rule::CardAttachment(CardAttachment {
            op: r.op.clone(),
            owner: bind_target(&r.owner, bindings)?,
            card: bind_card_ref(&r.card, bindings)?,
            target: match &r.target {
                Some(t) => Some(bind_target(t, bindings)?),
                None => None,
            },
            power: r.power.clone(),
            damage: match &r.damage {
                Some(d) => Some(bind_quantity_targets(d, bindings)?),
                None => None,
            },
        }),
        Rule::CardCostGrant(r) => Rule::CardCostGrant(CardCostGrant {
            owner: bind_target(&r.owner, bindings)?,
            card: match &r.card {
                Some(c) => Some(bind_card_ref(c, bindings)?),
                None => None,
            },
            amount: match &r.amount {
                Some(a) => Some(bind_quantity_targets(a, bindings)?),
                None => None,
            },
            scope: r.scope.clone(),
        }),
        Rule::CardEconomy(r) => {
            let mut nested = bindings.clone();
            nested.chosen_card = Some(CardRef::Binding("chosen".to_owned()));
            Rule::CardEconomy(CardEconomy {
                op: r.op.clone(),
                owner: bind_target(&r.owner, bindings)?,
                card: match &r.card {
                    Some(c) => Some(bind_card_ref(c, bindings)?),
                    None => None,
                },
                cost: match &r.cost {
                    Some(c) => Some(bind_quantity_targets(c, bindings)?),
                    None => None,
                },
                body: match &r.body {
                    Some(b) => Some(Box::new(Rule::from(bind_rule_targets(
                        &RuntimeRule::from((**b).clone()),
                        &nested,
                    )?))),
                    None => None,
                },
                otherwise: match &r.otherwise {
                    Some(o) => Some(Box::new(Rule::from(bind_rule_targets(
                        &RuntimeRule::from((**o).clone()),
                        bindings,
                    )?))),
                    None => None,
                },
            })
        }
        Rule::CardMove(r) => Rule::CardMove(CardMove {
            owner: bind_target(&r.owner, bindings)?,
            card: bind_card_ref(&r.card, bindings)?,
            from: r.from.clone(),
            to: r.to.clone(),
            reason: r.reason.clone(),
        }),
        Rule::CardRetention(r) => Rule::CardRetention(CardRetention {
            owner: bind_target(&r.owner, bindings)?,
            card: bind_card_ref(&r.card, bindings)?,
        }),
        Rule::CardSupply(r) => Rule::CardSupply(CardSupply {
            owner: bind_target(&r.owner, bindings)?,
            template: r.template.clone(),
            destination: r.destination.clone(),
            count: bind_quantity_targets(&r.count, bindings)?,
        }),
        Rule::ChooseCards(r) => {
            let mut nested = bindings.clone();
            nested.chosen_card = Some(CardRef::Binding("chosen".to_owned()));
            Rule::ChooseCards(ChooseCards {
                owner: bind_target(&r.owner, bindings)?,
                zone: r.zone.clone(),
                filter: r.filter.clone(),
                minimum: bind_quantity_targets(&r.minimum, bindings)?,
                maximum: bind_quantity_targets(&r.maximum, bindings)?,
                order_by: r.order_by.clone(),
                timing: r.timing.clone(),
                condition: bind_condition_targets(&r.condition, &nested)?,
                body: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((*r.body).clone()),
                    &nested,
                )?)),
                after_selection: match &r.after_selection {
                    Some(a) => Some(Box::new(Rule::from(bind_rule_targets(
                        &RuntimeRule::from((**a).clone()),
                        bindings,
                    )?))),
                    None => None,
                },
            })
        }
        Rule::ChooseEnemy(r) => {
            let mut nested = bindings.clone();
            nested.chosen_enemy = Some(Target::Binding("chosen_enemy".to_owned()));
            Rule::ChooseEnemy(ChooseEnemy {
                owner: bind_target(&r.owner, bindings)?,
                scope: r.scope.clone(),
                exclude: r
                    .exclude
                    .iter()
                    .map(|t| bind_target(t, bindings))
                    .collect::<Result<Vec<_>, _>>()?,
                optional: r.optional,
                body: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((*r.body).clone()),
                    &nested,
                )?)),
                if_none: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((*r.if_none).clone()),
                    bindings,
                )?)),
            })
        }
        Rule::ChooseOption(r) => Rule::ChooseOption(ChooseOption {
            owner: bind_target(&r.owner, bindings)?,
            options: r
                .options
                .iter()
                .map(|o| {
                    Ok(Rule::from(bind_rule_targets(
                        &RuntimeRule::from(o.clone()),
                        bindings,
                    )?))
                })
                .collect::<Result<Vec<_>, String>>()?,
        }),
        Rule::ChoosePlayer(r) => {
            let mut nested = bindings.clone();
            nested.chosen_player = Some(Target::Binding("chosen_player".to_owned()));
            Rule::ChoosePlayer(ChoosePlayer {
                owner: bind_target(&r.owner, bindings)?,
                all: r.all,
                auto_single: r.auto_single,
                body: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((*r.body).clone()),
                    &nested,
                )?)),
            })
        }
        Rule::DefeatBonus(r) => Rule::DefeatBonus(DefeatBonusOps::bind_targets(r, bindings)?),
        Rule::Deferred(r) => Rule::Deferred(bind_deferred_targets(r, bindings)?),
        Rule::DieAbilityCopy(r) => Rule::DieAbilityCopy(DieAbilityCopy {
            owner: bind_target(&r.owner, bindings)?,
            faces: r.faces.clone(),
            fallback: Box::new(Rule::from(bind_rule_targets(
                &RuntimeRule::from((*r.fallback).clone()),
                bindings,
            )?)),
        }),
        Rule::DrawAndPlay(r) => Rule::DrawAndPlay(DrawAndPlay {
            owner: bind_target(&r.owner, bindings)?,
            count: bind_quantity_targets(&r.count, bindings)?,
            drawn: r.drawn.clone(),
        }),
        Rule::DrawBranch(r) => {
            let mut nested = bindings.clone();
            nested.drawn_card = Some(CardRef::Binding("drawn".to_owned()));
            Rule::DrawBranch(DrawBranch {
                owner: bind_target(&r.owner, bindings)?,
                filter: r.filter.clone(),
                matched: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((*r.matched).clone()),
                    &nested,
                )?)),
                unmatched: Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((*r.unmatched).clone()),
                    bindings,
                )?)),
            })
        }
        Rule::DrawControl(r) => Rule::DrawControl(DrawControl {
            owner: bind_target(&r.owner, bindings)?,
            blocked: r.blocked,
        }),
        Rule::EnemyEscape(r) => Rule::EnemyEscape(EnemyEscape {
            owner: bind_target(&r.owner, bindings)?,
            row_player: bind_target(&r.row_player, bindings)?,
        }),
        Rule::HistoryCopy(r) => Rule::HistoryCopy(HistoryCopy {
            owner: bind_target(&r.owner, bindings)?,
            cost: bind_quantity_targets(&r.cost, bindings)?,
            target: match &r.target {
                Some(t) => Some(bind_target(t, bindings)?),
                None => None,
            },
        }),
        Rule::HpLossGuard(r) => Rule::HpLossGuard(HpLossGuardOps::bind_targets(r, bindings)?),
        Rule::Orbs(r) => Rule::Orbs(Orbs {
            op: r.op.clone(),
            owner: bind_target(&r.owner, bindings)?,
            orb_type: r.orb_type.clone(),
            count: bind_quantity_targets(&r.count, bindings)?,
        }),
        Rule::PotionReward(r) => Rule::PotionReward(PotionReward {
            owner: bind_target(&r.owner, bindings)?,
            count: bind_quantity_targets(&r.count, bindings)?,
        }),
        Rule::PowerChange(r) => Rule::PowerChange(PowerChange {
            op: r.op.clone(),
            owner: bind_target(&r.owner, bindings)?,
            power: r.power.clone(),
            amount: bind_quantity_targets(&r.amount, bindings)?,
        }),
        Rule::RunItemHandoff(r) => Rule::RunItemHandoff(RunItemHandoff {
            owner: bind_target(&r.owner, bindings)?,
            effect: r.effect.clone(),
            suspended_frames: r.suspended_frames,
        }),
        Rule::Scry(r) => Rule::Scry(Scry {
            owner: bind_target(&r.owner, bindings)?,
            count: bind_quantity_targets(&r.count, bindings)?,
        }),
        Rule::SelectedHits(r) => Rule::SelectedHits(SelectedHitsOps::bind_targets(r, bindings)?),
        Rule::Shivs(r) => Rule::Shivs(Shivs {
            op: r.op.clone(),
            owner: bind_target(&r.owner, bindings)?,
            target: match &r.target {
                Some(t) => Some(bind_target(t, bindings)?),
                None => None,
            },
            count: match &r.count {
                Some(c) => Some(bind_quantity_targets(c, bindings)?),
                None => None,
            },
            bonus_damage: match &r.bonus_damage {
                Some(b) => Some(bind_quantity_targets(b, bindings)?),
                None => None,
            },
        }),
        Rule::Shuffle(r) => Rule::Shuffle(Shuffle {
            owner: bind_target(&r.owner, bindings)?,
        }),
        Rule::StanceChange(r) => Rule::StanceChange(StanceChange {
            owner: bind_target(&r.owner, bindings)?,
            stance: r.stance.clone(),
        }),
        Rule::Summon(r) => Rule::Summon(Summon {
            owner: bind_target(&r.owner, bindings)?,
            roster: r.roster.clone(),
            count: bind_quantity_targets(&r.count, bindings)?,
            limit: r.limit,
            group: r.group.clone(),
            pool: r.pool.clone(),
            placement: r.placement.clone(),
            hidden_roster: r.hidden_roster,
            inherit_boss: r.inherit_boss,
            on_arrival: r.on_arrival.clone(),
        }),
        Rule::TimedPower(r) => Rule::TimedPower(TimedPower {
            owner: bind_target(&r.owner, bindings)?,
            power: r.power.clone(),
            remaining: bind_quantity_targets(&r.remaining, bindings)?,
            activation: r.activation.clone(),
            expiry: match &r.expiry {
                Some(e) => Some(Box::new(Rule::from(bind_rule_targets(
                    &RuntimeRule::from((**e).clone()),
                    bindings,
                )?))),
                None => None,
            },
        }),
        Rule::VirtualAttack(r) => Rule::VirtualAttack(VirtualAttackOps::bind_targets(r, bindings)?),
    };
    Ok(RuntimeRule::Ast(wrapped))
}

fn bind_card_copy_targets(c: &CardCopy, bindings: &Bindings) -> Result<CardCopy, String> {
    if c.op == "finish_card_copy" {
        return Ok(CardCopy {
            op: c.op.clone(),
            owner: bind_target(&c.owner, bindings)?,
            source: c.source.clone(),
            target: c.target.clone(),
            copy: match &c.copy {
                Some(cp) => Some(bind_card_ref(cp, bindings)?),
                None => None,
            },
            kind: c.kind.clone(),
            x_energy: c.x_energy.clone(),
            retained_last_turn: c.retained_last_turn.clone(),
            eligibility: c.eligibility.clone(),
            history: c.history,
        });
    }
    Ok(CardCopy {
        op: c.op.clone(),
        owner: bind_target(&c.owner, bindings)?,
        source: match &c.source {
            Some(s) => Some(bind_card_ref(s, bindings)?),
            None => None,
        },
        target: match &c.target {
            Some(t) => Some(bind_target(t, bindings)?),
            None => None,
        },
        copy: c.copy.clone(),
        kind: c.kind.clone(),
        x_energy: match &c.x_energy {
            Some(x) => Some(bind_quantity_targets(x, bindings)?),
            None => None,
        },
        retained_last_turn: match &c.retained_last_turn {
            Some(r) => Some(bind_quantity_targets(r, bindings)?),
            None => None,
        },
        eligibility: c.eligibility.clone(),
        history: c.history,
    })
}

pub fn bind_rule_event(rule: &RuntimeRule, amount: &Quantity) -> Result<RuntimeRule, String> {
    match rule {
        RuntimeRule::Poison(p) => Ok(RuntimeRule::Poison(*p)),
        RuntimeRule::CardHistory(ch) => Ok(RuntimeRule::CardHistory(ch.clone())),
        RuntimeRule::FinishScry(fs) => Ok(RuntimeRule::FinishScry(fs.clone())),
        RuntimeRule::FinishCard(fc) => Ok(RuntimeRule::FinishCard(fc.clone())),
        RuntimeRule::CardReplay(cr) => Ok(RuntimeRule::CardReplay(CardReplay {
            owner: cr.owner.clone(),
            card: cr.card.clone(),
            target: cr.target.clone(),
            body: Box::new(bind_rule_event(&cr.body, amount)?),
            x_energy: cr.x_energy,
            retained_last_turn: cr.retained_last_turn,
            manual_play: cr.manual_play,
        })),
        RuntimeRule::CardCopy(c) => {
            if c.op == "finish_card_copy" {
                Ok(RuntimeRule::CardCopy(c.clone()))
            } else {
                Ok(RuntimeRule::CardCopy(CardCopy {
                    op: c.op.clone(),
                    owner: c.owner.clone(),
                    source: c.source.clone(),
                    target: c.target.clone(),
                    copy: c.copy.clone(),
                    kind: c.kind.clone(),
                    x_energy: match &c.x_energy {
                        Some(x) => Some(bind_quantity_event(x, amount)?),
                        None => None,
                    },
                    retained_last_turn: match &c.retained_last_turn {
                        Some(r) => Some(bind_quantity_event(r, amount)?),
                        None => None,
                    },
                    eligibility: c.eligibility.clone(),
                    history: c.history,
                }))
            }
        }
        RuntimeRule::Ast(ast) => bind_ast_event(ast, amount),
    }
}

fn bind_ast_event(ast: &Rule, amount: &Quantity) -> Result<RuntimeRule, String> {
    let wrapped = match ast {
        Rule::Runtime(inner) => return bind_rule_event(inner, amount),
        Rule::Program(prog) => Rule::Program(match prog {
            Program::ReactionCheckpoint => Program::ReactionCheckpoint,
            Program::TransferAll { .. } => prog.clone(),
            Program::Sequence(rules) => Program::Sequence(
                rules
                    .iter()
                    .map(|r| {
                        Ok(Rule::from(bind_rule_event(
                            &RuntimeRule::from(r.clone()),
                            amount,
                        )?))
                    })
                    .collect::<Result<Vec<_>, String>>()?,
            ),
            Program::Conditional { condition, yes, no } => Program::Conditional {
                condition: bind_condition_event(condition, amount)?,
                yes: Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**yes).clone()),
                    amount,
                )?)),
                no: Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**no).clone()),
                    amount,
                )?)),
            },
            Program::EachEnemy { selection, body } => Program::EachEnemy {
                selection: selection.clone(),
                body: Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**body).clone()),
                    amount,
                )?)),
            },
            Program::Repeat { count, body } => Program::Repeat {
                count: bind_quantity_event(count, amount)?,
                body: Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**body).clone()),
                    amount,
                )?)),
            },
            Program::Snapshot { quantity, body } => Program::Snapshot {
                quantity: bind_quantity_event(quantity, amount)?,
                body: Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**body).clone()),
                    amount,
                )?)),
            },
            Program::Hits {
                source,
                targets,
                amounts,
                count,
                kind,
            } => Program::Hits {
                source: source.clone(),
                targets: targets.clone(),
                amounts: amounts
                    .iter()
                    .map(|a| bind_quantity_event(a, amount))
                    .collect::<Result<Vec<_>, _>>()?,
                count: bind_quantity_event(count, amount)?,
                kind: kind.clone(),
            },
        }),
        Rule::Effect(e) => Rule::Effect(Effect {
            op: e.op.clone(),
            target: e.target.clone(),
            amount: bind_quantity_event(&e.amount, amount)?,
            source: e.source.clone(),
        }),
        Rule::Autoplay(r) => Rule::Autoplay(Autoplay {
            body: match &r.body {
                Some(b) => Some(Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**b).clone()),
                    amount,
                )?))),
                None => None,
            },
            ..r.clone()
        }),
        Rule::CardAttachment(r) => {
            if r.op == "release_card_attachment" {
                Rule::CardAttachment(r.clone())
            } else {
                Rule::CardAttachment(CardAttachment {
                    damage: match &r.damage {
                        Some(d) => Some(bind_quantity_event(d, amount)?),
                        None => None,
                    },
                    ..r.clone()
                })
            }
        }
        Rule::CardCostGrant(r) => Rule::CardCostGrant(CardCostGrant {
            amount: match &r.amount {
                Some(a) => Some(bind_quantity_event(a, amount)?),
                None => None,
            },
            ..r.clone()
        }),
        Rule::CardEconomy(r) => Rule::CardEconomy(CardEconomy {
            cost: match &r.cost {
                Some(c) => Some(bind_quantity_event(c, amount)?),
                None => None,
            },
            body: match &r.body {
                Some(b) => Some(Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**b).clone()),
                    amount,
                )?))),
                None => None,
            },
            otherwise: match &r.otherwise {
                Some(o) => Some(Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**o).clone()),
                    amount,
                )?))),
                None => None,
            },
            ..r.clone()
        }),
        Rule::CardSupply(r) => Rule::CardSupply(CardSupply {
            count: bind_quantity_event(&r.count, amount)?,
            ..r.clone()
        }),
        Rule::ChooseCards(r) => Rule::ChooseCards(ChooseCards {
            minimum: bind_quantity_event(&r.minimum, amount)?,
            maximum: bind_quantity_event(&r.maximum, amount)?,
            condition: bind_condition_event(&r.condition, amount)?,
            body: Box::new(Rule::from(bind_rule_event(
                &RuntimeRule::from((*r.body).clone()),
                amount,
            )?)),
            after_selection: match &r.after_selection {
                Some(a) => Some(Box::new(Rule::from(bind_rule_event(
                    &RuntimeRule::from((**a).clone()),
                    amount,
                )?))),
                None => None,
            },
            ..r.clone()
        }),
        Rule::ChooseEnemy(r) => Rule::ChooseEnemy(ChooseEnemy {
            body: Box::new(Rule::from(bind_rule_event(
                &RuntimeRule::from((*r.body).clone()),
                amount,
            )?)),
            if_none: Box::new(Rule::from(bind_rule_event(
                &RuntimeRule::from((*r.if_none).clone()),
                amount,
            )?)),
            ..r.clone()
        }),
        Rule::ChooseOption(r) => Rule::ChooseOption(ChooseOption {
            owner: r.owner.clone(),
            options: r
                .options
                .iter()
                .map(|o| {
                    Ok(Rule::from(bind_rule_event(
                        &RuntimeRule::from(o.clone()),
                        amount,
                    )?))
                })
                .collect::<Result<Vec<_>, String>>()?,
        }),
        Rule::ChoosePlayer(r) => Rule::ChoosePlayer(ChoosePlayer {
            body: Box::new(Rule::from(bind_rule_event(
                &RuntimeRule::from((*r.body).clone()),
                amount,
            )?)),
            ..r.clone()
        }),
        Rule::DefeatBonus(r) => Rule::DefeatBonus(DefeatBonusOps::bind_event(r, amount)?),
        Rule::Deferred(r) => Rule::Deferred(r.clone()),
        Rule::DieAbilityCopy(r) => Rule::DieAbilityCopy(DieAbilityCopy {
            fallback: Box::new(Rule::from(bind_rule_event(
                &RuntimeRule::from((*r.fallback).clone()),
                amount,
            )?)),
            ..r.clone()
        }),
        Rule::DrawAndPlay(r) => Rule::DrawAndPlay(DrawAndPlay {
            count: bind_quantity_event(&r.count, amount)?,
            ..r.clone()
        }),
        Rule::DrawBranch(r) => Rule::DrawBranch(DrawBranch {
            matched: Box::new(Rule::from(bind_rule_event(
                &RuntimeRule::from((*r.matched).clone()),
                amount,
            )?)),
            unmatched: Box::new(Rule::from(bind_rule_event(
                &RuntimeRule::from((*r.unmatched).clone()),
                amount,
            )?)),
            ..r.clone()
        }),
        Rule::HistoryCopy(r) => Rule::HistoryCopy(HistoryCopy {
            cost: bind_quantity_event(&r.cost, amount)?,
            ..r.clone()
        }),
        Rule::HpLossGuard(r) => Rule::HpLossGuard(HpLossGuardOps::bind_event(r, amount)?),
        Rule::Orbs(r) => Rule::Orbs(Orbs {
            count: bind_quantity_event(&r.count, amount)?,
            ..r.clone()
        }),
        Rule::PotionReward(r) => Rule::PotionReward(PotionReward {
            count: bind_quantity_event(&r.count, amount)?,
            ..r.clone()
        }),
        Rule::PowerChange(r) => Rule::PowerChange(PowerChange {
            amount: bind_quantity_event(&r.amount, amount)?,
            ..r.clone()
        }),
        Rule::Scry(r) => Rule::Scry(Scry {
            count: bind_quantity_event(&r.count, amount)?,
            ..r.clone()
        }),
        Rule::SelectedHits(r) => Rule::SelectedHits(SelectedHitsOps::bind_event(r, amount)?),
        Rule::Shivs(r) => Rule::Shivs(Shivs {
            count: match &r.count {
                Some(c) => Some(bind_quantity_event(c, amount)?),
                None => None,
            },
            bonus_damage: match &r.bonus_damage {
                Some(b) => Some(bind_quantity_event(b, amount)?),
                None => None,
            },
            ..r.clone()
        }),
        Rule::Summon(r) => Rule::Summon(Summon {
            count: bind_quantity_event(&r.count, amount)?,
            ..r.clone()
        }),
        Rule::TimedPower(r) => Rule::TimedPower(TimedPower {
            remaining: bind_quantity_event(&r.remaining, amount)?,
            ..r.clone()
        }),
        Rule::VirtualAttack(r) => Rule::VirtualAttack(VirtualAttackOps::bind_event(r, amount)?),
        other => other.clone(),
    };
    Ok(RuntimeRule::Ast(wrapped))
}

pub fn bind_rule_context(rule: &RuntimeRule, ctx: &PlayContext) -> Result<RuntimeRule, String> {
    match rule {
        RuntimeRule::Poison(_)
        | RuntimeRule::CardHistory(_)
        | RuntimeRule::CardReplay(_)
        | RuntimeRule::FinishScry(_)
        | RuntimeRule::FinishCard(_) => Ok(rule.clone()),
        RuntimeRule::CardCopy(c) => {
            if c.op == "finish_card_copy" {
                Ok(RuntimeRule::CardCopy(c.clone()))
            } else {
                Ok(RuntimeRule::CardCopy(CardCopy {
                    x_energy: match &c.x_energy {
                        Some(x) => Some(bind_quantity_play(x, ctx)?),
                        None => None,
                    },
                    retained_last_turn: match &c.retained_last_turn {
                        Some(r) => Some(bind_quantity_play(r, ctx)?),
                        None => None,
                    },
                    ..c.clone()
                }))
            }
        }
        RuntimeRule::Ast(ast) => bind_ast_context(ast, ctx),
    }
}

fn bind_ast_context(ast: &Rule, ctx: &PlayContext) -> Result<RuntimeRule, String> {
    let wrapped = match ast {
        Rule::Runtime(inner) => return bind_rule_context(inner, ctx),
        Rule::Program(prog) => Rule::Program(match prog {
            Program::ReactionCheckpoint => Program::ReactionCheckpoint,
            Program::TransferAll { .. } => prog.clone(),
            Program::Sequence(rules) => Program::Sequence(
                rules
                    .iter()
                    .map(|r| {
                        Ok(Rule::from(bind_rule_context(
                            &RuntimeRule::from(r.clone()),
                            ctx,
                        )?))
                    })
                    .collect::<Result<Vec<_>, String>>()?,
            ),
            Program::Conditional { condition, yes, no } => Program::Conditional {
                condition: bind_condition_play(condition, ctx)?,
                yes: Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((**yes).clone()),
                    ctx,
                )?)),
                no: Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((**no).clone()),
                    ctx,
                )?)),
            },
            Program::EachEnemy { selection, body } => Program::EachEnemy {
                selection: selection.clone(),
                body: Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((**body).clone()),
                    ctx,
                )?)),
            },
            Program::Repeat { count, body } => Program::Repeat {
                count: bind_quantity_play(count, ctx)?,
                body: Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((**body).clone()),
                    ctx,
                )?)),
            },
            Program::Snapshot { quantity, body } => {
                let mut nested = ctx.clone();
                nested.saved_quantity = None;
                Program::Snapshot {
                    quantity: bind_quantity_play(quantity, ctx)?,
                    body: Box::new(Rule::from(bind_rule_context(
                        &RuntimeRule::from((**body).clone()),
                        &nested,
                    )?)),
                }
            }
            Program::Hits {
                source,
                targets,
                amounts,
                count,
                kind,
            } => Program::Hits {
                source: source.clone(),
                targets: targets.clone(),
                amounts: bind_card_hit_amounts(source, amounts, kind, ctx)?,
                count: bind_quantity_play(count, ctx)?,
                kind: kind.clone(),
            },
        }),
        Rule::Effect(e) => Rule::Effect(Effect {
            amount: bind_quantity_play(&e.amount, ctx)?,
            ..e.clone()
        }),
        Rule::Autoplay(r) => {
            let mut nested = ctx.clone();
            nested.defer_card_context = true;
            Rule::Autoplay(Autoplay {
                body: match &r.body {
                    Some(b) => Some(Box::new(Rule::from(bind_rule_context(
                        &RuntimeRule::from((**b).clone()),
                        &nested,
                    )?))),
                    None => None,
                },
                ..r.clone()
            })
        }
        Rule::CardAttachment(r) => {
            if r.op == "release_card_attachment" {
                Rule::CardAttachment(r.clone())
            } else {
                Rule::CardAttachment(CardAttachment {
                    damage: match &r.damage {
                        Some(d) => Some(bind_quantity_play(d, ctx)?),
                        None => None,
                    },
                    ..r.clone()
                })
            }
        }
        Rule::CardCostGrant(r) => Rule::CardCostGrant(CardCostGrant {
            amount: match &r.amount {
                Some(a) => Some(bind_quantity_play(a, ctx)?),
                None => None,
            },
            ..r.clone()
        }),
        Rule::CardEconomy(r) => Rule::CardEconomy(CardEconomy {
            cost: match &r.cost {
                Some(c) => Some(bind_quantity_play(c, ctx)?),
                None => None,
            },
            body: match &r.body {
                Some(b) => Some(Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((**b).clone()),
                    ctx,
                )?))),
                None => None,
            },
            otherwise: match &r.otherwise {
                Some(o) => Some(Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((**o).clone()),
                    ctx,
                )?))),
                None => None,
            },
            ..r.clone()
        }),
        Rule::CardSupply(r) => Rule::CardSupply(CardSupply {
            count: bind_quantity_play(&r.count, ctx)?,
            ..r.clone()
        }),
        Rule::ChooseCards(r) => {
            let mut nested = ctx.clone();
            nested.selection_count = None;
            Rule::ChooseCards(ChooseCards {
                minimum: bind_quantity_play(&r.minimum, ctx)?,
                maximum: bind_quantity_play(&r.maximum, ctx)?,
                condition: bind_condition_play(&r.condition, ctx)?,
                body: Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((*r.body).clone()),
                    &nested,
                )?)),
                after_selection: match &r.after_selection {
                    Some(a) => Some(Box::new(Rule::from(bind_rule_context(
                        &RuntimeRule::from((**a).clone()),
                        &nested,
                    )?))),
                    None => None,
                },
                ..r.clone()
            })
        }
        Rule::ChooseEnemy(r) => Rule::ChooseEnemy(ChooseEnemy {
            body: Box::new(Rule::from(bind_rule_context(
                &RuntimeRule::from((*r.body).clone()),
                ctx,
            )?)),
            if_none: Box::new(Rule::from(bind_rule_context(
                &RuntimeRule::from((*r.if_none).clone()),
                ctx,
            )?)),
            ..r.clone()
        }),
        Rule::ChooseOption(r) => Rule::ChooseOption(ChooseOption {
            owner: r.owner.clone(),
            options: r
                .options
                .iter()
                .map(|o| {
                    Ok(Rule::from(bind_rule_context(
                        &RuntimeRule::from(o.clone()),
                        ctx,
                    )?))
                })
                .collect::<Result<Vec<_>, String>>()?,
        }),
        Rule::ChoosePlayer(r) => Rule::ChoosePlayer(ChoosePlayer {
            body: Box::new(Rule::from(bind_rule_context(
                &RuntimeRule::from((*r.body).clone()),
                ctx,
            )?)),
            ..r.clone()
        }),
        Rule::DefeatBonus(r) => Rule::DefeatBonus(DefeatBonusOps::bind_context(r, ctx)?),
        Rule::Deferred(r) => Rule::Deferred(bind_deferred_context(r, ctx)?),
        Rule::DieAbilityCopy(r) => Rule::DieAbilityCopy(DieAbilityCopy {
            fallback: Box::new(Rule::from(bind_rule_context(
                &RuntimeRule::from((*r.fallback).clone()),
                ctx,
            )?)),
            ..r.clone()
        }),
        Rule::DrawAndPlay(r) => Rule::DrawAndPlay(DrawAndPlay {
            count: bind_quantity_play(&r.count, ctx)?,
            ..r.clone()
        }),
        Rule::DrawBranch(r) => Rule::DrawBranch(DrawBranch {
            matched: Box::new(Rule::from(bind_rule_context(
                &RuntimeRule::from((*r.matched).clone()),
                ctx,
            )?)),
            unmatched: Box::new(Rule::from(bind_rule_context(
                &RuntimeRule::from((*r.unmatched).clone()),
                ctx,
            )?)),
            ..r.clone()
        }),
        Rule::HistoryCopy(r) => Rule::HistoryCopy(HistoryCopy {
            cost: bind_quantity_play(&r.cost, ctx)?,
            ..r.clone()
        }),
        Rule::HpLossGuard(r) => Rule::HpLossGuard(HpLossGuardOps::bind_context(r, ctx)?),
        Rule::Orbs(r) => Rule::Orbs(Orbs {
            count: bind_quantity_play(&r.count, ctx)?,
            ..r.clone()
        }),
        Rule::PotionReward(r) => Rule::PotionReward(PotionReward {
            count: bind_quantity_play(&r.count, ctx)?,
            ..r.clone()
        }),
        Rule::PowerChange(r) => Rule::PowerChange(PowerChange {
            amount: bind_quantity_play(&r.amount, ctx)?,
            ..r.clone()
        }),
        Rule::Scry(r) => Rule::Scry(Scry {
            count: bind_quantity_play(&r.count, ctx)?,
            ..r.clone()
        }),
        Rule::SelectedHits(r) => Rule::SelectedHits(SelectedHitsOps::bind_context(r, ctx)?),
        Rule::Shivs(r) => Rule::Shivs(Shivs {
            count: match &r.count {
                Some(c) => Some(bind_quantity_play(c, ctx)?),
                None => None,
            },
            bonus_damage: match &r.bonus_damage {
                Some(b) => Some(bind_quantity_play(b, ctx)?),
                None => None,
            },
            ..r.clone()
        }),
        Rule::Summon(r) => Rule::Summon(Summon {
            count: bind_quantity_play(&r.count, ctx)?,
            ..r.clone()
        }),
        Rule::TimedPower(r) => Rule::TimedPower(TimedPower {
            remaining: bind_quantity_play(&r.remaining, ctx)?,
            expiry: match &r.expiry {
                Some(e) => Some(Box::new(Rule::from(bind_rule_context(
                    &RuntimeRule::from((**e).clone()),
                    ctx,
                )?))),
                None => None,
            },
            ..r.clone()
        }),
        Rule::VirtualAttack(r) => Rule::VirtualAttack(VirtualAttackOps::bind_context(r, ctx)?),
        other => other.clone(),
    };
    Ok(RuntimeRule::Ast(wrapped))
}

pub fn bind_card_hit_amounts(
    source: &Target,
    amounts: &[Quantity],
    kind: &str,
    ctx: &PlayContext,
) -> Result<Vec<Quantity>, String> {
    let bound: Vec<Quantity> = amounts
        .iter()
        .map(|a| bind_quantity_play(a, ctx))
        .collect::<Result<Vec<_>, _>>()?;
    let Some(bonus) = &ctx.card_bonus_context else {
        return Ok(bound);
    };
    if kind != "ordinary" || bonus.traits.kind != "attack" || ctx.defer_card_context {
        return Ok(bound);
    }
    let matches_owner = matches!(source, Target::Id(id) if id == &bonus.owner);
    if !matches_owner {
        return Ok(bound);
    }
    let traits_val = serde_json::to_value(&bonus.traits)
        .map_err(|e| format!("failed to serialize CardTraits: {e}"))?;
    Ok(bound
        .into_iter()
        .map(|amount| Quantity {
            struct_tag: Default::default(),
            unit: "damage".to_owned(),
            expression: QuantityExpr::Add(
                Box::new(amount),
                Box::new(Quantity {
                    struct_tag: Default::default(),
                    unit: "damage".to_owned(),
                    expression: QuantityExpr::CardBonus(
                        source.clone(),
                        traits_val.clone(),
                        bonus.fixed_zero,
                    ),
                }),
            ),
        })
        .collect())
}

/// Evaluates `CardCount` subexpressions into literals (`Spire.Quantity.bind_counts/3`).
pub fn bind_quantity_counts(
    q: &Quantity,
    state: &State,
    catalog: Option<&Catalog>,
    host: &dyn EvalHost,
) -> Result<Quantity, String> {
    let expr = match &q.expression {
        QuantityExpr::CardCount(_, _, _) => {
            let count = eval_quantity(q, state, catalog, host)?;
            return Ok(Quantity::literal("count", count));
        }
        QuantityExpr::As(inner) => {
            QuantityExpr::As(Box::new(bind_quantity_counts(inner, state, catalog, host)?))
        }
        QuantityExpr::Add(l, r) => QuantityExpr::Add(
            Box::new(bind_quantity_counts(l, state, catalog, host)?),
            Box::new(bind_quantity_counts(r, state, catalog, host)?),
        ),
        QuantityExpr::Subtract(l, r) => QuantityExpr::Subtract(
            Box::new(bind_quantity_counts(l, state, catalog, host)?),
            Box::new(bind_quantity_counts(r, state, catalog, host)?),
        ),
        QuantityExpr::Multiply(l, r) => QuantityExpr::Multiply(
            Box::new(bind_quantity_counts(l, state, catalog, host)?),
            Box::new(bind_quantity_counts(r, state, catalog, host)?),
        ),
        QuantityExpr::Scale(inner, f) => QuantityExpr::Scale(
            Box::new(bind_quantity_counts(inner, state, catalog, host)?),
            *f,
        ),
        QuantityExpr::Conditional(cond, yes, no) => QuantityExpr::Conditional(
            Box::new(bind_condition_counts(cond, state, catalog, host)?),
            Box::new(bind_quantity_counts(yes, state, catalog, host)?),
            Box::new(bind_quantity_counts(no, state, catalog, host)?),
        ),
        other => other.clone(),
    };
    Ok(Quantity {
        struct_tag: q.struct_tag,
        unit: q.unit.clone(),
        expression: expr,
    })
}

pub fn bind_condition_counts(
    cond: &Condition,
    state: &State,
    catalog: Option<&Catalog>,
    host: &dyn EvalHost,
) -> Result<Condition, String> {
    match cond {
        Condition::All(list) => Ok(Condition::All(
            list.iter()
                .map(|c| bind_condition_counts(c, state, catalog, host))
                .collect::<Result<Vec<_>, _>>()?,
        )),
        Condition::Any(list) => Ok(Condition::Any(
            list.iter()
                .map(|c| bind_condition_counts(c, state, catalog, host))
                .collect::<Result<Vec<_>, _>>()?,
        )),
        Condition::Not(c) => Ok(Condition::Not(Box::new(bind_condition_counts(
            c, state, catalog, host,
        )?))),
        Condition::Eq(l, r) => Ok(Condition::Eq(
            bind_quantity_counts(l, state, catalog, host)?,
            bind_quantity_counts(r, state, catalog, host)?,
        )),
        Condition::Lt(l, r) => Ok(Condition::Lt(
            bind_quantity_counts(l, state, catalog, host)?,
            bind_quantity_counts(r, state, catalog, host)?,
        )),
        Condition::Lte(l, r) => Ok(Condition::Lte(
            bind_quantity_counts(l, state, catalog, host)?,
            bind_quantity_counts(r, state, catalog, host)?,
        )),
        Condition::Gt(l, r) => Ok(Condition::Gt(
            bind_quantity_counts(l, state, catalog, host)?,
            bind_quantity_counts(r, state, catalog, host)?,
        )),
        Condition::Gte(l, r) => Ok(Condition::Gte(
            bind_quantity_counts(l, state, catalog, host)?,
            bind_quantity_counts(r, state, catalog, host)?,
        )),
        Condition::HistoryMatch(owner, cost, card) => Ok(Condition::HistoryMatch(
            owner.clone(),
            bind_quantity_counts(cost, state, catalog, host)?,
            card.clone(),
        )),
        other => Ok(other.clone()),
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::eval::CardTraits;
    use crate::events::{EventType, Reactions};
    use crate::state::Zones;
    use crate::types::ActorRole;
    use std::collections::BTreeMap;

    #[derive(Debug, Default)]
    pub struct MockRuleHost {
        pub hit_bonus_value: i64,
        pub revival_hp: Option<i64>,
        pub card_play_completion_calls: std::cell::Cell<usize>,
    }

    impl EvalHost for MockRuleHost {
        fn card_block_bonus(&self, _state: &State, _owner: &str) -> Result<i64, String> {
            Ok(0)
        }
        fn card_bonus(
            &self,
            _state: &State,
            _owner: &str,
            _traits: &CardTraits,
            _unit: &str,
            _fixed_zero: bool,
        ) -> Result<i64, String> {
            Ok(0)
        }
        fn history_match(
            &self,
            _state: &State,
            _catalog: Option<&Catalog>,
            _owner: &str,
            _cost: i64,
            _current_card: Option<&str>,
        ) -> Result<bool, String> {
            Ok(false)
        }
        fn intended_hits(&self, _state: &State, _enemy: &str) -> Result<i64, String> {
            Ok(0)
        }
        fn attacking_enemy_count(&self, _state: &State) -> Result<i64, String> {
            Ok(0)
        }
    }

    impl RuleHost for MockRuleHost {
        fn expire_after_attack(&self, state: State, _owner: &str) -> Result<State, String> {
            Ok(state)
        }
        fn flush_terminal_attachments(&self, state: State) -> Result<State, String> {
            Ok(state)
        }
        fn resolve_draw(
            &self,
            state: State,
            _effect: &Effect,
            _catalog: Option<&Catalog>,
        ) -> Result<(State, TraceEvent), String> {
            Ok((state, TraceEvent::new("draw")))
        }
        fn preview_draw_transition(
            &self,
            state: State,
            _effect: &Effect,
            _catalog: Option<&Catalog>,
        ) -> Result<TransitionResult, String> {
            Ok(TransitionResult::Ok {
                state,
                trace: vec![TraceEvent::new("draw")],
            })
        }
        fn draw_uncertain(&self, _state: &State, _effect: &Effect) -> Result<bool, String> {
            Ok(false)
        }
        fn apply_poison(
            &self,
            state: State,
            _effect: &Effect,
        ) -> Result<(State, TraceEvent), String> {
            Ok((state, TraceEvent::new("apply_poison")))
        }
        fn poison_selection_uncertain(
            &self,
            _state: &State,
            _effect: &Effect,
        ) -> Result<bool, String> {
            Ok(false)
        }
        fn poison_selection_chance(
            &self,
            _state: &State,
            effect: &Effect,
        ) -> Result<BlockedEffect, String> {
            Ok(BlockedEffect {
                op: effect.op.clone(),
                ..BlockedEffect::default()
            })
        }
        fn resolve_poison_selection(
            &self,
            state: State,
            _effect: &Effect,
        ) -> Result<(State, Vec<TraceEvent>), String> {
            Ok((state, vec![TraceEvent::new("apply_poison")]))
        }
        fn limit_outgoing_damage(
            &self,
            _state: &State,
            _source: &str,
            amount: i64,
        ) -> Result<i64, String> {
            Ok(amount)
        }
        fn limit_hit(&self, _state: &State, _target: &str, amount: i64) -> Result<i64, String> {
            Ok(amount)
        }
        fn incoming_hit_bonus(&self, _state: &State, _target: &str) -> Result<i64, String> {
            Ok(0)
        }
        fn hit_bonus(
            &self,
            _state: &State,
            _owner: &str,
            _kind: &str,
            target: Option<&str>,
        ) -> Result<i64, String> {
            if target.is_none() {
                Ok(self.hit_bonus_value)
            } else {
                Ok(0)
            }
        }
        fn hp_floor(&self, _state: &State, _target: &str) -> Result<i64, String> {
            Ok(0)
        }
        fn blocks_gain(
            &self,
            _state: &State,
            _owner: &str,
            _resource: &str,
        ) -> Result<bool, String> {
            Ok(false)
        }
        fn attack_retaliation(&self, _state: &State, _owner: &str) -> Result<i64, String> {
            Ok(0)
        }
        fn damage_block_responses(
            &self,
            _state: &State,
            _owner: &str,
        ) -> Result<Vec<(Power, i64, Quantity)>, String> {
            Ok(Vec::new())
        }
        fn remove_power(
            &self,
            state: State,
            _owner: &str,
            _power: &Power,
            _stacks: i64,
        ) -> Result<(State, TraceEvent), String> {
            Ok((state, TraceEvent::new("remove_power")))
        }
        fn revive(
            &self,
            state: State,
            _owner: &str,
        ) -> Result<(State, Option<LethalRevival>), String> {
            if let Some(hp) = self.revival_hp {
                Ok((
                    state,
                    Some(LethalRevival {
                        source: "@mock/revive".to_owned(),
                        restored_hp: hp,
                    }),
                ))
            } else {
                Ok((state, None))
            }
        }
        fn retire_defeated(
            &self,
            state: State,
            _consequence: &TraceEvent,
        ) -> Result<State, String> {
            Ok(state)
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
        fn move_card(
            &self,
            mut state: State,
            owner: &str,
            card: &str,
            from: &str,
            to: &str,
            reason: &str,
            _catalog: Option<&Catalog>,
        ) -> Result<(State, TraceEvent), String> {
            let mut z = state.zones(owner)?.clone();
            if from == "hand" {
                z.remove_hand(card)?;
            } else {
                z.zone_mut(from)?.retain(|c| c != card);
            }
            z.zone_mut(to)?.push(card.to_owned());
            state.put_zones(owner, z)?;
            let mut tr = TraceEvent::new("move_card");
            tr.owner = Some(owner.to_owned());
            tr.card = Some(card.to_owned());
            tr.from = Some(from.to_owned());
            tr.to = Some(to.to_owned());
            tr.reason = Some(reason.to_owned());
            Ok((state, tr))
        }
        fn move_card_batch(
            &self,
            mut state: State,
            moves: &[CardMove],
            catalog: Option<&Catalog>,
        ) -> Result<(State, Vec<TraceEvent>), String> {
            let mut trace = Vec::with_capacity(moves.len());
            for m in moves {
                let owner = resolve_target_id(&m.owner)?;
                let card = crate::eval::resolve_card_copy(&m.card)?;
                let (next, tr) =
                    self.move_card(state, owner, card, &m.from, &m.to, &m.reason, catalog)?;
                state = next;
                trace.push(tr);
            }
            Ok((state, trace))
        }
        fn order_card_copies(
            &self,
            _state: &State,
            _catalog: &Catalog,
            _owner: &str,
            copies: &[String],
        ) -> Result<Vec<String>, String> {
            Ok(copies.to_vec())
        }
        fn card_history_record(
            &self,
            state: State,
            _owner: &str,
            _source: Option<&str>,
            _card: &Card,
            _x_energy: i64,
            _fixed_zero: bool,
        ) -> Result<State, String> {
            Ok(state)
        }
        fn card_play_complete_or_wait(
            &self,
            state: State,
            _owner: &str,
            copy: &str,
            _card: &Card,
        ) -> Result<(State, TraceEvent), String> {
            self.card_play_completion_calls
                .set(self.card_play_completion_calls.get() + 1);
            let mut tr = TraceEvent::new("card_finished");
            tr.card = Some(copy.to_owned());
            Ok((state, tr))
        }
        fn scry_uncertain(&self, _state: &State, _rule: &Scry) -> Result<bool, String> {
            Ok(false)
        }
        fn scry_suspend(
            &self,
            state: State,
            _rule: &Scry,
            _catalog: Option<&Catalog>,
        ) -> Result<(State, TraceEvent), String> {
            Ok((state, TraceEvent::new("scry")))
        }
        fn scry_prepare_discards(
            &self,
            state: State,
            _rule: &Scry,
            _selected: &[String],
            _catalog: Option<&Catalog>,
        ) -> Result<(State, Vec<RuntimeRule>, Vec<TraceEvent>), String> {
            Ok((state, Vec::new(), Vec::new()))
        }
        fn shiv_overflow_after_selection(
            &self,
            _rule: &Shivs,
            _selected: &[String],
        ) -> Result<Vec<RuntimeRule>, String> {
            Ok(Vec::new())
        }
        fn execute_autoplay(
            &self,
            state: State,
            _rule: &Autoplay,
            _preview: bool,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_attachment(
            &self,
            state: State,
            _rule: &CardAttachment,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_cost_grant(
            &self,
            state: State,
            _rule: &CardCostGrant,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_economy(
            &self,
            state: State,
            _rule: &CardEconomy,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_move(
            &self,
            state: State,
            rule: &CardMove,
            _preview: bool,
            catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            let owner = resolve_target_id(&rule.owner)?;
            let card = crate::eval::resolve_card_copy(&rule.card)?;
            let (next, tr) = self.move_card(
                state,
                owner,
                card,
                &rule.from,
                &rule.to,
                &rule.reason,
                catalog,
            )?;
            Ok(HostRuleOutcome::Done {
                state: next,
                trace: vec![tr],
            })
        }
        fn execute_card_retention(
            &self,
            state: State,
            _rule: &CardRetention,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_supply(
            &self,
            state: State,
            _rule: &CardSupply,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_copy(
            &self,
            state: State,
            _rule: &CardCopy,
            _preview: bool,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_history(
            &self,
            state: State,
            _rule: &CardHistory,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_card_replay(
            &self,
            state: State,
            _rule: &CardReplay,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_finish_card(
            &self,
            state: State,
            rule: &FinishCard,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            let mut tr = TraceEvent::new("finish_card");
            tr.card = Some(crate::eval::resolve_card_copy(&rule.card)?.to_owned());
            Ok(HostRuleOutcome::Done {
                state,
                trace: vec![tr],
            })
        }
        fn execute_finish_scry(
            &self,
            state: State,
            _rule: &FinishScry,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: vec![TraceEvent::new("finish_scry_discards")],
            })
        }
        fn execute_history_copy(
            &self,
            state: State,
            _rule: &HistoryCopy,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_power_change(
            &self,
            state: State,
            _rule: &PowerChange,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_timed_power(
            &self,
            state: State,
            _rule: &TimedPower,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_die_ability_copy(
            &self,
            state: State,
            _rule: &DieAbilityCopy,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_run_item_handoff(
            &self,
            mut state: State,
            rule: &RunItemHandoff,
        ) -> Result<HostRuleOutcome, String> {
            state.run_item_request = Some(rule.clone());
            Ok(HostRuleOutcome::Reactions {
                state,
                trace: vec![TraceEvent::new("run_item_requested")],
                rest: Vec::new(),
            })
        }
        fn execute_orbs(
            &self,
            state: State,
            _rule: &Orbs,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_shivs(
            &self,
            state: State,
            _rule: &Shivs,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_poison(&self, state: State) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_stance_change(
            &self,
            state: State,
            _rule: &StanceChange,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_draw_and_play(
            &self,
            state: State,
            _rule: &DrawAndPlay,
            _preview: bool,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_draw_branch(
            &self,
            state: State,
            _rule: &DrawBranch,
            _preview: bool,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_draw_control(
            &self,
            state: State,
            _rule: &DrawControl,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_shuffle(
            &self,
            state: State,
            _rule: &Shuffle,
            _preview: bool,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
        }
        fn execute_potion_reward(
            &self,
            state: State,
            _rule: &PotionReward,
            _preview: bool,
            _catalog: Option<&Catalog>,
        ) -> Result<HostRuleOutcome, String> {
            Ok(HostRuleOutcome::Done {
                state,
                trace: Vec::new(),
            })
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

    #[test]
    fn lethal_combat_termination_bypasses_non_cleanup_rules_but_runs_cleanup() {
        let host = MockRuleHost::default();
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert("e".to_owned(), Actor::new(ActorRole::Enemy, 5, 5).unwrap());
        let mut state = State::new(actors, 1).unwrap();
        let mut z = Zones::new();
        z.playing.push("c1".to_owned());
        state.put_zones("p", z).unwrap();

        let seq = RuntimeRule::sequence(vec![
            RuntimeRule::Ast(Rule::Program(Program::Hits {
                source: Target::Id("p".to_owned()),
                targets: HitTargets::Targets(vec![Target::Id("e".to_owned())]),
                amounts: vec![Quantity::literal("damage", 5)],
                count: Quantity::literal("count", 1),
                kind: "ordinary".to_owned(),
            })),
            // Non-cleanup rule: MUST be skipped once outcome == Won
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id("p".to_owned())),
                amount: Quantity::literal("block", 4),
                source: None,
            })),
            // Cleanup rule (FinishCard): MUST still execute!
            RuntimeRule::FinishCard(FinishCard {
                owner: Target::Id("p".to_owned()),
                card: CardRef::Copy("c1".to_owned()),
                kind: "attack".to_owned(),
                destination: "discard".to_owned(),
                force_destination: false,
            }),
        ]);

        let TransitionResult::Ok { state: next, trace } = run(
            state,
            &seq,
            RunOptions {
                combat: true,
                catalog: None,
            },
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };

        assert_eq!(next.outcome(), Outcome::Won);
        assert_eq!(next.actor("p").unwrap().block, 0);
        assert!(trace.iter().any(|t| t.op == "finish_card"));
        assert!(!trace.iter().any(|t| t.op == "gain_block"));
    }

    #[test]
    fn reaction_checkpoint_suspends_and_resumes_continuation_stack() {
        let host = MockRuleHost::default();
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert(
            "e".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut state = State::new(actors, 1).unwrap();

        let trig = crate::events::simple_trigger(
            EventType::BlockGained,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_energy".to_owned(),
                target: EffectTarget::Target(Target::Id("p".to_owned())),
                amount: Quantity::literal("energy", 1),
                source: None,
            })),
            Some(Target::Id("p".to_owned())),
            None,
        );
        state = Reactions::register(state, "t".to_owned(), trig).unwrap();

        let prog = RuntimeRule::sequence(vec![
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id("p".to_owned())),
                amount: Quantity::literal("block", 5),
                source: None,
            })),
            RuntimeRule::Ast(Rule::Program(Program::ReactionCheckpoint)),
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id("p".to_owned())),
                amount: Quantity::literal("block", 4),
                source: None,
            })),
        ]);

        let TransitionResult::Ok {
            state: s1,
            trace: t1,
        } = run(
            state,
            &prog,
            RunOptions {
                combat: true,
                catalog: None,
            },
            &host,
        )
        .unwrap()
        else {
            panic!("expected Ok");
        };

        assert_eq!(s1.actor("p").unwrap().block, 5);
        assert_eq!(s1.reactions.pending.len(), 1);
        assert_eq!(s1.reaction_continuations.len(), 1);
        assert!(t1
            .iter()
            .any(|t| t.op == "reaction_checkpoint" && t.waiting == Some(true)));

        let TransitionResult::Ok { state: s2, .. } = Reactions::resolve(
            s1,
            0,
            RunOptions {
                combat: true,
                catalog: None,
            },
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };
        assert_eq!(s2.actor("p").unwrap().energy, 1);
        assert_eq!(s2.actor("p").unwrap().block, 9);
        assert!(s2.reaction_continuations.is_empty());
    }

    #[test]
    fn transfer_all_preview_requires_chance_when_draw_has_unknown_card() {
        let host = MockRuleHost::default();
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        let mut state = State::new(actors, 1).unwrap();
        let mut z = Zones::new();
        z.draw = vec!["c1".to_owned(), "c2".to_owned()];
        z.known_top = vec!["c2".to_owned()]; // c1 is unknown!
        state.put_zones("p", z).unwrap();

        let transfer = RuntimeRule::Ast(Rule::Program(Program::TransferAll {
            owner: Target::Id("p".to_owned()),
            from: "draw".to_owned(),
            to: "exhaust".to_owned(),
            reason: "effect".to_owned(),
            filter: CardFilter::All(Vec::new()),
            order_by: "source".to_owned(),
        }));

        let prev = preview(state, &transfer, RunOptions::default(), &host).unwrap();
        assert!(matches!(
            prev,
            PreviewResult::RequiresChance {
                blocked_effect: BlockedEffect { op, unknown_source: true, .. },
                ..
            } if op == "transfer_all"
        ));
    }
}
