"""Active relics can resolve while potion replacement choices remain open."""

from spire_rl.game import (ClaimPendingPotion, Effect, EffectType,
                           RelicDefinition, Target, UsePotion, UseRelic,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.potions import (BLOCK_POTION,
                                                      ENERGY_POTION,
                                                      ENTROPIC_BREW)


BLOCK_RELIC = RelicDefinition("pending-potion-block-relic", (), active_effects=(
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), active_uses_per_combat=1)


def test_active_relic_during_pending_potion_keeps_choice_and_use_limit():
    state = new_game(deck=(), relics=(BLOCK_RELIC,),
                     potions=(ENTROPIC_BREW, BLOCK_POTION),
                     potion_capacity=2,
                     potion_deck=(BLOCK_POTION.key, ENERGY_POTION.key))
    pending = step(state, UsePotion(0))
    assert UseRelic(0) in legal_actions(pending)

    activated = step(pending, UseRelic(0))
    assert activated.block == 2
    assert activated.pending_potions == pending.pending_potions
    assert UseRelic(0) not in legal_actions(activated)
    assert ClaimPendingPotion(0) in legal_actions(activated)
