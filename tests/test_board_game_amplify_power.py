from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import DARK, FROST
from spire_rl.game.content.board_game.powers import AMPLIFY, POWERS


def test_amplify_power_stacks_and_only_changes_dark_evoke():
    assert POWERS[AMPLIFY.key] is AMPLIFY
    apply = CardDefinition("apply", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=AMPLIFY),))
    evoke = CardDefinition("evoke", 0, (
        Effect(EffectType.EVOKE_ORB, 1, Target.CHOSEN_ORB),))
    state = new_game(deck=(apply.key,), cards={apply.key: apply, evoke.key: evoke},
                     hand_size=1, enemy_attack=0)
    state.orbs = [DARK, FROST]
    boosted = step(state, PlayCard(0))
    assert boosted.power_stacks == {AMPLIFY.key: 2}
    assert boosted.orb_type_evoke_bonuses == {DARK.key: 2}
    boosted.hand = [evoke.key]
    dark = step(boosted, PlayCard(0, 0))
    assert dark.enemy_hp == state.enemy_hp - 5
    frost = step(boosted, PlayCard(0, 1))
    assert frost.block == 1
    assert state.orb_type_evoke_bonuses == {}


def test_amplify_power_encodes_dark_target():
    tokens = mechanic_tokens(AMPLIFY)
    assert any(token.effect_type == EffectType.GAIN_ORB_TYPE_EVOKE_BONUS for token in tokens)
    assert any(token.entity_type == 5 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(AMPLIFY).shape == (16,)
