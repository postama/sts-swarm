from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CORRUPTION
from spire_rl.game.content.board_game.powers import CORRUPTION as POWER


SKILL = CardDefinition("corruption-costly-skill", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
))


def test_corruption_cost_and_upgrade_match_source():
    assert CARDS[CORRUPTION.key] is CORRUPTION
    assert CORRUPTION.cost == 3
    assert CORRUPTION.upgrade.cost == 2
    for card, energy, legal in ((CORRUPTION, 2, False),
                                (CORRUPTION.upgrade, 2, True)):
        state = new_game(deck=(), cards={card.key: card}, enemy_attack=0)
        state.hand = [card.key]
        state.energy = energy
        assert (PlayCard(0) in legal_actions(state)) is legal


def test_corruption_card_applies_persistent_skill_rule():
    state = new_game(deck=(), cards={CORRUPTION.key: CORRUPTION,
                                     SKILL.key: SKILL}, enemy_attack=0)
    state.hand = [CORRUPTION.key, SKILL.key]
    state = step(state, PlayCard(0))
    assert state.power_stacks[POWER.key] == 1
    assert state.energy == 0
    state = step(state, PlayCard(0))
    assert (state.block, state.energy, state.exhaust_pile) == (2, 0, [SKILL.key])


def test_corruption_card_encodes_power_rules():
    tokens = mechanic_tokens(CORRUPTION)
    assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
    assert any(t.kind == 62 for t in tokens)
    assert any(t.kind == 63 for t in tokens)
