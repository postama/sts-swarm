"""White Beast Statue grants one extra potion reward after won combat."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, Resource, Trigger,
                           UsePotion, begin_combat, claim_potion_reward,
                           finish_combat, new_run, step)
from spire_rl.game.content.board_game.potions import BLOCK_POTION, FIRE_POTION
from spire_rl.game.content.board_game.relics import RELICS, WHITE_BEAST


def test_white_beast_offers_potion_after_combat_and_draws_from_deck() -> None:
    run = new_run((), {}, player_hp=10, relics=(WHITE_BEAST,),
                  potions=(FIRE_POTION,), potion_deck=(BLOCK_POTION.key,))
    combat = begin_combat(run, EnemyDefinition("dummy", 4, 0))
    won = step(combat, UsePotion(0))
    finished = finish_combat(run, won)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
    assert finished.potions == ()
    claimed = claim_potion_reward(finished, 0)
    assert claimed.potions == (BLOCK_POTION,)
    assert claimed.pending_potion_rewards == ()
    assert claimed.relics == (WHITE_BEAST,)


def test_white_beast_definition_encodes_reward_timing_and_resource() -> None:
    assert RELICS[WHITE_BEAST.key] is WHITE_BEAST
    tokens = mechanic_tokens(WHITE_BEAST)
    assert any(token.trigger == Trigger.COMBAT_REWARD for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_POTIONS
               and token.resource == Resource.OWNED_POTIONS for token in tokens)
