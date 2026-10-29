from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Target, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, ELECTRODYNAMICS
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.content.board_game.powers import ELECTRO


def test_electrodynamics_channels_lightning_and_changes_its_target():
    for card, orb_count in ((ELECTRODYNAMICS, 2),
                            (ELECTRODYNAMICS.upgraded(), 3)):
        assert CARDS[card.key] is card
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_hp=10, enemy_attack=0)
        played = step(state, PlayCard(0))
        assert played.power_stacks[ELECTRO.key] == 1
        assert played.orbs == [LIGHTNING] * orb_count
        assert played.energy == 1
        pending = step(played, EndTurn())
        for _ in range(orb_count):
            assert legal_actions(pending) == (ChooseEnemyTarget(0),)
            pending = step(pending, ChooseEnemyTarget(0))
        assert pending.enemy_hp == 10 - orb_count
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.CHANNEL_ORB
                   and token.amount > 0 for token in tokens)
        assert any(token.kind == 124 for token in tokens)
        assert SemanticEntityEncoder()(card).shape == (64,)


def test_electrodynamics_lightning_chooses_each_row_independently():
    enemies = tuple(EnemyDefinition(f"electro-row-{index}", 10, 0)
                    for index in range(3))
    state = new_game(deck=(ELECTRODYNAMICS.key,), cards=CARDS,
                     hand_size=1, enemies=enemies, enemy_rows=(0, 1, 1))
    played = step(state, PlayCard(0))
    pending = step(played, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    pending = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in pending.enemy_members] == [9, 10, 10]
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    resolved = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [9, 9, 9]
    assert any(token.kind == 124 and token.target == Target.CHOSEN_ENEMY_ROW
               for token in mechanic_tokens(ELECTRODYNAMICS))


def test_electrodynamics_power_applies_before_full_slot_lightning_evokes():
    enemies = tuple(EnemyDefinition(f"electro-evoke-{index}", 10, 0)
                    for index in range(3))
    state = new_game(deck=(ELECTRODYNAMICS.key,), cards=CARDS,
                     hand_size=1, orb_slots=1,
                     enemies=enemies, enemy_rows=(0, 1, 1))
    state.orbs = [LIGHTNING]
    pending = step(state, PlayCard(0))
    assert pending.power_stacks[ELECTRO.key] == 1
    assert pending.orbs == [LIGHTNING]
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    pending = step(pending, ChooseEnemyTarget(1))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    resolved = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in resolved.enemy_members] == [8, 8, 8]
