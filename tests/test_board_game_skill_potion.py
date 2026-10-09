from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, ReplayCard, UsePotion, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.potions import POTIONS, SKILL_POTION
from spire_rl.game.content.board_game.powers import BURST


def test_skill_potion_is_consumed_and_replays_next_skill():
    state = new_game(deck=(), cards=CARDS, potions=(SKILL_POTION,), enemy_attack=0)
    state.hand = ["BGDefend_G"]
    pending = step(state, UsePotion(0))
    assert (pending.potions, pending.power_stacks[BURST.key]) == ([], 1)
    first = step(pending, PlayCard(0))
    assert (first.block, first.pending_skill_replay) == (1, "BGDefend_G")
    second = step(first, ReplayCard())
    assert (second.block, second.skill_replays) == (2, 0)


def test_skill_potion_encodes_burst_mechanic():
    assert POTIONS[SKILL_POTION.key] is SKILL_POTION
    tokens = mechanic_tokens(SKILL_POTION)
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
    assert any(token.effect_type == EffectType.GRANT_SKILL_REPLAY for token in tokens)
