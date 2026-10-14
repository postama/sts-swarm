"""Event relic payments require an explicitly mapped eligibility rule."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (RelicDefinition, Resource, new_run, pay_relic)


PAYABLE = RelicDefinition("payable", (), usable_as_payment=True)
PROTECTED = RelicDefinition("protected", (), usable_as_payment=False)
UNKNOWN = RelicDefinition("unknown", ())


def test_payment_removes_only_explicitly_eligible_relic():
    state = new_run((), {}, player_hp=10,
                    relics=(PROTECTED, PAYABLE, UNKNOWN))
    with pytest.raises(ValueError):
        pay_relic(state, 0)
    with pytest.raises(NotImplementedError):
        pay_relic(state, 2)
    paid = pay_relic(state, 1)
    assert paid.relics == (PROTECTED, UNKNOWN)
    assert state.relics == (PROTECTED, PAYABLE, UNKNOWN)
    with pytest.raises(IndexError):
        pay_relic(state, 3)


def test_payment_eligibility_is_distinct_in_model_input():
    assert any(token.kind == 146 and token.resource == Resource.OWNED_RELICS
               for token in mechanic_tokens(PAYABLE))
    assert any(token.kind == 147 and token.resource == Resource.OWNED_RELICS
               for token in mechanic_tokens(PROTECTED))
    assert not any(token.kind in (146, 147) for token in mechanic_tokens(UNKNOWN))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(PROTECTED).shape == (16,)
