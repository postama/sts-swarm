from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STACK
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_stack_gains_block_from_orb_count_plus_dexterity():
    for card, base in ((STACK, 0), (STACK.upgraded(), 1)):
        for orbs in ([], [FROST], [FROST, LIGHTNING]):
            state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                             orb_slots=3)
            state.hand = [card.key]
            state.orbs = orbs.copy()
            state.player_dexterity = 1
            result = step(state, PlayCard(0))
            assert result.block == base + len(orbs) + 1
            assert result.energy == state.energy - 1


def test_stack_encoder_exposes_orb_count_and_base_upgrade():
    base = next(t for t in mechanic_tokens(STACK) if t.effect_type)
    upgraded = next(t for t in mechanic_tokens(STACK.upgraded()) if t.effect_type)
    assert base.effect_type == upgraded.effect_type == EffectType.GAIN_BLOCK
    assert base.resource == upgraded.resource == Resource.ORBS_IN_PLAY
    assert base.target == upgraded.target == Target.ANY_PLAYER
    assert base.bonus_per_orb == upgraded.bonus_per_orb
    assert upgraded.amount > base.amount
