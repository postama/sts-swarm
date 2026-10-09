from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, PlayCard, PotionDefinition,
                           Target, UsePotion, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SHIV_SURROGATE
from spire_rl.game.content.board_game.powers import DOUBLE_ATTACK


def test_shiv_surrogate_deals_one_damage_and_exhausts():
    state = new_game(deck=(SHIV_SURROGATE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (29, 3)
    assert result.exhaust_pile == [SHIV_SURROGATE.key]


def test_shiv_surrogate_cannot_consume_attack_replay():
    grant = PotionDefinition("test-replay", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,), enemy_hp=10)
    state.hand = [SHIV_SURROGATE.key]
    pending = step(state, UsePotion(0))
    played = step(pending, PlayCard(0))
    assert (played.enemy_hp, played.attack_replays) == (9, 1)
    assert SHIV_SURROGATE.copyable is False
    assert SHIV_SURROGATE.upgraded().copyable is False
    assert any(token.kind == 32 for token in mechanic_tokens(SHIV_SURROGATE))
