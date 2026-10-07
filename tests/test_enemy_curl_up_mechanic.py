from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, UsePotion, new_game, step
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType, EnemyDefinition,
                                       PotionDefinition, PowerDefinition, Target, Trigger)
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.engine import _resolve_orb_effects


CURL = PowerDefinition("test-curl", (Effect(EffectType.GAIN_CURL_UP, 2, Target.ENEMY),))
STRIKE = CardDefinition("strike", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))


def _enemy(hp=3):
    return EnemyDefinition("curl-test", hp, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=CURL),))


def test_curl_up_activates_after_nonlethal_hp_damage_and_blocks_next_attack():
    state = new_game(deck=("strike", "strike"), cards={"strike": STRIKE},
                     hand_size=2, enemy=_enemy())
    assert state.enemy_curl_up == 2
    assert state.enemy_power_stacks == {CURL.key: 1}
    first = step(state, PlayCard(0))
    assert (first.enemy_hp, first.enemy_block, first.enemy_curl_up) == (2, 2, 0)
    assert first.enemy_power_stacks == {}
    assert first.enemy_curl_up_power_key is None
    second = step(first, PlayCard(0))
    assert (second.enemy_hp, second.enemy_block) == (2, 1)
    assert state.enemy_curl_up == 2


def test_curl_up_does_not_activate_for_blocked_or_lethal_damage():
    blocked = new_game(deck=("strike",), cards={"strike": STRIKE}, enemy=_enemy())
    blocked.enemy_block = 1
    after_block = step(blocked, PlayCard(0))
    assert (after_block.enemy_hp, after_block.enemy_curl_up) == (3, 2)

    lethal = new_game(deck=("strike",), cards={"strike": STRIKE}, enemy=_enemy(hp=1))
    after_lethal = step(lethal, PlayCard(0))
    assert (after_lethal.enemy_hp, after_lethal.enemy_block, after_lethal.enemy_curl_up) == (0, 0, 2)


def test_enemy_prebattle_and_curl_reaction_are_encoded():
    tokens = mechanic_tokens(_enemy())
    assert any(token.trigger == Trigger.PRE_BATTLE for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_CURL_UP
               and token.trigger == Trigger.ENEMY_HIT_SURVIVE
               and token.amount > 0 for token in tokens)


def test_lightning_thorns_damage_triggers_curl_up():
    state = new_game(enemy=_enemy(), deck=("strike",), cards={"strike": STRIKE})
    _resolve_orb_effects(state, LIGHTNING, evoke=False)
    assert (state.enemy_hp, state.enemy_block, state.enemy_curl_up) == (2, 2, 0)


def test_potion_damage_also_triggers_curl_up_after_hp_loss():
    potion = PotionDefinition("test-hit", (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
    state = new_game(enemy=_enemy(), deck=("strike",), cards={"strike": STRIKE},
                     potions=(potion,))
    after = step(state, UsePotion(0))
    assert (after.enemy_hp, after.enemy_block, after.enemy_curl_up) == (2, 2, 0)
    assert after.enemy_power_stacks == {}
