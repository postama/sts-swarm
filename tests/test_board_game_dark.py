from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import DARK, ORBS


def test_dark_evoke_scales_with_powers_played_and_ignores_attack_strength():
    assert ORBS[DARK.key] is DARK
    power = CardDefinition("power", 0, (), power=True)
    evoke = CardDefinition("evoke", 0, (
        Effect(EffectType.EVOKE_ORB, 1, Target.CHOSEN_ORB),))
    state = new_game(deck=(power.key, evoke.key),
                     cards={power.key: power, evoke.key: evoke}, hand_size=2,
                     enemy_attack=0)
    state.orbs = [DARK]
    state.hand = [power.key, evoke.key]
    state.player_strength = 4
    played = step(state, PlayCard(0))
    result = step(played, PlayCard(0, 0))
    assert result.enemy_hp == state.enemy_hp - 4
    assert result.orbs == []
    assert state.powers_played_this_combat == 0


def test_dark_has_no_passive_and_obeys_three_orb_empty_slot_cap():
    channel = CardDefinition("channel", 0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=DARK),))
    state = new_game(deck=(channel.key,), cards={channel.key: channel}, hand_size=1,
                     orb_slots=4, enemy_attack=0)
    state.orbs = [DARK, DARK, DARK]
    blocked = step(state, PlayCard(0))
    assert blocked.orbs == [DARK, DARK, DARK]
    after_turn = step(blocked, EndTurn())
    assert after_turn.enemy_hp == state.enemy_hp
    full = state.clone()
    full.orb_slots = 3
    allowed = step(full, PlayCard(0))
    assert allowed.orbs == [DARK, DARK, DARK]
    assert allowed.enemy_hp == full.enemy_hp - 3


def test_dark_encoder_exposes_power_history_and_orb_cap():
    tokens = mechanic_tokens(DARK)
    assert any(token.bonus_per_power_played > 0 for token in tokens)
    assert any(token.kind == 19 and token.amount > 0 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(DARK).shape == (16,)
