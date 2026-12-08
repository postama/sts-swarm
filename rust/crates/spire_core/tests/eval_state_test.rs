mod common;

use std::collections::BTreeMap;

use common::oracle::ElixirOracle;
use spire_core::ast::{
    CardFilter, CardRef, Condition, EnemySelection, Quantity, QuantityExpr, StructTag, Target,
};
use spire_core::catalog::{BoardGameCatalog, Catalog};
use spire_core::eval::{
    bind_card_ref, bind_quantity_play, bind_quantity_targets, bind_target, defeated_ally,
    eval_card_filter, eval_card_filter_traits, eval_condition, eval_quantity,
    resolve_enemy_selection, Bindings, CardBonusContext, CardTraits, NoopEvalHost, PlayContext,
};
use spire_core::rng::Rng;
use spire_core::state::{State, Zones};
use spire_core::types::{
    Actor, ActorRole, EnemyLayout, EnemyTrait, HpLossGuardEntry, OrbBoard, OrbType, Outcome,
    PotionInventory, Stance,
};

fn load_bg_catalog() -> BoardGameCatalog {
    let path = ElixirOracle::repo_root()
        .join("rust")
        .join("data")
        .join("board_game_catalog.json");
    let raw = std::fs::read_to_string(&path).unwrap();
    BoardGameCatalog::from_json(&raw).unwrap()
}

fn q_res(unit: &str, target: Target, resource: &str) -> Quantity {
    Quantity {
        struct_tag: StructTag::default(),
        unit: unit.to_owned(),
        expression: QuantityExpr::Resource(target, resource.to_owned()),
    }
}

#[test]
fn multiplayer_state_invariants_and_outcome_transitions() {
    // Multi-player coverage lives strictly on `State` (`SPEC.md` §5.3).
    let mut actors = BTreeMap::new();
    actors.insert(
        "p1".to_owned(),
        Actor::with_orb_board(ActorRole::Player, 8, 10, Some(OrbBoard::Defect)).unwrap(),
    );
    actors.insert(
        "p2".to_owned(),
        Actor::with_orb_board(ActorRole::Player, 7, 9, Some(OrbBoard::Prismatic)).unwrap(),
    );
    let mut e1 = Actor::new(ActorRole::Enemy, 5, 5).unwrap();
    e1.enemy_traits = vec![EnemyTrait::GuardedAlly];
    let mut e2 = Actor::new(ActorRole::Enemy, 6, 6).unwrap();
    e2.enemy_traits = vec![EnemyTrait::GuardedAlly];
    actors.insert("e1".to_owned(), e1);
    actors.insert("e2".to_owned(), e2);
    actors.insert(
        "boss".to_owned(),
        Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
    );

    let mut state = State::new(actors, 42).unwrap();
    assert_eq!(state.outcome(), Outcome::Ongoing);
    assert_eq!(state.actor("p1").unwrap().orb_slots, 3);
    assert_eq!(state.actor("p2").unwrap().orb_slots, 2);
    assert_eq!(state.stances.get("p1"), Some(&Stance::Neutral));
    assert_eq!(state.stances.get("p2"), Some(&Stance::Neutral));
    assert_eq!(state.shivs.get("p1"), Some(&0));
    assert_eq!(state.shivs.get("p2"), Some(&0));

    // Layout rows, bosses, and action order
    state.enemy_layout.rows.insert("e1".to_owned(), 0);
    state.enemy_layout.rows.insert("e2".to_owned(), 1);
    state.enemy_layout.rows.insert("boss".to_owned(), 1);
    state.enemy_layout.bosses = vec!["boss".to_owned()];
    state.enemy_layout.player_rows.insert("p1".to_owned(), 0);
    state.enemy_layout.player_rows.insert("p2".to_owned(), 1);
    state.enemy_layout.validate(&state.actors).unwrap();

    let order = state.enemy_layout.action_order(
        &["boss".to_owned(), "e2".to_owned(), "e1".to_owned()],
        |id| id == "e1",
    );
    // Non-bosses precede bosses; among non-bosses, non-delayed e2 precedes delayed e1.
    assert_eq!(order, vec!["e2", "e1", "boss"]);

    // Boss appears in every row's members list.
    assert_eq!(
        state.enemy_layout.members(&state.actors, 0),
        vec!["boss", "e1"]
    );

    // Defeating an enemy clears its poison; defeating any player makes outcome Lost.
    state.poison.insert("e1".to_owned(), 4);
    let mut dead_e1 = state.actor("e1").unwrap().clone();
    dead_e1.hp = 0;
    state.put_actor("e1", dead_e1).unwrap();
    assert!(!state.poison.contains_key("e1"));
    assert_eq!(state.outcome(), Outcome::Ongoing);

    let mut dead_p2 = state.actor("p2").unwrap().clone();
    dead_p2.hp = 0;
    state.put_actor("p2", dead_p2).unwrap();
    assert_eq!(state.outcome(), Outcome::Lost);

    // Revive p2 and defeat remaining enemies -> Won (provided death_arrivals is empty).
    let mut alive_p2 = state.actor("p2").unwrap().clone();
    alive_p2.hp = 1;
    state.put_actor("p2", alive_p2).unwrap();
    for id in ["e2", "boss"] {
        let mut dead = state.actor(id).unwrap().clone();
        dead.hp = 0;
        state.put_actor(id, dead).unwrap();
    }
    assert_eq!(state.outcome(), Outcome::Won);

    // Non-empty death_arrivals keeps combat Ongoing.
    state.death_arrivals.insert("boss".to_owned(), vec![]);
    assert_eq!(state.outcome(), Outcome::Ongoing);
}

#[test]
fn zones_hp_loss_guards_actor_caps_and_potion_ascension_limits() {
    let mut actors = BTreeMap::new();
    actors.insert(
        "p".to_owned(),
        Actor::new(ActorRole::Player, 10, 10).unwrap(),
    );
    actors.insert(
        "e".to_owned(),
        Actor::new(ActorRole::Enemy, 10, 10).unwrap(),
    );
    let mut state = State::new(actors, 0).unwrap();

    // Zones: singleton known_draw auto-promotes to known_top
    let mut z = Zones::new();
    z.draw = vec!["c1".to_owned()];
    z.known_draw = vec!["c1".to_owned()];
    z.hand = vec!["c2".to_owned()];
    z.retained = vec!["c2".to_owned()];
    z.free_grants = vec!["c2".to_owned()];
    z.cost_discounts.insert("c2".to_owned(), 1);
    state.hp_loss_guards.insert(
        "p".to_owned(),
        vec![
            HpLossGuardEntry {
                card: "p_card".to_owned(),
                remaining: 1,
            },
            HpLossGuardEntry {
                card: "c2".to_owned(),
                remaining: 1,
            },
        ],
    );
    z.powers = vec!["p_card".to_owned()];
    state.put_zones("p", z).unwrap();
    let stored = state.zones("p").unwrap();
    assert_eq!(stored.known_top, vec!["c1".to_owned()]);
    // Stale guard on c2 (which is in hand, not powers/playing) was pruned by put_zones.
    assert_eq!(state.hp_loss_guards["p"].len(), 1);
    assert_eq!(state.hp_loss_guards["p"][0].card, "p_card");

    // remove_hand clears per-copy hand grants/discounts
    let mut z2 = stored.clone();
    z2.remove_hand("c2").unwrap();
    assert!(z2.retained.is_empty());
    assert!(z2.free_grants.is_empty());
    assert!(z2.cost_discounts.is_empty());

    // Actor caps validation
    let mut bad_actor = state.actor("p").unwrap().clone();
    bad_actor.block = Actor::PLAYER_BLOCK_CAP + 1;
    assert!(bad_actor.validate().is_err());
    bad_actor.block = 0;
    bad_actor.energy = Actor::ENERGY_CAP + 1;
    assert!(bad_actor.validate().is_err());

    // Potion ascension cap: A0..3 -> 3, A4..13 -> 2
    let bg = load_bg_catalog();
    let fire = bg.potions["BGFire Potion"].clone();
    assert!(PotionInventory::for_ascension(vec![fire.clone(); 3], 3).is_ok());
    assert!(PotionInventory::for_ascension(vec![fire.clone(); 3], 4).is_err());
    assert_eq!(
        PotionInventory::for_ascension(vec![fire; 2], 4)
            .unwrap()
            .limit,
        2
    );
}

#[test]
fn catalog_instantiate_upgrade_and_rng_parity() {
    let bg = load_bg_catalog();
    let strike = bg.cards["BGStrike_R"].clone();
    let strike_plus = strike.upgrade.as_ref().unwrap().as_ref().clone();

    let mut copies = BTreeMap::new();
    copies.insert("s0".to_owned(), "BGStrike_R".to_owned());
    let mut catalog = Catalog::new(vec![strike.clone(), strike_plus], copies).unwrap();

    let mut actors = BTreeMap::new();
    actors.insert(
        "p".to_owned(),
        Actor::new(ActorRole::Player, 10, 10).unwrap(),
    );
    let mut state = State::new(actors, 7).unwrap();

    let inst = catalog.instantiate(&mut state, strike).unwrap();
    assert_eq!(inst, "@instance/1");
    assert_eq!(
        catalog.card_in_state(&state, &inst).unwrap().key,
        "BGStrike_R"
    );
    assert_eq!(state.next_card_instance, 2);

    catalog.upgrade_copy("s0").unwrap();
    assert_eq!(catalog.card("s0").unwrap().key, "BGStrike_R+");

    // RNG matches Elixir SplitMix64 across negative and positive seeds
    let mut rng_neg = Rng::new(-1);
    assert_eq!(rng_neg.state(), 18_446_744_073_709_551_615);
    assert_eq!(rng_neg.next53(), 8_051_922_005_355_685);
}

#[test]
fn eval_quantities_conditions_filters_selections_and_bindings() {
    let bg = load_bg_catalog();
    let strike = bg.cards["BGStrike_R"].clone();
    let bash = bg.cards["BGBash"].clone();
    let defend = bg.cards["BGDefend_R"].clone();

    let mut copies = BTreeMap::new();
    copies.insert("c_strike".to_owned(), strike.key.clone());
    copies.insert("c_bash".to_owned(), bash.key.clone());
    copies.insert("c_defend".to_owned(), defend.key.clone());
    let catalog = Catalog::new(vec![strike.clone(), bash, defend], copies).unwrap();

    let mut actors = BTreeMap::new();
    let mut player =
        Actor::with_orb_board(ActorRole::Player, 7, 10, Some(OrbBoard::Defect)).unwrap();
    player.energy = 3;
    player.block = 4;
    player.orbs = vec![OrbType::Dark, OrbType::Lightning, OrbType::Lightning];
    actors.insert("p".to_owned(), player);

    let mut e1 = Actor::new(ActorRole::Enemy, 5, 5).unwrap();
    e1.enemy_traits = vec![EnemyTrait::GuardedAlly];
    let mut e2 = Actor::new(ActorRole::Enemy, 0, 5).unwrap();
    e2.enemy_traits = vec![EnemyTrait::GuardedAlly];
    actors.insert("e1".to_owned(), e1);
    actors.insert("e2".to_owned(), e2);

    let mut state = State::new(actors, 1).unwrap();
    state.enemy_layout = EnemyLayout::new(&state.actors);
    state.die.face = Some(5);
    state.die.initial = Some(5);
    state.poison.insert("e1".to_owned(), 4);
    state.stances.insert("p".to_owned(), Stance::Calm);

    let mut zones = Zones::new();
    zones.hand = vec!["c_strike".to_owned(), "c_defend".to_owned()];
    zones.powers = vec!["c_bash".to_owned()];
    zones.retain_grants = vec!["c_strike".to_owned()];
    state.put_zones("p", zones).unwrap();

    let host = NoopEvalHost;

    // Resource quantities
    assert_eq!(
        eval_quantity(
            &q_res("count", Target::Id("p".to_owned()), "orb_count"),
            &state,
            None,
            &host
        )
        .unwrap(),
        3
    );
    assert_eq!(
        eval_quantity(
            &q_res("count", Target::Id("p".to_owned()), "lightning_count"),
            &state,
            None,
            &host
        )
        .unwrap(),
        2
    );
    assert_eq!(
        eval_quantity(
            &q_res("count", Target::Id("p".to_owned()), "orb_type_count"),
            &state,
            None,
            &host
        )
        .unwrap(),
        2
    );
    assert_eq!(
        eval_quantity(
            &q_res("poison", Target::Id("e1".to_owned()), "poison"),
            &state,
            None,
            &host
        )
        .unwrap(),
        4
    );

    // Filtered CardCount in public zone
    let strike_count = Quantity {
        struct_tag: StructTag::default(),
        unit: "count".to_owned(),
        expression: QuantityExpr::CardCount(
            Target::Id("p".to_owned()),
            "hand".to_owned(),
            Box::new(CardFilter::Tag("starter_strike".to_owned())),
        ),
    };
    assert_eq!(
        eval_quantity(&strike_count, &state, Some(&catalog), &host).unwrap(),
        1
    );

    // Subtract clamps to 0
    let clamped_sub = Quantity {
        struct_tag: StructTag::default(),
        unit: "hp".to_owned(),
        expression: QuantityExpr::Subtract(
            Box::new(Quantity::literal("hp", 2)),
            Box::new(q_res("hp", Target::Id("p".to_owned()), "hp")),
        ),
    };
    assert_eq!(eval_quantity(&clamped_sub, &state, None, &host).unwrap(), 0);

    // Conditions
    assert!(eval_condition(&Condition::DieRolled, &state, None, &host).unwrap());
    assert!(eval_condition(
        &Condition::StanceIs(Target::Id("p".to_owned()), "calm".to_owned()),
        &state,
        None,
        &host
    )
    .unwrap());
    assert!(eval_condition(
        &Condition::CardIn(
            Target::Id("p".to_owned()),
            CardRef::Copy("c_strike".to_owned()),
            "hand".to_owned()
        ),
        &state,
        None,
        &host
    )
    .unwrap());
    assert!(eval_condition(
        &Condition::CardRetentionGranted(
            Target::Id("p".to_owned()),
            CardRef::Copy("c_strike".to_owned())
        ),
        &state,
        None,
        &host
    )
    .unwrap());

    let ally_sel = EnemySelection {
        struct_tag: StructTag::default(),
        scope: "ally_in_row".to_owned(),
        anchor: Some(Target::Id("e1".to_owned())),
        trait_name: Some("guarded_ally".to_owned()),
    };
    assert!(defeated_ally(&state, &ally_sel).unwrap());
    assert!(resolve_enemy_selection(&state, &ally_sel, &host)
        .unwrap()
        .is_empty());

    // Bindings + PlayContext
    let mut bindings = Bindings::with_self("p");
    bindings.target = Some("e1".to_owned());
    bindings.source_card = Some("c_strike".to_owned());
    assert_eq!(
        bind_target(&Target::Binding("self".to_owned()), &bindings).unwrap(),
        Target::Id("p".to_owned())
    );
    assert_eq!(
        bind_card_ref(&CardRef::Binding("source".to_owned()), &bindings).unwrap(),
        CardRef::Copy("c_strike".to_owned())
    );

    let x_q = Quantity {
        struct_tag: StructTag::default(),
        unit: "energy".to_owned(),
        expression: QuantityExpr::PlayedCard("x_energy".to_owned()),
    };
    let bound_target_q = bind_quantity_targets(&x_q, &bindings).unwrap();
    let ctx = PlayContext {
        x_energy: Some(3),
        card_bonus_context: Some(CardBonusContext {
            owner: "p".to_owned(),
            traits: CardTraits::from_card(&strike),
            fixed_zero: false,
        }),
        ..PlayContext::default()
    };
    let bound_play_q = bind_quantity_play(&bound_target_q, &ctx).unwrap();
    assert_eq!(
        eval_quantity(&bound_play_q, &state, None, &host).unwrap(),
        3
    );

    // CardFilter against traits omits rarity (returns false for Rarity)
    let traits = CardTraits::from_card(&strike);
    assert!(eval_card_filter(&CardFilter::Rarity("basic".to_owned()), &strike).unwrap());
    assert!(!eval_card_filter_traits(&CardFilter::Rarity("basic".to_owned()), &traits).unwrap());
}
