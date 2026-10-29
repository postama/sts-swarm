from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import BUFFER as BUFFER_CARD, CARDS
from spire_rl.game.content.board_game.powers import BUFFER, POWERS
from spire_rl.game.engine import _resolve


def test_buffer_power_prevents_one_hp_loss_without_a_source_card():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BUFFER))
    _resolve(state, Effect(EffectType.LOSE_HP, 2, Target.SELF))
    assert state.player_hp == 30
    assert BUFFER.key not in state.power_stacks
    _resolve(state, Effect(EffectType.LOSE_HP, 2, Target.SELF))
    assert state.player_hp == 28


def test_buffer_blocked_hit_preserves_charges_and_sources_expire_separately():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, max_energy=4)
    state.hand = [BUFFER_CARD.key, BUFFER_CARD.upgrade.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[BUFFER.key] == 3
    assert powered.active_powers == [BUFFER_CARD.key, BUFFER_CARD.upgrade.key]

    powered.block = 3
    _resolve(powered, Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER), attack=True)
    assert (powered.player_hp, powered.block, powered.power_stacks[BUFFER.key]) == (30, 0, 3)

    for remaining, active, exhausted in (
        (2, [BUFFER_CARD.upgrade.key], [BUFFER_CARD.key]),
        (1, [BUFFER_CARD.upgrade.key], [BUFFER_CARD.key]),
        (0, [], [BUFFER_CARD.key, BUFFER_CARD.upgrade.key]),
    ):
        _resolve(powered, Effect(EffectType.LOSE_HP, 2, Target.SELF))
        assert powered.player_hp == 30
        assert powered.power_stacks.get(BUFFER.key, 0) == remaining
        assert powered.active_powers == active
        assert powered.exhaust_pile == exhausted


def test_buffer_power_registered_and_encodes_hp_prevention_and_source_exhaust():
    assert POWERS[BUFFER.key] is BUFFER
    tokens = mechanic_tokens(BUFFER)
    assert any(token.kind == 43 and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert any(token.kind == 44 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)
