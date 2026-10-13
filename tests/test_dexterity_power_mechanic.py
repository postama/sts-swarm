from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Resource, Target, new_game, step)


DEXTERITY = PowerDefinition("dexterity_fixture", (), max_stacks=999,
                            tracks_player_dexterity=True)


def test_dexterity_power_tracks_block_and_negative_stacks():
    grant = CardDefinition("grant_dexterity_fixture", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=DEXTERITY),
    ))
    defend = CardDefinition("defend_dexterity_fixture", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ))
    reduce = CardDefinition("reduce_dexterity_fixture", 0, (
        Effect(EffectType.LOSE_DEXTERITY, 3, Target.SELF),
    ))
    restore = CardDefinition("restore_dexterity_fixture", 0, (
        Effect(EffectType.GAIN_DEXTERITY, 1, Target.SELF),
    ))
    cards = {card.key: card for card in (grant, defend, reduce, restore)}
    state = new_game(deck=(), cards=cards)
    state.hand = [grant.key, defend.key, reduce.key, defend.key, restore.key]
    positive = step(state, PlayCard(0))
    assert positive.player_dexterity == positive.power_stacks[DEXTERITY.key] == 2
    blocked = step(positive, PlayCard(0))
    assert blocked.block == 3
    negative = step(blocked, PlayCard(0))
    assert negative.player_dexterity == negative.power_stacks[DEXTERITY.key] == -1
    assert step(negative, PlayCard(0)).block == 3
    cleared = step(negative, PlayCard(1))
    assert cleared.player_dexterity == 0
    assert DEXTERITY.key not in cleared.power_stacks
    tokens = mechanic_tokens(DEXTERITY)
    assert any(token.kind == 129 and token.resource == Resource.PLAYER_DEXTERITY
               for token in tokens)
    assert SemanticEntityEncoder()(DEXTERITY).shape == (64,)


def test_dexterity_power_caps_both_signs_and_can_be_removed():
    grant = CardDefinition("grant_large_dexterity_fixture", 0, (
        Effect(EffectType.APPLY_POWER, 1200, Target.SELF, power=DEXTERITY),
    ))
    reduce = CardDefinition("reduce_large_dexterity_fixture", 0, (
        Effect(EffectType.LOSE_DEXTERITY, 2000, Target.SELF),
    ))
    remove = CardDefinition("remove_dexterity_fixture", 0, (
        Effect(EffectType.REMOVE_POWER, 0, Target.SELF, power=DEXTERITY),
    ))
    cards = {card.key: card for card in (grant, reduce, remove)}
    state = new_game(deck=(), cards=cards)
    state.hand = [grant.key, reduce.key, remove.key]
    positive = step(state, PlayCard(0))
    negative = step(positive, PlayCard(0))
    assert positive.player_dexterity == 999
    assert negative.player_dexterity == negative.power_stacks[DEXTERITY.key] == -999
    cleared = step(negative, PlayCard(0))
    assert cleared.player_dexterity == 0
    assert DEXTERITY.key not in cleared.power_stacks
