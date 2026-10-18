"""Source-verified board-game run events."""

from .accursed_blacksmith import EVENT as ACCURSED_BLACKSMITH
from .beggar import EVENT as BEGGAR
from .back_to_basics import EVENT as BACK_TO_BASICS
from .big_fish import EVENT as BIG_FISH
from .bonfire import EVENT as BONFIRE
from .augmenter import EVENT as AUGMENTER
from .cleric import EVENT as CLERIC
from .colosseum import EVENT as COLOSSEUM
from .cursed_tome import EVENT as CURSED_TOME
from .designer import EVENT as DESIGNER
from .dead_adventurer import EVENT as DEAD_ADVENTURER
from .falling import EVENT as FALLING
from .face_trader import EVENT as FACE_TRADER
from .forgotten_altar import EVENT as FORGOTTEN_ALTAR
from .golden_shrine import EVENT as GOLDEN_SHRINE
from .golden_idol import EVENT as GOLDEN_IDOL
from .golden_wing import EVENT as GOLDEN_WING
from .hallway_encounter import EVENT as HALLWAY_ENCOUNTER
from .gremlin_wheel import EVENT as GREMLIN_WHEEL
from .lab import EVENT as LAB
from .knowing_skull import EVENT as KNOWING_SKULL
from .living_wall import EVENT as LIVING_WALL
from .mind_bloom import EVENT as MIND_BLOOM
from .merchant_encounter import EVENT as MERCHANT_ENCOUNTER
from .nloth import EVENT as NLOTH
from .note_for_yourself import EVENT as NOTE_FOR_YOURSELF
from .purification_shrine import EVENT as PURIFICATION_SHRINE
from .scrap_ooze import EVENT as SCRAP_OOZE
from .secret_portal import EVENT as SECRET_PORTAL
from .sensory_stone import EVENT as SENSORY_STONE
from .the_library import EVENT as THE_LIBRARY
from .the_moai_head import EVENT as THE_MOAI_HEAD
from .the_joust import EVENT as THE_JOUST
from .the_mausoleum import EVENT as THE_MAUSOLEUM
from .tomb_red_mask import EVENT as TOMB_RED_MASK
from .transmogrifier import EVENT as TRANSMOGRIFIER
from .upgrade_shrine import EVENT as UPGRADE_SHRINE
from .winding_halls import EVENT as WINDING_HALLS
from .world_of_goop import EVENT as WORLD_OF_GOOP
from .woman_in_blue import EVENT as WOMAN_IN_BLUE
from .we_meet_again import EVENT as WE_MEET_AGAIN

EVENTS = {event.key: event for event in (ACCURSED_BLACKSMITH, AUGMENTER, BACK_TO_BASICS, BEGGAR, BIG_FISH, BONFIRE, CLERIC, COLOSSEUM, CURSED_TOME, DEAD_ADVENTURER, DESIGNER, FACE_TRADER, FALLING, FORGOTTEN_ALTAR, GOLDEN_IDOL, GOLDEN_SHRINE,
                                        GOLDEN_WING, GREMLIN_WHEEL, HALLWAY_ENCOUNTER, KNOWING_SKULL, LAB, LIVING_WALL, MERCHANT_ENCOUNTER, MIND_BLOOM, NLOTH, NOTE_FOR_YOURSELF, PURIFICATION_SHRINE, SCRAP_OOZE, SECRET_PORTAL, SENSORY_STONE, THE_JOUST, THE_LIBRARY, THE_MAUSOLEUM, THE_MOAI_HEAD, TOMB_RED_MASK, TRANSMOGRIFIER,
                                        UPGRADE_SHRINE, WE_MEET_AGAIN, WINDING_HALLS, WOMAN_IN_BLUE, WORLD_OF_GOOP)}
