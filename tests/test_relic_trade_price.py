"""Board-game relic trade prices remain typed numerical model inputs."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RelicDefinition, Resource


def test_price_is_encoded_as_a_trade_value_quantity():
    six = RelicDefinition("six", (), price=6)
    seven = RelicDefinition("seven", (), price=7)
    six_price = next(token for token in mechanic_tokens(six)
                     if token.resource == Resource.RELIC_TRADE_VALUE)
    seven_price = next(token for token in mechanic_tokens(seven)
                       if token.resource == Resource.RELIC_TRADE_VALUE)
    assert six_price.amount == pytest.approx(math.log1p(6))
    assert seven_price.amount == pytest.approx(math.log1p(7))
    assert six_price.amount < seven_price.amount
    assert not any(token.resource == Resource.RELIC_TRADE_VALUE
                   for token in mechanic_tokens(RelicDefinition("unmapped", ())))


def test_price_requires_positive_integer_when_known():
    with pytest.raises(ValueError, match="price must be positive"):
        RelicDefinition("free", (), price=0)
    with pytest.raises(ValueError, match="price must be positive"):
        RelicDefinition("fraction", (), price=1.5)
