"""Source-backed Spiker Thorns power behavior."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget,
                           ChooseScryDiscards, Effect, EffectType, PlayCard,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, SPIKER
from spire_rl.game.definitions import DamageKind, EnemyDefinition


ATTACK = CardDefinition("test-spiker-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("test-spiker-skill", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.SKILL)
DEBUFF_ATTACK = CardDefinition("test-spiker-debuff-attack", 0, (
    Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)
AREA_ATTACK = CardDefinition("test-spiker-area-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES),
), card_kind=CardKind.ATTACK)
CHOSEN_ATTACK = CardDefinition("test-spiker-chosen-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY),
), card_kind=CardKind.ATTACK)
SCRY_ATTACK = CardDefinition("test-spiker-scry-attack", 0, (
    Effect(EffectType.SCRY, 1, Target.SELF),
    Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)
FILLER = CardDefinition("test-spiker-scry-filler", 0, ())


def _state(stacks=1):
    enemy = EnemyDefinition("test-spiker-power-holder", 10, 0,
                            prebattle_effects=(
                                Effect(EffectType.APPLY_POWER, stacks,
                                       Target.ENEMY, power=SPIKER),))
    state = new_game(deck=(), cards={card.key: card for card in
                                    (ATTACK, SKILL, DEBUFF_ATTACK)},
                     enemy=enemy, player_hp=10)
    state.hand = [ATTACK.key, SKILL.key]
    return state


def test_spiker_thorns_reflects_once_per_attack_and_caps_at_five():
    state = _state(8)
    assert state.enemy_power_stacks[SPIKER.key] == 5
    state.block = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block, played.player_hp) == (8, 0, 7)
    after_skill = step(played, PlayCard(0))
    assert (after_skill.enemy_hp, after_skill.player_hp) == (7, 7)


def test_spiker_thorns_reflects_even_when_attack_is_blocked():
    state = _state(2)
    state.enemy_block = 3
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block, played.player_hp) == (10, 1, 8)


def test_spiker_thorns_reacts_to_attack_without_damage():
    state = _state(2)
    state.hand = [DEBUFF_ATTACK.key]
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_weak, played.player_hp) == (10, 1, 8)


def test_spiker_reflects_each_replayed_attack_once():
    state = _state()
    state.hand = [ATTACK.key]
    state.attack_replays = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_hp) == (6, 8)


def test_first_replayed_attack_reflects_before_second_kills_spiker():
    state = _state()
    state.hand = [ATTACK.key]
    state.attack_replays = 1
    state.enemy_hp = 3
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_hp, played.winner) == (0, 9, "player")


def test_lethal_reflection_stops_the_replayed_attack():
    state = _state()
    state.hand = [ATTACK.key]
    state.attack_replays = 1
    state.player_hp = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_hp, played.winner) == (8, 0, "enemy")


def test_spiker_reflects_each_replayed_chosen_target_attack():
    state = _state()
    state.cards[CHOSEN_ATTACK.key] = CHOSEN_ATTACK
    state.hand = [CHOSEN_ATTACK.key]
    state.attack_replays = 1
    pending = step(state, PlayCard(0))
    first = step(pending, ChooseEnemyTarget(0))
    second = step(first, ChooseEnemyTarget(0))
    assert (second.enemy_hp, second.player_hp) == (8, 8)


def test_spiker_reflects_each_replayed_attack_after_scry_choice():
    state = _state()
    state.cards.update({SCRY_ATTACK.key: SCRY_ATTACK, FILLER.key: FILLER})
    state.hand = [SCRY_ATTACK.key]
    state.draw_pile = [FILLER.key, FILLER.key]
    state.attack_replays = 1
    pending = step(state, PlayCard(0))
    first = step(pending, ChooseScryDiscards())
    second = step(first, ChooseScryDiscards())
    assert (second.enemy_hp, second.player_hp) == (10, 8)


def test_each_living_spiker_reflects_an_area_attack():
    enemies = tuple(EnemyDefinition(f"test-spiker-{index}", hp, 0,
                                    prebattle_effects=(Effect(
                                        EffectType.APPLY_POWER, 1, Target.ENEMY,
                                        power=SPIKER),))
                    for index, hp in enumerate((10, 10)))
    state = new_game(deck=(), cards={AREA_ATTACK.key: AREA_ATTACK},
                     enemies=enemies, player_hp=10)
    state.hand = [AREA_ATTACK.key]
    played = step(state, PlayCard(0))
    assert [member.hp for member in played.enemy_members] == [9, 9]
    assert played.player_hp == 8


def test_killed_spiker_and_surviving_spiker_both_reflect_area_attack():
    enemies = tuple(EnemyDefinition(f"test-spiker-{index}", hp, 0,
                                    prebattle_effects=(Effect(
                                        EffectType.APPLY_POWER, 1, Target.ENEMY,
                                        power=SPIKER),))
                    for index, hp in enumerate((1, 10)))
    state = new_game(deck=(), cards={AREA_ATTACK.key: AREA_ATTACK},
                     enemies=enemies, player_hp=10)
    state.hand = [AREA_ATTACK.key]
    played = step(state, PlayCard(0))
    assert [member.hp for member in played.enemy_members] == [0, 9]
    assert played.player_hp == 8


def test_spiker_delayed_reflection_skips_fight_ending_hit():
    state = _state(2)
    state.enemy_hp = 1
    killed = step(state, PlayCard(0))
    assert killed.winner == "player"
    assert killed.player_hp == 10


def test_spiker_power_encodes_thorns_timing_and_limit():
    assert POWERS[SPIKER.key] is SPIKER
    tokens = mechanic_tokens(SPIKER)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS for token in tokens)
    assert any(token.kind == 107 for token in tokens)
    assert any(token.kind == 29 for token in tokens)
    assert any(token.trigger == Trigger.ATTACK_EFFECT_TARGETED_ENEMY
               for token in tokens)
