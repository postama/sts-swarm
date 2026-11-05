from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import PANACEA
from spire_rl.game.content.board_game.cards.panacea import UPGRADED


def test_panacea_retains_then_clears_debuffs_and_exhausts():
    state = new_game(deck=(PANACEA.key,), cards={PANACEA.key: PANACEA},
                     hand_size=1, enemy_attack=0)
    state.player_weak = 2
    state.player_vulnerable = 2
    retained = step(state, EndTurn())
    assert retained.hand == [PANACEA.key]
    played = step(retained, PlayCard(0))
    assert (played.player_weak, played.player_vulnerable) == (0, 0)
    assert played.exhaust_pile == [PANACEA.key]


def test_upgraded_panacea_has_same_combat_effects():
    assert PANACEA.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED},
                     hand_size=1)
    state.player_weak = 1
    state.player_vulnerable = 1
    played = step(state, PlayCard(0))
    assert (played.player_weak, played.player_vulnerable, played.exhaust_pile) == (
        0, 0, [UPGRADED.key]
    )


def test_panacea_targets_any_player_and_upgrade_all_players():
    for card, target in ((PANACEA, Target.ANY_PLAYER),
                         (UPGRADED, Target.ALL_PLAYERS)):
        assert [effect.target for effect in card.effects] == [target, target]
        tokens = [token for token in mechanic_tokens(card)
                  if token.effect_type in (EffectType.CLEAR_WEAK,
                                           EffectType.CLEAR_VULNERABLE)]
        assert [token.target for token in tokens] == [target, target]
