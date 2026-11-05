from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, PlayCard, UsePotion, UseShiv,
                           new_game, step)
from spire_rl.game import Effect, EffectType, EnemyDefinition, Resource, Target
from spire_rl.game.content.board_game.cards import FINISHER, STRIKE_GREEN
from spire_rl.game.content.board_game.cards.finisher import UPGRADED
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.potions import CUNNING_POTION
from spire_rl.game.content.board_game.powers import SPIKER


def test_finisher_hits_once_per_previous_attack():
    cards = {card.key: card for card in (FINISHER, STRIKE_GREEN)}
    state = new_game(deck=(STRIKE_GREEN.key, STRIKE_GREEN.key, FINISHER.key),
                     cards=cards, hand_size=3, enemy_hp=20)
    for _ in range(2):
        state = step(state, PlayCard(state.hand.index(STRIKE_GREEN.key)))
    result = step(state, PlayCard(state.hand.index(FINISHER.key)))
    assert (state.enemy_hp, result.enemy_hp) == (18, 16)


def test_upgraded_finisher_doubles_each_hit_and_zero_prior_attacks_still_play():
    assert FINISHER.upgraded() is UPGRADED
    cards = {card.key: card for card in (UPGRADED, STRIKE_GREEN)}
    state = new_game(deck=(STRIKE_GREEN.key, UPGRADED.key), cards=cards,
                     hand_size=2, enemy_hp=20)
    after_strike = step(state, PlayCard(state.hand.index(STRIKE_GREEN.key)))
    assert step(after_strike, PlayCard(after_strike.hand.index(UPGRADED.key))).enemy_hp == 17
    alone = new_game(deck=(FINISHER.key,), cards={FINISHER.key: FINISHER}, hand_size=1)
    assert step(alone, PlayCard(0)).enemy_hp == alone.enemy_hp


def test_finisher_counts_real_and_virtual_shivs_as_previous_attacks():
    state = new_game(deck=(), cards=CARDS, potions=(CUNNING_POTION,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = ["BGBladeDance", FINISHER.key]
    after_dance = step(state, PlayCard(0))
    after_real = step(after_dance, UseShiv())
    after_potion = step(after_real, UsePotion(0))
    for _ in range(3):
        after_potion = step(after_potion, ChooseEnemyTarget(0))
    assert (after_potion.enemy_hp, after_potion.attacks_played_this_turn,
            after_potion.cards_played_this_turn) == (16, 4, 1)
    finished = step(after_potion, PlayCard(0))
    assert finished.enemy_hp == 12


def test_finisher_zero_hits_still_counts_as_an_attack_against_spiker():
    enemy = EnemyDefinition("spiker", 10, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=SPIKER),))
    state = new_game(deck=(), cards=CARDS, enemy=enemy, player_hp=10)
    state.hand = [FINISHER.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_hp, result.attacks_played_this_turn) == (
        10, 9, 1)


def test_finisher_encoder_links_each_hit_to_prior_attack_count():
    for card, per_hit in ((FINISHER, 1), (UPGRADED, 2)):
        effect = next(token for token in mechanic_tokens(card)
                      if token.kind == 5 and
                      token.effect_type == EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED)
        assert effect.target == Target.ENEMY
        assert effect.resource == Resource.ATTACKS_PLAYED_THIS_TURN
        assert effect.amount == log1p(per_hit)
