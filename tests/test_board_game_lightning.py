from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EndTurn, EnemyDefinition, PlayCard, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.orbs import LIGHTNING, ORBS


def test_lightning_passive_and_evoke_use_source_amounts_and_ignore_attack_modifiers():
    channel = CardDefinition("test_channel", 0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING),))
    state = new_game(deck=(channel.key,), cards={channel.key: channel}, hand_size=1,
                     orb_slots=1, enemy_hp=10, enemy_attack=0)
    state.player_strength = 3
    state.enemy_vulnerable = 2
    state = step(state, PlayCard(0))
    assert state.orbs == [LIGHTNING]
    state = step(state, EndTurn())
    assert state.enemy_hp == 9
    state = step(state, PlayCard(0))
    assert state.enemy_hp == 7
    assert state.orbs == [LIGHTNING]


def test_lightning_is_registered_and_encodes_passive_and_evoke():
    assert ORBS[LIGHTNING.key] is LIGHTNING
    tokens = mechanic_tokens(LIGHTNING)
    assert sum(t.effect_type == EffectType.DEAL_DAMAGE for t in tokens) == 2
    assert tokens[3].amount < tokens[5].amount
    damage_tokens = [token for token in tokens
                     if token.effect_type == EffectType.DEAL_DAMAGE]
    assert all(token.target == Target.CHOSEN_ENEMY for token in damage_tokens)


def test_lightning_passive_chooses_enemy_each_end_turn():
    enemies = (EnemyDefinition("first", 5, 0), EnemyDefinition("second", 5, 0))
    state = new_game(deck=(), enemies=enemies, orb_slots=1)
    state.orbs = [LIGHTNING]

    pending = step(state, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in chosen.enemy_members] == [5, 4]
    assert chosen.turn == pending.turn + 1


def test_lightning_evoke_chooses_enemy_when_channeling_into_full_slots():
    channel = CardDefinition("test_channel", 0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING),))
    enemies = (EnemyDefinition("first", 5, 0), EnemyDefinition("second", 5, 0))
    state = new_game(deck=(channel.key,), cards={channel.key: channel},
                     hand_size=1, orb_slots=1, enemies=enemies)
    state.orbs = [LIGHTNING]

    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in chosen.enemy_members] == [5, 3]
    assert chosen.orbs == [LIGHTNING]
