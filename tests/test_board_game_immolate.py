from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EnemyDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, IMMOLATE
from spire_rl.game.definitions import EffectType, Target


def test_immolate_and_upgrade_damage_then_generate_two_dazed():
    for card, damage in ((IMMOLATE, 5), (IMMOLATE.upgrade, 7)):
        assert CARDS[card.key] is card
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                         enemy_hp=10)
        after = step(state, PlayCard(0))
        assert (after.enemy_hp, after.draw_pile, after.energy) == (
            10 - damage, ["BGDazed", "BGDazed"], 1)
        assert state.enemy_hp == 10


def test_immolate_area_damage_and_status_are_encoded():
    tokens = mechanic_tokens(IMMOLATE)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_ENEMIES for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.amount > 0 for token in tokens)


def test_immolate_hits_each_enemy_but_adds_two_dazed_once():
    state = new_game(deck=(), cards=CARDS,
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 9, 0)))
    state.hand = [IMMOLATE.key]
    played = step(state, PlayCard(0))
    assert [enemy.hp for enemy in played.enemy_members] == [3, 4]
    assert played.draw_pile == ["BGDazed", "BGDazed"]
