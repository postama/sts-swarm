from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BERSERK, CARDS
from spire_rl.game.definitions import EffectType, Trigger


EXHAUST = CardDefinition("test-exhaust", 0, (), exhaust=True)


def test_berserk_and_upgrade_damage_per_exhaust_after_block():
    for card, damage in ((BERSERK, 1), (BERSERK.upgrade, 2)):
        assert CARDS[card.key] is card
        cards = {card.key: card, EXHAUST.key: EXHAUST}
        state = new_game(deck=(card.key, EXHAUST.key), cards=cards, hand_size=2,
                         enemy_hp=10)
        applied = step(state, PlayCard(state.hand.index(card.key)))
        assert applied.power_stacks == {"BGBerserk": damage}
        applied.enemy_block = 1
        after = step(applied, PlayCard(applied.hand.index(EXHAUST.key)))
        assert (after.enemy_hp, after.enemy_block) == (10 - (damage - 1), 0)
        assert after.exhaust_pile == [EXHAUST.key]
        assert state.enemy_hp == 10


def test_berserk_card_encodes_power_triggered_damage():
    tokens = mechanic_tokens(BERSERK.upgrade)
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
    assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
