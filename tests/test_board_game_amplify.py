from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import AMPLIFY, CARDS, DUALCAST
from spire_rl.game.content.board_game.orbs import DARK, LIGHTNING
from spire_rl.game.content.board_game.powers import AMPLIFY as AMPLIFY_POWER


def test_amplify_and_upgrade_stack_dark_evoke_bonus():
    assert CARDS["BGAmplify"] is AMPLIFY
    assert CARDS["BGAmplify+"] is AMPLIFY.upgrade
    for card, stacks in ((AMPLIFY, 3), (AMPLIFY.upgrade, 5)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        state.orbs = [DARK]
        played = step(state, PlayCard(0))
        assert card.power and card.exhaust
        assert played.power_stacks == {AMPLIFY_POWER.key: stacks}
        assert played.orb_type_evoke_bonuses == {DARK.key: stacks}
        assert played.active_powers == [card.key]
        played.hand = [DUALCAST.key]
        result = step(played, PlayCard(0, 0))
        assert result.enemy_hp == state.enemy_hp - 2 * (3 + 1 + stacks)


def test_amplify_encoder_includes_power_effect_and_exhaust():
    tokens = mechanic_tokens(AMPLIFY)
    assert any(token.effect_type == EffectType.GAIN_ORB_TYPE_EVOKE_BONUS for token in tokens)
    assert any(token.kind == 7 for token in tokens)


def test_amplify_does_not_raise_lightning_evoke_damage():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.orbs = [LIGHTNING]
    state.hand = [AMPLIFY.key]
    amplified = step(state, PlayCard(0))
    assert amplified.orb_type_evoke_bonuses == {DARK.key: 3}
    amplified.hand = [DUALCAST.key]
    evoked = step(amplified, PlayCard(0, 0))
    assert evoked.enemy_hp == state.enemy_hp - 4
