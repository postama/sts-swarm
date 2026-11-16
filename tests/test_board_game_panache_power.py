from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget, Effect,
                           EffectType, EndTurn, EnemyDefinition, PlayCard,
                           Target, Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import PANACHE, POWERS
from spire_rl.game.definitions import DamageKind


GRANT = CardDefinition("grant-panache", 0, (
    Effect(EffectType.APPLY_POWER, 3, Target.SELF, power=PANACHE),
), power=True)
HELD = CardDefinition("held-status", 0, (), playable=False,
                      card_kind=CardKind.STATUS)


def test_panache_triggers_for_empty_hand_and_scales_with_stacks():
    cards = {card.key: card for card in (GRANT, HELD)}
    state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    assert powered.power_stacks[PANACHE.key] == 3
    assert step(step(powered, EndTurn()), ChooseEnemyTarget(0)).enemy_hp == 7

    powered.hand = [HELD.key]
    after = step(powered, EndTurn())
    assert after.enemy_hp == 10


def test_panache_damage_is_absorbed_by_enemy_block_before_hp():
    state = new_game(deck=(), cards={GRANT.key: GRANT},
                     enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    powered.enemy_block = 2
    assert step(step(powered, EndTurn()), ChooseEnemyTarget(0)).enemy_hp == 9


def test_panache_power_is_registered_and_encodes_empty_hand_timing():
    assert POWERS[PANACHE.key] is PANACHE
    tokens = mechanic_tokens(PANACHE)
    assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY_ROW
               and token.damage_kind == DamageKind.THORNS
               and token.hand_size_condition == 1
               and token.max_hand_size == 0 for token in tokens)
    assert any(token.kind == 300 for token in tokens)


def test_panache_empty_hand_damages_only_chosen_row():
    state = new_game(deck=(), cards={GRANT.key: GRANT},
                     enemies=(EnemyDefinition("panache-front", 8, 0),
                              EnemyDefinition("panache-back", 8, 0)),
                     enemy_rows=(0, 1))
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    pending = step(powered, EndTurn())
    assert set(legal_actions(pending)) == {ChooseEnemyTarget(0),
                                           ChooseEnemyTarget(1)}
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.enemy_hp, chosen.enemy_members[1].hp) == (8, 5)
