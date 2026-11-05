from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           PotionDefinition, Target, Trigger, UsePotion,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import A_THOUSAND_CUTS, POWERS
from spire_rl.game.definitions import DamageKind
from spire_rl.game.engine import _resolve


DRAW = PotionDefinition("draw", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))
CARD = CardDefinition("drawn", 0, ())


def test_a_thousand_cuts_damages_on_reshuffle_using_power_stacks():
    state = new_game(deck=(), cards={CARD.key: CARD}, potions=(DRAW,),
                     enemy_hp=15, enemy_attack=0)
    state.discard_pile = [CARD.key]
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.APPLY_POWER, 5, Target.SELF,
                           power=A_THOUSAND_CUTS))
    pending = step(state, UsePotion(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert pending.hand == []
    after = step(pending, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.enemy_block, after.hand) == (12, 0, [CARD.key])
    assert after.power_stacks[A_THOUSAND_CUTS.key] == 5


def test_a_thousand_cuts_registered_and_encodes_chosen_row_thorns_damage():
    assert POWERS[A_THOUSAND_CUTS.key] is A_THOUSAND_CUTS
    tokens = mechanic_tokens(A_THOUSAND_CUTS)
    assert any(token.trigger == Trigger.DRAW_PILE_SHUFFLED for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE and
               token.target == Target.CHOSEN_ENEMY_ROW and
               token.damage_kind == DamageKind.THORNS for token in tokens)


def test_a_thousand_cuts_does_not_trigger_on_draw_without_shuffle():
    state = new_game(deck=(), cards={CARD.key: CARD}, potions=(DRAW,),
                     enemy_hp=15)
    state.draw_pile = [CARD.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 5, Target.SELF,
                           power=A_THOUSAND_CUTS))
    result = step(state, UsePotion(0))
    assert result.hand == [CARD.key]
    assert result.enemy_hp == 15
    assert not result.pending_enemy_target_effects
