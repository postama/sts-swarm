from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, THUNDER_STRIKE
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import SPIKER


def test_thunder_strike_hits_per_lightning_orb():
    for card, damage in ((THUNDER_STRIKE, 8), (THUNDER_STRIKE.upgraded(), 12)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1, orb_slots=3)
        state.hand = [card.key]
        state.orbs = [LIGHTNING, FROST, LIGHTNING]
        result = step(state, PlayCard(0))
        assert result.enemy_hp == state.enemy_hp - damage
        assert result.energy == state.energy - 3


def test_thunder_strike_without_lightning_has_no_hits():
    state = new_game(deck=(THUNDER_STRIKE.key,), cards=CARDS, hand_size=1,
                     orb_slots=2)
    state.hand = [THUNDER_STRIKE.key]
    state.orbs = [FROST]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp


def test_thunder_strike_zero_lightning_still_triggers_attack_status_and_spiker():
    enemy = EnemyDefinition("thunder_zero_lightning_spiker", 10, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.ENEMY, power=SPIKER),))
    state = new_game(deck=(), cards={THUNDER_STRIKE.key: THUNDER_STRIKE},
                     enemy=enemy, player_hp=20)
    state.hand = [THUNDER_STRIKE.key]
    state.player_weak = 1
    state.enemy_vulnerable = 1

    result = step(state, PlayCard(0))

    assert (result.enemy_hp, result.player_hp) == (10, 19)
    assert (result.player_weak, result.enemy_vulnerable) == (0, 0)
    assert {token.resource for token in mechanic_tokens(THUNDER_STRIKE)
            if token.kind == 184} == {Resource.PLAYER_WEAK, Resource.ENEMY_VULNERABLE}


def test_thunder_strike_repeats_area_attack_for_each_lightning():
    enemies = (EnemyDefinition("first", 10, 0),
               EnemyDefinition("second", 10, 0))
    state = new_game(deck=(), cards={THUNDER_STRIKE.key: THUNDER_STRIKE},
                     enemies=enemies, orb_slots=3)
    state.hand = [THUNDER_STRIKE.key]
    state.orbs = [LIGHTNING, FROST, LIGHTNING]
    state.enemy_members[1].block = 3

    result = step(state, PlayCard(0))

    assert [(enemy.hp, enemy.block) for enemy in result.enemy_members] == [
        (2, 0), (5, 0)]


def test_thunder_strike_encodes_area_lightning_hits_and_strike_tag():
    for card in (THUNDER_STRIKE, THUNDER_STRIKE.upgraded()):
        effect = next(t for t in mechanic_tokens(card) if t.effect_type)
        assert effect.effect_type == EffectType.DEAL_DAMAGE_PER_ORB
        assert effect.target == Target.ALL_ENEMIES
        assert effect.resource == Resource.ORBS_IN_PLAY
        assert effect.snapshot_before_effects == 1
        assert card.effects[0].orb is LIGHTNING
        assert card.strike
