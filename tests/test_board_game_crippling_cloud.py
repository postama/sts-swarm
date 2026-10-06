from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CRIPPLING_CLOUD
from spire_rl.game.content.board_game.cards.crippling_cloud import UPGRADED
from spire_rl.game.definitions import Target


def test_crippling_cloud_poison_weak_and_exhaust():
    assert all(effect.target == Target.ALL_ENEMIES for effect in CRIPPLING_CLOUD.effects)
    state = new_game(deck=(CRIPPLING_CLOUD.key,), cards={CRIPPLING_CLOUD.key: CRIPPLING_CLOUD},
                     hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.enemy_weak, result.exhaust_pile) == (
        1, 1, [CRIPPLING_CLOUD.key]
    )


def test_upgraded_crippling_cloud_applies_two_poison():
    assert CRIPPLING_CLOUD.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.enemy_weak) == (2, 1)
