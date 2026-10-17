"""Pinned relic tiers and getPrice values drive event payment and model input."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Resource, new_run, pay_relic
from spire_rl.game.content.board_game.relics import RELICS


@pytest.mark.parametrize(("key", "payable", "price"), (
    ("BGAkabeko", True, 6),
    ("BGAstrolabe", False, None),
    ("BGBird Faced Urn", True, 9),
    ("BGBlood Vial", True, 6),
    ("BGBlue Candle", True, 7),
    ("BoardGame:BurningBlood", False, None),
    ("BGCalipers", True, 6),
    ("BGCaptainsWheel", True, 8),
    ("BGCentennialPuzzle", True, 8),
    ("BGCharonsAshes", True, 7),
    ('BGCoffee Dripper', False, None),
    ('BGCrackedCore', False, None),
    ('BGDead Branch', True, 9),
    ('BGDollysMirror', True, 7),
    ('BGDu-Vu Doll', True, 7),
    ('BGDuality', True, 8),
    ('BGEctoplasm', False, None),
    ('BGEmpty Cage', False, None),
    ('BGFrozenCore', False, None),
    ('BGFusion Hammer', False, None),
    ('BGGambling Chip', True, 6),
    ('BGGoldenEye', True, 7),
    ('BGGolden Idol', True, 4),
    ('BGGremlin Horn', True, 8),
    ('BGHappy Flower', True, 6),
    ('BGHolyWater', False, None),
    ('BGHornCleat', True, 6),
    ('BGIce Cream', True, 7),
    ('BGIncense Burner', True, 11),
    ('BGInkBottle', True, 6),
    ('BGLantern', True, 6),
    ('BoardGame:BGTheDieRelic', False, None),
    ('BGMeat on the Bone', True, 8),
    ('BGMercury Hourglass', True, 6),
    ('BoardGame:BGMiracles', False, None),
    ('BGMummified Hand', True, 10),
    ('BGMutagenicStrength', True, 6),
    ('BGNecronomicon', True, 9),
    ("BGNilry's Codex", True, 7),
    ('BGNinjaScroll', False, 6),
    ('BGOddly Smooth Stone', True, 7),
    ('BGOrichalcum', True, 5),
    ('BGPeace Pipe', True, 8),
    ('BGPen Nib', True, 8),
    ('BGPocketwatch', True, 9),
    ('BGPrismaticShard', False, None),
    ('BGRed Skull', True, 8),
    ('BGRegal Pillow', True, 6),
    ('BGRing of the Serpent', False, None),
    ('BGRunic Pyramid', True, 6),
    ('BGSelf Forming Clay', True, 8),
    ('BoardGame:BGShivs', False, None),
    ('BGRing of the Snake', False, None),
    ('BGSnecko Eye', False, 8),
    ('BGSozu', False, None),
    ('BGStoneCalendar', True, 7),
    ('BGStrikeDummy', True, 8),
    ('BGSundial', True, 8),
    ('BGTheAbacus', True, 6),
    ('BGTheBoot', True, 5),
    ('BGToolbox', True, 7),
    ('BGTungstenRod', True, 8),
    ('BGVajra', True, 7),
    ('BGWhite Beast Statue', False, None),
    ('BGWristBlade', False, None),
    ('BGMolten Egg 2', True, 8),
    ('BGOmamori', True, 5),
    ('BGSecretPortalRelic', True, 9999),
    ('BGSsserpentHead', True, 6),
    ('BGTheCourier', True, 6),
    ('BGToxic Egg 2', True, 8),
    ('BGWar Paint', True, 8),
    ('BGWhetstone', True, 7),
    ('BGWingedGreaves', True, 7),
))
def test_source_relic_payment_metadata(key, payable, price):
    relic = RELICS[key]
    assert relic.usable_as_payment is payable
    assert relic.price == price
    state = new_run((), {}, player_hp=10, relics=(relic,))
    if payable:
        assert pay_relic(state, 0).relics == ()
    else:
        with pytest.raises(ValueError, match="cannot be used as payment"):
            pay_relic(state, 0)
    price_tokens = [token for token in mechanic_tokens(relic)
                    if token.resource == Resource.RELIC_TRADE_VALUE]
    if price is None:
        assert not price_tokens
    else:
        assert len(price_tokens) == 1
        assert price_tokens[0].amount == pytest.approx(math.log1p(price))
