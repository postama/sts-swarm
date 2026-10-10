from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CORE_SURGE


def test_core_surge_clears_debuffs_before_damage_and_retains():
    state = new_game(deck=(CORE_SURGE.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    state.player_weak = 2
    state.player_vulnerable = 3
    held = step(state, EndTurn())
    assert held.hand == [CORE_SURGE.key]
    played = step(held, PlayCard(0))
    assert (played.enemy_hp, played.player_weak, played.player_vulnerable) == (
        held.enemy_hp - 3, 0, 0
    )


def test_upgraded_core_surge_deals_four_after_clearing_weak():
    upgraded = CORE_SURGE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    state.player_weak = 1
    played = step(state, PlayCard(0))
    assert played.enemy_hp == state.enemy_hp - 4
    assert played.player_weak == 0
    assert upgraded.retain


def test_core_surge_encoder_preserves_order_and_amount():
    for card, damage in ((CORE_SURGE, 3), (CORE_SURGE.upgraded(), 4)):
        effects = [token for token in mechanic_tokens(card)
                   if token.effect_type in (EffectType.CLEAR_WEAK,
                                            EffectType.CLEAR_VULNERABLE,
                                            EffectType.DEAL_DAMAGE)]
        assert [(token.effect_type, token.target) for token in effects] == [
            (EffectType.CLEAR_WEAK, Target.PLAYER),
            (EffectType.CLEAR_VULNERABLE, Target.PLAYER),
            (EffectType.DEAL_DAMAGE, Target.ENEMY),
        ]
        assert card.effects[-1].amount == damage
