//! Strategic run feature extraction into `PreparedFrame`, matching
//! `SpireTactical.RunFeatures` (`ml/portable/spire_tactical/run_features.ex`).

use std::collections::{BTreeMap, BTreeSet, HashMap};

use serde_json::{json, Map, Value};

use crate::consequence::{Consequence, RunConsequence, RunOrCombatConsequence};
use crate::features::{
    build_action, build_board, collapse_entities, flag, make_entity, make_run_entity,
    ordered_entities, scale_value, ElixirTerm, EntitySpec,
};
use crate::merchant::ShopAction;
use crate::model_observation::{
    canonical_json, observe_run, run_action_pairs, CombatActionRef, EventPaymentRef,
    RewardActionRef, RunActionRef, RunItemActionRef,
};
use crate::run::Run;
use crate::run_items::RunItemAction;
use crate::tensor::PreparedFrame;
use crate::types::CombatAction;

/// Re-exposes upgrade, removal, and rarity fields on card mechanics maps so `walk_value`
/// (which drops `:upgrade`, `:on_master_deck_remove`, `:rarity`) keeps them visible for
/// strategic run decisions (`SpireTactical.RunFeatures.run_card/1`).
pub fn run_card(item: &Value) -> Value {
    if let Some(map) = item.as_object() {
        if map.contains_key("upgrade") {
            let mut out = map.clone();
            let upgrade = map.get("upgrade").cloned().unwrap_or(Value::Null);
            let removal = map
                .get("on_master_deck_remove")
                .cloned()
                .unwrap_or(Value::Null);
            let rarity = map.get("rarity").cloned().unwrap_or(Value::Null);
            out.insert("upgrade_mechanics".to_owned(), upgrade);
            out.insert("removal_mechanics".to_owned(), removal);
            out.insert("card_rarity".to_owned(), rarity);
            return Value::Object(out);
        }
    }
    item.clone()
}

/// Convenience helper that observes `run`, previews all legal run actions in exact Elixir
/// `Enum.sort/1` reference order, and prepares a strategic `PreparedFrame`.
pub fn prepare_run_frame_from_run(run: &Run) -> Result<PreparedFrame, String> {
    let observation = observe_run(run)?;
    let mut pairs = run_action_pairs(run)?;
    pairs.sort_by(|(ra, _), (rb, _)| run_action_ref_term(ra).cmp(&run_action_ref_term(rb)));
    let mut references = Vec::with_capacity(pairs.len());
    let mut previews = Vec::with_capacity(pairs.len());
    for (reference, action) in pairs {
        match Consequence::preview_run(run, &action)? {
            RunOrCombatConsequence::Run(preview) => {
                references.push(reference);
                previews.push(preview);
            }
            RunOrCombatConsequence::Combat(_) => {
                return Err(
                    "prepare_run_frame_from_run called while run has combat actions".to_owned(),
                );
            }
        }
    }
    prepare_run_frame(&observation, &references, &previews)
}

fn run_action_ref_term(r: &RunActionRef) -> ElixirTerm {
    match r {
        RunActionRef::Recall => ElixirTerm::atom("recall"),
        RunActionRef::ClaimSapphire => ElixirTerm::atom("claim_sapphire"),
        RunActionRef::FinishRoom => ElixirTerm::atom("finish_room"),
        RunActionRef::EndRun => ElixirTerm::atom("end_run"),
        RunActionRef::AdvanceRegion => ElixirTerm::atom("advance_region"),
        RunActionRef::Rest => ElixirTerm::atom("rest"),
        RunActionRef::BeginCombat => ElixirTerm::atom("begin_combat"),
        RunActionRef::OpenCombatItem => ElixirTerm::atom("open_combat_item"),
        RunActionRef::ResumeCombatItem => ElixirTerm::atom("resume_combat_item"),
        RunActionRef::FinishCombat => ElixirTerm::atom("finish_combat"),
        RunActionRef::ActivateRelic(s) => ElixirTerm::tuple2(
            ElixirTerm::atom("activate_relic"),
            ElixirTerm::Int(*s as i64),
        ),
        RunActionRef::Neow(s) => {
            ElixirTerm::tuple2(ElixirTerm::atom("neow"), ElixirTerm::Int(*s as i64))
        }
        RunActionRef::Event {
            slot,
            payment: None,
        } => ElixirTerm::tuple2(ElixirTerm::atom("event"), ElixirTerm::Int(*slot as i64)),
        RunActionRef::Event {
            slot,
            payment: Some(p),
        } => {
            let pt = match p {
                EventPaymentRef::Relic(i) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("relic"), ElixirTerm::Int(*i as i64))
                }
                EventPaymentRef::Potion(i) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("potion"), ElixirTerm::Int(*i as i64))
                }
                EventPaymentRef::Card(c) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone()))
                }
            };
            ElixirTerm::tuple3(ElixirTerm::atom("event"), ElixirTerm::Int(*slot as i64), pt)
        }
        RunActionRef::Shop(s) => {
            let st = match s {
                ShopAction::CloseShop => ElixirTerm::atom("close_shop"),
                ShopAction::ReturnShopStock => ElixirTerm::atom("return_shop_stock"),
                ShopAction::ReturnShopItem(i) => ElixirTerm::tuple2(
                    ElixirTerm::atom("return_shop_item"),
                    ElixirTerm::Int(*i as i64),
                ),
                ShopAction::BuyShopItem(i) => ElixirTerm::tuple2(
                    ElixirTerm::atom("buy_shop_item"),
                    ElixirTerm::Int(*i as i64),
                ),
                ShopAction::DiscardShopPotion(i) => ElixirTerm::tuple2(
                    ElixirTerm::atom("discard_shop_potion"),
                    ElixirTerm::Int(*i as i64),
                ),
                ShopAction::ShopRemove(c) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("shop_remove"), ElixirTerm::Str(c.clone()))
                }
            };
            ElixirTerm::tuple2(ElixirTerm::atom("shop"), st)
        }
        RunActionRef::Item(ia) => {
            ElixirTerm::tuple2(ElixirTerm::atom("item"), run_item_action_ref_term(ia))
        }
        RunActionRef::Reward(rw) => match rw {
            RewardActionRef::RevealReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("reveal_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RewardActionRef::SkipReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("skip_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RewardActionRef::ClaimGoldReward => {
                ElixirTerm::tuple2(ElixirTerm::atom("claim_reward"), ElixirTerm::atom("gold"))
            }
            RewardActionRef::ClaimRewardTake(k) => ElixirTerm::tuple3(
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                ElixirTerm::atom("take"),
            ),
            RewardActionRef::ClaimRewardItem(k, ia) => ElixirTerm::tuple3(
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                run_item_action_ref_term(ia),
            ),
            RewardActionRef::DiscardForReward(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("discard_for_reward"),
                ElixirTerm::Int(*i as i64),
            ),
            RewardActionRef::ClaimBonusPotion(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("claim_bonus_potion"),
                ElixirTerm::Int(*i as i64),
            ),
            RewardActionRef::SkipBonusPotion(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("skip_bonus_potion"),
                ElixirTerm::Int(*i as i64),
            ),
        },
        RunActionRef::EnterRoom(room) => ElixirTerm::tuple2(
            ElixirTerm::atom("enter_room"),
            ElixirTerm::Str(room.clone()),
        ),
        RunActionRef::IgnorePath(s, room) => ElixirTerm::tuple3(
            ElixirTerm::atom("ignore_path"),
            ElixirTerm::Int(*s as i64),
            ElixirTerm::Str(room.clone()),
        ),
        RunActionRef::Smith(c) => {
            ElixirTerm::tuple2(ElixirTerm::atom("smith"), ElixirTerm::Str(c.clone()))
        }
        RunActionRef::CombatItemRun(ia) => ElixirTerm::tuple2(
            ElixirTerm::atom("combat_item"),
            run_item_action_ref_term(ia),
        ),
        RunActionRef::Combat(ca) => {
            ElixirTerm::tuple2(ElixirTerm::atom("combat"), ElixirTerm::atom(ca.kind()))
        }
        RunActionRef::CombatItemCombat(ca) => {
            ElixirTerm::tuple2(ElixirTerm::atom("combat_item"), ElixirTerm::atom(ca.kind()))
        }
    }
}

fn run_item_action_ref_term(ia: &RunItemActionRef) -> ElixirTerm {
    match ia {
        RunItemActionRef::DieControl { slot, value } => ElixirTerm::tuple3(
            ElixirTerm::atom("die_control"),
            ElixirTerm::Int(*slot as i64),
            match value {
                Some(v) => ElixirTerm::Int(*v),
                None => ElixirTerm::atom("nil"),
            },
        ),
        RunItemActionRef::ChooseRunCards(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_run_cards"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        RunItemActionRef::Item(action) => match action {
            RunItemAction::ClaimGold => ElixirTerm::atom("claim_gold"),
            RunItemAction::SkipEncounterGold => ElixirTerm::atom("skip_encounter_gold"),
            RunItemAction::SkipRunReward => ElixirTerm::atom("skip_run_reward"),
            RunItemAction::BuyItem => ElixirTerm::atom("buy_item"),
            RunItemAction::SkipItemPurchase => ElixirTerm::atom("skip_item_purchase"),
            RunItemAction::LockEventDie => ElixirTerm::atom("lock_event_die"),
            RunItemAction::JumpRoom(r) => {
                ElixirTerm::tuple2(ElixirTerm::atom("jump_room"), ElixirTerm::Str(r.clone()))
            }
            RunItemAction::ClaimRunReward(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("claim_run_reward"),
                ElixirTerm::Int(*i as i64),
            ),
            RunItemAction::ChooseRunCards(cs) => ElixirTerm::tuple2(
                ElixirTerm::atom("choose_run_cards"),
                ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
            ),
            RunItemAction::SelectItemDeck(d) => ElixirTerm::tuple2(
                ElixirTerm::atom("select_item_deck"),
                ElixirTerm::atom(d.as_str()),
            ),
            RunItemAction::RevealEncounterReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("reveal_encounter_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RunItemAction::SkipEncounterReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("skip_encounter_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RunItemAction::Shared(ca) => match ca {
                CombatAction::UsePotion(i) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("use_potion"), ElixirTerm::Int(*i as i64))
                }
                CombatAction::DiscardPotion(i) => ElixirTerm::tuple2(
                    ElixirTerm::atom("discard_potion"),
                    ElixirTerm::Int(*i as i64),
                ),
                CombatAction::ClaimPotionOffer(i) => ElixirTerm::tuple2(
                    ElixirTerm::atom("claim_potion_offer"),
                    ElixirTerm::Int(*i as i64),
                ),
                CombatAction::SkipPotionOffer(i) => ElixirTerm::tuple2(
                    ElixirTerm::atom("skip_potion_offer"),
                    ElixirTerm::Int(*i as i64),
                ),
                CombatAction::LockDie => ElixirTerm::atom("lock_die"),
                CombatAction::UseMiracle => ElixirTerm::atom("use_miracle"),
                CombatAction::EndTurn => ElixirTerm::atom("end_turn"),
                _ => ElixirTerm::atom("shared"),
            },
        },
    }
}

/// Ports `SpireTactical.RunFeatures.prepare_run_frame/3`.
pub fn prepare_run_frame(
    observation: &Value,
    references: &[RunActionRef],
    previews: &[RunConsequence],
) -> Result<PreparedFrame, String> {
    validate_run_actions(observation, references, previews)?;

    let actors_map = observation
        .get("items")
        .and_then(|i| i.get("state"))
        .and_then(|s| s.get("actors"))
        .and_then(Value::as_object)
        .ok_or_else(|| "run observation missing items.state.actors".to_owned())?;

    let (player, actor) = actors_map
        .iter()
        .find(|(_, a)| a.get("role").and_then(Value::as_str) == Some("player"))
        .ok_or_else(|| "run observation missing player actor".to_owned())?;

    let mut context_map = Map::new();
    for field in [
        "region",
        "floor",
        "ascension",
        "bosses_defeated",
        "phase",
        "room",
        "act_keys",
        "act_four_unlocked",
    ] {
        if let Some(v) = observation.get(field) {
            context_map.insert(field.to_owned(), v.clone());
        }
    }
    context_map.insert(
        "run_character".to_owned(),
        observation.get("character").cloned().unwrap_or(Value::Null),
    );

    let entries = build_run_entities(observation, player, actor)?;
    let (entities, slots) = build_board(
        make_run_entity("context", Value::Object(context_map), None),
        entries,
    );

    let mut routes: HashMap<String, Vec<String>> = HashMap::new();
    if let Some(paths) = observation
        .get("map")
        .and_then(|m| m.get("paths"))
        .and_then(|p| p.get("items"))
        .and_then(Value::as_array)
    {
        for pair in paths {
            if let Some(arr) = pair.as_array() {
                if arr.len() == 2 {
                    if let (Some(from), Some(to)) = (arr[0].as_str(), arr[1].as_str()) {
                        routes
                            .entry(from.to_owned())
                            .or_default()
                            .push(to.to_owned());
                    }
                }
            }
        }
    }

    let player_hp = actor.get("hp").and_then(Value::as_i64).unwrap_or(0);
    let mut alive_before = HashMap::new();
    alive_before.insert(player.clone(), player_hp > 0);
    let empty_roles: HashMap<String, String> = HashMap::new();
    let actor_ids = vec![player.clone()];
    let current_room = observation.get("room").and_then(Value::as_str);

    let mut actions = Vec::with_capacity(references.len());
    for (reference, preview) in references.iter().zip(previews.iter()) {
        let (kind, source, targets, detail) = run_selection(reference);

        let room_targets: Vec<&str> = targets
            .iter()
            .filter_map(|t| match t {
                ElixirTerm::Tuple(elems) if elems.len() == 2 => {
                    if elems[0] == ElixirTerm::atom("room") {
                        if let ElixirTerm::Str(id) = &elems[1] {
                            return Some(id.as_str());
                        }
                    }
                    None
                }
                _ => None,
            })
            .collect();
        let reachable = reachable_rooms(&routes, &room_targets);
        let mut route_keys = Vec::new();
        for id in &reachable {
            route_keys.push(ElixirTerm::tuple2(
                ElixirTerm::atom("room"),
                ElixirTerm::Str(id.clone()),
            ));
            if let Some(nexts) = routes.get(id) {
                for next in nexts {
                    route_keys.push(ElixirTerm::tuple3(
                        ElixirTerm::atom("path"),
                        ElixirTerm::Str(id.clone()),
                        ElixirTerm::Str(next.clone()),
                    ));
                }
            }
        }

        let number = if let Some(n) = detail.as_i64() {
            Some(n)
        } else {
            detail.get("die_step").and_then(Value::as_i64)
        };

        let mechanics = json!({
            "action_kind": kind,
            "action_detail": detail,
            "boundary": preview.boundary,
        });

        let keys_gained_count = preview
            .keys_gained
            .get("items")
            .and_then(Value::as_array)
            .map_or(0, Vec::len);

        let is_shop = matches!(reference, RunActionRef::Shop(_));
        let is_campfire = current_room == Some("campfire")
            && matches!(kind, "rest" | "smith" | "recall" | "finish_room");
        let is_reward = is_reward_kind(kind)
            || matches!(
                reference,
                RunActionRef::Reward(
                    RewardActionRef::ClaimRewardTake(_) | RewardActionRef::ClaimRewardItem(_, _)
                )
            );

        let mut extra_scalars = [0.0f32; 16];
        extra_scalars[0] = scale_value("count", preview.carried_deck_size_delta as f64);
        extra_scalars[1] = scale_value("count", preview.relic_count_delta as f64);
        extra_scalars[2] = (keys_gained_count as f64 / 4.0) as f32;
        extra_scalars[3] = scale_value("energy", number.unwrap_or(0) as f64);
        extra_scalars[4] = flag(kind == "enter_room");
        extra_scalars[5] = flag(is_shop);
        extra_scalars[6] = flag(is_campfire);
        extra_scalars[7] = flag(is_reward);

        let source_slice: Vec<ElixirTerm> = source.into_iter().collect();
        actions.push(build_action(
            &preview.status,
            &mechanics,
            &empty_roles,
            number,
            [&source_slice, &targets, &route_keys],
            extra_scalars,
            &actor_ids,
            &alive_before,
            &preview.actors,
            None,
            &slots,
        ));
    }

    let player_slot = slots
        .get(&ElixirTerm::atom("player"))
        .copied()
        .ok_or_else(|| "missing player entity slot".to_owned())?;

    Ok(PreparedFrame {
        entities,
        actors: vec![player_slot],
        actions,
    })
}

fn validate_run_actions(
    observation: &Value,
    references: &[RunActionRef],
    previews: &[RunConsequence],
) -> Result<(), String> {
    if references.len() != previews.len() {
        return Err("each candidate requires a preview".to_owned());
    }
    let legal_items = observation
        .get("legal_actions")
        .and_then(|la| la.get("items"))
        .and_then(Value::as_array)
        .ok_or_else(|| "run observation missing legal_actions.items".to_owned())?;
    let legal: BTreeSet<String> = legal_items.iter().map(canonical_json).collect();
    for r in references {
        if !legal.contains(&canonical_json(&r.to_value())) {
            return Err("action must be a legal reference in this frame".to_owned());
        }
    }
    Ok(())
}

fn build_run_entities(
    o: &Value,
    player: &str,
    actor: &Value,
) -> Result<Vec<(ElixirTerm, EntitySpec)>, String> {
    let items = o
        .get("items")
        .ok_or_else(|| "run observation missing items".to_owned())?;
    let state = items
        .get("state")
        .ok_or_else(|| "run observation missing items.state".to_owned())?;
    let inventory = state.get("potions").and_then(|p| p.get(player));
    let empty_roles: HashMap<String, String> = HashMap::new();

    // Bottled copies
    let mut bottled: BTreeSet<String> = BTreeSet::new();
    if let Some(b) = items.get("bottled") {
        if let Some(arr) = b.get("items").and_then(Value::as_array) {
            for v in arr {
                if let Some(s) = v.as_str() {
                    bottled.insert(s.to_owned());
                }
            }
        } else if let Some(mults) = b.get("multiplicities").and_then(Value::as_array) {
            for entry in mults {
                if let Some(copy) = entry
                    .get("key")
                    .and_then(|k| k.get("copy"))
                    .and_then(Value::as_str)
                {
                    bottled.insert(copy.to_owned());
                }
            }
        }
    }

    // Deck (collapsed)
    let mut deck_entries = Vec::new();
    if let Some(deck_items) = items
        .get("deck")
        .and_then(|d| d.get("items"))
        .and_then(Value::as_array)
    {
        for pair in deck_items {
            if let Some(arr) = pair.as_array() {
                if arr.len() == 2 {
                    if let Some(copy) = arr[0].as_str() {
                        let card = &arr[1];
                        let mechanics = json!({
                            "owned_card": run_card(card),
                            "bottled": bottled.contains(copy),
                        });
                        deck_entries.push((
                            ElixirTerm::tuple2(
                                ElixirTerm::atom("card"),
                                ElixirTerm::Str(copy.to_owned()),
                            ),
                            make_run_entity("card", mechanics, None),
                        ));
                    }
                }
            }
        }
    }

    // Player entity
    let potion_capacity = inventory
        .and_then(|inv| inv.get("limit"))
        .cloned()
        .unwrap_or(Value::Null);
    let inv_items: &[Value] = inventory
        .and_then(|inv| inv.get("items"))
        .and_then(|i| i.get("items"))
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or(&[]);
    let player_entity = make_entity(
        "player",
        None,
        None,
        1,
        Some(actor),
        json!({
            "gold": actor.get("gold").cloned().unwrap_or(Value::Null),
            "potion_capacity": potion_capacity,
            "potion_count": inv_items.len(),
            "potion_deck_count": state.get("potion_deck_count").cloned().unwrap_or(Value::Null),
            "die": state.get("die").cloned().unwrap_or(Value::Null),
        }),
        &empty_roles,
    );

    // Map rooms & paths
    let position = o.get("position").and_then(Value::as_str);
    let map_start = o
        .get("map")
        .and_then(|m| m.get("start"))
        .and_then(Value::as_str);
    let mut by_row: BTreeMap<i64, Vec<(String, Value)>> = BTreeMap::new();
    if let Some(room_items) = o
        .get("map")
        .and_then(|m| m.get("rooms"))
        .and_then(|r| r.get("items"))
        .and_then(Value::as_array)
    {
        for room in room_items {
            if let (Some(key), Some(row)) = (
                room.get("key").and_then(Value::as_str),
                room.get("row").and_then(Value::as_i64),
            ) {
                by_row
                    .entry(row)
                    .or_default()
                    .push((key.to_owned(), room.clone()));
            }
        }
    }
    let mut rooms_by_key: HashMap<String, Value> = HashMap::new();
    for (_row, mut nodes) in by_row {
        nodes.sort_by(|(ka, _), (kb, _)| ka.cmp(kb));
        for (column, (key, room)) in nodes.into_iter().enumerate() {
            let mut m = room.as_object().cloned().unwrap_or_default();
            m.remove("key");
            m.insert("map_column".to_owned(), json!(column));
            m.insert(
                "current_room".to_owned(),
                json!(position == Some(key.as_str())),
            );
            m.insert(
                "start_room".to_owned(),
                json!(map_start == Some(key.as_str())),
            );
            rooms_by_key.insert(key, Value::Object(m));
        }
    }

    let mut entries = Vec::new();
    entries.push((ElixirTerm::atom("player"), player_entity));

    // Services context entity
    let shop_without_stock = match o.get("shop") {
        Some(Value::Object(sm)) => {
            let mut m = sm.clone();
            m.remove("stock");
            Value::Object(m)
        }
        _ => Value::Null,
    };
    let encounter_gold = items
        .get("encounter_rewards")
        .and_then(|e| e.get("gold"))
        .cloned()
        .unwrap_or(Value::Null);
    entries.push((
        ElixirTerm::atom("services"),
        make_run_entity(
            "context",
            json!({
                "shop": shop_without_stock,
                "encounter_gold": encounter_gold,
            }),
            None,
        ),
    ));

    // Collapsed deck
    entries.extend(collapse_entities(deck_entries));

    // Map rooms
    for (key, room) in &rooms_by_key {
        entries.push((
            ElixirTerm::tuple2(ElixirTerm::atom("room"), ElixirTerm::Str(key.clone())),
            make_run_entity("context", json!({ "map_room": room }), None),
        ));
    }

    // Map paths
    if let Some(path_items) = o
        .get("map")
        .and_then(|m| m.get("paths"))
        .and_then(|p| p.get("items"))
        .and_then(Value::as_array)
    {
        for pair in path_items {
            if let Some(arr) = pair.as_array() {
                if arr.len() == 2 {
                    if let (Some(from), Some(to)) = (arr[0].as_str(), arr[1].as_str()) {
                        let from_room = rooms_by_key.get(from).cloned().unwrap_or(Value::Null);
                        let to_room = rooms_by_key.get(to).cloned().unwrap_or(Value::Null);
                        entries.push((
                            ElixirTerm::tuple3(
                                ElixirTerm::atom("path"),
                                ElixirTerm::Str(from.to_owned()),
                                ElixirTerm::Str(to.to_owned()),
                            ),
                            make_run_entity(
                                "context",
                                json!({ "map_path": { "from": from_room, "to": to_room } }),
                                None,
                            ),
                        ));
                    }
                }
            }
        }
    }

    // Boss
    if let Some(boss_obj) = o.get("boss").and_then(Value::as_object) {
        if let Some(members) = boss_obj
            .get("members")
            .and_then(|m| m.get("items"))
            .and_then(Value::as_array)
        {
            let mut boss_rest = boss_obj.clone();
            boss_rest.remove("members");
            entries.push((
                ElixirTerm::atom("boss"),
                make_run_entity(
                    "context",
                    json!({ "upcoming_boss": Value::Object(boss_rest) }),
                    None,
                ),
            ));
            entries.extend(ordered_entities(members, "boss_member", "enemy"));
        }
    }

    // Rewards (unrevealed + revealed)
    if let Some(rewards) = o.get("rewards") {
        let rewards_gold = rewards.get("gold").cloned().unwrap_or(Value::Null);
        if let Some(unrev) = rewards
            .get("unrevealed")
            .and_then(|u| u.get("items"))
            .and_then(Value::as_array)
        {
            for kind_val in unrev {
                if let Some(kind) = kind_val.as_str() {
                    let offer = json!({
                        "reward_kind": kind,
                        "gold": if kind == "gold" { rewards_gold.clone() } else { Value::Null },
                    });
                    entries.extend(offer_entities(
                        ElixirTerm::tuple2(ElixirTerm::atom("reward"), ElixirTerm::atom(kind)),
                        &offer,
                    ));
                }
            }
        }
        if let Some(rev) = rewards.get("revealed").and_then(Value::as_object) {
            for (kind, offer) in rev {
                let mut offer_map = offer.as_object().cloned().unwrap_or_default();
                offer_map.insert("reward_kind".to_owned(), json!(kind));
                entries.extend(offer_entities(
                    ElixirTerm::tuple2(ElixirTerm::atom("reward"), ElixirTerm::atom(kind)),
                    &Value::Object(offer_map),
                ));
            }
        }
    }

    // Encounter rewards (unrevealed)
    if let Some(enc_unrev) = items
        .get("encounter_rewards")
        .and_then(|e| e.get("unrevealed"))
        .and_then(|u| u.get("items"))
        .and_then(Value::as_array)
    {
        for kind_val in enc_unrev {
            if let Some(kind) = kind_val.as_str() {
                entries.push((
                    ElixirTerm::tuple2(
                        ElixirTerm::atom("encounter_reward"),
                        ElixirTerm::atom(kind),
                    ),
                    make_run_entity("context", json!({ "encounter_reward": kind }), None),
                ));
            }
        }
    }

    // Shop stock
    if let Some(stock_items) = o
        .get("shop")
        .and_then(|s| s.get("stock"))
        .and_then(|st| st.get("items"))
        .and_then(Value::as_array)
    {
        let updated: Vec<Value> = stock_items
            .iter()
            .map(|entry| {
                let mut m = entry.as_object().cloned().unwrap_or_default();
                if let Some(item) = m.get("item") {
                    let rc = run_card(item);
                    m.insert("item".to_owned(), rc);
                }
                Value::Object(m)
            })
            .collect();
        entries.extend(ordered_entities(&updated, "shop_stock", "context"));
    }

    // Campfire actions
    if o.get("room").and_then(Value::as_str) == Some("campfire") {
        if let Some(legal_items) = o
            .get("legal_actions")
            .and_then(|l| l.get("items"))
            .and_then(Value::as_array)
        {
            let mut seen = BTreeSet::new();
            for act in legal_items {
                let kind = action_kind_from_value(act);
                if matches!(kind, Some("rest" | "smith" | "recall" | "finish_room")) {
                    if let Some(k) = kind {
                        if seen.insert(k) {
                            entries.push((
                                ElixirTerm::tuple2(
                                    ElixirTerm::atom("campfire"),
                                    ElixirTerm::atom(k),
                                ),
                                make_run_entity("context", json!({ "campfire_action": k }), None),
                            ));
                        }
                    }
                }
            }
        }
    }

    // Relics
    if let Some(relics) = items
        .get("relics")
        .and_then(|r| r.get("items"))
        .and_then(Value::as_array)
    {
        entries.extend(ordered_entities(relics, "relic", "relic"));
    }

    // Potions
    entries.extend(ordered_entities(inv_items, "potion", "context"));

    // Bonus potions
    if let Some(bonus) = o
        .get("rewards")
        .and_then(|r| r.get("bonus_potions"))
        .and_then(|b| b.get("items"))
        .and_then(Value::as_array)
    {
        entries.extend(ordered_entities(bonus, "bonus_potion", "context"));
    }

    // Potion offers
    if let Some(offers) = state
        .get("potion_offers")
        .and_then(|p| p.get(player))
        .and_then(|i| i.get("items"))
        .and_then(Value::as_array)
    {
        entries.extend(ordered_entities(offers, "potion_offer", "context"));
    }

    // Pending item offer
    if let Some(pending) = items.get("pending") {
        if !pending.is_null() {
            entries.extend(offer_entities(ElixirTerm::atom("pending"), pending));
        }
    }

    // Event & Neow opening
    if let Some(event) = o.get("event") {
        if !event.is_null() {
            entries.extend(event_entities("event", event));
        }
    }
    if let Some(opening) = o.get("opening") {
        if !opening.is_null() {
            entries.extend(event_entities("neow", opening));
        }
    }

    // Die controls
    if let Some(dc_items) = state
        .get("die_controls")
        .and_then(|d| d.get("items"))
        .and_then(Value::as_object)
    {
        for (slot_str, rule) in dc_items {
            if let Ok(slot) = slot_str.parse::<i64>() {
                entries.push((
                    ElixirTerm::tuple2(ElixirTerm::atom("die_control"), ElixirTerm::Int(slot)),
                    make_run_entity("context", json!({ "die_control": rule }), None),
                ));
            }
        }
    }

    Ok(entries)
}

fn action_kind_from_value(val: &Value) -> Option<&str> {
    if let Some(s) = val.as_str() {
        return Some(s);
    }
    val.as_array()
        .and_then(|arr| arr.first())
        .and_then(Value::as_str)
}

fn offer_entities(key: ElixirTerm, offer: &Value) -> Vec<(ElixirTerm, EntitySpec)> {
    let Some(map) = offer.as_object() else {
        return Vec::new();
    };
    let cards: &[Value] = map
        .get("cards")
        .and_then(|c| c.get("items"))
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or(&[]);
    let mut detail = map.clone();
    detail.remove("cards");
    detail.remove("candidates");
    detail.remove("targets");

    let reward_kind = map
        .get("reward_kind")
        .filter(|v| !v.is_null())
        .or_else(|| map.get("kind"))
        .cloned()
        .unwrap_or(Value::Null);

    let mut out = Vec::with_capacity(cards.len() + 1);
    out.push((
        key.clone(),
        make_run_entity("context", json!({ "offer": Value::Object(detail) }), None),
    ));
    for (index, item) in cards.iter().enumerate() {
        let mechanics = json!({
            "offered_item": run_card(item),
            "reward_kind": reward_kind,
        });
        out.push((
            ElixirTerm::tuple2(key.clone(), ElixirTerm::Int(index as i64)),
            make_run_entity("context", mechanics, Some(index)),
        ));
    }
    out
}

fn event_entities(kind: &'static str, event: &Value) -> Vec<(ElixirTerm, EntitySpec)> {
    let Some(map) = event.as_object() else {
        return Vec::new();
    };
    let mut state_map = map.clone();
    state_map.remove("options");

    let mut state_mech = Map::new();
    state_mech.insert(kind.to_owned(), Value::Object(state_map));

    let mut out = Vec::new();
    out.push((
        ElixirTerm::tuple2(ElixirTerm::atom(kind), ElixirTerm::atom("state")),
        make_run_entity("context", Value::Object(state_mech), None),
    ));

    if let Some(opts) = map
        .get("options")
        .and_then(|o| o.get("items"))
        .and_then(Value::as_object)
    {
        for (slot_str, option) in opts {
            if let Ok(slot) = slot_str.parse::<i64>() {
                let mut opt_mech = Map::new();
                opt_mech.insert(kind.to_owned(), option.clone());
                out.push((
                    ElixirTerm::tuple2(ElixirTerm::atom(kind), ElixirTerm::Int(slot)),
                    make_run_entity("context", Value::Object(opt_mech), None),
                ));
            }
        }
    }
    out
}

fn reachable_rooms(routes: &HashMap<String, Vec<String>>, targets: &[&str]) -> BTreeSet<String> {
    let mut seen = BTreeSet::new();
    for &t in targets {
        visit_reachable(routes, t, &mut seen);
    }
    seen
}

fn visit_reachable(routes: &HashMap<String, Vec<String>>, id: &str, seen: &mut BTreeSet<String>) {
    if !seen.insert(id.to_owned()) {
        return;
    }
    if let Some(nexts) = routes.get(id) {
        for next in nexts {
            visit_reachable(routes, next, seen);
        }
    }
}

fn is_reward_kind(kind: &str) -> bool {
    matches!(
        kind,
        "reveal_reward"
            | "claim_reward"
            | "skip_reward"
            | "claim_run_reward"
            | "skip_run_reward"
            | "claim_gold"
            | "claim_sapphire"
            | "claim_bonus_potion"
            | "skip_bonus_potion"
            | "discard_for_reward"
            | "reveal_encounter_reward"
            | "skip_encounter_reward"
    )
}

fn run_selection(
    reference: &RunActionRef,
) -> (&'static str, Option<ElixirTerm>, Vec<ElixirTerm>, Value) {
    match reference {
        RunActionRef::EnterRoom(id) => (
            "enter_room",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("room"),
                ElixirTerm::Str(id.clone()),
            )),
            vec![ElixirTerm::tuple2(
                ElixirTerm::atom("room"),
                ElixirTerm::Str(id.clone()),
            )],
            Value::Null,
        ),
        RunActionRef::IgnorePath(relic, id) => (
            "ignore_path",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("relic"),
                ElixirTerm::Int(*relic as i64),
            )),
            vec![ElixirTerm::tuple2(
                ElixirTerm::atom("room"),
                ElixirTerm::Str(id.clone()),
            )],
            Value::Null,
        ),
        RunActionRef::Smith(copy) => (
            "smith",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("campfire"),
                ElixirTerm::atom("smith"),
            )),
            vec![ElixirTerm::tuple2(
                ElixirTerm::atom("card"),
                ElixirTerm::Str(copy.clone()),
            )],
            Value::Null,
        ),
        RunActionRef::ActivateRelic(i) => (
            "activate_relic",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("relic"),
                ElixirTerm::Int(*i as i64),
            )),
            Vec::new(),
            Value::Null,
        ),
        RunActionRef::Neow(i) => (
            "neow",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("neow"),
                ElixirTerm::Int(*i as i64),
            )),
            Vec::new(),
            Value::Null,
        ),
        RunActionRef::Event {
            slot,
            payment: None,
        } => (
            "event",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("event"),
                ElixirTerm::Int(*slot as i64),
            )),
            Vec::new(),
            Value::Null,
        ),
        RunActionRef::Event {
            slot,
            payment: Some(pay),
        } => {
            let (pay_key, pay_kind) = match pay {
                EventPaymentRef::Relic(r) => (
                    ElixirTerm::tuple2(ElixirTerm::atom("relic"), ElixirTerm::Int(*r as i64)),
                    "relic",
                ),
                EventPaymentRef::Potion(p) => (
                    ElixirTerm::tuple2(ElixirTerm::atom("potion"), ElixirTerm::Int(*p as i64)),
                    "potion",
                ),
                EventPaymentRef::Card(c) => (
                    ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone())),
                    "card",
                ),
            };
            (
                "event",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("event"),
                    ElixirTerm::Int(*slot as i64),
                )),
                vec![pay_key],
                json!(pay_kind),
            )
        }
        RunActionRef::Shop(s) => match s {
            ShopAction::BuyShopItem(i) => (
                "buy_shop_item",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("shop_stock"),
                    ElixirTerm::Int(*i as i64),
                )),
                Vec::new(),
                Value::Null,
            ),
            ShopAction::ReturnShopItem(i) => (
                "return_shop_item",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("shop_stock"),
                    ElixirTerm::Int(*i as i64),
                )),
                Vec::new(),
                Value::Null,
            ),
            ShopAction::ShopRemove(copy) => (
                "shop_remove",
                Some(ElixirTerm::atom("services")),
                vec![ElixirTerm::tuple2(
                    ElixirTerm::atom("card"),
                    ElixirTerm::Str(copy.clone()),
                )],
                Value::Null,
            ),
            ShopAction::DiscardShopPotion(i) => (
                "discard_shop_potion",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("potion"),
                    ElixirTerm::Int(*i as i64),
                )),
                Vec::new(),
                Value::Null,
            ),
            ShopAction::CloseShop => (
                "close_shop",
                Some(ElixirTerm::atom("services")),
                Vec::new(),
                Value::Null,
            ),
            ShopAction::ReturnShopStock => (
                "return_shop_stock",
                Some(ElixirTerm::atom("services")),
                Vec::new(),
                Value::Null,
            ),
        },
        RunActionRef::Reward(r) => match r {
            RewardActionRef::RevealReward(k) => (
                "reveal_reward",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("reward"),
                    ElixirTerm::atom(k.as_str()),
                )),
                Vec::new(),
                json!(k.as_str()),
            ),
            RewardActionRef::SkipReward(k) => (
                "skip_reward",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("reward"),
                    ElixirTerm::atom(k.as_str()),
                )),
                Vec::new(),
                json!(k.as_str()),
            ),
            RewardActionRef::ClaimGoldReward => (
                "claim_reward",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("reward"),
                    ElixirTerm::atom("gold"),
                )),
                Vec::new(),
                json!("gold"),
            ),
            RewardActionRef::ClaimRewardTake(k) => (
                "take",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("reward"),
                    ElixirTerm::atom(k.as_str()),
                )),
                Vec::new(),
                Value::Null,
            ),
            RewardActionRef::ClaimRewardItem(k, item) => offer_selection_run_item(
                item,
                ElixirTerm::tuple2(ElixirTerm::atom("reward"), ElixirTerm::atom(k.as_str())),
            ),
            RewardActionRef::ClaimBonusPotion(i) => (
                "claim_bonus_potion",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("bonus_potion"),
                    ElixirTerm::Int(*i as i64),
                )),
                Vec::new(),
                Value::Null,
            ),
            RewardActionRef::SkipBonusPotion(i) => (
                "skip_bonus_potion",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("bonus_potion"),
                    ElixirTerm::Int(*i as i64),
                )),
                Vec::new(),
                Value::Null,
            ),
            RewardActionRef::DiscardForReward(i) => (
                "discard_for_reward",
                Some(ElixirTerm::tuple2(
                    ElixirTerm::atom("potion"),
                    ElixirTerm::Int(*i as i64),
                )),
                Vec::new(),
                Value::Null,
            ),
        },
        RunActionRef::Item(RunItemActionRef::Item(RunItemAction::RevealEncounterReward(k))) => (
            "reveal_encounter_reward",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("encounter_reward"),
                ElixirTerm::atom(k.as_str()),
            )),
            Vec::new(),
            json!(k.as_str()),
        ),
        RunActionRef::Item(RunItemActionRef::Item(RunItemAction::SkipEncounterReward(k))) => (
            "skip_encounter_reward",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("encounter_reward"),
                ElixirTerm::atom(k.as_str()),
            )),
            Vec::new(),
            json!(k.as_str()),
        ),
        RunActionRef::Item(item) | RunActionRef::CombatItemRun(item) => {
            offer_selection_run_item(item, ElixirTerm::atom("pending"))
        }
        RunActionRef::CombatItemCombat(ca) => {
            offer_selection_combat_ref(ca, ElixirTerm::atom("pending"))
        }
        RunActionRef::ClaimSapphire => (
            "claim_sapphire",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("reward"),
                ElixirTerm::atom("relic"),
            )),
            Vec::new(),
            Value::Null,
        ),
        RunActionRef::Recall => atom_selection("recall"),
        RunActionRef::FinishRoom => atom_selection("finish_room"),
        RunActionRef::EndRun => atom_selection("end_run"),
        RunActionRef::AdvanceRegion => atom_selection("advance_region"),
        RunActionRef::Rest => atom_selection("rest"),
        RunActionRef::BeginCombat => atom_selection("begin_combat"),
        RunActionRef::OpenCombatItem => atom_selection("open_combat_item"),
        RunActionRef::ResumeCombatItem => atom_selection("resume_combat_item"),
        RunActionRef::FinishCombat => atom_selection("finish_combat"),
        RunActionRef::Combat(_) => ("combat", None, Vec::new(), Value::Null),
    }
}

fn atom_selection(
    kind: &'static str,
) -> (&'static str, Option<ElixirTerm>, Vec<ElixirTerm>, Value) {
    (
        kind,
        Some(ElixirTerm::tuple2(
            ElixirTerm::atom("campfire"),
            ElixirTerm::atom(kind),
        )),
        Vec::new(),
        Value::Null,
    )
}

fn offer_selection_run_item(
    action: &RunItemActionRef,
    offer: ElixirTerm,
) -> (&'static str, Option<ElixirTerm>, Vec<ElixirTerm>, Value) {
    match action {
        RunItemActionRef::ChooseRunCards(copies) => (
            "choose_run_cards",
            Some(offer),
            copies
                .iter()
                .map(|c| ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone())))
                .collect(),
            json!({ "selected_count": copies.len() }),
        ),
        RunItemActionRef::DieControl { slot, value } => (
            "die_control",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("die_control"),
                ElixirTerm::Int(*slot as i64),
            )),
            vec![offer],
            json!({ "die_step": value }),
        ),
        RunItemActionRef::Item(ia) => match ia {
            RunItemAction::ChooseRunCards(copies) => (
                "choose_run_cards",
                Some(offer),
                copies
                    .iter()
                    .map(|c| {
                        ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone()))
                    })
                    .collect(),
                json!({ "selected_count": copies.len() }),
            ),
            RunItemAction::ClaimRunReward(i) => (
                "claim_run_reward",
                Some(ElixirTerm::tuple2(offer, ElixirTerm::Int(*i as i64))),
                Vec::new(),
                Value::Null,
            ),
            RunItemAction::JumpRoom(id) => (
                "jump_room",
                Some(offer),
                vec![ElixirTerm::tuple2(
                    ElixirTerm::atom("room"),
                    ElixirTerm::Str(id.clone()),
                )],
                Value::Null,
            ),
            RunItemAction::SelectItemDeck(deck) => (
                "select_item_deck",
                Some(offer),
                Vec::new(),
                json!(deck.as_str()),
            ),
            RunItemAction::ClaimGold => ("claim_gold", Some(offer), Vec::new(), Value::Null),
            RunItemAction::SkipEncounterGold => {
                ("skip_encounter_gold", Some(offer), Vec::new(), Value::Null)
            }
            RunItemAction::SkipRunReward => {
                ("skip_run_reward", Some(offer), Vec::new(), Value::Null)
            }
            RunItemAction::BuyItem => ("buy_item", Some(offer), Vec::new(), Value::Null),
            RunItemAction::SkipItemPurchase => {
                ("skip_item_purchase", Some(offer), Vec::new(), Value::Null)
            }
            RunItemAction::LockEventDie => ("lock_event_die", Some(offer), Vec::new(), Value::Null),
            RunItemAction::RevealEncounterReward(k) => (
                "reveal_encounter_reward",
                Some(offer),
                Vec::new(),
                json!(k.as_str()),
            ),
            RunItemAction::SkipEncounterReward(k) => (
                "skip_encounter_reward",
                Some(offer),
                Vec::new(),
                json!(k.as_str()),
            ),
            RunItemAction::Shared(ca) => match ca {
                CombatAction::UsePotion(i) => (
                    "use_potion",
                    Some(ElixirTerm::tuple2(
                        ElixirTerm::atom("potion"),
                        ElixirTerm::Int(*i as i64),
                    )),
                    Vec::new(),
                    Value::Null,
                ),
                CombatAction::DiscardPotion(i) => (
                    "discard_potion",
                    Some(ElixirTerm::tuple2(
                        ElixirTerm::atom("potion"),
                        ElixirTerm::Int(*i as i64),
                    )),
                    Vec::new(),
                    Value::Null,
                ),
                CombatAction::ClaimPotionOffer(i) => (
                    "claim_potion_offer",
                    Some(ElixirTerm::tuple2(
                        ElixirTerm::atom("potion_offer"),
                        ElixirTerm::Int(*i as i64),
                    )),
                    Vec::new(),
                    Value::Null,
                ),
                CombatAction::SkipPotionOffer(i) => (
                    "skip_potion_offer",
                    Some(ElixirTerm::tuple2(
                        ElixirTerm::atom("potion_offer"),
                        ElixirTerm::Int(*i as i64),
                    )),
                    Vec::new(),
                    Value::Null,
                ),
                CombatAction::LockDie => ("lock_die", Some(offer), Vec::new(), Value::Null),
                CombatAction::UseMiracle => ("use_miracle", Some(offer), Vec::new(), Value::Null),
                CombatAction::EndTurn => ("end_turn", Some(offer), Vec::new(), Value::Null),
                CombatAction::ChooseCards(_) => {
                    ("choose_cards", Some(offer), Vec::new(), Value::Null)
                }
                CombatAction::ChooseScryDiscards(_) => {
                    ("choose_scry_discards", Some(offer), Vec::new(), Value::Null)
                }
                CombatAction::ChooseOption(_) => {
                    ("choose_option", Some(offer), Vec::new(), Value::Null)
                }
                CombatAction::ChooseEnemy(_) => {
                    ("choose_enemy", Some(offer), Vec::new(), Value::Null)
                }
                CombatAction::ChoosePlayer(_) => {
                    ("choose_player", Some(offer), Vec::new(), Value::Null)
                }
                CombatAction::ChooseShivOverflow(_) => {
                    ("choose_shiv_overflow", Some(offer), Vec::new(), Value::Null)
                }
                _ => ("shared", Some(offer), Vec::new(), Value::Null),
            },
        },
    }
}

fn offer_selection_combat_ref(
    ca: &CombatActionRef,
    offer: ElixirTerm,
) -> (&'static str, Option<ElixirTerm>, Vec<ElixirTerm>, Value) {
    match ca {
        CombatActionRef::DieControl { slot, value } => (
            "die_control",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("die_control"),
                ElixirTerm::Int(*slot as i64),
            )),
            vec![offer],
            json!({ "die_step": value }),
        ),
        CombatActionRef::UsePotion(i) => (
            "use_potion",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("potion"),
                ElixirTerm::Int(*i as i64),
            )),
            Vec::new(),
            Value::Null,
        ),
        CombatActionRef::DiscardPotion(i) => (
            "discard_potion",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("potion"),
                ElixirTerm::Int(*i as i64),
            )),
            Vec::new(),
            Value::Null,
        ),
        CombatActionRef::ClaimPotionOffer(i) => (
            "claim_potion_offer",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("potion_offer"),
                ElixirTerm::Int(*i as i64),
            )),
            Vec::new(),
            Value::Null,
        ),
        CombatActionRef::SkipPotionOffer(i) => (
            "skip_potion_offer",
            Some(ElixirTerm::tuple2(
                ElixirTerm::atom("potion_offer"),
                ElixirTerm::Int(*i as i64),
            )),
            Vec::new(),
            Value::Null,
        ),
        other => (other.kind(), Some(offer), Vec::new(), Value::Null),
    }
}
