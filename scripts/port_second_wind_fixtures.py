"""Second Wind reference plays over typed mixed hands, retaining the Block cap correction."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.second_wind import CARD, UPGRADED


KINDS = {"attack": CardKind.ATTACK, "skill": CardKind.SKILL, "skill2": CardKind.SKILL,
         "power": CardKind.POWER, "status": CardKind.STATUS, "curse": CardKind.CURSE}
HANDS = ((), ("attack",), ("skill",), ("attack", "skill", "power", "status", "curse"),
         ("attack", "skill", "skill2", "status"))


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for held in HANDS:
            for block in (0, 19):
                cards = {key: CardDefinition(key, 0, (), card_kind=KINDS[key], power=KINDS[key] == CardKind.POWER) for key in held}
                cards[card.key] = card
                state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
                state.hand, state.energy, state.block = [card.key] + list(held), 1, block
                state.retained_hand_indices = set(range(1, len(state.hand)))
                after = step(state, PlayCard(0))
                cases.append({"key": card.key, "held": list(held), "block": block,
                              "after": {"hand": after.hand, "discard": after.discard_pile,
                                        "exhaust": after.exhaust_pile, "energy": after.energy,
                                        "python_block": after.block, "block": min(20, after.block),
                                        "retained": sorted(after.hand[i] for i in after.retained_hand_indices)}})
    return {"schema_version": 1, "reference": "cards.second_wind; step/PlayCard",
            "kinds": {key: value.value for key, value in KINDS.items()}, "cases": cases,
            "correction": "official player Block cap 20"}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/second_wind.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
