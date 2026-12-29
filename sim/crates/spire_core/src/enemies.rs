//! Enemy patterns, moves, intents, arrivals, escapes, recoveries, regrowth,
//! pools, summons, layout helpers, and encounter rewards matching Elixir `:spire`
//! (`EnemyPattern`, `EnemyMove`, `EnemyIntent`, `EnemyArrival`, `EnemyEscape`,
//! `EnemyRecovery`, `EnemyRegrowth`, `EnemyPool`, `EnemyDefinition`, `Summon`,
//! `EnemyLayout`, `EncounterReward`, `Encounter`).

use std::collections::{BTreeMap, BTreeSet};

use crate::ast::{Rule, Target};
use crate::catalog::{EncounterReward, EnemyDefinition, EnemyMove, EnemyPattern, Power};
use crate::eval::{
    bind_condition_targets, bind_quantity_targets, eval_condition, eval_quantity,
    resolve_enemy_selection, resolve_target_id, Bindings, EvalHost, PlayContext,
};
use crate::events::{Event, EventType, Reactions};
use crate::powers::{EnemyHost, M2bHost, PowerChangeOps, PowerOps};
use crate::program::{bind_rule_context, bind_rule_targets, HostRuleOutcome, RuleHost};
use crate::resolver::{BlockedEffect, EnemyRecoveryTrace, Resolver, StatusOps, TraceEvent};
use crate::rng::Rng;
use crate::state::State;
use crate::types::{
    Actor, ActorRole, Combat, EnemyDieIntent, EnemyLayout, EnemySelectionKind, EnemyTrack,
    EnemyTrackSelection, EnemyTrait, RuntimeRule, SummonEntry, SummonPlacement,
};

/// Concrete M3 `EnemyHost` implementation backed by `enemies.rs` operations.
#[derive(Debug, Clone, Copy, Default)]
pub struct SpireEnemyHost;

/// Static `M2bHost<SpireEnemyHost>` adapter for M2b/M3 callers.
pub fn m2b_host() -> M2bHost<'static, SpireEnemyHost> {
    static HOST: SpireEnemyHost = SpireEnemyHost;
    M2bHost(&HOST)
}

impl EnemyHost for SpireEnemyHost {
    fn intended_hits(&self, state: &State, enemy: &str) -> Result<i64, String> {
        EnemyIntentOps::hit_count(state, enemy, &M2bHost(self))
    }

    fn attacking_enemy_count(&self, state: &State) -> Result<i64, String> {
        EnemyIntentOps::attacking_count(state, &M2bHost(self))
    }

    fn enemy_arrival_reserve(
        &self,
        state: State,
        consequence: &TraceEvent,
    ) -> Result<State, String> {
        EnemyArrivalOps::reserve(state, consequence, &M2bHost(self))
    }

    fn enemy_regrowth_reserve(
        &self,
        state: State,
        consequence: &TraceEvent,
    ) -> Result<State, String> {
        Ok(EnemyRegrowthOps::reserve(state, consequence))
    }

    fn enemy_recovery_attempt(
        &self,
        state: State,
        owner: &str,
        at_zero: Actor,
    ) -> Result<(State, Actor, Option<EnemyRecoveryTrace>), String> {
        EnemyRecoveryOps::attempt(state, owner, at_zero, &M2bHost(self))
    }

    fn reselect_die(&self, state: State) -> Result<State, String> {
        EnemyIntentOps::reselect_die(state)
    }

    fn execute_summon(
        &self,
        state: State,
        rule: &crate::ast::Summon,
        preview: bool,
    ) -> Result<HostRuleOutcome, String> {
        let count = SummonOps::pending_count(&state, rule, &M2bHost(self))?;
        if preview && SummonOps::uncertain(rule, count) {
            return Ok(HostRuleOutcome::Chance {
                state,
                trace: Vec::new(),
                blocked_effect: BlockedEffect {
                    op: "summon_enemy".to_owned(),
                    target: resolve_target_id(&rule.owner).ok().map(str::to_owned),
                    ..Default::default()
                },
            });
        }
        let (next, setup, tr) = SummonOps::resolve(state, rule, count)?;
        Ok(HostRuleOutcome::Expand {
            state: next,
            trace: vec![tr],
            body: setup,
        })
    }

    fn execute_enemy_escape(
        &self,
        state: State,
        rule: &crate::ast::EnemyEscape,
    ) -> Result<HostRuleOutcome, String> {
        let (next, trace) = EnemyEscapeOps::resolve(state, rule, &M2bHost(self))?;
        Ok(HostRuleOutcome::Done { state: next, trace })
    }
}

/// Enemy move validation and idle status evaluation (`Spire.EnemyMove`).
pub struct EnemyMoveOps;

impl EnemyMoveOps {
    pub fn validate_move(mv: &EnemyMove) -> Result<(), String> {
        let mut seen_faces = BTreeSet::new();
        for &face in &mv.faces {
            if !(1..=6).contains(&face) || !seen_faces.insert(face) {
                return Err("invalid enemy move".to_owned());
            }
        }
        if mv.sleep_until.is_some() && *mv.body != Rule::empty_sequence() {
            return Err("invalid enemy move".to_owned());
        }
        if let Some(next_idx) = mv.next_index {
            if next_idx < 0 {
                return Err("invalid enemy move".to_owned());
            }
        }
        for branch in &mv.branches {
            if branch.items.1 < 0 {
                return Err("invalid enemy move".to_owned());
            }
        }
        Ok(())
    }

    pub fn idle_status(
        mv: &EnemyMove,
        state: &State,
        bindings: &Bindings,
        host: &dyn EvalHost,
    ) -> Result<Option<&'static str>, String> {
        let Some(cond) = &mv.sleep_until else {
            return Ok(None);
        };
        let bound = bind_condition_targets(cond, bindings)?;
        if eval_condition(&bound, state, None, host)? {
            Ok(Some("stunned"))
        } else {
            Ok(Some("sleeping"))
        }
    }
}

/// Enemy pattern validation, selection, die reselection, and advance (`Spire.EnemyPattern`).
pub struct EnemyPatternOps;

impl EnemyPatternOps {
    pub fn validate_pattern(pattern: &EnemyPattern) -> Result<(), String> {
        if pattern.script.is_empty() && pattern.die_moves.is_empty() {
            return Err("invalid enemy pattern".to_owned());
        }
        for mv in pattern.script.iter().chain(pattern.die_moves.iter()) {
            EnemyMoveOps::validate_move(mv)?;
        }
        if !pattern.script.iter().all(|mv| mv.faces.is_empty()) {
            return Err("invalid enemy pattern".to_owned());
        }
        if !pattern.die_moves.is_empty() {
            let mut faces: Vec<i64> = pattern
                .die_moves
                .iter()
                .flat_map(|mv| mv.faces.iter().copied())
                .collect();
            faces.sort_unstable();
            if faces != [1, 2, 3, 4, 5, 6] {
                return Err("die moves must cover all six faces exactly once".to_owned());
            }
        }
        if let Some(ls) = pattern.loop_start {
            if !pattern.die_moves.is_empty() || ls < 0 || (ls as usize) >= pattern.script.len() {
                return Err("invalid script loop position".to_owned());
            }
        }
        for mv in pattern.script.iter().chain(pattern.die_moves.iter()) {
            if let Some(next_idx) = mv.next_index {
                if next_idx < 0 || (next_idx as usize) >= pattern.script.len() {
                    return Err("enemy transition points outside the script".to_owned());
                }
            }
            for branch in &mv.branches {
                let idx = branch.items.1;
                if idx < 0 || (idx as usize) >= pattern.script.len() {
                    return Err("enemy transition points outside the script".to_owned());
                }
            }
        }
        Ok(())
    }

    pub fn validate_track(pattern: &EnemyPattern, track: &EnemyTrack) -> Result<(), String> {
        if let Some(forced) = track.forced_index {
            if forced >= pattern.script.len() {
                return Err("invalid enemy pattern state".to_owned());
            }
        }
        if let Some(sel) = track.selection {
            let len = match sel.kind {
                EnemySelectionKind::Script => pattern.script.len(),
                EnemySelectionKind::Die => pattern.die_moves.len(),
            };
            if sel.index >= len {
                return Err("selected move outside enemy pattern".to_owned());
            }
        }
        Ok(())
    }

    pub fn select(
        pattern: &EnemyPattern,
        track: &EnemyTrack,
        face: Option<i64>,
    ) -> Result<EnemyTrack, String> {
        let selection = if let Some(forced) = track.forced_index {
            EnemyTrackSelection {
                kind: EnemySelectionKind::Script,
                index: forced,
            }
        } else if !pattern.script.is_empty()
            && (pattern.die_moves.is_empty() || track.turns_taken < pattern.script.len())
        {
            let index = if track.turns_taken < pattern.script.len() {
                track.turns_taken
            } else if let Some(ls) = pattern.loop_start {
                let ls_u =
                    usize::try_from(ls).map_err(|_| "invalid script loop position".to_owned())?;
                if ls_u >= pattern.script.len() {
                    return Err("invalid script loop position".to_owned());
                }
                ls_u + ((track.turns_taken - ls_u) % (pattern.script.len() - ls_u))
            } else {
                pattern.script.len() - 1
            };
            EnemyTrackSelection {
                kind: EnemySelectionKind::Script,
                index,
            }
        } else {
            Self::die_selection(pattern, face)?
        };

        let next = EnemyTrack {
            turns_taken: track.turns_taken,
            forced_index: track.forced_index,
            selection: Some(selection),
        };
        Self::validate_track(pattern, &next)?;
        Ok(next)
    }

    pub fn reselect_die(
        pattern: &EnemyPattern,
        track: &EnemyTrack,
        face: Option<i64>,
    ) -> Result<EnemyTrack, String> {
        if let (
            Some(EnemyTrackSelection {
                kind: EnemySelectionKind::Die,
                ..
            }),
            Some(f),
        ) = (track.selection, face)
        {
            if (1..=6).contains(&f) {
                if Self::move_for(pattern, track)?.faces.contains(&f) {
                    return Ok(track.clone());
                }
                let sel = Self::die_selection(pattern, Some(f))?;
                return Ok(EnemyTrack {
                    turns_taken: track.turns_taken,
                    forced_index: track.forced_index,
                    selection: Some(sel),
                });
            }
        }
        Ok(track.clone())
    }

    pub fn move_for<'a>(
        pattern: &'a EnemyPattern,
        track: &EnemyTrack,
    ) -> Result<&'a EnemyMove, String> {
        let sel = track
            .selection
            .ok_or_else(|| "enemy track has no selected move".to_owned())?;
        let slice = match sel.kind {
            EnemySelectionKind::Script => &pattern.script,
            EnemySelectionKind::Die => &pattern.die_moves,
        };
        slice
            .get(sel.index)
            .ok_or_else(|| "selected move outside enemy pattern".to_owned())
    }

    pub fn advance(
        pattern: &EnemyPattern,
        track: &EnemyTrack,
        state: &State,
        bindings: &Bindings,
        host: &dyn EvalHost,
    ) -> Result<EnemyTrack, String> {
        let mv = Self::move_for(pattern, track)?;
        let mut branched_idx: Option<i64> = None;
        for branch in &mv.branches {
            let bound = bind_condition_targets(&branch.items.0, bindings)?;
            if eval_condition(&bound, state, None, host)? {
                branched_idx = Some(branch.items.1);
                break;
            }
        }
        let next_raw = branched_idx.or(mv.next_index);
        let forced_index = match next_raw {
            Some(idx) => Some(
                usize::try_from(idx)
                    .map_err(|_| "enemy transition points outside the script".to_owned())?,
            ),
            None => None,
        };
        Ok(EnemyTrack {
            turns_taken: track.turns_taken + 1,
            forced_index,
            selection: track.selection,
        })
    }

    fn die_selection(
        pattern: &EnemyPattern,
        face: Option<i64>,
    ) -> Result<EnemyTrackSelection, String> {
        let f = face
            .filter(|v| (1..=6).contains(v))
            .ok_or_else(|| "die-selected intent needs an observed face".to_owned())?;
        let index = pattern
            .die_moves
            .iter()
            .position(|mv| mv.faces.contains(&f))
            .ok_or_else(|| "die-selected intent needs an observed face".to_owned())?;
        Ok(EnemyTrackSelection {
            kind: EnemySelectionKind::Die,
            index,
        })
    }
}

/// Public selected move bodies and intent queries (`Spire.EnemyIntent`).
pub struct EnemyIntentOps;

impl EnemyIntentOps {
    pub fn bindings(enemy: &str, player: &str) -> Bindings {
        Bindings {
            self_actor: Some(enemy.to_owned()),
            target: Some(player.to_owned()),
            all_players: Some(player.to_owned()),
            row_player: Some(player.to_owned()),
            ..Bindings::default()
        }
    }

    pub fn selected(combat: &Combat) -> Result<BTreeMap<String, RuntimeRule>, String> {
        let mut out = BTreeMap::new();
        for (id, track) in &combat.enemy_tracks {
            if track.selection.is_some() {
                let pattern = combat
                    .enemy_rules
                    .get(id)
                    .ok_or_else(|| format!("missing enemy rule for {id}"))?;
                out.insert(
                    id.clone(),
                    Self::selected_body(pattern, track, id, &combat.player)?,
                );
            }
        }
        Ok(out)
    }

    pub fn sync(combat: &mut Combat) -> Result<(), String> {
        let intents = Self::selected(combat)?;
        let mut die_intents = BTreeMap::new();
        for (id, track) in &combat.enemy_tracks {
            if matches!(
                track.selection,
                Some(EnemyTrackSelection {
                    kind: EnemySelectionKind::Die,
                    ..
                })
            ) {
                let pattern = combat
                    .enemy_rules
                    .get(id)
                    .ok_or_else(|| format!("missing enemy rule for {id}"))?;
                die_intents.insert(id.clone(), Self::die_bodies(pattern, id, &combat.player)?);
            }
        }
        combat.state.enemy_intents = intents.into();
        combat.state.enemy_die_intents = die_intents.into();
        Ok(())
    }

    pub fn insert_summon(
        mut state: State,
        id: &str,
        pattern: &EnemyPattern,
        player: &str,
    ) -> Result<State, String> {
        if state.die.face.is_some() {
            let track = EnemyPatternOps::select(pattern, &EnemyTrack::default(), state.die.face)?;
            let body = Self::selected_body(pattern, &track, id, player)?;
            state.enemy_intents.insert(id.to_owned(), body);
            if matches!(
                track.selection,
                Some(EnemyTrackSelection {
                    kind: EnemySelectionKind::Die,
                    ..
                })
            ) {
                state
                    .enemy_die_intents
                    .insert(id.to_owned(), Self::die_bodies(pattern, id, player)?);
            }
        } else {
            state
                .enemy_intents
                .insert(id.to_owned(), RuntimeRule::empty_sequence());
        }
        Ok(state)
    }

    pub fn reselect_die(mut state: State) -> Result<State, String> {
        let face = state
            .die
            .face
            .filter(|f| (1..=6).contains(f))
            .ok_or_else(|| "die face required for reselect_die".to_owned())?;
        for (id, groups) in &state.enemy_die_intents {
            let group = groups
                .iter()
                .find(|g| g.faces.contains(&face))
                .ok_or_else(|| format!("missing die intent group for face {face} on {id}"))?;
            state.enemy_intents.insert(id.clone(), group.body.clone());
        }
        Ok(state)
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        let empty_bindings = Bindings::default();
        for (id, rule) in &state.enemy_intents {
            if state.actor(id)?.role != ActorRole::Enemy {
                return Err("intent owner must be an enemy".to_owned());
            }
            let _ = bind_rule_targets(rule, &empty_bindings)?;
        }
        for (id, groups) in &state.enemy_die_intents {
            if !state.enemy_intents.contains_key(id) {
                return Err("invalid enemy die intents".to_owned());
            }
            let mut faces: Vec<i64> = groups
                .iter()
                .flat_map(|g| g.faces.iter().copied())
                .collect();
            faces.sort_unstable();
            if faces != [1, 2, 3, 4, 5, 6] {
                return Err("invalid enemy die intents".to_owned());
            }
            for g in groups {
                let _ = bind_rule_targets(&g.body, &empty_bindings)?;
            }
        }
        Ok(())
    }

    pub fn hit_count(state: &State, enemy: &str, host: &dyn EvalHost) -> Result<i64, String> {
        let actor = state.actor(enemy)?;
        if actor.role != ActorRole::Enemy {
            return Err("intent query requires an enemy".to_owned());
        }
        if actor.hp == 0 {
            return Ok(0);
        }
        let rule = state
            .enemy_intents
            .get(enemy)
            .ok_or_else(|| format!("missing enemy intent for {enemy}"))?;
        Self::count_hits(rule, state, enemy, host)
    }

    pub fn attacking_count(state: &State, host: &dyn EvalHost) -> Result<i64, String> {
        let mut count = 0i64;
        for (id, actor) in &state.actors {
            if actor.role == ActorRole::Enemy
                && actor.hp > 0
                && state.enemy_intents.contains_key(id)
                && Self::hit_count(state, id, host)? > 0
            {
                count += 1;
            }
        }
        Ok(count)
    }

    fn selected_body(
        pattern: &EnemyPattern,
        track: &EnemyTrack,
        id: &str,
        player: &str,
    ) -> Result<RuntimeRule, String> {
        let mv = EnemyPatternOps::move_for(pattern, track)?;
        bind_rule_targets(
            &RuntimeRule::from((*mv.body).clone()),
            &Self::bindings(id, player),
        )
    }

    fn die_bodies(
        pattern: &EnemyPattern,
        id: &str,
        player: &str,
    ) -> Result<Vec<EnemyDieIntent>, String> {
        let bindings = Self::bindings(id, player);
        let mut out = Vec::with_capacity(pattern.die_moves.len());
        for mv in &pattern.die_moves {
            out.push(EnemyDieIntent {
                faces: mv.faces.clone(),
                body: bind_rule_targets(&RuntimeRule::from((*mv.body).clone()), &bindings)?,
            });
        }
        Ok(out)
    }

    fn count_hits(
        rule: &RuntimeRule,
        state: &State,
        enemy: &str,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        match rule {
            RuntimeRule::Ast(Rule::Runtime(inner)) => Self::count_hits(inner, state, enemy, host),
            RuntimeRule::Ast(Rule::Program(prog)) => match prog {
                crate::ast::Program::Sequence(rules) => {
                    let mut sum = 0i64;
                    for r in rules {
                        sum += Self::count_hits(&RuntimeRule::from(r.clone()), state, enemy, host)?;
                    }
                    Ok(sum)
                }
                crate::ast::Program::Hits {
                    source,
                    targets,
                    amounts,
                    count,
                    ..
                } => {
                    if matches!(source, Target::Id(s) if s == enemy) {
                        if let crate::ast::HitTargets::Targets(ts) = targets {
                            let mut has_player = false;
                            for t in ts {
                                let id = resolve_target_id(t)?;
                                if state.actor(id)?.role == ActorRole::Player {
                                    has_player = true;
                                    break;
                                }
                            }
                            if has_player {
                                let repeats = eval_quantity(count, state, None, host)?;
                                return Ok((amounts.len() as i64) * repeats);
                            }
                        }
                    }
                    Ok(0)
                }
                crate::ast::Program::Repeat { count, body } => {
                    let repeats = eval_quantity(count, state, None, host)?;
                    let inner =
                        Self::count_hits(&RuntimeRule::from((**body).clone()), state, enemy, host)?;
                    Ok(repeats * inner)
                }
                crate::ast::Program::EachEnemy { selection, body } => {
                    if Self::includes_hits(body) {
                        let selected = resolve_enemy_selection(state, selection, host)?;
                        let body_rt = RuntimeRule::from((**body).clone());
                        let mut sum = 0i64;
                        for target in selected {
                            let bound = bind_rule_targets(
                                &body_rt,
                                &Bindings {
                                    chosen_enemy: Some(Target::Id(target)),
                                    ..Bindings::default()
                                },
                            )?;
                            sum += Self::count_hits(&bound, state, enemy, host)?;
                        }
                        Ok(sum)
                    } else {
                        Ok(0)
                    }
                }
                crate::ast::Program::Conditional { condition, yes, no } => {
                    let branch = if eval_condition(condition, state, None, host)? {
                        yes
                    } else {
                        no
                    };
                    Self::count_hits(&RuntimeRule::from((**branch).clone()), state, enemy, host)
                }
                crate::ast::Program::Snapshot { quantity, body } => {
                    let val = eval_quantity(quantity, state, None, host)?;
                    let saved = crate::ast::Quantity::literal(&quantity.unit, val);
                    let bound = bind_rule_context(
                        &RuntimeRule::from((**body).clone()),
                        &PlayContext {
                            saved_quantity: Some(saved),
                            ..PlayContext::default()
                        },
                    )?;
                    Self::count_hits(&bound, state, enemy, host)
                }
                _ => Err("intent hit query does not support this move composition".to_owned()),
            },
            RuntimeRule::Ast(
                Rule::Effect(_)
                | Rule::PowerChange(_)
                | Rule::Deferred(_)
                | Rule::EnemyEscape(_)
                | Rule::Summon(_)
                | Rule::Shuffle(_)
                | Rule::CardSupply(_),
            ) => Ok(0),
            _ => Err("intent hit query does not support this move composition".to_owned()),
        }
    }

    fn includes_hits(rule: &Rule) -> bool {
        match rule {
            Rule::Runtime(inner) => match inner.as_ref() {
                RuntimeRule::Ast(ast) => Self::includes_hits(ast),
                _ => false,
            },
            Rule::Program(prog) => match prog {
                crate::ast::Program::Hits { .. } => true,
                crate::ast::Program::Sequence(rules) => rules.iter().any(Self::includes_hits),
                crate::ast::Program::Conditional { yes, no, .. } => {
                    Self::includes_hits(yes) || Self::includes_hits(no)
                }
                crate::ast::Program::EachEnemy { body, .. }
                | crate::ast::Program::Repeat { body, .. }
                | crate::ast::Program::Snapshot { body, .. } => Self::includes_hits(body),
                _ => false,
            },
            _ => false,
        }
    }
}

/// Next-round summons reserved at defeat (`Spire.EnemyArrival`).
pub struct EnemyArrivalOps;

impl EnemyArrivalOps {
    pub fn reserve(
        mut state: State,
        consequence: &TraceEvent,
        host: &dyn EvalHost,
    ) -> Result<State, String> {
        let is_enemy_defeat = consequence.defeated == Some(true)
            && consequence
                .before_actor
                .as_ref()
                .is_some_and(|a| a.role == ActorRole::Enemy);
        if !is_enemy_defeat {
            return Ok(state);
        }
        let Some(target) = consequence.target.as_deref() else {
            return Ok(state);
        };

        let matching: Vec<(Power, i64)> = PowerChangeOps::sources(&state, target)
            .into_iter()
            .filter(|(_, entry)| entry.stacks > 0 && !entry.definition.death_arrival.is_empty())
            .map(|(_, entry)| ((*entry.definition).clone(), entry.stacks))
            .collect();

        let mut rules = Vec::new();
        for (power, stacks) in matching {
            let remove = crate::ast::PowerChange {
                op: "remove_power".to_owned(),
                owner: Target::Id(target.to_owned()),
                power: Box::new(power.clone()),
                amount: crate::ast::Quantity::literal("count", stacks),
            };
            let (next, _) = PowerChangeOps::resolve(state, &remove, host)?;
            state = next;
            let bindings = Bindings::with_self(target);
            for rule in &power.death_arrival {
                rules.push(bind_rule_targets(
                    &RuntimeRule::from(rule.clone()),
                    &bindings,
                )?);
            }
        }

        if !rules.is_empty() {
            state.death_arrivals.insert(target.to_owned(), rules);
        }
        Ok(state)
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        for (id, rules) in &state.death_arrivals {
            let actor = state.actor(id)?;
            if actor.role != ActorRole::Enemy || actor.hp != 0 || rules.is_empty() {
                return Err("invalid queued enemy arrival".to_owned());
            }
            for rule in rules {
                let mut current = rule;
                while let RuntimeRule::Ast(Rule::Runtime(inner)) = current {
                    current = inner.as_ref();
                }
                match current {
                    RuntimeRule::Ast(Rule::Summon(s))
                        if s.owner == Target::Id(id.clone()) && s.limit.is_none() => {}
                    _ => return Err("invalid queued enemy arrival".to_owned()),
                }
            }
        }
        Ok(())
    }
}

/// Enemy escape without HP loss or defeat (`Spire.EnemyEscape`).
pub struct EnemyEscapeOps;

impl EnemyEscapeOps {
    pub fn resolve(
        mut state: State,
        rule: &crate::ast::EnemyEscape,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let before = state.actor(&owner)?.clone();
        if before.role != ActorRole::Enemy || before.hp <= 0 {
            return Err("escape requires a living enemy".to_owned());
        }

        let stolen = PowerOps::escape_gold_cost(&state, &owner, host)?;
        let mut trace = Vec::new();
        if stolen > 0 {
            let lose_gold = crate::ast::Effect {
                op: "lose_gold".to_owned(),
                target: crate::ast::EffectTarget::Target(rule.row_player.clone()),
                amount: crate::ast::Quantity::literal("gold", stolen),
                source: None,
            };
            let (next, result) = Resolver::resolve(state, &lose_gold, None, host)?;
            state = next;
            trace.push(result);
        }

        let mut after_actor = before.clone();
        after_actor.hp = 0;
        let _ = after_actor.finish_hp_change(before.hp);
        state.put_actor(&owner, after_actor)?;
        state = PowerChangeOps::retire_owner(state, &owner)?;
        state.escaped.push(owner.clone());
        state.escaped.sort();
        let (next, released) =
            crate::card_play::CardAttachmentOps::release_target(state, &owner, host)?;
        state = next;

        let mut escape_trace = TraceEvent::new("enemy_escape");
        escape_trace.owner = Some(owner);
        escape_trace.amount = Some(before.hp);
        trace.push(escape_trace);
        trace.extend(released);
        Ok((state, trace))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        let mut sorted = state.escaped.clone();
        sorted.sort();
        sorted.dedup();
        if sorted != state.escaped {
            return Err("invalid escaped enemy storage".to_owned());
        }
        for id in &state.escaped {
            match state.actors.get(id) {
                Some(a) if a.role == ActorRole::Enemy && a.hp == 0 => {}
                _ => return Err("invalid escaped enemy storage".to_owned()),
            }
        }
        Ok(())
    }
}

/// One-use recovery at zero HP (`Spire.EnemyRecovery`).
pub struct EnemyRecoveryOps;

impl EnemyRecoveryOps {
    pub fn attempt(
        mut state: State,
        owner: &str,
        mut at_zero: Actor,
        host: &dyn RuleHost,
    ) -> Result<(State, Actor, Option<EnemyRecoveryTrace>), String> {
        let found = PowerChangeOps::sources(&state, owner)
            .into_iter()
            .find(|(_, entry)| entry.stacks > 0 && entry.definition.enemy_recovery.is_some())
            .map(|(_, entry)| (entry.definition.clone(), entry.stacks));

        let Some((definition, stacks)) = found else {
            return Ok((state, at_zero, None));
        };
        let rule = definition
            .enemy_recovery
            .as_ref()
            .ok_or_else(|| "missing enemy recovery rule".to_owned())?
            .clone();

        let self_bindings = Bindings::with_self(owner);
        let raw_heal = eval_quantity(
            &bind_quantity_targets(&rule.heal, &self_bindings)?,
            &state,
            None,
            host,
        )?;
        let healed = at_zero.max_hp.min(raw_heal);
        if healed <= 0 {
            return Err("enemy recovery must restore HP".to_owned());
        }

        let raw_strength = match &rule.strength {
            Some(str_q) => Some(eval_quantity(
                &bind_quantity_targets(str_q, &self_bindings)?,
                &state,
                None,
                host,
            )?),
            None => None,
        };

        let remove = crate::ast::PowerChange {
            op: "remove_power".to_owned(),
            owner: Target::Id(owner.to_owned()),
            power: Box::new((*definition).clone()),
            amount: crate::ast::Quantity::literal("count", stacks),
        };
        let (next, _) = PowerChangeOps::resolve(state, &remove, host)?;
        state = next;

        at_zero.hp = healed;
        state.put_actor(owner, at_zero)?;

        let strength_gained = if let Some(amt) = raw_strength {
            let effect = crate::ast::Effect {
                op: "gain_strength".to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id(owner.to_owned())),
                amount: crate::ast::Quantity::literal("strength", amt),
                source: None,
            };
            let (next, res) = StatusOps::resolve(state, &effect, host)?;
            state = next;
            res.change.unwrap_or(0)
        } else {
            0
        };

        let mut actor = state.actor(owner)?.clone();
        for status in &rule.clear {
            match status.as_str() {
                "weak" => actor.weak = 0,
                "vulnerable" => actor.vulnerable = 0,
                other => return Err(format!("invalid enemy recovery clear status: {other}")),
            }
        }
        state.put_actor(owner, actor.clone())?;

        if let Some(next_idx) = rule.next_index {
            let idx = usize::try_from(next_idx)
                .map_err(|_| "invalid enemy recovery next_index".to_owned())?;
            state = Self::queue_jump(state, owner, idx);
        }

        let mut events = vec![Event::new(
            EventType::Healed,
            owner,
            crate::ast::Quantity::literal("hp", healed),
            None,
            None,
        )?];
        if strength_gained > 0 {
            events.push(Event::new(
                EventType::StrengthGained,
                owner,
                crate::ast::Quantity::literal("strength", strength_gained),
                None,
                None,
            )?);
        }
        state = Reactions::record_window(state, &events, host)?;

        Ok((
            state,
            actor,
            Some(EnemyRecoveryTrace {
                restored_hp: healed,
                strength_gained,
                cleared: rule.clear,
            }),
        ))
    }

    pub fn queue_jump(mut state: State, owner: &str, index: usize) -> State {
        state.enemy_jumps.insert(owner.to_owned(), index);
        state
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        for id in state.enemy_jumps.keys() {
            match state.actors.get(id) {
                Some(a) if a.role == ActorRole::Enemy => {}
                _ => return Err("invalid enemy intent changes".to_owned()),
            }
        }
        Ok(())
    }
}

/// Round-start enemy regrowth if group still survives (`Spire.EnemyRegrowth`).
pub struct EnemyRegrowthOps;

impl EnemyRegrowthOps {
    pub fn reserve(mut state: State, consequence: &TraceEvent) -> State {
        let is_enemy_defeat = consequence.defeated == Some(true)
            && consequence
                .before_actor
                .as_ref()
                .is_some_and(|a| a.role == ActorRole::Enemy);
        if !is_enemy_defeat {
            return state;
        }
        if let Some(target) = consequence.target.as_deref() {
            if let Some((_, entry)) = PowerChangeOps::sources(&state, target)
                .into_iter()
                .find(|(_, e)| e.stacks > 0 && e.definition.regrowth.is_some())
            {
                state
                    .regrowing
                    .insert(target.to_owned(), (*entry.definition).clone());
            }
        }
        state
    }

    pub fn eligible(state: &State) -> Result<Vec<(String, Power)>, String> {
        if state.regrowing.is_empty() {
            return Ok(Vec::new());
        }
        let mut groups = BTreeSet::new();
        for (id, actor) in &state.actors {
            if actor.role == ActorRole::Enemy && actor.hp > 0 {
                for (_, entry) in PowerChangeOps::sources(state, id) {
                    if entry.stacks > 0 {
                        if let Some(rule) = &entry.definition.regrowth {
                            groups.insert(rule.group.as_str());
                        }
                    }
                }
            }
        }

        let mut out = Vec::new();
        for (id, power) in &state.regrowing {
            if state.actor(id)?.hp == 0
                && power
                    .regrowth
                    .as_ref()
                    .is_some_and(|r| groups.contains(r.group.as_str()))
            {
                out.push((id.clone(), power.clone()));
            }
        }
        Ok(out)
    }

    pub fn restore(
        mut state: State,
        host: &dyn RuleHost,
    ) -> Result<(Vec<TraceEvent>, State), String> {
        let mut order = Self::eligible(&state)?;
        order.sort_by(|(a, _), (b, _)| a.cmp(b));
        state.regrowing.clear();

        let mut traces = Vec::with_capacity(order.len());
        for (owner, power) in order {
            let mut actor = state.actor(&owner)?.clone();
            let reg = power
                .regrowth
                .as_ref()
                .ok_or_else(|| "missing regrowth rule".to_owned())?;
            let bound = bind_quantity_targets(&reg.hp, &Bindings::with_self(&owner))?;
            let raw_hp = eval_quantity(&bound, &state, None, host)?;
            let hp = actor.max_hp.min(raw_hp);
            if hp <= 0 {
                return Err("regrowth must restore HP".to_owned());
            }
            actor.hp = hp;
            state.put_actor(&owner, actor)?;

            let apply = crate::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id(owner.clone()),
                power: Box::new(power),
                amount: crate::ast::Quantity::literal("count", 1),
            };
            let (next, _) = PowerChangeOps::resolve(state, &apply, host)?;
            state = next;

            let mut tr = TraceEvent::new("enemy_regrown");
            tr.owner = Some(owner);
            tr.amount = Some(hp);
            traces.push(tr);
        }
        Ok((traces, state))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        for (id, power) in &state.regrowing {
            match state.actors.get(id) {
                Some(a) if a.role == ActorRole::Enemy && a.hp == 0 && power.regrowth.is_some() => {}
                _ => return Err("invalid regrowth queue".to_owned()),
            }
        }
        Ok(())
    }
}

/// Shuffled enemy variant pool with draw without replacement (`Spire.EnemyPool`).
pub struct EnemyPoolOps;

impl EnemyPoolOps {
    pub fn draw(
        pool_key: &str,
        variants: &[String],
        remaining_by_pool: &mut BTreeMap<String, Vec<String>>,
        rng: Rng,
    ) -> Result<(String, Rng), String> {
        if pool_key.is_empty() || variants.is_empty() {
            return Err("enemy pool requires nonempty, unique variant keys".to_owned());
        }
        let mut uniq = BTreeSet::new();
        for v in variants {
            if v.is_empty() || !uniq.insert(v.as_str()) {
                return Err("enemy pool requires nonempty, unique variant keys".to_owned());
            }
        }

        let (mut remaining, next_rng) = match remaining_by_pool.get(pool_key) {
            None => {
                let mut shuffled = variants.to_vec();
                let mut r = rng;
                r.shuffle(&mut shuffled);
                (shuffled, r)
            }
            Some(rem) if rem.is_empty() => {
                let mut shuffled = variants.to_vec();
                let mut r = rng;
                r.shuffle(&mut shuffled);
                (shuffled, r)
            }
            Some(rem) => {
                let mut rem_uniq = BTreeSet::new();
                for v in rem {
                    if !uniq.contains(v.as_str()) || !rem_uniq.insert(v.as_str()) {
                        return Err("invalid remaining enemy variants".to_owned());
                    }
                }
                (rem.clone(), rng)
            }
        };

        let selected = remaining.remove(0);
        remaining_by_pool.insert(pool_key.to_owned(), remaining);
        Ok((selected, next_rng))
    }
}

/// `Spire.EnemyDefinition` actor conversion helper.
pub struct EnemyDefinitionOps;

impl EnemyDefinitionOps {
    pub fn actor(def: &EnemyDefinition) -> Result<Actor, String> {
        if def.key.is_empty() || def.hp <= 0 {
            return Err("invalid enemy definition".to_owned());
        }
        let mut actor = Actor::new(ActorRole::Enemy, def.hp, def.hp)?;
        for t in &def.traits {
            match t.as_str() {
                "guarded_ally" => actor.enemy_traits.push(EnemyTrait::GuardedAlly),
                other => return Err(format!("invalid enemy trait: {other}")),
            }
        }
        actor.validate()?;
        Ok(actor)
    }
}

/// Enemy summoning and summon state validation (`Spire.Summon`).
pub struct SummonOps;

impl SummonOps {
    pub fn pending_count(
        state: &State,
        rule: &crate::ast::Summon,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        let requested = eval_quantity(&rule.count, state, None, host)?;
        if requested < 0 {
            return Err("invalid summon count".to_owned());
        }
        if let Some(limit) = rule.limit {
            let owner = resolve_target_id(&rule.owner)?;
            let living = Self::living_count(state, owner, rule.group.as_deref())?;
            Ok(0.max(requested.min(limit - living)))
        } else {
            Ok(requested)
        }
    }

    pub fn uncertain(rule: &crate::ast::Summon, count: i64) -> bool {
        count > 0 && (rule.hidden_roster || (rule.pool.is_some() && rule.roster.len() > 1))
    }

    pub fn living_count(state: &State, owner: &str, group: Option<&str>) -> Result<i64, String> {
        let mut count = 0i64;
        for (id, summon) in &state.summons {
            if summon.owner == owner
                && group.is_none_or(|g| summon.group.as_deref() == Some(g))
                && state.actor(id)?.hp > 0
            {
                count += 1;
            }
        }
        Ok(count)
    }

    pub fn resolve(
        mut state: State,
        rule: &crate::ast::Summon,
        count: i64,
    ) -> Result<(State, RuntimeRule, TraceEvent), String> {
        if count < 0 {
            return Err("invalid summon count".to_owned());
        }
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        if state.actor(&owner)?.role != ActorRole::Enemy {
            return Err("summoner must be an enemy".to_owned());
        }
        if rule.inherit_boss && count > 1 {
            return Err("only one replacement can inherit the Boss position".to_owned());
        }
        if count > 0 && rule.roster.is_empty() {
            return Err("summon requires a non-empty roster".to_owned());
        }
        let placement = match rule.placement.as_str() {
            "left" => SummonPlacement::Left,
            "right" => SummonPlacement::Right,
            other => return Err(format!("invalid summon placement: {other}")),
        };
        let player = state
            .actors
            .iter()
            .find(|(_, a)| a.role == ActorRole::Player)
            .map(|(id, _)| id.clone());

        let mut spawned: Vec<(String, Box<Rule>)> = Vec::with_capacity(count as usize);
        for fallback in rule.roster.iter().cycle().take(count as usize) {
            let player_id = player
                .as_deref()
                .ok_or_else(|| "summon requires a player actor".to_owned())?;
            let enemy = if let Some(pool_key) = &rule.pool {
                let variants: Vec<String> = (0..rule.roster.len()).map(|i| i.to_string()).collect();
                let pool_rng = crate::coupled_rng::next_misc(
                    "summon_pool",
                    crate::coupled_rng::stable_hash(pool_key),
                )
                .map(crate::rng::Rng::from_state)
                .unwrap_or(state.rng);
                let (selected, next_rng) =
                    EnemyPoolOps::draw(pool_key, &variants, &mut state.summon_pools, pool_rng)?;
                if crate::coupled_rng::active_seed().is_none() {
                    state.rng = next_rng;
                }
                let roster_idx: usize = selected
                    .parse()
                    .map_err(|_| "invalid summon pool selection".to_owned())?;
                rule.roster
                    .get(roster_idx)
                    .ok_or_else(|| "summon pool index out of range".to_owned())?
                    .clone()
            } else {
                fallback.clone()
            };

            let index = Self::next_index(&state, state.next_summon);
            let id = Self::actor_id(index);
            let row = state.enemy_layout.row(&owner)?;
            if rule.inherit_boss && state.enemy_layout.bosses.contains(&owner) {
                state.enemy_layout.bosses.retain(|b| b != &owner);
                state.enemy_layout.bosses.push(id.clone());
                state.enemy_layout.bosses.sort();
            }

            let actor = EnemyDefinitionOps::actor(&enemy)?;
            state.actors.insert(id.clone(), actor);
            state.enemy_layout.rows.insert(id.clone(), row);
            let start = enemy.pattern.setup.clone();
            let pattern_for_intent = enemy.pattern.clone();
            state.summons.insert(
                id.clone(),
                SummonEntry {
                    definition: enemy,
                    owner: owner.clone(),
                    group: rule.group.clone(),
                    placement,
                    index,
                },
            );
            state.next_summon = index + 1;
            state = EnemyIntentOps::insert_summon(state, &id, &pattern_for_intent, player_id)?;
            spawned.push((id, start));
        }

        let mut setup_rules = Vec::with_capacity(spawned.len());
        let mut spawned_ids = Vec::with_capacity(spawned.len());
        for (id, start) in spawned {
            let player_id = player
                .as_deref()
                .ok_or_else(|| "summon requires a player actor".to_owned())?;
            let body = if let Some(on_arrival) = &rule.on_arrival {
                RuntimeRule::sequence(vec![
                    RuntimeRule::from(*start),
                    RuntimeRule::from((**on_arrival).clone()),
                ])
            } else {
                RuntimeRule::from(*start)
            };
            setup_rules.push(bind_rule_targets(
                &body,
                &EnemyIntentOps::bindings(&id, player_id),
            )?);
            spawned_ids.push(id);
        }

        let mut tr = TraceEvent::new("summon_enemy");
        tr.owner = Some(owner);
        tr.targets = spawned_ids;
        Ok((state, RuntimeRule::sequence(setup_rules), tr))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        if state.next_summon <= 0 {
            return Err("invalid enemy summon storage".to_owned());
        }
        for remaining in state.summon_pools.values() {
            let mut uniq = BTreeSet::new();
            for item in remaining {
                if !uniq.insert(item.as_str()) {
                    return Err("invalid enemy summon storage".to_owned());
                }
            }
        }
        for (id, entry) in &state.summons {
            if entry.index < 1
                || entry.index >= state.next_summon
                || *id != Self::actor_id(entry.index)
                || *id == entry.owner
                || !state
                    .actors
                    .get(id)
                    .is_some_and(|a| a.role == ActorRole::Enemy)
                || !state
                    .actors
                    .get(&entry.owner)
                    .is_some_and(|a| a.role == ActorRole::Enemy)
            {
                return Err("invalid summoned enemy".to_owned());
            }
            if let Some(owner_entry) = state.summons.get(&entry.owner) {
                if owner_entry.index >= entry.index {
                    return Err("a summoned enemy must follow its summoner".to_owned());
                }
            }
        }
        Ok(())
    }

    fn next_index(state: &State, mut index: i64) -> i64 {
        while state.actors.contains_key(&Self::actor_id(index)) {
            index += 1;
        }
        index
    }

    fn actor_id(index: i64) -> String {
        format!("@summon/{index}")
    }
}

/// Enemy layout validation and player-row helpers (`Spire.EnemyLayout`).
pub struct EnemyLayoutOps;

impl EnemyLayoutOps {
    pub fn validate_distinct_rows(state: &State) -> Result<(), String> {
        let mut seen = BTreeSet::new();
        for (id, &row) in &state.enemy_layout.rows {
            if PowerOps::facing_role(state, id, "distinct_enemy_rows") && !seen.insert(row) {
                return Err("enemies marked for different rows cannot share a row".to_owned());
            }
        }
        Ok(())
    }

    pub fn put_player_row(mut state: State, player: &str, row: usize) -> Result<State, String> {
        state
            .enemy_layout
            .player_rows
            .insert(player.to_owned(), row);
        state.enemy_layout.validate(&state.actors)?;
        Ok(state)
    }
}

/// Encounter reward validation and Ascension 10 boss gold reduction (`Spire.EncounterReward`).
pub struct EncounterRewardOps;

impl EncounterRewardOps {
    pub fn validate(reward: &EncounterReward) -> Result<(), String> {
        if reward.key.is_empty() || reward.gold < 0 {
            return Err("invalid encounter reward".to_owned());
        }
        Ok(())
    }

    #[cfg(test)]
    pub fn new(
        key: impl Into<String>,
        gold: i64,
        potion: bool,
        relic: bool,
        upgrade: bool,
        card_reward: bool,
    ) -> Result<EncounterReward, String> {
        let reward = EncounterReward {
            struct_tag: Default::default(),
            key: key.into(),
            gold,
            potion,
            relic,
            upgrade,
            card_reward,
        };
        Self::validate(&reward)?;
        Ok(reward)
    }

    pub fn apply_ascension(
        reward: Option<EncounterReward>,
        bosses: &[String],
        ascension: u8,
    ) -> Option<EncounterReward> {
        match reward {
            Some(mut r) if !bosses.is_empty() && ascension >= 10 => {
                r.gold = (r.gold - 1).max(0);
                Some(r)
            }
            other => other,
        }
    }

    pub fn items(reward: &EncounterReward) -> Vec<&'static str> {
        let mut out = Vec::new();
        if reward.potion {
            out.push("potion");
        }
        if reward.relic {
            out.push("relic");
        }
        if reward.upgrade {
            out.push("upgrade");
        }
        if reward.card_reward {
            out.push("normal");
        }
        out
    }
}

/// Prepared encounter state/rules prior to `Combat::new` (`Spire.Encounter`).
#[derive(Debug, Clone, PartialEq)]
pub struct PreparedEncounter {
    pub state: State,
    pub player: String,
    pub enemy_order: Vec<String>,
    pub enemy_rules: BTreeMap<String, EnemyPattern>,
    pub encounter_reward: Option<EncounterReward>,
}

/// Solo encounter construction helper (`Spire.Encounter`).
pub struct EncounterOps;

impl EncounterOps {
    pub fn prepare(
        mut state: State,
        player: &str,
        members: &[(EnemyDefinition, usize)],
        boss_indices: &[usize],
        reward: Option<EncounterReward>,
        ascension: u8,
    ) -> Result<PreparedEncounter, String> {
        if members.is_empty() || ascension > 13 {
            return Err("invalid encounter placement".to_owned());
        }
        if state.actors.len() != 1
            || !state
                .actors
                .get(player)
                .is_some_and(|a| a.role == ActorRole::Player)
        {
            return Err("encounter requires a prepared solo player state".to_owned());
        }
        let mut uniq_bosses = BTreeSet::new();
        for &idx in boss_indices {
            if idx >= members.len() || !uniq_bosses.insert(idx) {
                return Err("invalid encounter placement".to_owned());
            }
        }
        if let Some(ref r) = reward {
            EncounterRewardOps::validate(r)?;
        }

        let mut enemy_order = Vec::with_capacity(members.len());
        let mut enemy_rules = BTreeMap::new();
        let mut rows = BTreeMap::new();
        for (index, (enemy, row)) in members.iter().enumerate() {
            let id = format!("@enemy/{index}");
            if id == player {
                return Err("player ID collides with enemy placement".to_owned());
            }
            let actor = EnemyDefinitionOps::actor(enemy)?;
            state.actors.insert(id.clone(), actor);
            enemy_rules.insert(id.clone(), enemy.pattern.clone());
            rows.insert(id.clone(), *row);
            enemy_order.push(id);
        }
        let mut bosses: Vec<String> = boss_indices
            .iter()
            .map(|&idx| enemy_order[idx].clone())
            .collect();
        bosses.sort();

        let layout = EnemyLayout {
            rows,
            bosses: bosses.clone(),
            player_rows: state.enemy_layout.player_rows.clone(),
        };
        layout.validate(&state.actors)?;
        state.enemy_layout = layout;

        let encounter_reward = EncounterRewardOps::apply_ascension(reward, &bosses, ascension);
        Ok(PreparedEncounter {
            state,
            player: player.to_owned(),
            enemy_order,
            enemy_rules,
            encounter_reward,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::{
        Condition, Deferred, Effect, EffectTarget, EnemyEscape, EnemyRecovery, EnemyRegrowth,
        EnemySelection, HitTargets, PowerChange, Program, Quantity, QuantityExpr, StructTag,
        Summon, Trigger, Tuple,
    };
    use crate::catalog::{BoardGameCatalog, EnemyMove};
    use crate::eval::NoopEvalHost;
    use crate::state::Zones;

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

    fn simple_pattern(script: Vec<EnemyMove>, loop_start: Option<i64>) -> EnemyPattern {
        EnemyPattern {
            struct_tag: StructTag::default(),
            script,
            die_moves: Vec::new(),
            loop_start,
            setup: Box::new(Rule::empty_sequence()),
        }
    }

    fn base_state() -> State {
        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 30, 30).unwrap();
        p.gold = 15;
        actors.insert("p".to_owned(), p);
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        actors.insert(
            "e2".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut s = State::new(actors, 42).unwrap();
        s.put_zones("p", Zones::new()).unwrap();
        s
    }

    #[test]
    fn enemy_move_and_pattern_validation_selection_and_advance() {
        let dmg_rule = Rule::Program(Program::Hits {
            source: Target::Binding("self".to_owned()),
            targets: HitTargets::Targets(vec![Target::Binding("target".to_owned())]),
            amounts: vec![Quantity::literal("damage", 6)],
            count: Quantity::literal("count", 1),
            kind: "ordinary".to_owned(),
        });

        let mut sleep_mv = simple_move(Rule::empty_sequence());
        sleep_mv.sleep_until = Some(Condition::Gt(
            Quantity {
                struct_tag: StructTag::default(),
                unit: "hp".to_owned(),
                expression: QuantityExpr::Resource(
                    Target::Binding("self".to_owned()),
                    "hp".to_owned(),
                ),
            },
            Quantity::literal("hp", 10),
        ));
        EnemyMoveOps::validate_move(&sleep_mv).unwrap();

        let state = base_state();
        let bindings = EnemyIntentOps::bindings("e1", "p");
        assert_eq!(
            EnemyMoveOps::idle_status(&sleep_mv, &state, &bindings, &NoopEvalHost).unwrap(),
            Some("stunned")
        );

        let mut sleep_bad = sleep_mv.clone();
        sleep_bad.body = Box::new(dmg_rule.clone());
        assert!(EnemyMoveOps::validate_move(&sleep_bad).is_err());

        let mut m0 = simple_move(dmg_rule.clone());
        m0.branches.push(Tuple {
            items: (Condition::always(), 2),
        });
        let m1 = simple_move(Rule::empty_sequence());
        let mut m2 = simple_move(dmg_rule);
        m2.next_index = Some(1);
        let pat = simple_pattern(vec![m0, m1, m2], Some(1));
        EnemyPatternOps::validate_pattern(&pat).unwrap();

        let t0 = EnemyPatternOps::select(&pat, &EnemyTrack::default(), None).unwrap();
        assert_eq!(
            t0.selection,
            Some(EnemyTrackSelection {
                kind: EnemySelectionKind::Script,
                index: 0
            })
        );
        let t1 = EnemyPatternOps::advance(&pat, &t0, &state, &bindings, &NoopEvalHost).unwrap();
        assert_eq!(t1.turns_taken, 1);
        assert_eq!(t1.forced_index, Some(2));
        let t1_sel = EnemyPatternOps::select(&pat, &t1, None).unwrap();
        assert_eq!(
            t1_sel.selection,
            Some(EnemyTrackSelection {
                kind: EnemySelectionKind::Script,
                index: 2
            })
        );

        // Die moves pattern + reselection
        let mut dm1 = simple_move(Rule::empty_sequence());
        dm1.faces = vec![1, 2, 3];
        let mut dm2 = simple_move(Rule::empty_sequence());
        dm2.faces = vec![4, 5, 6];
        let die_pat = EnemyPattern {
            struct_tag: StructTag::default(),
            script: Vec::new(),
            die_moves: vec![dm1, dm2],
            loop_start: None,
            setup: Box::new(Rule::empty_sequence()),
        };
        EnemyPatternOps::validate_pattern(&die_pat).unwrap();

        let dt0 = EnemyPatternOps::select(&die_pat, &EnemyTrack::default(), Some(2)).unwrap();
        assert_eq!(dt0.selection.unwrap().index, 0);
        // Same face group -> unchanged
        let dt_same = EnemyPatternOps::reselect_die(&die_pat, &dt0, Some(3)).unwrap();
        assert_eq!(dt_same, dt0);
        // Different face group -> switches to index 1
        let dt_new = EnemyPatternOps::reselect_die(&die_pat, &dt0, Some(5)).unwrap();
        assert_eq!(dt_new.selection.unwrap().index, 1);
    }

    #[test]
    fn enemy_intent_hit_count_attacking_count_and_reselect_die() {
        let host = m2b_host();
        let mut state = base_state();

        let hits_body = RuntimeRule::Ast(Rule::Program(Program::Sequence(vec![
            Rule::Program(Program::Hits {
                source: Target::Id("e1".to_owned()),
                targets: HitTargets::Targets(vec![Target::Id("p".to_owned())]),
                amounts: vec![
                    Quantity::literal("damage", 4),
                    Quantity::literal("damage", 4),
                ],
                count: Quantity::literal("count", 2),
                kind: "ordinary".to_owned(),
            }),
            Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id("e1".to_owned())),
                amount: Quantity::literal("block", 5),
                source: None,
            }),
        ])));
        let non_hit_body = RuntimeRule::Ast(Rule::Program(Program::EachEnemy {
            selection: EnemySelection {
                struct_tag: StructTag::default(),
                scope: "all_enemies".to_owned(),
                anchor: None,
                trait_name: None,
            },
            body: Box::new(Rule::Effect(Effect {
                op: "gain_strength".to_owned(),
                target: EffectTarget::Target(Target::Binding("chosen_enemy".to_owned())),
                amount: Quantity::literal("strength", 1),
                source: None,
            })),
        }));

        state.enemy_intents.insert("e1".to_owned(), hits_body);
        state
            .enemy_intents
            .insert("e2".to_owned(), non_hit_body.clone());
        EnemyIntentOps::validate_state(&state).unwrap();

        assert_eq!(EnemyIntentOps::hit_count(&state, "e1", &host).unwrap(), 4);
        assert_eq!(EnemyIntentOps::hit_count(&state, "e2", &host).unwrap(), 0);
        assert_eq!(EnemyIntentOps::attacking_count(&state, &host).unwrap(), 1);

        // Die intents + reselect_die
        state.die.face = Some(4);
        state.die.initial = Some(4);
        state.die.locked = true;
        state.enemy_die_intents.insert(
            "e2".to_owned(),
            vec![
                EnemyDieIntent {
                    faces: vec![1, 2, 3],
                    body: non_hit_body,
                },
                EnemyDieIntent {
                    faces: vec![4, 5, 6],
                    body: RuntimeRule::Ast(Rule::Program(Program::Hits {
                        source: Target::Id("e2".to_owned()),
                        targets: HitTargets::Targets(vec![Target::Id("p".to_owned())]),
                        amounts: vec![Quantity::literal("damage", 7)],
                        count: Quantity::literal("count", 1),
                        kind: "ordinary".to_owned(),
                    })),
                },
            ],
        );
        state = EnemyIntentOps::reselect_die(state).unwrap();
        assert_eq!(EnemyIntentOps::hit_count(&state, "e2", &host).unwrap(), 1);
        assert_eq!(EnemyIntentOps::attacking_count(&state, &host).unwrap(), 2);
    }

    #[test]
    fn enemy_arrival_escape_recovery_and_regrowth() {
        let host = m2b_host();
        let mut state = base_state();

        // Test EnemyRecovery
        let mut rec_power = empty_power("curiosity_split_recovery");
        rec_power.enemy_recovery = Some(EnemyRecovery {
            struct_tag: StructTag::default(),
            heal: Quantity::literal("hp", 12),
            next_index: Some(1),
            strength: Some(Quantity::literal("strength", 2)),
            clear: vec!["weak".to_owned(), "vulnerable".to_owned()],
        });
        let (next, _) = PowerChangeOps::resolve(
            state,
            &PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("e1".to_owned()),
                power: Box::new(rec_power),
                amount: Quantity::literal("count", 1),
            },
            &host,
        )
        .unwrap();
        state = next;
        state.actor_mut("e1").unwrap().weak = 2;
        state.actor_mut("e1").unwrap().vulnerable = 1;
        let mut at_zero = state.actor("e1").unwrap().clone();
        at_zero.hp = 0;

        let (s_rec, recovered_actor, trace_opt) =
            EnemyRecoveryOps::attempt(state, "e1", at_zero, &host).unwrap();
        let rec_tr = trace_opt.unwrap();
        assert_eq!(rec_tr.restored_hp, 12);
        assert_eq!(rec_tr.strength_gained, 2);
        assert_eq!(recovered_actor.hp, 12);
        assert_eq!(recovered_actor.strength, 2);
        assert_eq!(recovered_actor.weak, 0);
        assert_eq!(recovered_actor.vulnerable, 0);
        assert_eq!(s_rec.enemy_jumps.get("e1"), Some(&1));
        EnemyRecoveryOps::validate_state(&s_rec).unwrap();

        // Test EnemyEscape with escape_gold_cost
        let mut esc_state = s_rec;
        let mut thievery = empty_power("escape_steal");
        thievery.escape_gold_cost = Some(Quantity::literal("gold", 5));
        let (next, _) = PowerChangeOps::resolve(
            esc_state,
            &PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("e1".to_owned()),
                power: Box::new(thievery),
                amount: Quantity::literal("count", 1),
            },
            &host,
        )
        .unwrap();
        esc_state = next;
        let (esc_state, esc_trace) = EnemyEscapeOps::resolve(
            esc_state,
            &EnemyEscape {
                owner: Target::Id("e1".to_owned()),
                row_player: Target::Id("p".to_owned()),
            },
            &host,
        )
        .unwrap();
        assert_eq!(esc_state.actor("p").unwrap().gold, 10);
        assert_eq!(esc_state.actor("e1").unwrap().hp, 0);
        assert_eq!(esc_state.escaped, vec!["e1".to_owned()]);
        assert!(esc_trace
            .iter()
            .any(|t| t.op == "enemy_escape" && t.amount == Some(12)));
        EnemyEscapeOps::validate_state(&esc_state).unwrap();

        // Test EnemyRegrowth
        let mut reg_power = empty_power("regrowth");
        reg_power.regrowth = Some(EnemyRegrowth {
            struct_tag: StructTag::default(),
            group: "darklings".to_owned(),
            hp: Quantity::literal("hp", 10),
        });
        let mut reg_state = base_state();
        for id in ["e1", "e2"] {
            let (next, _) = PowerChangeOps::resolve(
                reg_state,
                &PowerChange {
                    op: "apply_power".to_owned(),
                    owner: Target::Id(id.to_owned()),
                    power: Box::new(reg_power.clone()),
                    amount: Quantity::literal("count", 1),
                },
                &host,
            )
            .unwrap();
            reg_state = next;
        }
        let (reg_state, dmg_res) = Resolver::resolve(
            reg_state,
            &Effect {
                op: "damage".to_owned(),
                target: EffectTarget::Target(Target::Id("e1".to_owned())),
                amount: Quantity::literal("damage", 20),
                source: None,
            },
            None,
            &host,
        )
        .unwrap();
        assert_eq!(dmg_res.defeated, Some(true));
        assert!(reg_state.regrowing.contains_key("e1"));
        EnemyRegrowthOps::validate_state(&reg_state).unwrap();
        let (reg_traces, restored_state) = EnemyRegrowthOps::restore(reg_state, &host).unwrap();
        assert!(restored_state.regrowing.is_empty());
        assert_eq!(restored_state.actor("e1").unwrap().hp, 10);
        assert_eq!(reg_traces.len(), 1);
        assert_eq!(reg_traces[0].op, "enemy_regrown");

        // Test EnemyArrival
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let cultist = bg.monsters["BGCultist"].clone();
        let mut arr_power = empty_power("split_arrival");
        arr_power.death_arrival = vec![Rule::Summon(Summon {
            owner: Target::Binding("self".to_owned()),
            roster: vec![cultist],
            count: Quantity::literal("count", 1),
            limit: None,
            group: None,
            pool: None,
            placement: "right".to_owned(),
            hidden_roster: false,
            inherit_boss: false,
            on_arrival: None,
        })];
        let mut arr_state = base_state();
        let (next, _) = PowerChangeOps::resolve(
            arr_state,
            &PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("e1".to_owned()),
                power: Box::new(arr_power),
                amount: Quantity::literal("count", 1),
            },
            &host,
        )
        .unwrap();
        arr_state = next;
        let (arr_state, _) = Resolver::resolve(
            arr_state,
            &Effect {
                op: "damage".to_owned(),
                target: EffectTarget::Target(Target::Id("e1".to_owned())),
                amount: Quantity::literal("damage", 20),
                source: None,
            },
            None,
            &host,
        )
        .unwrap();
        assert!(arr_state.death_arrivals.contains_key("e1"));
        EnemyArrivalOps::validate_state(&arr_state).unwrap();
    }

    #[test]
    fn summon_pool_draw_inherit_boss_and_layout_helpers() {
        let host = m2b_host();
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let gremlin1 = bg.monsters["BGGremlinFat"].clone();
        let gremlin2 = bg.monsters["BGGremlinSneaky"].clone();

        let mut state = base_state();
        state.enemy_layout.bosses = vec!["e1".to_owned()];
        state.die.face = Some(3);
        state.die.initial = Some(3);
        state.die.locked = true;

        let summon_rule = Summon {
            owner: Target::Id("e1".to_owned()),
            roster: vec![gremlin1, gremlin2],
            count: Quantity::literal("count", 2),
            limit: Some(1),
            group: Some("minions".to_owned()),
            pool: Some("gremlins".to_owned()),
            placement: "right".to_owned(),
            hidden_roster: false,
            inherit_boss: true,
            on_arrival: None,
        };
        let count = SummonOps::pending_count(&state, &summon_rule, &host).unwrap();
        assert_eq!(count, 1);
        assert!(SummonOps::uncertain(&summon_rule, count));

        let (next, _setup, tr) = SummonOps::resolve(state, &summon_rule, count).unwrap();
        assert_eq!(tr.op, "summon_enemy");
        assert_eq!(tr.targets, vec!["@summon/1".to_owned()]);
        assert_eq!(next.enemy_layout.bosses, vec!["@summon/1".to_owned()]);
        assert_eq!(next.summon_pools["gremlins"].len(), 1);
        assert_eq!(
            SummonOps::living_count(&next, "e1", Some("minions")).unwrap(),
            1
        );
        SummonOps::validate_state(&next).unwrap();

        // EnemyLayoutOps
        let next = EnemyLayoutOps::put_player_row(next, "p", 1).unwrap();
        assert_eq!(next.enemy_layout.player_rows.get("p"), Some(&1));

        let mut distinct_power = empty_power("distinct");
        distinct_power.facing_role = Some("distinct_enemy_rows".to_owned());
        let mut d_state = base_state();
        for id in ["e1", "e2"] {
            let (s, _) = PowerChangeOps::resolve(
                d_state,
                &PowerChange {
                    op: "apply_power".to_owned(),
                    owner: Target::Id(id.to_owned()),
                    power: Box::new(distinct_power.clone()),
                    amount: Quantity::literal("count", 1),
                },
                &host,
            )
            .unwrap();
            d_state = s;
        }
        assert!(EnemyLayoutOps::validate_distinct_rows(&d_state).is_err());
        d_state.enemy_layout.rows.insert("e2".to_owned(), 1);
        EnemyLayoutOps::validate_distinct_rows(&d_state).unwrap();
    }

    #[test]
    fn encounter_reward_and_board_game_catalog_patterns_validate() {
        let reward = EncounterRewardOps::new("boss_1", 3, true, true, false, true).unwrap();
        assert_eq!(
            EncounterRewardOps::items(&reward),
            vec!["potion", "relic", "normal"]
        );
        let a9 = EncounterRewardOps::apply_ascension(Some(reward.clone()), &["b".to_owned()], 9)
            .unwrap();
        assert_eq!(a9.gold, 3);
        let a10 = EncounterRewardOps::apply_ascension(Some(reward.clone()), &["b".to_owned()], 10)
            .unwrap();
        assert_eq!(a10.gold, 2);

        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let cultist = bg.monsters["BGCultist"].clone();
        let mut p_actors = BTreeMap::new();
        p_actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 50, 50).unwrap(),
        );
        let p_state = State::new(p_actors, 9).unwrap();
        let prep =
            EncounterOps::prepare(p_state, "p", &[(cultist, 0)], &[0], Some(reward), 10).unwrap();
        assert_eq!(prep.enemy_order, vec!["@enemy/0".to_owned()]);
        assert_eq!(prep.state.enemy_layout.bosses, vec!["@enemy/0".to_owned()]);
        assert_eq!(prep.encounter_reward.unwrap().gold, 2);
        for (key, monster) in &bg.monsters {
            EnemyDefinitionOps::actor(monster)
                .unwrap_or_else(|e| panic!("invalid monster {key}: {e}"));
            EnemyPatternOps::validate_pattern(&monster.pattern)
                .unwrap_or_else(|e| panic!("invalid pattern {key}: {e}"));
        }

        // Verify Deferred/PowerChange/etc. return 0 hits cleanly in EnemyIntentOps
        let host = m2b_host();
        let mut state = base_state();
        state.enemy_intents.insert(
            "e1".to_owned(),
            RuntimeRule::Ast(Rule::Deferred(Deferred {
                trigger: Box::new(Trigger {
                    struct_tag: StructTag::default(),
                    event: "turn_end".to_owned(),
                    body: Box::new(Rule::empty_sequence()),
                    actor: None,
                    actor_role: None,
                    card: None,
                    card_filter: None,
                    max_per_turn: None,
                    max_per_combat: None,
                    condition: Condition::always(),
                    resolution_condition: Condition::always(),
                }),
            })),
        );
        assert_eq!(EnemyIntentOps::hit_count(&state, "e1", &host).unwrap(), 0);
    }
}
