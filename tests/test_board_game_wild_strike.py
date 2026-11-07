import math

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, PotionDefinition, Resource, Target, UsePotion, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, EVOLVE, WILD_STRIKE
from spire_rl.game.definitions import Effect, EffectType


def test_wild_strike_and_upgrade_damage_then_dazed_on_draw_top():
    assert CARDS[WILD_STRIKE.key] is WILD_STRIKE
    assert CARDS[WILD_STRIKE.upgrade.key] is WILD_STRIKE.upgrade
    for card, damage in ((WILD_STRIKE, 3), (WILD_STRIKE.upgrade, 4)):
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                         enemy_hp=8, enemy_attack=0)
        after = step(state, PlayCard(0))
        assert after.enemy_hp == 8 - damage
        assert after.draw_pile == ["BGDazed"]
        assert after.cards["BGDazed"].playable is False
        assert state.enemy_hp == 8


def test_wild_strike_encoding_includes_damage_and_generated_status():
    for card, damage in ((WILD_STRIKE, 3), (WILD_STRIKE.upgrade, 4)):
        assert card.strike
        tokens = mechanic_tokens(card)
        effects = [token for token in tokens if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.ADD_TO_DRAW_TOP]
        assert effects[0].resource == Resource.ENEMY_HP
        assert effects[0].amount == math.log1p(damage)
        assert effects[1].resource == Resource.DRAW_PILE_CARDS
        assert effects[1].amount == math.log1p(1)
        assert any(token.kind == 12 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(WILD_STRIKE).shape == (16,)


def test_wild_strike_dazed_on_draw_top_triggers_evolve_when_drawn():
    draw = PotionDefinition("draw-one", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(draw,), enemy_attack=0)
    state.hand = [EVOLVE.key, WILD_STRIKE.key]
    state.draw_pile = ["BGStrike_R"]
    powered = step(state, PlayCard(0))
    attacked = step(powered, PlayCard(0))
    assert attacked.draw_pile == ["BGStrike_R", "BGDazed"]
    drawn = step(attacked, UsePotion(0))
    assert drawn.draw_pile == []
    assert drawn.hand == ["BGDazed", "BGStrike_R"]
