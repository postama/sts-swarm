from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, FISSION
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_fission_removes_or_evokes_all_then_grants_resource_per_orb():
    assert CARDS["BGFission"] is FISSION
    assert CARDS["BGFission+"] is FISSION.upgrade
    for card, evokes in ((FISSION, False), (FISSION.upgrade, True)):
        state = new_game(deck=(card.key, "BGStrike_B", "BGStrike_B"),
                         cards=CARDS, hand_size=1, enemy_attack=0)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_B", "BGStrike_B"]
        state.discard_pile = []
        state.orbs = [LIGHTNING, FROST]
        result = step(state, PlayCard(0))
        assert result.orbs == []
        assert result.energy == state.energy + 2
        assert result.hand == ["BGStrike_B", "BGStrike_B"]
        assert result.exhaust_pile == [card.key]
        assert result.enemy_hp == state.enemy_hp - (2 if evokes else 0)
        assert result.block == (1 if evokes else 0)
        assert state.orbs == [LIGHTNING, FROST]


def test_fission_with_no_orbs_exhausts_without_resource_gain():
    state = new_game(deck=(FISSION.key,), cards=CARDS, hand_size=1, enemy_attack=0)
    result = step(state, PlayCard(0))
    assert result.energy == state.energy
    assert result.hand == []
    assert result.exhaust_pile == [FISSION.key]


def test_fission_encoding_distinguishes_remove_and_evoke_with_per_orb_draw_energy():
    base = mechanic_tokens(FISSION)
    upgraded = mechanic_tokens(FISSION.upgrade)
    assert any(token.effect_type == EffectType.REMOVE_ALL_ORBS for token in base)
    assert any(token.effect_type == EffectType.EVOKE_ALL_ORBS for token in upgraded)
    assert any(token.kind == 20 for token in base)
    assert any(token.effect_type == EffectType.GAIN_ENERGY for token in base)
    assert any(token.effect_type == EffectType.DRAW_CARDS for token in base)


def test_upgraded_fission_resolves_evoke_target_before_per_orb_resources():
    enemies = (EnemyDefinition("fission-first", 5, 0),
               EnemyDefinition("fission-second", 5, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, enemy_attack=0)
    state.hand = [FISSION.upgrade.key]
    state.draw_pile = ["BGStrike_B"]
    state.orbs = [LIGHTNING]

    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    resolved = step(pending, ChooseEnemyTarget(1))

    assert [enemy.hp for enemy in resolved.enemy_members] == [5, 3]
    assert resolved.orbs == []
    assert resolved.energy == state.energy + 1
    assert resolved.hand == ["BGStrike_B"]
