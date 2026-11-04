from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, ChooseEnemyTarget,
                           CopyDieAbility, Effect, EffectType, EnemyDefinition,
                           PlayCard, Target, Trigger, legal_actions, new_game,
                           step)
from spire_rl.game.definitions import DamageKind
from spire_rl.game.content.board_game.cards import (CARDS, DUALITY_2_BLOCK,
                                                    DUALITY_2_DAMAGE)
from spire_rl.game.content.board_game.relics import (DUALITY, LOADED_DIE,
                                                     NILRYS_CODEX, RELICS)


def test_duality_rolled_effects_are_distinct():
    for seed, roll, block, enemy_hp in ((11, 2, 2, 10), (1, 4, 0, 8),
                                        (4, 3, 0, 10)):
        state = new_game(seed=seed, deck=(), relics=(DUALITY,),
                         enemy_hp=10, enemy_attack=0)
        if roll == 4:
            assert legal_actions(state) == (ChooseEnemyTarget(0),)
            state = step(state, ChooseEnemyTarget(0))
        assert (state.enemy_roll, state.block, state.enemy_hp) == (
            roll, block, enemy_hp)


def test_duality_wildcard_copy_offers_block_or_damage():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, DUALITY),
                     enemy_hp=10, enemy_attack=0)
    assert CopyDieAbility(1, 0) in legal_actions(state)
    assert CopyDieAbility(1, 1) in legal_actions(state)
    block = step(state, CopyDieAbility(1, 0))
    damage = step(state, CopyDieAbility(1, 1))
    assert (block.block, block.enemy_hp) == (2, 10)
    assert (damage.block, damage.enemy_hp) == (0, 10)
    assert step(damage, ChooseEnemyTarget(0)).enemy_hp == 8


def test_duality_two_copy_is_fixed_block():
    state = new_game(seed=1, deck=(), relics=(NILRYS_CODEX, DUALITY),
                     enemy_hp=10, enemy_attack=0)
    state = step(state, ChooseEnemyTarget(0))
    assert state.enemy_hp == 8
    copied = step(state, CopyDieAbility(1))
    assert (copied.block, copied.enemy_hp) == (2, 8)
    assert CopyDieAbility(1, 1) not in legal_actions(state)


def test_duality_encoder_preserves_choice_and_two_copy():
    assert RELICS[DUALITY.key] is DUALITY
    tokens = mechanic_tokens(DUALITY)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.kind == 31 for t in tokens) == 2
    assert any(t.trigger == Trigger.DIE_COPY_TWO_USED for t in tokens)
    assert sum(t.effect_type == EffectType.GAIN_BLOCK for t in tokens) == 3
    assert any(t.effect_type == EffectType.DEAL_DAMAGE
               and t.target == Target.CHOSEN_ENEMY for t in tokens)


def test_duality_block_option_is_fixed_with_dexterity():
    assert CARDS[DUALITY_2_BLOCK.key] is DUALITY_2_BLOCK
    assert DUALITY.die_ability_options[0] == DUALITY_2_BLOCK.effects
    choice = CardDefinition("duality_block_choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(DUALITY_2_BLOCK,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice})
    state.hand = [choice.key]
    state.player_dexterity = 3
    assert step(step(state, PlayCard(0)), ChooseCardOption(0)).block == 2
    assert any(t.kind == 120 for t in mechanic_tokens(choice))


def test_duality_damage_option_is_thorns_and_ignores_strength():
    assert CARDS[DUALITY_2_DAMAGE.key] is DUALITY_2_DAMAGE
    assert DUALITY.die_ability_options[1] == DUALITY_2_DAMAGE.effects
    assert DUALITY_2_DAMAGE.effects[0].damage_kind == DamageKind.THORNS
    assert any(t.effect_type == EffectType.DEAL_DAMAGE
               and t.damage_kind == DamageKind.THORNS
               for t in mechanic_tokens(DUALITY_2_DAMAGE))
    choice = CardDefinition("duality_damage_choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(DUALITY_2_DAMAGE,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice}, enemy_hp=10)
    state.hand = [choice.key]
    state.player_strength = 3
    pending = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert step(pending, ChooseEnemyTarget(0)).enemy_hp == 8


def test_duality_damage_option_chooses_among_living_enemies():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, DUALITY),
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    pending = step(state, CopyDieAbility(1, 1))
    assert set(legal_actions(pending)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.enemy_hp, chosen.enemy_members[1].hp) == (8, 6)
