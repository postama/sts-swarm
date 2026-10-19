"""Source-defined card insertion during Exordium ascension setup."""

from dataclasses import dataclass

from .content.board_game.cards.ascenders_bane import CARD as ASCENDERS_BANE
from .definitions import CardDefinition, Effect, EffectType, Target


@dataclass(frozen=True, slots=True)
class AscensionStartingCard:
    minimum_ascension: int
    card: CardDefinition

    def __post_init__(self) -> None:
        if (type(self.minimum_ascension) is not int
                or not 0 <= self.minimum_ascension <= 20
                or not isinstance(self.card, CardDefinition)):
            raise ValueError("starting card needs an ascension threshold and card")


# Ascension259Patch.MaxHPPatch adds this directly to the top of the master deck.
ASCENDERS_BANE_START = AscensionStartingCard(5, ASCENDERS_BANE)


@dataclass(frozen=True, slots=True)
class AscensionMaxHpLoss:
    minimum_ascension: int
    amount: int

    def __post_init__(self) -> None:
        if (type(self.minimum_ascension) is not int
                or not 0 <= self.minimum_ascension <= 20
                or type(self.amount) is not int or self.amount <= 0):
            raise ValueError("starting maximum HP loss needs a threshold and amount")


# Ascension259Patch calls each board-game character's one-HP loss method.
ASCENSION_START_MAX_HP_LOSS = AscensionMaxHpLoss(2, 1)


@dataclass(frozen=True, slots=True)
class AscensionStartingHpBelowMax:
    minimum_ascension: int
    amount: int

    def __post_init__(self) -> None:
        if (type(self.minimum_ascension) is not int
                or not 0 <= self.minimum_ascension <= 20
                or type(self.amount) is not int or self.amount <= 0):
            raise ValueError("starting HP offset needs a threshold and amount")


# Ascension259Patch assigns currentHealth = maxHealth - 1 at level 9.
ASCENSION_START_HP_BELOW_MAX = AscensionStartingHpBelowMax(9, 1)


@dataclass(frozen=True, slots=True)
class AscensionTransitionHeal:
    minimum_ascension: int
    below_threshold: Effect
    at_or_above_threshold: Effect

    def __post_init__(self) -> None:
        if (type(self.minimum_ascension) is not int
                or not 0 <= self.minimum_ascension <= 20
                or self.below_threshold.type != EffectType.HEAL_TO_MAX_HP
                or self.at_or_above_threshold.type != EffectType.HEAL
                or self.below_threshold.target != Target.SELF
                or self.at_or_above_threshold.target != Target.SELF):
            raise ValueError("transition heal needs full and fixed HP effects")


# Ascension259Patch.MaxHPPatch replaces vanilla dungeon-transition healing.
ASCENSION_TRANSITION_HEAL = AscensionTransitionHeal(
    6, Effect(EffectType.HEAL_TO_MAX_HP, 0, Target.SELF),
    Effect(EffectType.HEAL, 4, Target.SELF))
