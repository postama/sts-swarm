from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CHARGE_BATTERY
from spire_rl.game.content.board_game.orbs import LIGHTNING


def test_charge_battery_block_and_energy_depend_on_filled_orbs():
    assert CARDS["BGChargeBattery"] is CHARGE_BATTERY
    assert CARDS["BGChargeBattery+"] is CHARGE_BATTERY.upgrade
    for card, expected_block in ((CHARGE_BATTERY, 2), (CHARGE_BATTERY.upgrade, 3)):
        for orb_count in (0, 2, 3):
            state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
            state.orbs = [LIGHTNING] * orb_count
            result = step(state, PlayCard(0))
            assert result.block == expected_block
            assert result.energy == 2 + (orb_count >= 3)
            assert state.energy == 3


def test_charge_battery_encodes_energy_threshold():
    tokens = mechanic_tokens(CHARGE_BATTERY)
    assert any(token.effect_type == EffectType.GAIN_ENERGY and token.min_orbs > 0
               and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.kind == 307 and token.resource == Resource.ORBS_IN_PLAY
               for token in tokens)


def test_charge_battery_dexterity_changes_block_not_orb_threshold():
    state = new_game(deck=(CHARGE_BATTERY.upgrade.key,), cards=CARDS,
                     hand_size=1, orb_slots=3)
    state.player_dexterity = 1
    state.orbs = [LIGHTNING] * 3
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (4, 3)
