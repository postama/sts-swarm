from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, ELECTRODYNAMICS
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.content.board_game.powers import ELECTRO


def test_electrodynamics_channels_lightning_and_changes_its_target():
    for card, orb_count in ((ELECTRODYNAMICS, 2),
                            (ELECTRODYNAMICS.upgraded(), 3)):
        assert CARDS[card.key] is card
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_hp=10, enemy_attack=0)
        played = step(state, PlayCard(0))
        assert played.power_stacks[ELECTRO.key] == 1
        assert played.orbs == [LIGHTNING] * orb_count
        assert played.energy == 1
        assert step(played, EndTurn()).enemy_hp == 10 - orb_count
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.CHANNEL_ORB
                   and token.amount > 0 for token in tokens)
        assert any(token.kind == 124 for token in tokens)
        assert SemanticEntityEncoder()(card).shape == (64,)
