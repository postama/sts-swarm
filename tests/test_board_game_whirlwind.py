from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, WHIRLWIND
from spire_rl.game.definitions import EffectType, Target


def test_whirlwind_x_and_upgrade_add_one_separate_area_hit():
    for card, hit_count in ((WHIRLWIND, 2), (WHIRLWIND.upgrade, 3)):
        assert CARDS[card.key] is card
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                         enemy_hp=10)
        state.enemy_block = 1
        after = step(state, PlayCard(0, x_energy=2))
        assert (after.enemy_hp, after.enemy_block, after.energy) == (
            10 - (hit_count - 1), 0, 1)


def test_whirlwind_zero_hit_consumes_attack_statuses():
    state = new_game(deck=(WHIRLWIND.key,), cards={WHIRLWIND.key: WHIRLWIND},
                     hand_size=1, enemy_hp=10)
    state.player_weak = 1
    state.enemy_vulnerable = 1
    after = step(state, PlayCard(0, x_energy=0))
    assert (after.enemy_hp, after.player_weak, after.enemy_vulnerable) == (10, 0, 0)


def test_whirlwind_area_target_and_x_bonus_are_encoded():
    upgraded = WHIRLWIND.upgrade
    assert upgraded is not None
    tokens = mechanic_tokens(upgraded)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_ENEMIES
               and token.x_repeat_per_energy > 0 and token.x_bonus_repeats > 0
               for token in tokens)
