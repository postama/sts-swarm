"""Pinned source: powers/BGRegrowPower.java and BGDarkling.regrowthCheck."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Resource, Trigger
from spire_rl.game.content.board_game.powers import POWERS, REGROW


def test_regrow_power_encodes_group_survival_and_four_hp_round_end():
    assert POWERS[REGROW.key] is REGROW
    assert REGROW.revive_if_group_survives_hp == 4
    tokens = mechanic_tokens(REGROW)
    assert any(token.kind == 163 and token.trigger == Trigger.ROUND_END
               and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(4) for token in tokens)
    assert any(token.kind == 164 and token.trigger == Trigger.ENEMY_DEFEATED
               and token.resource == Resource.LIVING_ENEMIES for token in tokens)
