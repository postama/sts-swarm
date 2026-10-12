from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, RAGNAROK


def test_ragnarok_resolves_five_separate_strength_modified_hits():
    assert CARDS[RAGNAROK.key] is RAGNAROK
    state = new_game(deck=(RAGNAROK.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.player_strength = 1
    state.enemy_block = 3
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp, result.energy) == (0, 3, 0)


def test_upgraded_ragnarok_adds_one_hit_and_encoder_sees_each_hit():
    upgraded = RAGNAROK.upgraded()
    assert CARDS[upgraded.key] is upgraded
    for card, count in ((RAGNAROK, 5), (upgraded, 6)):
        assert sum(token.effect_type == EffectType.DEAL_DAMAGE
                   for token in mechanic_tokens(card)) == count
        assert SemanticEntityEncoder()(card).shape == (64,)
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10)
    state.enemy_block = 3
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp) == (0, 7)
