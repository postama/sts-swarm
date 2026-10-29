from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EndTurn, PlayCard, Target, new_game, step)
from spire_rl.game import engine
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.content.board_game.powers import ELECTRO, POWERS


def test_electro_power_makes_lightning_passive_choose_a_row(monkeypatch):
    assert POWERS[ELECTRO.key] is ELECTRO
    grant = CardDefinition("grant_electro_fixture", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ELECTRO),
    ))
    state = new_game(deck=(), cards={grant.key: grant}, enemy_hp=10,
                     enemy_attack=0)
    state.hand = [grant.key]
    state.orbs = [LIGHTNING]
    active = step(state, PlayCard(0))
    targets = []
    original = engine._resolve

    def capture(state, effect, **kwargs):
        if effect.type == EffectType.DEAL_DAMAGE:
            targets.append(effect.target)
        return original(state, effect, **kwargs)

    monkeypatch.setattr(engine, "_resolve", capture)
    pending = step(active, EndTurn())
    result = step(pending, ChooseEnemyTarget(0))
    assert result.enemy_hp == 9
    assert Target.CHOSEN_ENEMY_ROW in targets
    assert any(token.kind == 124 and token.target == Target.CHOSEN_ENEMY_ROW
               for token in mechanic_tokens(ELECTRO))
    assert SemanticEntityEncoder()(ELECTRO).shape == (64,)
