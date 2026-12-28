//! Pending player decision suspension, legal option generation, continuation
//! resumption, and chained completion transfer matching Elixir `:spire`
//! (`Choices`, `ChooseCards`, `ChooseEnemy`, `ChooseOption`, `ChoosePlayer`, `PendingChoice`).

use std::collections::{BTreeMap, BTreeSet};

use crate::ast::{
    CardFilter, CardMove, CardRef, ChooseCards, ChooseEnemy, ChooseOption, ChoosePlayer,
    EnemySelection, QuantityExpr, Rule, StructTag, Target,
};
use crate::catalog::Catalog;
use crate::eval::{
    eval_card_filter, eval_condition, eval_quantity, resolve_enemy_selection, resolve_target_id,
    Bindings, PlayContext,
};
use crate::program::{
    after_result, bind_rule_context, bind_rule_targets, preview_transition, run, RuleHost,
    RunOptions,
};
#[cfg(test)]
use crate::resolver::PreviewResult;
use crate::resolver::{BlockedEffect, TraceEvent, TransitionResult};
use crate::state::State;
use crate::types::{
    ActorRole, ChoiceCandidate, ChooseEnemyTarget, CombatAction, Outcome, PendingChoice,
    RuntimeRule,
};

pub struct Choices;

impl Choices {
    pub fn choose_cards_uncertain(state: &State, choice: &ChooseCards) -> Result<bool, String> {
        if choice.zone != "draw" {
            return Ok(false);
        }
        let owner = resolve_target_id(&choice.owner)?;
        Ok(!state.zones(owner)?.draw_is_accounted())
    }

    pub fn choose_player_candidates(
        state: &State,
        spec: &ChoosePlayer,
    ) -> Result<Vec<String>, String> {
        let owner = resolve_target_id(&spec.owner)?;
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("player choice owner must be a player".to_owned());
        }
        Ok(state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Player && a.hp > 0)
            .map(|(id, _)| id.clone())
            .collect())
    }

    pub fn choose_enemy_candidates(
        state: &State,
        spec: &ChooseEnemy,
        host: &dyn RuleHost,
    ) -> Result<Vec<String>, String> {
        let owner = resolve_target_id(&spec.owner)?;
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("enemy choice owner must be a player".to_owned());
        }
        let mut excluded = BTreeSet::new();
        for t in &spec.exclude {
            let id = resolve_target_id(t)?;
            if state.actor(id)?.role != ActorRole::Enemy {
                return Err("excluded targets must be bound enemies".to_owned());
            }
            excluded.insert(id.to_owned());
        }

        let all_sel = EnemySelection {
            struct_tag: StructTag::default(),
            scope: "all_enemies".to_owned(),
            anchor: None,
            trait_name: None,
        };
        let enemies: Vec<String> = resolve_enemy_selection(state, &all_sel, host)?
            .into_iter()
            .filter(|id| !excluded.contains(id))
            .collect();

        if spec.scope == "enemy" {
            Ok(enemies)
        } else if spec.scope == "enemy_row" {
            let mut by_row: BTreeMap<usize, String> = BTreeMap::new();
            for id in enemies {
                let row = state.enemy_layout.row(&id)?;
                by_row
                    .entry(row)
                    .and_modify(|cur| {
                        if id < *cur {
                            *cur = id.clone();
                        }
                    })
                    .or_insert(id);
            }
            let mut out: Vec<String> = by_row.into_values().collect();
            out.sort();
            Ok(out)
        } else {
            Err(format!("invalid enemy choice scope: {}", spec.scope))
        }
    }

    pub fn choose_option_candidates(spec: &ChooseOption) -> Vec<usize> {
        (0..spec.options.len()).collect()
    }

    pub fn choose_cards_candidates(
        state: &State,
        spec: &ChooseCards,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<Vec<String>, String> {
        let owner = resolve_target_id(&spec.owner)?;
        let mut copies = state.zones(owner)?.zone(&spec.zone)?.clone();
        if matches!(spec.zone.as_str(), "draw" | "discard" | "hand" | "exhaust") {
            if let Some(cat) = catalog {
                let mut keyed = copies
                    .into_iter()
                    .map(|copy| Ok((cat.card_in_state(state, &copy)?.key.clone(), copy)))
                    .collect::<Result<Vec<_>, String>>()?;
                keyed.sort();
                copies = keyed.into_iter().map(|(_, copy)| copy).collect();
            } else {
                copies.sort();
            }
        }
        let empty_filter = matches!(spec.filter, CardFilter::All(ref v) if v.is_empty());
        if !empty_filter {
            let cat =
                catalog.ok_or_else(|| "filtered choices require catalog context".to_owned())?;
            let mut filtered = Vec::new();
            for copy in copies {
                let card = cat.card_in_state(state, &copy)?;
                if eval_card_filter(&spec.filter, card)? {
                    filtered.push(copy);
                }
            }
            copies = filtered;
        }

        let mut out = Vec::new();
        for copy in copies {
            let bound_cond = crate::eval::bind_condition_targets(
                &spec.condition,
                &Bindings {
                    chosen_card: Some(CardRef::Copy(copy.clone())),
                    ..Bindings::default()
                },
            )?;
            if eval_condition(&bound_cond, state, catalog, host)? {
                out.push(copy);
            }
        }
        Ok(out)
    }

    pub fn suspend_choose_cards(
        mut state: State,
        spec: &ChooseCards,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        if state.pending_choice.is_some() {
            return Err("cannot suspend choice while another choice is pending".to_owned());
        }
        if spec.order_by == "energy_desc" && catalog.is_none() {
            return Err("energy-ordered choices require catalog context".to_owned());
        }
        let owner = resolve_target_id(&spec.owner)?.to_owned();
        if spec.zone == "draw" {
            let mut zones = state.zones(&owner)?.clone();
            let mut known = zones.draw.clone();
            known.sort();
            zones.known_draw = known;
            state.put_zones(&owner, zones)?;
        }

        let candidates = Self::choose_cards_candidates(&state, spec, catalog, host)?;
        let raw_min = eval_quantity(&spec.minimum, &state, catalog, host)?;
        let raw_max = eval_quantity(&spec.maximum, &state, catalog, host)?;
        if raw_min < 0 || raw_max < 0 || raw_min > raw_max {
            return Err("choice minimum exceeds maximum".to_owned());
        }
        let maximum = (raw_max as usize).min(candidates.len());
        let minimum = (raw_min as usize).min(maximum);

        if maximum == 0 {
            let mut tr = TraceEvent::new("choice_skipped");
            tr.owner = Some(owner);
            tr.zone = Some(spec.zone.clone());
            Ok((state, tr))
        } else {
            let pending = PendingChoice {
                spec: RuntimeRule::Ast(Rule::ChooseCards(spec.clone())),
                minimum,
                maximum,
                candidates: candidates
                    .iter()
                    .cloned()
                    .map(ChoiceCandidate::Id)
                    .collect(),
                continuation: Vec::new(),
                completion: None,
                catalog: catalog.cloned(),
                ethereal: false,
            };
            state.pending_choice = Some(pending);
            let mut tr = TraceEvent::new("choice_requested");
            tr.owner = Some(owner);
            tr.zone = Some(spec.zone.clone());
            tr.minimum = Some(minimum);
            tr.maximum = Some(maximum);
            tr.candidates = candidates;
            Ok((state, tr))
        }
    }

    pub fn suspend_choose_player(
        mut state: State,
        spec: &ChoosePlayer,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String> {
        if state.pending_choice.is_some() {
            return Err("cannot suspend choice while another choice is pending".to_owned());
        }
        let owner = resolve_target_id(&spec.owner)?.to_owned();
        let candidates = Self::choose_player_candidates(&state, spec)?;
        if candidates.is_empty() {
            return Err("player choice needs a living recipient".to_owned());
        }
        let pending = PendingChoice {
            spec: RuntimeRule::Ast(Rule::ChoosePlayer(spec.clone())),
            minimum: 1,
            maximum: 1,
            candidates: candidates
                .iter()
                .cloned()
                .map(ChoiceCandidate::Id)
                .collect(),
            continuation: Vec::new(),
            completion: None,
            catalog: catalog.cloned(),
            ethereal: false,
        };
        state.pending_choice = Some(pending);
        let mut tr = TraceEvent::new("player_choice_requested");
        tr.owner = Some(owner);
        tr.candidates = candidates;
        Ok((state, tr))
    }

    pub fn suspend_choose_enemy(
        mut state: State,
        spec: &ChooseEnemy,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        if state.pending_choice.is_some() {
            return Err("cannot suspend choice while another choice is pending".to_owned());
        }
        let owner = resolve_target_id(&spec.owner)?.to_owned();
        let candidates = Self::choose_enemy_candidates(&state, spec, host)?;
        if candidates.is_empty() {
            let mut tr = TraceEvent::new("choice_skipped");
            tr.owner = Some(owner);
            tr.scope = Some(spec.scope.clone());
            Ok((state, tr))
        } else {
            let pending = PendingChoice {
                spec: RuntimeRule::Ast(Rule::ChooseEnemy(spec.clone())),
                minimum: if spec.optional { 0 } else { 1 },
                maximum: 1,
                candidates: candidates
                    .iter()
                    .cloned()
                    .map(ChoiceCandidate::Id)
                    .collect(),
                continuation: Vec::new(),
                completion: None,
                catalog: catalog.cloned(),
                ethereal: false,
            };
            state.pending_choice = Some(pending);
            let mut tr = TraceEvent::new("enemy_choice_requested");
            tr.owner = Some(owner);
            tr.scope = Some(spec.scope.clone());
            tr.candidates = candidates;
            Ok((state, tr))
        }
    }

    pub fn suspend_choose_option(
        mut state: State,
        spec: &ChooseOption,
        catalog: Option<&Catalog>,
    ) -> Result<(State, TraceEvent), String> {
        if state.pending_choice.is_some() {
            return Err("cannot suspend choice while another choice is pending".to_owned());
        }
        let owner = resolve_target_id(&spec.owner)?.to_owned();
        if state.actor(&owner)?.role != ActorRole::Player {
            return Err("option chooser must be a player".to_owned());
        }
        if spec.options.is_empty() {
            return Err("option choice requires nonempty rule branches".to_owned());
        }
        let indices = Self::choose_option_candidates(spec);
        let pending = PendingChoice {
            spec: RuntimeRule::Ast(Rule::ChooseOption(spec.clone())),
            minimum: 1,
            maximum: 1,
            candidates: indices
                .iter()
                .copied()
                .map(ChoiceCandidate::Index)
                .collect(),
            continuation: Vec::new(),
            completion: None,
            catalog: catalog.cloned(),
            ethereal: false,
        };
        state.pending_choice = Some(pending);
        let mut tr = TraceEvent::new("option_choice_requested");
        tr.owner = Some(owner);
        Ok((state, tr))
    }

    #[cfg(test)]
    pub fn action_tag(state: &State) -> Option<&'static str> {
        let choice = state.pending_choice.as_ref()?;
        match &choice.spec {
            RuntimeRule::Ast(Rule::ChooseOption(_)) => Some("choose_option"),
            RuntimeRule::Ast(Rule::ChoosePlayer(_)) => Some("choose_player"),
            RuntimeRule::Ast(Rule::ChooseEnemy(_)) => Some("choose_enemy"),
            RuntimeRule::Ast(Rule::ChooseCards(_)) => Some("choose_cards"),
            RuntimeRule::Ast(Rule::Scry(_)) => Some("choose_scry_discards"),
            RuntimeRule::Ast(Rule::Shivs(s)) if s.op == "shiv_overflow" => {
                Some("choose_shiv_overflow")
            }
            _ => None,
        }
    }

    pub fn is_legal(state: &State, selected: &CombatAction) -> bool {
        let Some(choice) = state.pending_choice.as_ref() else {
            return false;
        };
        let ids = candidate_ids(&choice.candidates);
        let selected_ids = |selected: &[String]| {
            selected.len() >= choice.minimum
                && selected.len() <= choice.maximum
                && is_subsequence(selected, &ids)
        };
        match (&choice.spec, selected) {
            (RuntimeRule::Ast(Rule::ChooseCards(_)), CombatAction::ChooseCards(cards))
            | (RuntimeRule::Ast(Rule::Scry(_)), CombatAction::ChooseScryDiscards(cards)) => {
                selected_ids(cards)
            }
            (RuntimeRule::Ast(Rule::Shivs(spec)), CombatAction::ChooseShivOverflow(cards))
                if spec.op == "shiv_overflow" =>
            {
                selected_ids(cards)
            }
            (RuntimeRule::Ast(Rule::ChooseEnemy(spec)), CombatAction::ChooseEnemy(target)) => {
                match target {
                    ChooseEnemyTarget::Single(id) => !spec.optional && ids.contains(id),
                    ChooseEnemyTarget::Optional(chosen) => {
                        spec.optional
                            && (chosen.is_empty()
                                || (chosen.len() == 1 && ids.contains(&chosen[0])))
                    }
                }
            }
            (RuntimeRule::Ast(Rule::ChoosePlayer(_)), CombatAction::ChoosePlayer(id)) => {
                ids.contains(id)
            }
            (RuntimeRule::Ast(Rule::ChooseOption(_)), CombatAction::ChooseOption(index)) => {
                choice.candidates.contains(&ChoiceCandidate::Index(*index))
            }
            _ => false,
        }
    }

    pub fn available_bounded(state: &State, limit: usize) -> (Vec<CombatAction>, bool) {
        let Some(choice) = state.pending_choice.as_ref() else {
            return (Vec::new(), false);
        };
        if limit == 0 {
            let ids = candidate_ids(&choice.candidates);
            let has_actions = match &choice.spec {
                RuntimeRule::Ast(Rule::ChooseCards(_)) | RuntimeRule::Ast(Rule::Scry(_)) => {
                    choice.minimum <= choice.maximum
                        && (choice.minimum == 0 || choice.minimum <= ids.len())
                }
                RuntimeRule::Ast(Rule::Shivs(s)) if s.op == "shiv_overflow" => {
                    choice.minimum <= choice.maximum
                        && (choice.minimum == 0 || choice.minimum <= ids.len())
                }
                RuntimeRule::Ast(Rule::ChooseEnemy(spec)) => spec.optional || !ids.is_empty(),
                RuntimeRule::Ast(Rule::ChoosePlayer(_)) => !ids.is_empty(),
                RuntimeRule::Ast(Rule::ChooseOption(_)) => choice
                    .candidates
                    .iter()
                    .any(|candidate| matches!(candidate, ChoiceCandidate::Index(_))),
                _ => false,
            };
            return (Vec::new(), has_actions);
        }
        let ids = candidate_ids(&choice.candidates);
        let mut actions = Vec::new();
        let mut truncated = false;
        let mut push = |action| {
            if actions.len() == limit {
                truncated = true;
                false
            } else {
                actions.push(action);
                true
            }
        };
        match &choice.spec {
            RuntimeRule::Ast(Rule::ChooseCards(_)) => {
                truncated = bounded_combinations(
                    &ids,
                    choice.minimum,
                    choice.maximum,
                    limit,
                    &mut actions,
                    |v| CombatAction::ChooseCards(v),
                )
            }
            RuntimeRule::Ast(Rule::Scry(_)) => {
                truncated = bounded_combinations(
                    &ids,
                    choice.minimum,
                    choice.maximum,
                    limit,
                    &mut actions,
                    |v| CombatAction::ChooseScryDiscards(v),
                )
            }
            RuntimeRule::Ast(Rule::Shivs(s)) if s.op == "shiv_overflow" => {
                truncated = bounded_combinations(
                    &ids,
                    choice.minimum,
                    choice.maximum,
                    limit,
                    &mut actions,
                    |v| CombatAction::ChooseShivOverflow(v),
                )
            }
            RuntimeRule::Ast(Rule::ChooseEnemy(spec)) => {
                if spec.optional {
                    push(CombatAction::ChooseEnemy(ChooseEnemyTarget::Optional(
                        Vec::new(),
                    )));
                }
                for id in ids {
                    if !push(CombatAction::ChooseEnemy(if spec.optional {
                        ChooseEnemyTarget::Optional(vec![id])
                    } else {
                        ChooseEnemyTarget::Single(id)
                    })) {
                        break;
                    }
                }
            }
            RuntimeRule::Ast(Rule::ChoosePlayer(_)) => {
                for id in ids {
                    if !push(CombatAction::ChoosePlayer(id)) {
                        break;
                    }
                }
            }
            RuntimeRule::Ast(Rule::ChooseOption(_)) => {
                for c in &choice.candidates {
                    if let ChoiceCandidate::Index(i) = c {
                        if !push(CombatAction::ChooseOption(*i)) {
                            break;
                        }
                    }
                }
            }
            _ => {}
        }
        (actions, truncated)
    }

    pub fn available(state: &State) -> Vec<CombatAction> {
        Self::available_bounded(state, usize::MAX).0
    }

    pub fn resolve(
        state: State,
        selected: &CombatAction,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let res = Self::resume(state, selected, options, false, host)?;
        after_result(res, options, false, host)
    }

    pub fn preview_transition(
        state: State,
        selected: &CombatAction,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let res = Self::resume(state, selected, options, true, host)?;
        after_result(res, options, true, host)
    }

    fn resume(
        mut state: State,
        selected: &CombatAction,
        options: RunOptions<'_>,
        preview_mode: bool,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        Self::validate_state(&state, host)?;
        if !Self::is_legal(&state, selected) {
            return Err("illegal pending choice selection".to_owned());
        }

        let pending = state
            .pending_choice
            .take()
            .ok_or_else(|| "no pending choice to resolve".to_owned())?;
        let eff_catalog = pending.catalog.as_ref().or(options.catalog);
        let run_opts = RunOptions {
            combat: options.combat,
            catalog: eff_catalog,
        };

        let (marker, prefix, result) = match (&pending.spec, selected) {
            (RuntimeRule::Ast(Rule::Shivs(spec)), CombatAction::ChooseShivOverflow(targets))
                if spec.op == "shiv_overflow" =>
            {
                resume_shiv_overflow(
                    state,
                    spec,
                    targets,
                    &pending.continuation,
                    run_opts,
                    preview_mode,
                    host,
                )?
            }
            (RuntimeRule::Ast(Rule::Scry(spec)), CombatAction::ChooseScryDiscards(cards)) => {
                resume_scry(
                    state,
                    spec,
                    cards,
                    &pending.continuation,
                    eff_catalog,
                    run_opts,
                    preview_mode,
                    host,
                )?
            }
            (RuntimeRule::Ast(Rule::ChoosePlayer(spec)), CombatAction::ChoosePlayer(target)) => {
                resume_choose_player(
                    state,
                    spec,
                    target,
                    &pending.continuation,
                    run_opts,
                    preview_mode,
                    host,
                )?
            }
            (RuntimeRule::Ast(Rule::ChooseEnemy(spec)), CombatAction::ChooseEnemy(sel_target)) => {
                resume_choose_enemy(
                    state,
                    spec,
                    sel_target,
                    &pending.continuation,
                    run_opts,
                    preview_mode,
                    host,
                )?
            }
            (RuntimeRule::Ast(Rule::ChooseOption(spec)), CombatAction::ChooseOption(idx)) => {
                resume_choose_option(
                    state,
                    spec,
                    *idx,
                    &pending.continuation,
                    run_opts,
                    preview_mode,
                    host,
                )?
            }
            (RuntimeRule::Ast(Rule::ChooseCards(spec)), CombatAction::ChooseCards(cards)) => {
                resume_choose_cards(
                    state,
                    spec,
                    cards,
                    &pending.continuation,
                    eff_catalog,
                    run_opts,
                    preview_mode,
                    host,
                )?
            }
            _ => return Err("selection action does not match pending choice".to_owned()),
        };

        match result {
            TransitionResult::Ok { state: next, trace } => {
                let (done, cleanup) = Self::complete(next, &pending, host)?;
                let mut full = Vec::with_capacity(1 + prefix.len() + trace.len() + cleanup.len());
                full.push(marker);
                full.extend(prefix);
                full.extend(trace);
                full.extend(cleanup);
                Ok(TransitionResult::Ok {
                    state: done,
                    trace: full,
                })
            }
            TransitionResult::Chance {
                state: next,
                trace,
                blocked_effect,
            } => {
                let mut full = Vec::with_capacity(1 + prefix.len() + trace.len());
                full.push(marker);
                full.extend(prefix);
                full.extend(trace);
                Ok(TransitionResult::Chance {
                    state: next,
                    trace: full,
                    blocked_effect,
                })
            }
        }
    }

    /// Chained `PendingChoice` completion transfer (`choices.ex:421-433`).
    fn complete(
        mut state: State,
        pending: &PendingChoice,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        if let Some(next_choice) = state.pending_choice.as_mut() {
            next_choice.completion = pending.completion.clone();
            next_choice.ethereal = pending.ethereal;
            return Ok((state, Vec::new()));
        }
        match &pending.completion {
            None => Ok((state, Vec::new())),
            Some(completion) => {
                let (next, cleanup) = host.card_play_complete_or_wait(
                    state,
                    &completion.owner,
                    &completion.copy,
                    &completion.card,
                )?;
                Ok((next, vec![cleanup]))
            }
        }
    }

    pub fn validate_state(state: &State, host: &dyn RuleHost) -> Result<(), String> {
        let Some(choice) = state.pending_choice.as_ref() else {
            return Ok(());
        };
        match &choice.spec {
            RuntimeRule::Ast(Rule::Shivs(spec)) if spec.op == "shiv_overflow" => {
                let owner = resolve_target_id(&spec.owner)?;
                let valid_count = spec.count.as_ref().is_some_and(|c| {
                    c.unit == "count" && matches!(c.expression, QuantityExpr::Literal(n) if n > 0)
                });
                let shiv_count = state.shivs.get(owner).copied().unwrap_or(0);
                let targets = Self::choose_enemy_candidates(
                    state,
                    &ChooseEnemy {
                        owner: spec.owner.clone(),
                        scope: "enemy".to_owned(),
                        exclude: Vec::new(),
                        optional: false,
                        body: Box::new(Rule::empty_sequence()),
                        if_none: Box::new(Rule::empty_sequence()),
                    },
                    host,
                )?;
                if !valid_count
                    || shiv_count != 5
                    || candidate_ids(&choice.candidates) != targets
                    || choice.candidates.is_empty()
                    || choice.minimum != 0
                    || choice.maximum != 1
                {
                    return Err("Shiv overflow snapshot disagrees with pool or targets".to_owned());
                }
            }
            RuntimeRule::Ast(Rule::Scry(spec)) => {
                let owner = resolve_target_id(&spec.owner)?;
                let count = eval_quantity(&spec.count, state, choice.catalog.as_ref(), host)?;
                let zones = state.zones(owner)?;
                let live: Vec<String> = zones
                    .draw
                    .iter()
                    .rev()
                    .take(count.max(0) as usize)
                    .cloned()
                    .collect();
                let known_prefix: Vec<String> =
                    zones.known_top.iter().take(live.len()).cloned().collect();
                if candidate_ids(&choice.candidates) != live
                    || live.is_empty()
                    || live != known_prefix
                    || choice.minimum != 0
                    || choice.maximum != live.len()
                {
                    return Err("Scry choice snapshot disagrees with revealed draw top".to_owned());
                }
            }
            RuntimeRule::Ast(Rule::ChoosePlayer(spec)) => {
                let live = Self::choose_player_candidates(state, spec)?;
                if candidate_ids(&choice.candidates) != live
                    || live.is_empty()
                    || choice.minimum != 1
                    || choice.maximum != 1
                {
                    return Err("player choice snapshot disagrees with living targets".to_owned());
                }
            }
            RuntimeRule::Ast(Rule::ChooseEnemy(spec)) => {
                let live = Self::choose_enemy_candidates(state, spec, host)?;
                let expected_min = if spec.optional { 0 } else { 1 };
                if candidate_ids(&choice.candidates) != live
                    || live.is_empty()
                    || choice.minimum != expected_min
                    || choice.maximum != 1
                {
                    return Err("enemy choice snapshot disagrees with living targets".to_owned());
                }
            }
            RuntimeRule::Ast(Rule::ChooseOption(spec)) => {
                let owner = resolve_target_id(&spec.owner)?;
                let expected: Vec<ChoiceCandidate> = Self::choose_option_candidates(spec)
                    .into_iter()
                    .map(ChoiceCandidate::Index)
                    .collect();
                if state.actor(owner)?.role != ActorRole::Player
                    || choice.candidates != expected
                    || choice.minimum != 1
                    || choice.maximum != 1
                {
                    return Err(
                        "option choice snapshot disagrees with its rule branches".to_owned()
                    );
                }
            }
            RuntimeRule::Ast(Rule::ChooseCards(spec)) => {
                let owner = resolve_target_id(&spec.owner)?;
                if spec.zone == "draw" {
                    let zones = state.zones(owner)?;
                    let mut sorted_draw = zones.draw.clone();
                    sorted_draw.sort();
                    if zones.known_draw != sorted_draw {
                        return Err("draw search must reveal unordered contents".to_owned());
                    }
                }
                if spec.order_by == "energy_desc" && choice.catalog.is_none() {
                    return Err("energy-ordered choices require a catalog snapshot".to_owned());
                }
                let live =
                    Self::choose_cards_candidates(state, spec, choice.catalog.as_ref(), host)?;
                let raw_max = eval_quantity(&spec.maximum, state, choice.catalog.as_ref(), host)?;
                let raw_min = eval_quantity(&spec.minimum, state, choice.catalog.as_ref(), host)?;
                if raw_min < 0 || raw_max < 0 || raw_min > raw_max {
                    return Err("choice snapshot disagrees with its source or bounds".to_owned());
                }
                let maximum = (raw_max as usize).min(live.len());
                let minimum = (raw_min as usize).min(maximum);
                if candidate_ids(&choice.candidates) != live
                    || choice.maximum != maximum
                    || choice.minimum != minimum
                    || maximum == 0
                {
                    return Err("choice snapshot disagrees with its source or bounds".to_owned());
                }
            }
            _ => return Err("unsupported pending choice spec".to_owned()),
        }

        if let Some(comp) = &choice.completion {
            let zones = state.zones(&comp.owner)?;
            if !zones.contains_any(&comp.copy) {
                return Err("pending card completion has no physical copy".to_owned());
            }
        }
        Ok(())
    }
}

#[inline(never)]
#[allow(clippy::too_many_arguments)]
fn resume_shiv_overflow(
    state: State,
    spec: &crate::ast::Shivs,
    targets: &[String],
    continuation: &[RuntimeRule],
    run_opts: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<(TraceEvent, Vec<TraceEvent>, TransitionResult), String> {
    let owner = resolve_target_id(&spec.owner)?.to_owned();
    let mut rules = host.shiv_overflow_after_selection(spec, targets)?;
    rules.extend(continuation.iter().cloned());
    let body = RuntimeRule::sequence(rules);
    let result = if preview_mode {
        preview_transition(state, &body, run_opts, host)?
    } else {
        run(state, &body, run_opts, host)?
    };
    let mut marker = TraceEvent::new("shiv_overflow_chosen");
    marker.owner = Some(owner);
    marker.targets = targets.to_vec();
    Ok((marker, Vec::new(), result))
}

#[inline(never)]
#[allow(clippy::too_many_arguments)]
fn resume_scry(
    state: State,
    spec: &crate::ast::Scry,
    cards: &[String],
    continuation: &[RuntimeRule],
    eff_catalog: Option<&Catalog>,
    run_opts: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<(TraceEvent, Vec<TraceEvent>, TransitionResult), String> {
    let owner = resolve_target_id(&spec.owner)?.to_owned();
    let (cleared, inline, prefix) = host.scry_prepare_discards(state, spec, cards, eff_catalog)?;
    let mut rules = inline;
    rules.extend(continuation.iter().cloned());
    let rule = RuntimeRule::sequence(rules);
    let result = if preview_mode {
        preview_transition(cleared, &rule, run_opts, host)?
    } else {
        run(cleared, &rule, run_opts, host)?
    };
    let mut marker = TraceEvent::new("scry_discards_chosen");
    marker.owner = Some(owner);
    marker.cards = cards.to_vec();
    Ok((marker, prefix, result))
}

#[inline(never)]
#[allow(clippy::too_many_arguments)]
fn resume_choose_player(
    state: State,
    spec: &ChoosePlayer,
    target: &str,
    continuation: &[RuntimeRule],
    run_opts: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<(TraceEvent, Vec<TraceEvent>, TransitionResult), String> {
    let owner = resolve_target_id(&spec.owner)?.to_owned();
    let body = bind_rule_targets(
        &RuntimeRule::from((*spec.body).clone()),
        &Bindings {
            chosen_player: Some(Target::Id(target.to_owned())),
            ..Bindings::default()
        },
    )?;
    let mut rules = Vec::with_capacity(1 + continuation.len());
    rules.push(body);
    rules.extend(continuation.iter().cloned());
    let rule = RuntimeRule::sequence(rules);
    let result = if preview_mode {
        preview_transition(state, &rule, run_opts, host)?
    } else {
        run(state, &rule, run_opts, host)?
    };
    let mut marker = TraceEvent::new("player_chosen");
    marker.owner = Some(owner);
    marker.target = Some(target.to_owned());
    Ok((marker, Vec::new(), result))
}

#[inline(never)]
#[allow(clippy::too_many_arguments)]
fn resume_choose_enemy(
    state: State,
    spec: &ChooseEnemy,
    sel_target: &ChooseEnemyTarget,
    continuation: &[RuntimeRule],
    run_opts: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<(TraceEvent, Vec<TraceEvent>, TransitionResult), String> {
    let owner = resolve_target_id(&spec.owner)?.to_owned();
    let target: Option<String> = match (spec.optional, sel_target) {
        (true, ChooseEnemyTarget::Optional(vec)) => vec.first().cloned(),
        (false, ChooseEnemyTarget::Single(id)) => Some(id.clone()),
        _ => return Err("illegal enemy selection payload".to_owned()),
    };
    let body = match &target {
        None => RuntimeRule::from((*spec.if_none).clone()),
        Some(t) => bind_rule_targets(
            &RuntimeRule::from((*spec.body).clone()),
            &Bindings {
                chosen_enemy: Some(Target::Id(t.clone())),
                ..Bindings::default()
            },
        )?,
    };
    let mut rules = Vec::with_capacity(1 + continuation.len());
    rules.push(body);
    rules.extend(continuation.iter().cloned());
    let rule = RuntimeRule::sequence(rules);
    let result = if preview_mode {
        preview_transition(state, &rule, run_opts, host)?
    } else {
        run(state, &rule, run_opts, host)?
    };
    let mut marker = TraceEvent::new("enemy_chosen");
    marker.owner = Some(owner);
    marker.scope = Some(spec.scope.clone());
    marker.target = target;
    Ok((marker, Vec::new(), result))
}

#[inline(never)]
#[allow(clippy::too_many_arguments)]
fn resume_choose_option(
    state: State,
    spec: &ChooseOption,
    idx: usize,
    continuation: &[RuntimeRule],
    run_opts: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<(TraceEvent, Vec<TraceEvent>, TransitionResult), String> {
    let owner = resolve_target_id(&spec.owner)?.to_owned();
    let branch = spec
        .options
        .get(idx)
        .ok_or_else(|| "illegal printed option index".to_owned())?;
    let mut rules = Vec::with_capacity(1 + continuation.len());
    rules.push(RuntimeRule::from(branch.clone()));
    rules.extend(continuation.iter().cloned());
    let rule = RuntimeRule::sequence(rules);
    let result = if preview_mode {
        preview_transition(state, &rule, run_opts, host)?
    } else {
        run(state, &rule, run_opts, host)?
    };
    let mut marker = TraceEvent::new("option_chosen");
    marker.owner = Some(owner);
    marker.option = Some(idx);
    Ok((marker, Vec::new(), result))
}

#[inline(never)]
#[allow(clippy::too_many_arguments)]
fn resume_choose_cards(
    state: State,
    spec: &ChooseCards,
    cards: &[String],
    pending_continuation: &[RuntimeRule],
    eff_catalog: Option<&Catalog>,
    run_opts: RunOptions<'_>,
    preview_mode: bool,
    host: &dyn RuleHost,
) -> Result<(TraceEvent, Vec<TraceEvent>, TransitionResult), String> {
    let owner = resolve_target_id(&spec.owner)?.to_owned();
    let live = state.zones(&owner)?.zone(&spec.zone)?;
    if !cards.iter().all(|c| live.contains(c)) {
        return Err("selected copy left its source zone".to_owned());
    }
    let context = PlayContext {
        selection_count: Some(cards.len() as i64),
        ..PlayContext::default()
    };
    let ordered = if spec.order_by == "source" {
        cards.to_vec()
    } else {
        let cat = eff_catalog.ok_or_else(|| "energy-ordered choices require catalog".to_owned())?;
        host.order_card_copies(&state, cat, &owner, cards)?
    };

    let body_rt = RuntimeRule::from((*spec.body).clone());
    let mut rules = Vec::with_capacity(ordered.len());
    for copy in ordered {
        let bound = bind_rule_targets(
            &body_rt,
            &Bindings {
                chosen_card: Some(CardRef::Copy(copy)),
                ..Bindings::default()
            },
        )?;
        rules.push(bind_rule_context(&bound, &context)?);
    }

    let after_sel_raw = spec
        .after_selection
        .as_ref()
        .map(|r| RuntimeRule::from((**r).clone()))
        .unwrap_or_else(RuntimeRule::empty_sequence);
    let after_selection = bind_rule_context(&after_sel_raw, &context)?;
    let mut continuation = Vec::with_capacity(1 + pending_continuation.len());
    continuation.push(after_selection);
    continuation.extend(pending_continuation.iter().cloned());

    let (next_state, final_rules, prefix) = if spec.timing == "simultaneous" {
        let moves: Vec<CardMove> = rules
            .into_iter()
            .map(|r| match r {
                RuntimeRule::Ast(Rule::CardMove(m)) => Ok(m),
                _ => Err("simultaneous choice requires CardMove body".to_owned()),
            })
            .collect::<Result<Vec<_>, _>>()?;
        let (s, tr) = if moves.is_empty()
            || (run_opts.combat && state.outcome() != Outcome::Ongoing)
        {
            (state, Vec::new())
        } else {
            if preview_mode
                && crate::card_play::CardMoveOps::batch_exposes_concealed_discard(&state, &moves)?
            {
                return Ok((
                    {
                        let mut marker = TraceEvent::new("cards_chosen");
                        marker.owner = Some(owner.clone());
                        marker.zone = Some(spec.zone.clone());
                        marker.cards = cards.to_vec();
                        marker
                    },
                    Vec::new(),
                    TransitionResult::Chance {
                        state,
                        trace: Vec::new(),
                        blocked_effect: BlockedEffect {
                            op: "move_card".to_owned(),
                            target: Some(owner),
                            unknown_source: true,
                            ..Default::default()
                        },
                    },
                ));
            }
            host.move_card_batch(state, &moves, eff_catalog)?
        };
        (s, continuation, tr)
    } else {
        rules.extend(continuation);
        (state, rules, Vec::new())
    };

    let rule = RuntimeRule::sequence(final_rules);
    let result = if preview_mode {
        preview_transition(next_state, &rule, run_opts, host)?
    } else {
        run(next_state, &rule, run_opts, host)?
    };
    let mut marker = TraceEvent::new("cards_chosen");
    marker.owner = Some(owner);
    marker.zone = Some(spec.zone.clone());
    marker.cards = cards.to_vec();
    Ok((marker, prefix, result))
}

#[cfg(test)]
pub fn result(state: State, trace: Vec<TraceEvent>) -> PreviewResult {
    if state.pending_choice.is_some() {
        PreviewResult::RequiresChoice { state, trace }
    } else {
        PreviewResult::Resolved { state, trace }
    }
}

fn candidate_ids(candidates: &[ChoiceCandidate]) -> Vec<String> {
    candidates
        .iter()
        .filter_map(|c| match c {
            ChoiceCandidate::Id(id) => Some(id.clone()),
            ChoiceCandidate::Index(_) => None,
        })
        .collect()
}

fn is_subsequence(selected: &[String], candidates: &[String]) -> bool {
    let mut next = 0;
    for candidate in candidates {
        if selected.get(next) == Some(candidate) {
            next += 1;
        }
    }
    next == selected.len()
}

fn bounded_combinations<F>(
    ids: &[String],
    minimum: usize,
    maximum: usize,
    limit: usize,
    out: &mut Vec<CombatAction>,
    mut wrap: F,
) -> bool
where
    F: FnMut(Vec<String>) -> CombatAction,
{
    fn visit<F>(
        ids: &[String],
        start: usize,
        need: usize,
        chosen: &mut Vec<String>,
        out: &mut Vec<CombatAction>,
        limit: usize,
        wrap: &mut F,
    ) -> bool
    where
        F: FnMut(Vec<String>) -> CombatAction,
    {
        if need == 0 {
            if out.len() == limit {
                return false;
            }
            out.push(wrap(chosen.clone()));
            return true;
        }
        if ids.len().saturating_sub(start) < need {
            return true;
        }
        for i in start..=ids.len() - need {
            chosen.push(ids[i].clone());
            if !visit(ids, i + 1, need - 1, chosen, out, limit, wrap) {
                chosen.pop();
                return false;
            }
            chosen.pop();
        }
        true
    }
    for count in minimum..=maximum.min(ids.len()) {
        if !visit(ids, 0, count, &mut Vec::new(), out, limit, &mut wrap) {
            return true;
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::{Condition, Effect, EffectTarget, Quantity};
    use crate::catalog::BoardGameCatalog;
    use crate::program::tests::MockRuleHost;
    use crate::state::Zones;
    use crate::types::{Actor, CardCompletion};

    fn multi_player_state() -> State {
        let mut actors = BTreeMap::new();
        actors.insert(
            "p1".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert(
            "p2".to_owned(),
            Actor::new(ActorRole::Player, 25, 25).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        actors.insert(
            "e2".to_owned(),
            Actor::new(ActorRole::Enemy, 15, 15).unwrap(),
        );
        let mut state = State::new(actors, 9).unwrap();
        state.enemy_layout.rows.insert("e1".to_owned(), 0);
        state.enemy_layout.rows.insert("e2".to_owned(), 0);
        let mut z1 = Zones::new();
        z1.hand = vec!["c1".to_owned(), "c2".to_owned(), "c3".to_owned()];
        z1.draw = vec!["d1".to_owned(), "d2".to_owned()];
        z1.known_top = vec!["d2".to_owned()];
        state.put_zones("p1", z1).unwrap();
        state
    }

    #[test]
    fn choose_cards_draw_preview_requires_chance_when_unknown_contents() {
        let host = MockRuleHost::default();
        let state = multi_player_state();
        let cc = ChooseCards {
            owner: Target::Id("p1".to_owned()),
            zone: "draw".to_owned(),
            filter: CardFilter::All(Vec::new()),
            minimum: Quantity::literal("count", 1),
            maximum: Quantity::literal("count", 1),
            order_by: "source".to_owned(),
            timing: "ordered".to_owned(),
            condition: Condition::always(),
            body: Box::new(Rule::empty_sequence()),
            after_selection: None,
        };
        assert!(Choices::choose_cards_uncertain(&state, &cc).unwrap());
        let prev = crate::program::preview(
            state,
            &RuntimeRule::Ast(Rule::ChooseCards(cc)),
            RunOptions::default(),
            &host,
        )
        .unwrap();
        assert!(matches!(prev, PreviewResult::RequiresChance { .. }));
    }

    #[test]
    fn simultaneous_hand_choice_guards_bound_discard_move() {
        let host = MockRuleHost::default();
        let mut state = multi_player_state();
        state.zones.get_mut("p1").unwrap().discard = vec![
            "hidden_a".to_owned(),
            "hidden_b".to_owned(),
            "fixed_top".to_owned(),
        ];
        let spec = ChooseCards {
            owner: Target::Id("p1".to_owned()),
            zone: "hand".to_owned(),
            filter: CardFilter::All(Vec::new()),
            minimum: Quantity::literal("count", 1),
            maximum: Quantity::literal("count", 1),
            order_by: "source".to_owned(),
            timing: "simultaneous".to_owned(),
            condition: Condition::always(),
            body: Box::new(Rule::CardMove(CardMove {
                owner: Target::Id("p1".to_owned()),
                card: CardRef::Copy("fixed_top".to_owned()),
                from: "discard".to_owned(),
                to: "exhaust".to_owned(),
                reason: "effect".to_owned(),
            })),
            after_selection: None,
        };
        let (state, _) = Choices::suspend_choose_cards(state, &spec, None, &host).unwrap();
        let result = Choices::preview_transition(
            state,
            &CombatAction::ChooseCards(vec!["c1".to_owned()]),
            RunOptions::default(),
            &host,
        )
        .unwrap();
        assert!(
            matches!(result, TransitionResult::Chance { blocked_effect, .. } if blocked_effect.op == "move_card")
        );
    }

    #[test]
    fn hand_choice_candidates_ignore_physical_hand_order() {
        let host = MockRuleHost::default();
        let mut state = multi_player_state();
        let spec = ChooseCards {
            owner: Target::Id("p1".to_owned()),
            zone: "hand".to_owned(),
            filter: CardFilter::All(Vec::new()),
            minimum: Quantity::literal("count", 1),
            maximum: Quantity::literal("count", 2),
            order_by: "source".to_owned(),
            timing: "sequential".to_owned(),
            condition: Condition::always(),
            body: Box::new(Rule::empty_sequence()),
            after_selection: None,
        };
        let first = Choices::choose_cards_candidates(&state, &spec, None, &host).unwrap();
        state.zones.get_mut("p1").unwrap().hand.reverse();
        let second = Choices::choose_cards_candidates(&state, &spec, None, &host).unwrap();
        assert_eq!(first, second);
    }

    #[test]
    fn choose_cards_combinations_and_chained_completion_transfer() {
        let host = MockRuleHost::default();
        let state = multi_player_state();
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let strike = bg.cards["BGStrike_R"].clone();

        // First choice: choose 1..=2 cards from hand, whose body opens a second ChooseEnemy!
        let second_choice = Rule::ChooseEnemy(ChooseEnemy {
            owner: Target::Id("p1".to_owned()),
            scope: "enemy_row".to_owned(),
            exclude: Vec::new(),
            optional: true,
            body: Box::new(Rule::Effect(Effect {
                op: "damage".to_owned(),
                target: EffectTarget::Target(Target::Binding("chosen_enemy".to_owned())),
                amount: Quantity::literal("damage", 4),
                source: None,
            })),
            if_none: Box::new(Rule::empty_sequence()),
        });
        let first_choice = ChooseCards {
            owner: Target::Id("p1".to_owned()),
            zone: "hand".to_owned(),
            filter: CardFilter::All(Vec::new()),
            minimum: Quantity::literal("count", 1),
            maximum: Quantity::literal("count", 2),
            order_by: "source".to_owned(),
            timing: "ordered".to_owned(),
            condition: Condition::always(),
            body: Box::new(Rule::CardMove(CardMove {
                owner: Target::Id("p1".to_owned()),
                card: CardRef::Binding("chosen".to_owned()),
                from: "hand".to_owned(),
                to: "discard".to_owned(),
                reason: "effect".to_owned(),
            })),
            after_selection: Some(Box::new(second_choice)),
        };

        let (mut s1, _) = Choices::suspend_choose_cards(state, &first_choice, None, &host).unwrap();
        // Attach card completion + ethereal marker onto first pending_choice
        let pc = s1.pending_choice.as_mut().unwrap();
        pc.completion = Some(CardCompletion {
            owner: "p1".to_owned(),
            copy: "c3".to_owned(),
            card: strike,
        });
        pc.ethereal = true;

        // Available combinations of 1..=2 from [c1, c2, c3]: 3 + 3 = 6 options
        let avail = Choices::available(&s1);
        assert_eq!(avail.len(), 6);
        assert_eq!(Choices::action_tag(&s1), Some("choose_cards"));

        // Resolve first choice with [c1] -> opens chained ChooseEnemy, transferring completion & ethereal!
        let TransitionResult::Ok { state: s2, .. } = Choices::resolve(
            s1,
            &CombatAction::ChooseCards(vec!["c1".to_owned()]),
            RunOptions::default(),
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };
        assert_eq!(host.card_play_completion_calls.get(), 0);
        let chained = s2.pending_choice.as_ref().expect("chained choice open");
        assert!(chained.ethereal);
        assert_eq!(
            chained.completion.as_ref().map(|c| c.copy.as_str()),
            Some("c3")
        );

        // ChooseEnemy with scope "enemy_row" deduplicates row 0 to min ID ("e1")
        // Optional => [[] , ["e1"]]
        let avail2 = Choices::available(&s2);
        assert_eq!(
            avail2,
            vec![
                CombatAction::ChooseEnemy(ChooseEnemyTarget::Optional(vec![])),
                CombatAction::ChooseEnemy(ChooseEnemyTarget::Optional(vec!["e1".to_owned()])),
            ]
        );

        // Resolve chained choice -> triggers completion callback!
        let TransitionResult::Ok { state: s3, trace } = Choices::resolve(
            s2,
            &CombatAction::ChooseEnemy(ChooseEnemyTarget::Optional(vec!["e1".to_owned()])),
            RunOptions::default(),
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };
        assert!(s3.pending_choice.is_none());
        assert_eq!(s3.actor("e1").unwrap().hp, 16);
        assert_eq!(host.card_play_completion_calls.get(), 1);
        assert!(trace.iter().any(|t| t.op == "card_finished"));
    }

    #[test]
    fn choose_player_and_choose_option_work() {
        let host = MockRuleHost::default();
        let state = multi_player_state();
        let cp = ChoosePlayer {
            owner: Target::Id("p1".to_owned()),
            all: false,
            auto_single: false,
            body: Box::new(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Binding("chosen_player".to_owned())),
                amount: Quantity::literal("block", 5),
                source: None,
            })),
        };
        let (s1, _) = Choices::suspend_choose_player(state, &cp, None).unwrap();
        assert_eq!(
            Choices::available(&s1),
            vec![
                CombatAction::ChoosePlayer("p1".to_owned()),
                CombatAction::ChoosePlayer("p2".to_owned()),
            ]
        );
        let TransitionResult::Ok { state: s2, .. } = Choices::resolve(
            s1,
            &CombatAction::ChoosePlayer("p2".to_owned()),
            RunOptions::default(),
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };
        assert_eq!(s2.actor("p2").unwrap().block, 5);

        let co = ChooseOption {
            owner: Target::Id("p1".to_owned()),
            options: vec![
                Rule::Effect(Effect {
                    op: "gain_energy".to_owned(),
                    target: EffectTarget::Target(Target::Id("p1".to_owned())),
                    amount: Quantity::literal("energy", 1),
                    source: None,
                }),
                Rule::Effect(Effect {
                    op: "gain_block".to_owned(),
                    target: EffectTarget::Target(Target::Id("p1".to_owned())),
                    amount: Quantity::literal("block", 4),
                    source: None,
                }),
            ],
        };
        let (s3, _) = Choices::suspend_choose_option(s2, &co, None).unwrap();
        assert_eq!(
            Choices::available(&s3),
            vec![CombatAction::ChooseOption(0), CombatAction::ChooseOption(1)]
        );
        let TransitionResult::Ok { state: s4, .. } = Choices::resolve(
            s3,
            &CombatAction::ChooseOption(1),
            RunOptions::default(),
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };
        assert_eq!(s4.actor("p1").unwrap().block, 4);
    }
}
