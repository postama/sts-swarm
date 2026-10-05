from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_weak_reduces_next_enemy_attack_by_one_then_expires():
    weak = CardDefinition("weak", 0, (Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),))
    state = new_game(deck=(weak.key,), cards={weak.key: weak}, enemy_attack=2, hand_size=1)
    applied = step(state, PlayCard(0))
    assert applied.enemy_weak == 1
    result = step(applied, EndTurn())
    assert result.player_hp == state.player_hp - 1
    assert result.enemy_weak == 0


def test_vulnerable_doubles_next_attack_card_only():
    mark = CardDefinition("mark", 0, (Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY),))
    strike = CardDefinition("strike", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
    cards = {card.key: card for card in (mark, strike)}
    state = new_game(deck=("mark", "strike", "strike"), cards=cards, hand_size=3)
    state.hand = ["mark", "strike", "strike"]
    marked = step(state, PlayCard(0))
    first = step(marked, PlayCard(0))
    second = step(first, PlayCard(0))
    assert (first.enemy_hp, first.enemy_vulnerable) == (26, 0)
    assert second.enemy_hp == 24


def test_attack_that_applies_vulnerable_does_not_spend_new_stack():
    bash = CardDefinition("bash", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY),
    ))
    state = new_game(deck=(bash.key,), cards={bash.key: bash}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (28, 1)
