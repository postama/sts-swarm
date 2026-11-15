from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, ERUPTION, STRIKE_WATCHER


def test_eruption_deals_damage_before_entering_wrath():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [ERUPTION.key, STRIKE_WATCHER.key]
    erupted = step(state, PlayCard(0))
    assert (erupted.enemy_hp, erupted.stance, erupted.energy) == (8, Stance.WRATH, 1)
    struck = step(erupted, PlayCard(0))
    assert struck.enemy_hp == 6


def test_eruption_already_in_wrath_gets_attack_bonus_and_upgrade_costs_one():
    upgraded = ERUPTION.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS,
                     enemy_hp=10, enemy_attack=0, hand_size=1)
    state.stance = Stance.WRATH
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.energy, played.stance) == (7, 2, Stance.WRATH)


def test_eruption_damage_uses_enemy_block_before_entering_wrath():
    state = new_game(deck=(ERUPTION.key,), cards=CARDS,
                     enemy_hp=10, enemy_attack=0, hand_size=1)
    state.enemy_block = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_block, played.enemy_hp, played.stance) == (
        0, 9, Stance.WRATH)


def test_eruption_variants_encode_damage_then_stance_change():
    assert CARDS[ERUPTION.key] is ERUPTION
    assert CARDS[ERUPTION.upgraded().key] is ERUPTION.upgraded()
    for card in (ERUPTION, ERUPTION.upgraded()):
        tokens = mechanic_tokens(card)
        damage_position = next(i for i, token in enumerate(tokens)
                               if token.effect_type == EffectType.DEAL_DAMAGE and token.kind == 5)
        stance_position = next(i for i, token in enumerate(tokens)
                               if token.effect_type == EffectType.CHANGE_STANCE and token.kind == 5)
        assert damage_position < stance_position
        assert tokens[stance_position].stance == Stance.WRATH
