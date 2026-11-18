"""Card-play reactions wait until every effect after a Scry choice resolves."""

from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget, ChooseScryDiscards,
                           Effect, EffectType, EnemyDefinition, PlayCard,
                           PowerDefinition, RelicDefinition, Target, Trigger,
                           TriggeredEffect, new_game, step)


ANGER = PowerDefinition("test-scry-anger", (), (
    TriggeredEffect(Trigger.SKILL_CARD_PLAYED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    )),
))
ON_CARD = RelicDefinition("test-scry-card-play", (
    TriggeredEffect(Trigger.CARD_PLAYED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
))
SKILL = CardDefinition("test-scry-then-block", 0, (
    Effect(EffectType.SCRY, 1, Target.SELF),
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), card_kind=CardKind.SKILL)
FILLER = CardDefinition("test-scry-filler", 0, (), card_kind=CardKind.SKILL)


def test_skill_and_card_play_triggers_wait_for_scry_continuation():
    enemy = EnemyDefinition("test-scry-enemy", 10, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=ANGER),
    ))
    cards = {card.key: card for card in (SKILL, FILLER)}
    state = new_game(deck=(), cards=cards, enemy=enemy, relics=(ON_CARD,))
    state.hand = [SKILL.key]
    state.draw_pile = [FILLER.key]
    pending = step(state, PlayCard(0))
    assert pending.pending_scry_cards == (FILLER.key,)
    assert (pending.player_hp, pending.block) == (state.player_hp, 0)
    assert pending.pending_card_play_triggers is not None
    finished = step(pending, ChooseScryDiscards(()))
    assert (finished.player_hp, finished.block) == (state.player_hp, 1)
    assert finished.pending_card_play_triggers is None


def test_scry_autoplay_preserves_both_cards_triggers_and_their_order():
    scry = CardDefinition("inspect-then-hit", 0, (
        Effect(EffectType.SCRY, 1, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),
    ), card_kind=CardKind.SKILL)
    auto = CardDefinition("attack-from-inspection", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ), on_scry_discard_effects=(
        Effect(EffectType.PLAY_SCRIED_CARD, 0, Target.ENEMY),
    ))
    enemies = (EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0))
    state = new_game(deck=(), cards={scry.key: scry, auto.key: auto},
                     enemies=enemies, relics=(ON_CARD,))
    state.hand = [scry.key]
    state.draw_pile = [auto.key]

    pending = step(step(state, PlayCard(0)), ChooseScryDiscards((0,)))
    assert pending.block == 0
    finished = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in finished.enemy_members] == [9, 8]
    assert finished.block == 2
    assert finished.pending_card_play_triggers is None


def test_scry_autoplay_rechecks_targets_after_each_play():
    scry = CardDefinition("inspect-two", 0, (Effect(EffectType.SCRY, 2, Target.SELF),))
    auto = CardDefinition("automatic-hit", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ), on_scry_discard_effects=(
        Effect(EffectType.PLAY_SCRIED_CARD, 0, Target.ENEMY),
    ))
    enemies = (EnemyDefinition("first", 1, 0), EnemyDefinition("second", 10, 0))
    state = new_game(deck=(), cards={scry.key: scry, auto.key: auto},
                     enemies=enemies, relics=(ON_CARD,))
    state.hand = [scry.key]
    state.draw_pile = [auto.key, auto.key]
    state.player_weak = 1

    pending = step(step(state, PlayCard(0)), ChooseScryDiscards((0, 1)))
    assert pending.attacks_played_this_turn == 0
    resolved = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in resolved.enemy_members] == [0, 8]
    assert resolved.attacks_played_this_turn == 2
    assert resolved.player_weak == 0
    assert resolved.block == 3
    assert resolved.discard_pile.count(auto.key) == 2


def test_autoplay_finishes_its_effects_before_the_scry_card_continues():
    scry = CardDefinition("inspect-then-damage", 0, (
        Effect(EffectType.SCRY, 1, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),
    ), card_kind=CardKind.SKILL)
    auto = CardDefinition("strike-then-block", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ), on_scry_discard_effects=(
        Effect(EffectType.PLAY_SCRIED_CARD, 0, Target.ENEMY),
    ))
    enemies = (EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0))
    state = new_game(deck=(), cards={scry.key: scry, auto.key: auto},
                     enemies=enemies, relics=(ON_CARD,))
    state.hand = [scry.key]
    state.draw_pile = [auto.key]

    pending = step(step(state, PlayCard(0)), ChooseScryDiscards((0,)))
    assert pending.block == 0
    assert auto.key not in pending.discard_pile
    resolved = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [6, 8]
    assert resolved.block == 5
    assert resolved.discard_pile == [auto.key, scry.key]


def test_nested_autoplay_defers_the_original_play_trigger_until_its_damage():
    on_discard = (Effect(EffectType.PLAY_SCRIED_CARD, 0, Target.ENEMY),)
    inspect = Effect(EffectType.SCRY, 1, Target.SELF)
    hit = Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY)
    original = CardDefinition("original", 0, (
        inspect, Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),
    ), card_kind=CardKind.SKILL)
    middle = CardDefinition("middle", 0, (
        hit, inspect, Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ), on_scry_discard_effects=on_discard)
    inner = CardDefinition("inner", 0, (
        hit, Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ), on_scry_discard_effects=on_discard)
    enemies = (EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0))
    state = new_game(deck=(), cards={card.key: card for card in (original, middle, inner)},
                     enemies=enemies, relics=(ON_CARD,))
    state.hand = [original.key]
    state.draw_pile = [inner.key, middle.key]

    for action in (PlayCard(0), ChooseScryDiscards((0,)), ChooseEnemyTarget(1),
                   ChooseScryDiscards((0,)), ChooseEnemyTarget(1)):
        state = step(state, action)

    assert [enemy.hp for enemy in state.enemy_members] == [3, 6]
    assert state.block == 8
    assert state.discard_pile == [inner.key, middle.key, original.key]
    assert state.pending_card_play_triggers is None


def test_later_autoplay_waits_for_the_first_cards_nested_scry():
    inspect = Effect(EffectType.SCRY, 1, Target.SELF)
    on_discard = (Effect(EffectType.PLAY_SCRIED_CARD, 0, Target.ENEMY),)
    original = CardDefinition("inspect-two", 0, (Effect(EffectType.SCRY, 2, Target.SELF),))
    first = CardDefinition("strike-inspect-block", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        inspect,
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ), on_scry_discard_effects=on_discard)
    second = CardDefinition("damage-from-block", 0, (
        Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),
    ), on_scry_discard_effects=on_discard)
    enemies = (EnemyDefinition("primary", 10, 0), EnemyDefinition("other", 10, 0))
    state = new_game(deck=(), cards={card.key: card for card in (original, first, second, FILLER)},
                     enemies=enemies)
    state.hand = [original.key]
    state.draw_pile = [FILLER.key, second.key, first.key]

    for action in (PlayCard(0), ChooseScryDiscards((0, 1)), ChooseEnemyTarget(1)):
        state = step(state, action)
    assert state.pending_scry_cards == (FILLER.key,)
    assert state.discard_pile == []
    pending = step(state, ChooseScryDiscards(()))
    assert pending.block == 3
    resolved = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in resolved.enemy_members] == [7, 8]
    assert resolved.discard_pile == [first.key, second.key, original.key]
