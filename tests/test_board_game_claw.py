from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CLAW
from spire_rl.game.content.board_game.cards.claw import UPGRADED
from spire_rl.game.definitions import CardDefinition, EffectType, Resource


def test_claw_checks_top_discard_card_at_play_time():
    free = CardDefinition("free", 0, ())
    cards = {card.key: card for card in (CLAW, free)}
    state = new_game(deck=(CLAW.key, free.key), cards=cards, hand_size=2, enemy_hp=20)
    after_free = step(state, PlayCard(state.hand.index(free.key)))
    assert after_free.discard_pile[-1] == free.key
    result = step(after_free, PlayCard(after_free.hand.index(CLAW.key)))
    assert result.enemy_hp == 18


def test_upgraded_claw_has_larger_bonus_only_with_zero_cost_discard():
    assert CLAW.upgraded() is UPGRADED
    expensive = CardDefinition("expensive", 1, ())
    cards = {card.key: card for card in (UPGRADED, expensive)}
    state = new_game(deck=(UPGRADED.key,), cards=cards, hand_size=1, enemy_hp=20)
    assert step(state, PlayCard(0)).enemy_hp == 19
    state.discard_pile.append(UPGRADED.key)
    assert step(state, PlayCard(0)).enemy_hp == 17
    state.discard_pile.append(expensive.key)
    assert step(state, PlayCard(0)).enemy_hp == 19


def test_claw_ignores_effective_discount_on_printed_one_cost_discard():
    discounted = CardDefinition("claw-discounted-discard", 1, (),
                                cost_reduction_per_power_played=1)
    for claw in (CLAW, UPGRADED):
        state = new_game(deck=(claw.key,),
                         cards={claw.key: claw, discounted.key: discounted},
                         hand_size=1, enemy_hp=20)
        state.powers_played_this_combat = 1
        state.discard_pile.append(discounted.key)
        assert step(state, PlayCard(0)).enemy_hp == 19
        token = next(token for token in mechanic_tokens(claw)
                     if token.effect_type == EffectType.DEAL_DAMAGE)
        assert token.resource == Resource.DISCARD_PILE_CARDS
        assert token.bonus_if_last_discard_cost_zero > 0
