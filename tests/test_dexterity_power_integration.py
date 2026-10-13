from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import FOOTWORK
from spire_rl.game.content.board_game.powers import DEXTERITY


def test_direct_dexterity_effects_share_source_power_and_block_rule():
    reduce = CardDefinition("direct_dexterity_loss_fixture", 0, (
        Effect(EffectType.LOSE_DEXTERITY, 2, Target.SELF),
    ))
    block = CardDefinition("direct_dexterity_block_fixture", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ))
    restore = CardDefinition("direct_dexterity_restore_fixture", 0, (
        Effect(EffectType.GAIN_DEXTERITY, 1, Target.SELF),
    ))
    cards = {card.key: card for card in (FOOTWORK, reduce, block, restore)}
    state = new_game(deck=(), cards=cards)
    state.hand = [FOOTWORK.key, reduce.key, block.key, restore.key]
    active = step(state, PlayCard(0))
    assert active.player_dexterity == active.power_stacks[DEXTERITY.key] == 1
    negative = step(active, PlayCard(0))
    assert negative.player_dexterity == negative.power_stacks[DEXTERITY.key] == -1
    assert step(negative, PlayCard(0)).block == 0
    cleared = step(negative, PlayCard(1))
    assert cleared.player_dexterity == 0
    assert DEXTERITY.key not in cleared.power_stacks
