from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, EffectType, EndTurn, PlayCard, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import DOUBLE_ATTACK
from spire_rl.game.content.board_game.relics import LOADED_DIE, NECRONOMICON, RELICS


def test_necronomicon_grants_attack_replay_on_one_only():
    on_one = new_game(seed=3, deck=(), relics=(NECRONOMICON,), enemy_attack=0)
    off_one = new_game(seed=11, deck=(), relics=(NECRONOMICON,), enemy_attack=0)
    assert (on_one.enemy_roll, on_one.attack_replays) == (1, 1)
    assert (off_one.enemy_roll, off_one.attack_replays) == (2, 0)
    assert on_one.power_stacks[DOUBLE_ATTACK.key] == 1


def test_necronomicon_replays_next_attack_once():
    state = new_game(seed=3, deck=(), cards=CARDS, relics=(NECRONOMICON,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = ["BGStrike_R", "BGStrike_R"]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert (first.enemy_hp, first.attack_replays) == (8, 0)
    assert (second.enemy_hp, second.attack_replays) == (7, 0)
    assert first.energy == state.energy - 1


def test_necronomicon_waits_through_skill_and_expires_if_unused() -> None:
    state = new_game(seed=3, deck=(), cards=CARDS, relics=(NECRONOMICON,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = ["BGDefend_R", "BGStrike_R"]
    after_skill = step(state, PlayCard(0))
    assert after_skill.attack_replays == 1
    assert after_skill.enemy_hp == 10
    after_attack = step(after_skill, PlayCard(0))
    assert after_attack.enemy_hp == 8
    assert after_attack.attack_replays == 0
    assert step(after_skill, EndTurn()).attack_replays == 0


def test_necronomicon_ability_can_be_copied_on_six():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, NECRONOMICON),
                     enemy_attack=0)
    assert state.attack_replays == 0
    copied = step(state, CopyDieAbility(1))
    assert copied.attack_replays == 1
    assert copied.die_copy_any == 0


def test_necronomicon_encoder_links_die_to_double_attack():
    assert RELICS[NECRONOMICON.key] is NECRONOMICON
    tokens = mechanic_tokens(NECRONOMICON)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert any(t.trigger == Trigger.DIE_ABILITY for t in tokens)
    assert sum(t.effect_type == EffectType.APPLY_POWER for t in tokens) == 2
    assert any(t.effect_type == EffectType.GRANT_ATTACK_REPLAY for t in tokens)
