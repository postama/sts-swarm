from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import NOXIOUS_FUMES
from spire_rl.game.content.board_game.cards.noxious_fumes import UPGRADED
from spire_rl.game.content.board_game.powers import (
    NOXIOUS_FUMES as NOXIOUS_FUMES_POWER, NOXIOUS_FUMES_AOE)
from spire_rl.game.definitions import EffectType, Target


def test_noxious_fumes_poison_starts_on_next_turn():
    state = new_game(deck=(NOXIOUS_FUMES.key,), cards={NOXIOUS_FUMES.key: NOXIOUS_FUMES},
                     hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert (played.enemy_poison, played.active_powers) == (0, [NOXIOUS_FUMES.key])
    assert played.power_stacks[NOXIOUS_FUMES_POWER.key] == 1
    assert step(played, EndTurn()).enemy_poison == 1


def test_upgraded_noxious_fumes_targets_all_enemies():
    assert NOXIOUS_FUMES.upgraded() is UPGRADED
    assert UPGRADED.effects[0].target == Target.SELF
    assert UPGRADED.effects[0].power is NOXIOUS_FUMES_AOE
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.power_stacks[NOXIOUS_FUMES_AOE.key], result.enemy_poison) == (1, 0)
    assert step(result, EndTurn()).enemy_poison == 1


def test_fumes_card_encoding_exposes_power_timing_and_target():
    normal = mechanic_tokens(NOXIOUS_FUMES)
    upgraded = mechanic_tokens(UPGRADED)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.ENEMY for token in normal)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.ALL_ENEMIES for token in upgraded)
