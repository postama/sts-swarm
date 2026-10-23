"""The Sentry trio preserves source order, ascension variants, and reward."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, THREE_SENTRIES
from spire_rl.game.content.board_game.encounters.three_sentries import make_three_sentries


def test_three_sentries_ascension_variants_and_elite_reward():
    assert ENCOUNTERS[THREE_SENTRIES.key] is THREE_SENTRIES
    assert [enemy.key for enemy in THREE_SENTRIES.enemies] == [
        "BGSentry_3D", "BGSentry_D3", "BGSentry_2D"]
    assert make_three_sentries(1).enemies[2].key == "BGSentry_2D_a1"
    hard = make_three_sentries(12)
    assert hard.enemies[2].key == "BGSentry_2D_a12"
    assert hard.enemies[2].hp == 9
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, hard)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGSentry_3D", "BGSentry_D3", "BGSentry_2D_a12"]
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    combat.enemy_members[2].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (2,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
    tokens = mechanic_tokens(hard)
    assert sum(token.entity_type == 3 for token in tokens) == 3
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               for token in tokens)


def test_three_sentries_default_encounter_uses_run_ascension():
    for ascension, expected in ((0, "BGSentry_2D"),
                                (1, "BGSentry_2D_a1"),
                                (12, "BGSentry_2D_a12")):
        run = enter_room(new_run((), {}, player_hp=30, ascension=ascension),
                         RoomKind.ELITE)
        combat = begin_combat(run, THREE_SENTRIES)
        assert combat.enemy_members[2].definition.key == expected
