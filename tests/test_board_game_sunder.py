from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SUNDER
from spire_rl.game.content.board_game.enemies import SLIME_BOSS_VARIANTS


def test_sunder_refunds_energy_only_on_kill():
    for card, damage in ((SUNDER, 5), (SUNDER.upgraded(), 7)):
        for hp, block, refund in ((damage, 0, 3), (damage + 1, 0, 0),
                                  (damage, 1, 0)):
            state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                             enemy_hp=hp)
            state.hand = [card.key]
            state.enemy_block = block
            result = step(state, PlayCard(0))
            assert result.enemy_hp == max(0, hp - max(0, damage - block))
            assert result.energy == state.energy - 3 + refund


def test_sunder_encoder_links_damage_then_defeat_reward():
    for card in (SUNDER, SUNDER.upgraded()):
        effects = [t for t in mechanic_tokens(card) if t.effect_type]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.GAIN_ENERGY]
        assert effects[1].enemy_defeat_condition == 1
        assert effects[1].resource == Resource.ENERGY
        assert any(t.kind == 64 and t.resource == Resource.ENEMY_HP
                   for t in mechanic_tokens(card))


def test_sunder_does_not_refund_energy_on_pending_slime_boss_split():
    for card, damage in ((SUNDER, 5), (SUNDER.upgraded(), 7)):
        state = new_game(deck=(), cards={card.key: card},
                         enemy=SLIME_BOSS_VARIANTS[0])
        state.enemy_hp = damage
        state.hand = [card.key]
        splitting = step(state, PlayCard(0))
        assert splitting.enemy_pending_lethal_move
        assert splitting.energy == 0
