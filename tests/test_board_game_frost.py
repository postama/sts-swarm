from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import FROST, ORBS


def test_frost_passive_and_evoke_grant_one_block_each():
    channel = CardDefinition("test_channel", 0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST),))
    state = new_game(deck=(channel.key,), cards={channel.key: channel}, hand_size=1,
                     orb_slots=1, enemy_attack=2)
    state.player_dexterity = 3
    state = step(state, PlayCard(0))
    initial_hp = state.player_hp
    state = step(state, EndTurn())
    assert state.orbs == [FROST]
    assert state.player_hp == initial_hp - 1
    assert state.block == 0  # Ordinary Block expires at the next turn start.
    state = step(state, PlayCard(0))
    assert state.block == 1  # Evoke is not card Block, so Dexterity does not apply.


def test_frost_is_registered_and_encodes_block_timing():
    assert ORBS[FROST.key] is FROST
    tokens = mechanic_tokens(FROST)
    assert sum(token.effect_type == EffectType.GAIN_BLOCK for token in tokens) == 2


def test_frost_passive_and_evoke_use_separate_orb_bonuses():
    channel = CardDefinition("test_channel", 0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST),))
    state = new_game(deck=(channel.key,), cards={channel.key: channel}, hand_size=1,
                     orb_slots=1, enemy_attack=4)
    state.orbs = [FROST]
    state.orb_passive_bonus = 2
    state.orb_evoke_bonus = 3
    state.player_dexterity = 5

    after_turn = step(state, EndTurn())
    assert after_turn.player_hp == state.player_hp - 1  # 1 + 2 passive Block.
    assert after_turn.block == 0

    evoked = step(after_turn, PlayCard(0))
    assert evoked.block == 4  # 1 + 3 evoke Block; Dexterity applies to neither.
    assert evoked.orbs == [FROST]
