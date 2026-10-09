from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, UsePotion, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.potions import ATTACK_POTION, POTIONS
from spire_rl.game.content.board_game.powers import DOUBLE_ATTACK


def test_attack_potion_is_consumed_and_replays_next_attack():
    state = new_game(deck=(), cards=CARDS, potions=(ATTACK_POTION,),
                     enemy_hp=10, enemy_attack=0)
    state.hand = ["BGStrike_R"]
    pending = step(state, UsePotion(0))
    assert pending.potions == []
    assert pending.power_stacks[DOUBLE_ATTACK.key] == 1
    attacked = step(pending, PlayCard(0))
    assert (attacked.enemy_hp, attacked.attack_replays) == (8, 0)


def test_attack_potion_encoder_links_to_replay_power():
    assert POTIONS[ATTACK_POTION.key] is ATTACK_POTION
    tokens = mechanic_tokens(ATTACK_POTION)
    assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
    assert any(t.effect_type == EffectType.GRANT_ATTACK_REPLAY for t in tokens)
