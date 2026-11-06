from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import BLASPHEMY, CARDS
from spire_rl.game.content.board_game.powers import TRIPLE_ATTACK


def test_blasphemy_exhausts_draw_pile_and_triples_next_attack():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [BLASPHEMY.key, "BGStrike_W"]
    state.draw_pile = ["BGStrike_R", "BGStrike_R"]
    played = step(state, PlayCard(0))
    assert played.energy == state.energy - 2
    assert played.draw_pile == []
    assert played.exhaust_pile == ["BGStrike_R", "BGStrike_R", BLASPHEMY.key]
    assert played.power_stacks[TRIPLE_ATTACK.key] == 1
    attacked = step(played, PlayCard(0))
    assert attacked.enemy_hp == 7
    assert attacked.triple_attack_replays == 0
    assert attacked.energy == 0


def test_blasphemy_upgrade_retains_without_changing_effects():
    assert CARDS[BLASPHEMY.key] is BLASPHEMY
    assert CARDS[BLASPHEMY.upgrade.key] is BLASPHEMY.upgrade
    assert BLASPHEMY.exhaust and BLASPHEMY.upgrade.exhaust
    assert not BLASPHEMY.retain and BLASPHEMY.upgrade.retain
    assert BLASPHEMY.effects == BLASPHEMY.upgrade.effects


def test_blasphemy_upgrade_stays_in_hand_at_turn_end():
    state = new_game(deck=(BLASPHEMY.upgrade.key,), cards=CARDS,
                     hand_size=1, enemy_attack=0)
    next_turn = step(state, EndTurn())
    assert next_turn.hand == [BLASPHEMY.upgrade.key]
    assert next_turn.retained_hand_indices == {0}


def test_blasphemy_encoder_links_draw_exhaust_and_triple_power():
    tokens = mechanic_tokens(BLASPHEMY)
    assert any(t.effect_type == EffectType.EXHAUST_DRAW_PILE
               and t.resource == Resource.DRAW_PILE_CARDS for t in tokens)
    assert any(t.effect_type == EffectType.GRANT_ATTACK_TRIPLE for t in tokens)
    assert any(t.kind == 7 for t in tokens)
    assert any(t.kind == 8 for t in mechanic_tokens(BLASPHEMY.upgrade))
