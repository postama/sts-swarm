from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, ZAP
from spire_rl.game.content.board_game.orbs import LIGHTNING


def test_zap_and_upgrade_channel_one_lightning_with_correct_cost():
    assert (ZAP.cost, ZAP.upgrade.cost) == (1, 0)
    assert CARDS["BGZap"] is ZAP
    assert CARDS["BGZap+"] is ZAP.upgrade
    for card in (ZAP, ZAP.upgrade):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
        result = step(state, PlayCard(0))
        assert result.orbs == [LIGHTNING]
        assert result.energy == state.energy - card.cost


def test_zap_encoder_includes_nested_orb_passive_and_evoke():
    tokens = mechanic_tokens(ZAP)
    assert any(token.effect_type == EffectType.CHANNEL_ORB
               and token.target == Target.SELF for token in tokens)
    assert any(token.entity_type == 5 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(ZAP).shape == (16,)


def test_zap_full_row_evokes_existing_lightning_before_replacing_it():
    enemies = (EnemyDefinition("first", 5, 0),
               EnemyDefinition("second", 5, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, orb_slots=1)
    state.hand = [ZAP.key]
    state.orbs = [LIGHTNING]

    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    result = step(pending, ChooseEnemyTarget(1))

    assert [enemy.hp for enemy in result.enemy_members] == [5, 3]
    assert result.orbs == [LIGHTNING]
    assert result.discard_pile == [ZAP.key]
