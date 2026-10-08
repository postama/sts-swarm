from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CLASH


def test_clash_and_upgrade_require_only_attacks_in_hand():
    for card, damage in ((CLASH, 3), (CLASH.upgraded(), 4)):
        attack_hand = new_game(deck=(card.key, "BGStrike_R"), cards=CARDS,
                               hand_size=2)
        choice = PlayCard(attack_hand.hand.index(card.key))
        assert choice in legal_actions(attack_hand)
        result = step(attack_hand, choice)
        assert result.enemy_hp == attack_hand.enemy_hp - damage

        skill_hand = new_game(deck=(card.key, "BGDefend_R"), cards=CARDS,
                              hand_size=2)
        assert PlayCard(skill_hand.hand.index(card.key)) not in legal_actions(skill_hand)
        curse_hand = new_game(deck=(card.key, "BGInjury"), cards=CARDS,
                              hand_size=2)
        assert PlayCard(curse_hand.hand.index(card.key)) not in legal_actions(curse_hand)


def test_clash_constraint_is_encoded_for_both_versions():
    for card in (CLASH, CLASH.upgraded()):
        assert any(token.kind == 27 for token in mechanic_tokens(card))
