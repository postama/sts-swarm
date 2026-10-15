"""Run and combat preserve the same physical relic draw order."""

from spire_rl.game import EnemyDefinition, begin_combat, finish_combat, new_run
from spire_rl.game.content.board_game.relics import ANCHOR


def test_combat_carries_relic_deck_and_catalog_without_sharing_mutable_catalog():
    run = new_run((), {}, player_hp=10, relic_deck=(ANCHOR.key,),
                  relic_catalog={ANCHOR.key: ANCHOR})
    combat = begin_combat(run, EnemyDefinition("dummy", 5, 0))
    assert combat.relic_deck == (ANCHOR.key,)
    assert combat.relic_catalog[ANCHOR.key] is ANCHOR
    clone = combat.clone()
    assert clone.relic_deck == combat.relic_deck
    assert clone.relic_catalog == combat.relic_catalog
    clone.relic_catalog.clear()
    assert ANCHOR.key in combat.relic_catalog
    assert ANCHOR.key in run.relic_catalog
    combat.relic_deck = ("BGBlood Vial",)
    combat.enemy_hp = 0
    assert finish_combat(run, combat).relic_deck == ("BGBlood Vial",)
