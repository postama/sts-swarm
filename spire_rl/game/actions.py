from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class PlayCard:
    hand_index: int
    orb_index: int | None = None
    x_energy: int | None = None
    hand_indices: tuple[int, ...] = ()
    discard_index: int | None = None
    discard_indices: tuple[int, ...] = ()
    enemy_index: int = 0
    other_enemy_index: int | None = None


@dataclass(frozen=True, slots=True)
class ChooseEnemyTarget:
    enemy_index: int
    other_enemy_index: int | None = None


@dataclass(frozen=True, slots=True)
class ReplayCard:
    orb_index: int | None = None
    hand_indices: tuple[int, ...] = ()
    discard_index: int | None = None
    x_energy: int | None = None
    discard_indices: tuple[int, ...] = ()
    enemy_index: int = 0
    other_enemy_index: int | None = None


@dataclass(frozen=True, slots=True)
class DiscardCard:
    hand_index: int


@dataclass(frozen=True, slots=True)
class DiscardCards:
    hand_indices: tuple[int, ...]


@dataclass(frozen=True, slots=True)
class PutHandCardOnDrawTop:
    hand_index: int


@dataclass(frozen=True, slots=True)
class ChooseDrawPileCards:
    draw_indices: tuple[int, ...]


@dataclass(frozen=True, slots=True)
class ChooseDrawPileCardToPlayTwice:
    draw_index: int


@dataclass(frozen=True, slots=True)
class ChooseScryDiscards:
    revealed_indices: tuple[int, ...] = ()


@dataclass(frozen=True, slots=True)
class ChooseAutoplayOrder:
    """Choose the next revealed card to play; drawn_indices has one index."""

    drawn_indices: tuple[int, ...]


@dataclass(frozen=True, slots=True)
class PlayQueuedCard:
    orb_index: int | None = None
    hand_indices: tuple[int, ...] = ()
    discard_index: int | None = None
    discard_indices: tuple[int, ...] = ()
    enemy_index: int = 0
    other_enemy_index: int | None = None


@dataclass(frozen=True, slots=True)
class ContinueAutoplay:
    pass


@dataclass(frozen=True, slots=True)
class ResolvePendingEndTurn:
    pass


@dataclass(frozen=True, slots=True)
class ChooseEndTurnHandOrder:
    hand_indices: tuple[int, ...]


@dataclass(frozen=True, slots=True)
class ChooseExhaustCard:
    exhaust_index: int


@dataclass(frozen=True, slots=True)
class ChooseCardOption:
    option_index: int


@dataclass(frozen=True, slots=True)
class EndTurn:
    orb_choices: tuple[int, ...] = ()
    cards_before_metallicize: bool = False


@dataclass(frozen=True, slots=True)
class ChooseRetainCards:
    hand_indices: tuple[int, ...] = ()


@dataclass(frozen=True, slots=True)
class UsePotion:
    potion_index: int
    hand_indices: tuple[int, ...] = ()
    discard_index: int | None = None
    discard_indices: tuple[int, ...] = ()
    enemy_index: int = 0


@dataclass(frozen=True, slots=True)
class DiscardPotion:
    potion_index: int


@dataclass(frozen=True, slots=True)
class ClaimPendingPotion:
    pending_index: int


@dataclass(frozen=True, slots=True)
class DiscardPendingPotion:
    pending_index: int


@dataclass(frozen=True, slots=True)
class ChooseCourierDeck:
    kind: str


@dataclass(frozen=True, slots=True)
class BuyPurchaseOffer:
    pass


@dataclass(frozen=True, slots=True)
class DiscardPurchaseOffer:
    pass


@dataclass(frozen=True, slots=True)
class UseRelic:
    relic_index: int
    hand_indices: tuple[int, ...] = ()
    discard_index: int | None = None
    discard_indices: tuple[int, ...] = ()


@dataclass(frozen=True, slots=True)
class UsePower:
    power_key: str


@dataclass(frozen=True, slots=True)
class UseShiv:
    enemy_index: int = 0


@dataclass(frozen=True, slots=True)
class UseMiracle:
    pass


@dataclass(frozen=True, slots=True)
class DiscardExcessShiv:
    pass


@dataclass(frozen=True, slots=True)
class LockDieRoll:
    pass


@dataclass(frozen=True, slots=True)
class SelectDieRoll:
    roll: int


@dataclass(frozen=True, slots=True)
class CopyDieAbility:
    relic_index: int
    option_index: int = 0
    hand_indices: tuple[int, ...] = ()


@dataclass(frozen=True, slots=True)
class DeclineDieCopy:
    pass


@dataclass(frozen=True, slots=True)
class DeclineTwoDieCopy:
    pass


Action = (PlayCard | ChooseEnemyTarget | ReplayCard | DiscardCard | DiscardCards | PutHandCardOnDrawTop |
          ChooseDrawPileCards | ChooseDrawPileCardToPlayTwice | ChooseScryDiscards |
          ChooseAutoplayOrder | PlayQueuedCard |
          ContinueAutoplay | ResolvePendingEndTurn | ChooseEndTurnHandOrder |
          ChooseExhaustCard | ChooseCardOption |
          ChooseRetainCards |
          UsePotion | DiscardPotion | ClaimPendingPotion | DiscardPendingPotion |
          ChooseCourierDeck | BuyPurchaseOffer | DiscardPurchaseOffer |
          UseRelic | UsePower | UseShiv | UseMiracle |
          DiscardExcessShiv | EndTurn | LockDieRoll |
          SelectDieRoll | CopyDieAbility | DeclineDieCopy | DeclineTwoDieCopy)
