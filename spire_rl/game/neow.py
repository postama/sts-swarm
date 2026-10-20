"""Neow blessing cards from BGNeowEvent/BGNeowReward in the pinned mod."""

from dataclasses import dataclass

from .definitions import ActKey, DailyModifier, Effect, EffectType, RoomKind, RunMode, RunRegion, Target
from .rng import RNG
from .boss_relic_deck import BOSS_RELIC_OFFER_SIZE


# BGNeowEvent.blessing's active rewardoptions list. The first symbol in each
# option is its drawback; the second is its reward.
NEOW_BLESSING_CARDS: tuple[str, ...] = (
    "-= -t DX", "-u -r DX", "-u -? CX", "-= -r D!", "-u -P C!",
    "-5 -? G!", "-= -? G%", "-u -5 C%", "-P -c G%", "-r -t D%",
    "-= -u GR", "-t -5 GR", "-? -c DR", "-? -t CU", "-r -5 GU",
    "-u -P DU", "-= -P CT", "-r -t 3T", "-t -5 C)", "-r -P CW",
)


def _effect(kind: EffectType, amount: int) -> Effect:
    return Effect(kind, amount, Target.SELF)


_DRAWBACKS: dict[str, Effect | None] = {
    "-": None,
    "D": _effect(EffectType.LOSE_HP, 2),
    "3": _effect(EffectType.LOSE_HP, 3),
    "G": _effect(EffectType.LOSE_GOLD_UP_TO, 3),
    "C": _effect(EffectType.DRAW_ROTATING_CURSE, 1),
}

_REWARDS: dict[str, tuple[Effect, ...]] = {
    "4": (_effect(EffectType.GAIN_GOLD, 4),),
    "8": (_effect(EffectType.GAIN_GOLD, 8),),
    "C": (_effect(EffectType.GAIN_RANDOM_NORMAL_CARDS, 2),),
    "V": (_effect(EffectType.OFFER_NORMAL_CARD_PACKS, 2),),
    "=": (_effect(EffectType.OFFER_COLORLESS_CARD_PACKS, 1),),
    "t": (_effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 1),),
    "X": (_effect(EffectType.GAIN_GOLD, 10),),
    "u": (_effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1),),
    "r": (_effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1),),
    "?": (_effect(EffectType.GAIN_RANDOM_RARE_CARDS, 1),),
    "P": (_effect(EffectType.GAIN_RANDOM_POTIONS, 3),),
    "!": (_effect(EffectType.OFFER_RARE_CARD_CHOICE, 3),),
    "5": (_effect(EffectType.GAIN_GOLD, 5),),
    "%": (_effect(EffectType.GAIN_RANDOM_RELIC, 1),),
    "c": (_effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1),),
    "R": (_effect(EffectType.REMOVE_MASTER_DECK_CARDS, 2),),
    "T": (_effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 2),),
    "U": (_effect(EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS, 2),),
    ")": (_effect(EffectType.OFFER_COLORLESS_CARD_PACKS, 2),),
    "+": (_effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 2),),
    "W": (_effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1),
          _effect(EffectType.GAIN_GOLD, 5)),
}


@dataclass(frozen=True, slots=True)
class NeowOption:
    drawback: Effect | None
    rewards: tuple[Effect, ...]


@dataclass(frozen=True, slots=True)
class NeowDailyBlessing:
    """Nonstandard Neow entry and enabled modifier rewards."""

    mode: RunMode = RunMode.DAILY
    modifiers: frozenset[DailyModifier] = frozenset()
    effects: tuple[Effect, ...] = ()


NEOW_DAILY_BLESSING = NeowDailyBlessing()
# Board-game rulebook v2.30 page 21: Heirloom starts with a random Boss relic.
# BGNeowEvent.dailyBlessing draws a non-boss relic instead.
NEOW_DAILY_HEIRLOOM = NeowDailyBlessing(
    modifiers=frozenset({DailyModifier.HEIRLOOM}),
    effects=(_effect(EffectType.GAIN_RANDOM_BOSS_RELIC, 1),))
NEOW_DAILY_ALLSTAR = NeowDailyBlessing(
    modifiers=frozenset({DailyModifier.ALLSTAR}),
    effects=(_effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 5),))
NEOW_DAILY_SHINY = NeowDailyBlessing(
    modifiers=frozenset({DailyModifier.SHINY}),
    effects=(_effect(EffectType.GAIN_RANDOM_RARE_CARDS, 5),))
NEOW_DAILY_CURSED = NeowDailyBlessing(
    modifiers=frozenset({DailyModifier.CURSED}),
    effects=(_effect(EffectType.GAIN_RANDOM_CURSES, 2),))
NEOW_DAILY_SPECIALIZED = NeowDailyBlessing(
    modifiers=frozenset({DailyModifier.SPECIALIZED}),
    effects=(_effect(EffectType.REVEAL_DUPLICATE_RANDOM_CARD, 5),))
NEOW_DAILY_SPECIALIZED_WITH_SEALED = NeowDailyBlessing(
    modifiers=frozenset({DailyModifier.SPECIALIZED, DailyModifier.SEALED_DECK}),
    effects=(_effect(EffectType.GAIN_DUPLICATE_RANDOM_CARD, 5),))


@dataclass(frozen=True, slots=True)
class NeowDailySealedDeck:
    """Sealed Deck's unique offer and master-deck selection."""

    offer_count: int = 30
    choose_count: int = 10


NEOW_DAILY_SEALED_DECK = NeowDailySealedDeck()


@dataclass(frozen=True, slots=True)
class NeowQuickStartOpening:
    """Source quickStartQuantities rows 1 and 2 for the chosen destination."""

    target_region: RunRegion
    effects: tuple[Effect, ...]


NEOW_QUICK_START_OPENINGS: dict[RunRegion, NeowQuickStartOpening] = {
    target: NeowQuickStartOpening(target, (
        _effect(EffectType.GAIN_GOLD, gold),
        _effect(EffectType.OFFER_NORMAL_CARD_PACKS, cards)))
    for target, gold, cards in ((RunRegion.CITY, 6, 4),
                                (RunRegion.BEYOND, 7, 4),
                                (RunRegion.ENDING, 10, 5))
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartTransform:
    """Optional row-3 transform, whose source picker includes purgeable Curses."""

    effect: Effect


NEOW_QUICK_START_TRANSFORM = NeowQuickStartTransform(Effect(
    EffectType.TRANSFORM_MASTER_DECK_CARDS, 1, Target.SELF,
    include_purgeable_curses=True))


@dataclass(frozen=True, slots=True)
class NeowQuickStartDieFace:
    """One visible face of the six-sided quick-start reward die."""

    face: int
    effects: tuple[Effect, ...]
    optional: bool = False


NEOW_QUICK_START_DIE_FACES: dict[int, NeowQuickStartDieFace] = {
    1: NeowQuickStartDieFace(1, (_effect(EffectType.GAIN_RANDOM_RELIC, 1),)),
    2: NeowQuickStartDieFace(2, (NEOW_QUICK_START_TRANSFORM.effect,), True),
    3: NeowQuickStartDieFace(3, (_effect(EffectType.GAIN_GOLD, 1),
                                _effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 3))),
    4: NeowQuickStartDieFace(4, (_effect(EffectType.GAIN_GOLD, 2),
                                _effect(EffectType.GAIN_RANDOM_POTIONS, 1))),
    5: NeowQuickStartDieFace(5, (_effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1),)),
    6: NeowQuickStartDieFace(6, (_effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1),), True),
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartPotion:
    """The one potion reward in quickStartQuantities row 5."""

    effect: Effect


NEOW_QUICK_START_POTION = NeowQuickStartPotion(
    _effect(EffectType.GAIN_RANDOM_POTIONS, 1))


@dataclass(frozen=True, slots=True)
class NeowQuickStartRelics:
    """Physical non-boss relic draws from quickStartQuantities row 6."""

    target_region: RunRegion
    count: int
    effect: Effect


NEOW_QUICK_START_RELICS: dict[RunRegion, NeowQuickStartRelics] = {
    target: NeowQuickStartRelics(target, count,
                                _effect(EffectType.GAIN_RANDOM_RELIC, 1))
    for target, count in ((RunRegion.CITY, 2),
                          (RunRegion.BEYOND, 4),
                          (RunRegion.ENDING, 6))
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartBossChest:
    """BGNeowQuickStart/BGNeowBossChest: three previews, one claim or skip."""

    target_region: RunRegion
    rounds: int
    options_per_round: int = BOSS_RELIC_OFFER_SIZE
    claims_per_round: int = 1
    can_skip: bool = True


NEOW_QUICK_START_BOSS_CHESTS: dict[RunRegion, NeowQuickStartBossChest] = {
    target: NeowQuickStartBossChest(target, rounds)
    for target, rounds in ((RunRegion.CITY, 1),
                           (RunRegion.BEYOND, 2),
                           (RunRegion.ENDING, 2))
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartRareCards:
    """One or two three-card rare offers from quickStartQuantities row 7."""

    target_region: RunRegion
    rounds: int
    effect: Effect


NEOW_QUICK_START_RARE_CARDS: dict[RunRegion, NeowQuickStartRareCards] = {
    target: NeowQuickStartRareCards(
        target, rounds, _effect(EffectType.OFFER_RARE_CARD_CHOICE, 3))
    for target, rounds in ((RunRegion.CITY, 1),
                           (RunRegion.BEYOND, 2),
                           (RunRegion.ENDING, 2))
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartLaterCards:
    """Normal card packs after the boss chest; Act II receives none."""

    target_region: RunRegion
    count: int
    effect: Effect | None


NEOW_QUICK_START_LATER_CARDS: dict[RunRegion, NeowQuickStartLaterCards] = {
    target: NeowQuickStartLaterCards(
        target, count,
        _effect(EffectType.OFFER_NORMAL_CARD_PACKS, count) if count else None)
    for target, count in ((RunRegion.CITY, 0),
                          (RunRegion.BEYOND, 3),
                          (RunRegion.ENDING, 5))
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartRemoval:
    """Selectable post-chest purge counts in quickStartQuantities row 10."""

    target_region: RunRegion
    choices: tuple[int, ...]
    effects: tuple[Effect, ...]


NEOW_QUICK_START_REMOVAL: dict[RunRegion, NeowQuickStartRemoval] = {
    target: NeowQuickStartRemoval(
        target, choices,
        tuple(_effect(EffectType.REMOVE_MASTER_DECK_CARDS, count)
              for count in choices if count))
    for target, choices in ((RunRegion.CITY, (0,)),
                            (RunRegion.BEYOND, (1, 0)),
                            (RunRegion.ENDING, (2, 1, 0)))
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartUpgrades:
    """Chosen master-deck upgrades from quickStartQuantities row 11."""

    target_region: RunRegion
    effect: Effect


NEOW_QUICK_START_UPGRADES: dict[RunRegion, NeowQuickStartUpgrades] = {
    target: NeowQuickStartUpgrades(
        target, _effect(EffectType.UPGRADE_MASTER_DECK_CARDS, count))
    for target, count in ((RunRegion.CITY, 2),
                          (RunRegion.BEYOND, 4),
                          (RunRegion.ENDING, 6))
}


@dataclass(frozen=True, slots=True)
class NeowQuickStartMerchant:
    """The source's ShopRoom handoff after the upgrade reward."""

    room_kind: RoomKind


NEOW_QUICK_START_MERCHANT = NeowQuickStartMerchant(RoomKind.SHOP)


@dataclass(frozen=True, slots=True)
class NeowQuickStartDestination:
    """Direct Act jump when leaving the quick-start merchant."""

    target_region: RunRegion
    granted_keys: frozenset[ActKey] = frozenset()


NEOW_QUICK_START_DESTINATIONS: dict[RunRegion, NeowQuickStartDestination] = {
    target: NeowQuickStartDestination(
        target, frozenset(ActKey) if target == RunRegion.ENDING else frozenset())
    for target in (RunRegion.CITY, RunRegion.BEYOND, RunRegion.ENDING)
}


def neow_card_options(card: str) -> tuple[NeowOption, ...]:
    """Decode one physical blessing card into shared mechanical effects."""
    return tuple(NeowOption(_DRAWBACKS[code[0]], _REWARDS[code[1]])
                 for code in card.split())


def draw_neow_blessing(state: int) -> tuple[tuple[NeowOption, ...], int]:
    """Draw one of the source's 20 equiprobable three-option cards."""
    rng = RNG(state)
    card = NEOW_BLESSING_CARDS[int(rng.random() * len(NEOW_BLESSING_CARDS))]
    return neow_card_options(card), rng.state
