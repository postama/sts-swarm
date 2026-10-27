import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import POISONED_STAB
from spire_rl.game.content.board_game.cards.poisoned_stab import UPGRADED


def test_poisoned_stab_damages_applies_poison_and_exhausts():
    state = new_game(deck=(POISONED_STAB.key,), cards={POISONED_STAB.key: POISONED_STAB}, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_poison, played.exhaust_pile) == (29, 1, [POISONED_STAB.key])
    assert step(played, EndTurn()).enemy_hp == 28


def test_upgraded_poisoned_stab_applies_two_poison():
    assert POISONED_STAB.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_poison) == (29, 2)


def test_poisoned_stab_applies_poison_through_block():
    state = new_game(deck=(POISONED_STAB.key,),
                     cards={POISONED_STAB.key: POISONED_STAB}, hand_size=1)
    state.enemy_block = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block, played.enemy_poison) == (30, 0, 1)
    assert step(played, EndTurn()).enemy_hp == 29


def test_poisoned_stab_upgrade_encodes_damage_and_poison_separately():
    for card, poison in ((POISONED_STAB, 1), (UPGRADED, 2)):
        assert [effect.type for effect in card.effects] == [
            EffectType.DEAL_DAMAGE, EffectType.APPLY_POISON]
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_HP
                   and token.amount == math.log1p(1) for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_POISON
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_POISON
                   and token.amount == math.log1p(poison) for token in tokens)
