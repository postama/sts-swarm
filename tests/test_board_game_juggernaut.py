from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           PlayCard, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, JUGGERNAUT
from spire_rl.game.content.board_game.powers import JUGGERNAUT as POWER


BLOCK = CardDefinition("block-after-juggernaut", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))


def test_juggernaut_card_and_upgrade_apply_source_stack_values():
    assert CARDS[JUGGERNAUT.key] is JUGGERNAUT
    assert JUGGERNAUT.cost == JUGGERNAUT.upgrade.cost == 2
    for card, stacks in ((JUGGERNAUT, 1), (JUGGERNAUT.upgrade, 2)):
        state = new_game(deck=(), cards={card.key: card, BLOCK.key: BLOCK},
                         enemy_hp=20, enemy_attack=0)
        state.hand = [card.key, BLOCK.key]
        state = step(state, PlayCard(0))
        assert state.power_stacks[POWER.key] == stacks
        state = step(state, PlayCard(0))
        state = step(state, ChooseEnemyTarget(0))
        assert state.enemy_hp == 20 - stacks


def test_juggernaut_card_encodes_power_and_block_trigger():
    tokens = mechanic_tokens(JUGGERNAUT)
    assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
    assert any(t.trigger == Trigger.PLAYER_BLOCK_GAINED for t in tokens)
