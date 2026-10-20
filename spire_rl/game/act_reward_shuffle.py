"""Card reward deck setup when entering Acts II and III.

Source: Slay the Spire: The Board Game rulebook v2.30, page 4,
"Setup for Acts II & III", step D. Skipped cards are already in the rotating
physical deck and therefore take part in the shuffle. Rare rewards stay ordered.
"""

from dataclasses import dataclass

from .definitions import RunRegion


@dataclass(frozen=True, slots=True)
class ActCardRewardShuffle:
    destinations: tuple[RunRegion, ...]
    includes_skipped_cards: bool = True


ACT_CARD_REWARD_SHUFFLE = ActCardRewardShuffle(
    (RunRegion.CITY, RunRegion.BEYOND))
