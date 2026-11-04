from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, Effect, EffectType, EnemyDefinition, Target
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.content.board_game.cards import DAZED


def test_enemy_move_encodes_generated_cards_mechanics():
    enemy = EnemyDefinition("test-dazer", 5, 0, moves=(
        EnemyMove("daze", (1, 2, 3, 4, 5, 6), (
            Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
        )),
    ))
    tokens = mechanic_tokens(enemy)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.card_kind == CardKind.STATUS for token in tokens)
    assert any(token.kind == 12 for token in tokens)
    assert any(token.kind == 9 for token in tokens)  # Ethereal.
    assert any(token.kind == 10 for token in tokens)  # Unplayable.
    assert any(token.kind == 11 for token in tokens)  # Purged on exhaust.
