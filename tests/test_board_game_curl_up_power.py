from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.powers import CURL_UP, POWERS
from spire_rl.game.definitions import EnemyDefinition, Trigger


STRIKE = CardDefinition("test-curl-up-strike", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))


def _state(hp=3, block=0):
    enemy = EnemyDefinition("test-source-curl-up", hp, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=CURL_UP),))
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemy=enemy)
    state.hand = [STRIKE.key]
    state.enemy_block = block
    return state


def test_curl_up_source_power_is_registered_and_encodes_its_reaction():
    assert POWERS[CURL_UP.key] is CURL_UP
    effect, = CURL_UP.stack_effects
    assert (effect.type, effect.amount, effect.target) == (EffectType.GAIN_CURL_UP, 2, Target.ENEMY)
    assert any(token.effect_type == EffectType.GAIN_CURL_UP
               and token.trigger == Trigger.ENEMY_HIT_SURVIVE
               for token in mechanic_tokens(CURL_UP))


def test_curl_up_grants_block_only_after_nonlethal_hp_loss():
    hit = step(_state(), PlayCard(0))
    assert (hit.enemy_hp, hit.enemy_block, hit.enemy_curl_up) == (2, 2, 0)
    assert CURL_UP.key not in hit.enemy_power_stacks

    blocked = step(_state(block=1), PlayCard(0))
    assert (blocked.enemy_hp, blocked.enemy_block, blocked.enemy_curl_up) == (3, 0, 2)
    assert CURL_UP.key in blocked.enemy_power_stacks

    killed = step(_state(hp=1), PlayCard(0))
    assert (killed.enemy_hp, killed.enemy_block) == (0, 0)
