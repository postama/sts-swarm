from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, SADISTIC
from spire_rl.game.definitions import DamageKind


GRANT = CardDefinition("grant-sadistic", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=SADISTIC),
), power=True)
POISON = CardDefinition("poison-for-sadistic", 0, (
    Effect(EffectType.APPLY_POISON, 3, Target.ENEMY),
))
WEAK = CardDefinition("weak-for-sadistic", 0, (
    Effect(EffectType.APPLY_WEAK, 2, Target.ENEMY),
))
CARDS = {card.key: card for card in (GRANT, POISON, WEAK)}


def test_sadistic_power_deals_per_new_token_through_enemy_block():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    powered.enemy_block = 2
    powered.hand = [WEAK.key]
    weakened = step(powered, PlayCard(0))
    assert (weakened.enemy_weak, weakened.enemy_block, weakened.enemy_hp) == (2, 0, 18)
    weakened.hand = [POISON.key]
    poisoned = step(weakened, PlayCard(0))
    assert (poisoned.enemy_poison, poisoned.enemy_hp) == (3, 12)


def test_sadistic_power_is_registered_and_encodes_token_scaling():
    assert POWERS[SADISTIC.key] is SADISTIC
    tokens = mechanic_tokens(SADISTIC)
    assert any(token.trigger == Trigger.ENEMY_DEBUFF_TOKENS_APPLIED for token in tokens)
    assert any(token.resource == Resource.ENEMY_DEBUFF_TOKENS for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS for token in tokens)


def test_sadistic_power_counts_only_tokens_added_before_weak_cap():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [GRANT.key, WEAK.key, WEAK.key]
    powered = step(state, PlayCard(0))
    powered.enemy_weak = 2
    first = step(powered, PlayCard(0))
    assert (first.enemy_weak, first.enemy_hp) == (3, 18)
    second = step(first, PlayCard(0))
    assert (second.enemy_weak, second.enemy_hp) == (3, 18)
