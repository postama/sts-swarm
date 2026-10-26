from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, ReplayCard, UsePotion,
                           new_game, step)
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


def test_skill_potion_waits_through_attack_but_expires_at_turn_end():
    state = new_game(deck=(), cards=CARDS, potions=(SKILL_POTION,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = ["BGStrike_R", "BGDefend_G"]
    pending = step(state, UsePotion(0))
    attacked = step(pending, PlayCard(0))
    assert attacked.enemy_hp == 9
    assert attacked.skill_replays == 1
    defended = step(attacked, PlayCard(0))
    assert defended.pending_skill_replay == "BGDefend_G"

    state.hand = ["BGStrike_R"]
    expired = step(step(state, UsePotion(0)), EndTurn())
    assert expired.skill_replays == 0
    assert BURST.key not in expired.power_stacks
